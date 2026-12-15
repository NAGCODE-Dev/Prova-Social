import { MAX_EXPORT_BYTES } from './collect.ts';
import type { AccountExport } from './collect.ts';

export type ReserveResult =
  | { reserved: true; windowStart: string }
  | { reserved: false; reason: 'rate_limited'; retryAfterSeconds: number }
  | { reserved: false; reason: 'unavailable' };

type Deps = {
  authenticate(request: Request): Promise<string | null>;
  reserveExport(userId: string): Promise<ReserveResult>;
  buildExport(userId: string): Promise<AccountExport>;
  finishExport(
    userId: string,
    windowStart: string,
    bytes: number,
  ): Promise<void>;
  releaseExport(userId: string, windowStart: string): Promise<void>;
};

const allowedOrigins = new Set(['https://prova-social.pages.dev']);

function jsonResponse(
  body: Record<string, unknown>,
  status: number,
  headers: Record<string, string> = {},
): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      'content-type': 'application/json; charset=utf-8',
      'cache-control': 'no-store',
      ...headers,
    },
  });
}

function originAllowed(origin: string): boolean {
  if (allowedOrigins.has(origin)) return true;
  try {
    const url = new URL(origin);
    return (
      url.protocol === 'http:' &&
      (url.hostname === 'localhost' || url.hostname === '127.0.0.1')
    );
  } catch {
    return false;
  }
}

function corsHeaders(origin: string | null): Record<string, string> {
  return {
    ...(origin ? { 'access-control-allow-origin': origin } : {}),
    'access-control-allow-methods': 'GET, OPTIONS',
    'access-control-allow-headers':
      'authorization, apikey, content-type, x-client-info',
    'access-control-expose-headers': 'content-disposition, retry-after',
    'access-control-max-age': '86400',
    vary: 'Origin',
  };
}

export function createHandler(deps: Deps) {
  return async (request: Request): Promise<Response> => {
    const origin = request.headers.get('origin');
    if (origin && !originAllowed(origin)) {
      return jsonResponse({ error: 'origin_not_allowed' }, 403);
    }
    const cors = corsHeaders(origin);
    if (request.method === 'OPTIONS') {
      return new Response(null, { status: 204, headers: cors });
    }
    if (request.method !== 'GET') {
      return jsonResponse({ error: 'method_not_allowed' }, 405, cors);
    }

    let userId: string | null;
    try {
      userId = await deps.authenticate(request);
    } catch {
      return jsonResponse({ error: 'internal_error' }, 500, cors);
    }
    if (!userId) {
      return jsonResponse({ error: 'unauthorized' }, 401, cors);
    }

    let reservation: ReserveResult;
    try {
      reservation = await deps.reserveExport(userId);
    } catch {
      return jsonResponse({ error: 'rate_limit_unavailable' }, 503, cors);
    }
    if (!reservation.reserved) {
      if (reservation.reason === 'unavailable') {
        return jsonResponse({ error: 'rate_limit_unavailable' }, 503, cors);
      }
      return jsonResponse({ error: 'rate_limited' }, 429, {
        ...cors,
        'retry-after': String(reservation.retryAfterSeconds),
      });
    }
    const { windowStart } = reservation;

    let exportData: AccountExport;
    try {
      exportData = await deps.buildExport(userId);
    } catch {
      await deps.releaseExport(userId, windowStart).catch(() => {});
      return jsonResponse({ error: 'internal_error' }, 500, cors);
    }

    if (exportData.failedSections === exportData.totalSections) {
      await deps.releaseExport(userId, windowStart).catch(() => {});
      return jsonResponse(
        {
          error: 'export_unavailable',
          unavailableSections: exportData.unavailableSections,
        },
        502,
        cors,
      );
    }

    const body = JSON.stringify(exportData.payload);
    const bytes = new TextEncoder().encode(body).length;
    if (bytes > MAX_EXPORT_BYTES) {
      await deps.releaseExport(userId, windowStart).catch(() => {});
      return jsonResponse(
        { error: 'export_too_large', maxBytes: MAX_EXPORT_BYTES, bytes },
        413,
        cors,
      );
    }

    // A reserva já garante o limite por hora; falhar ao gravar o resultado não
    // invalida a exportação, então isso é best-effort.
    await deps.finishExport(userId, windowStart, bytes).catch(() => {});

    return new Response(body, {
      status: 200,
      headers: {
        ...cors,
        'content-type': 'application/json; charset=utf-8',
        'content-disposition': 'attachment; filename="prova-social-dados.json"',
        'cache-control': 'no-store',
      },
    });
  };
}
