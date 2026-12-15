import { createHandler } from './handler.ts';
import { createPurgeUser } from './purge.ts';

// Exclusão de conta (LGPD): exige sessão válida, remove os dados pessoais
// do servidor e por fim o usuário do Auth. A service role key existe só
// aqui, no servidor.
const supabaseUrl = (Deno.env.get('SUPABASE_URL') ?? '').replace(/\/$/, '');
const anonKey =
  Deno.env.get('SUPABASE_ANON_KEY') ??
  Deno.env.get('SUPABASE_PUBLISHABLE_KEY') ??
  '';
const serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? '';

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

const purgeUser = createPurgeUser({ supabaseUrl, serviceKey });

Deno.serve(createHandler({ authenticate, purgeUser }));
