type Deps = {
  authenticate(request: Request): Promise<string | null>;
  purgeUser(userId: string): Promise<void>;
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
    'access-control-allow-methods': 'POST, OPTIONS',
    'access-control-allow-headers':
      'authorization, apikey, content-type, x-client-info',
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
    if (request.method !== 'POST') {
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
    try {
      await deps.purgeUser(userId);
    } catch {
      return jsonResponse({ error: 'internal_error' }, 500, cors);
    }
    return jsonResponse({ deleted: true }, 200, cors);
  };
}
