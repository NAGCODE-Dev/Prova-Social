import { createHandler } from './handler.ts';
import type { ReserveResult } from './handler.ts';
import { collectUserData } from './collect.ts';

// Exportação de dados da conta (LGPD): exige sessão válida e devolve apenas os
// dados do próprio usuário em JSON. A service role key existe só aqui, no
// servidor; o cliente recebe o arquivo, nunca a chave.
const supabaseUrl = (Deno.env.get('SUPABASE_URL') ?? '').replace(/\/$/, '');
const anonKey =
  Deno.env.get('SUPABASE_ANON_KEY') ??
  Deno.env.get('SUPABASE_PUBLISHABLE_KEY') ??
  '';
const serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? '';

const TABLE = 'user_data_exports';
const HOUR_MS = 60 * 60 * 1000;

async function authenticate(request: Request): Promise<string | null> {
  const authorization = request.headers.get('authorization') ?? '';
  if (!authorization.startsWith('Bearer ') || !anonKey) return null;
  const response = await fetch(`${supabaseUrl}/auth/v1/user`, {
    headers: {
      apikey: anonKey,
      Authorization: authorization,
    },
  });
  if (!response.ok) return null;
  const user: unknown = await response.json();
  const id = (user as { id?: unknown } | null)?.id;
  return typeof id === 'string' && id.length > 0 ? id : null;
}

function windowStart(now: number): string {
  return new Date(Math.floor(now / HOUR_MS) * HOUR_MS).toISOString();
}

function retryAfterSeconds(window: string, now: number): number {
  const end = Date.parse(window) + HOUR_MS;
  return Math.max(1, Math.ceil((end - now) / 1000));
}

async function reserveExport(userId: string): Promise<ReserveResult> {
  if (!supabaseUrl || !serviceKey) {
    return { reserved: false, reason: 'unavailable' };
  }
  const now = Date.now();
  const window = windowStart(now);
  let response: Response;
  try {
    response = await fetch(`${supabaseUrl}/rest/v1/${TABLE}`, {
      method: 'POST',
      headers: {
        apikey: serviceKey,
        Authorization: `Bearer ${serviceKey}`,
        'content-type': 'application/json',
        Prefer: 'return=minimal',
      },
      body: JSON.stringify({
        user_id: userId,
        window_start: window,
        status: 'pending',
      }),
    });
  } catch {
    return { reserved: false, reason: 'unavailable' };
  }
  if (response.status === 409) {
    return {
      reserved: false,
      reason: 'rate_limited',
      retryAfterSeconds: retryAfterSeconds(window, now),
    };
  }
  if (!response.ok) {
    return { reserved: false, reason: 'unavailable' };
  }
  return { reserved: true, windowStart: window };
}

function rowFilter(userId: string, window: string): string {
  return `user_id=eq.${encodeURIComponent(userId)}&window_start=eq.${encodeURIComponent(window)}`;
}

async function finishExport(
  userId: string,
  window: string,
  bytes: number,
): Promise<void> {
  const response = await fetch(
    `${supabaseUrl}/rest/v1/${TABLE}?${rowFilter(userId, window)}`,
    {
      method: 'PATCH',
      headers: {
        apikey: serviceKey,
        Authorization: `Bearer ${serviceKey}`,
        'content-type': 'application/json',
        Prefer: 'return=minimal',
      },
      body: JSON.stringify({ status: 'completed', bytes }),
    },
  );
  if (!response.ok) {
    throw new Error(`finish export failed with ${response.status}`);
  }
}

async function releaseExport(userId: string, window: string): Promise<void> {
  const response = await fetch(
    `${supabaseUrl}/rest/v1/${TABLE}?${rowFilter(userId, window)}`,
    {
      method: 'DELETE',
      headers: {
        apikey: serviceKey,
        Authorization: `Bearer ${serviceKey}`,
        Prefer: 'return=minimal',
      },
    },
  );
  if (!response.ok) {
    throw new Error(`release export failed with ${response.status}`);
  }
}

Deno.serve(
  createHandler({
    authenticate,
    reserveExport,
    buildExport: (userId) =>
      collectUserData({ userId, supabaseUrl, serviceKey }),
    finishExport,
    releaseExport,
  }),
);
