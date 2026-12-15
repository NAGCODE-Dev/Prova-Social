import assert from 'node:assert/strict';
import test from 'node:test';
import { createHandler } from './handler.ts';

const emptyExport = {
  payload: { app: 'Prova Social', sections: {} },
  failedSections: 0,
  totalSections: 13,
  truncatedSections: [],
  unavailableSections: [],
};

function makeHandler({
  userId = 'user-1',
  reserve = { reserved: true, windowStart: '2026-12-14T22:00:00.000Z' },
  exportData = emptyExport,
  failExport = false,
} = {}) {
  const calls = { reserved: [], finished: [], released: [] };
  const handler = createHandler({
    authenticate: async (request) =>
      request.headers.get('authorization') === 'Bearer segredo'
        ? userId
        : null,
    reserveExport: async () => reserve,
    buildExport: async () => {
      if (failExport) throw new Error('falha simulada');
      return exportData;
    },
    finishExport: async (id, window, bytes) => {
      calls.finished.push({ id, window, bytes });
    },
    releaseExport: async (id, window) => {
      calls.released.push({ id, window });
    },
  });
  return { handler, calls };
}

function request(method = 'GET', authorization) {
  return new Request('https://example.test/export-user-data', {
    method,
    headers: authorization ? { authorization } : {},
  });
}

test('sem sessão válida responde 401 e não exporta nada', async () => {
  const { handler, calls } = makeHandler();
  const response = await handler(request('GET'));
  assert.equal(response.status, 401);
  assert.deepEqual(await response.json(), { error: 'unauthorized' });
  assert.deepEqual(calls.finished, []);
});

test('sessão válida devolve JSON do próprio usuário como anexo', async () => {
  const { handler, calls } = makeHandler();
  const response = await handler(request('GET', 'Bearer segredo'));
  assert.equal(response.status, 200);
  assert.equal(
    response.headers.get('content-disposition'),
    'attachment; filename="prova-social-dados.json"',
  );
  assert.equal(response.headers.get('cache-control'), 'no-store');
  assert.deepEqual(await response.json(), emptyExport.payload);
  assert.equal(calls.finished.length, 1);
  assert.equal(calls.finished[0].id, 'user-1');
  assert.equal(calls.finished[0].window, '2026-12-14T22:00:00.000Z');
  assert.ok(calls.finished[0].bytes > 0);
});

test('segunda chamada na mesma hora responde 429 com retry-after', async () => {
  const { handler, calls } = makeHandler({
    reserve: { reserved: false, reason: 'rate_limited', retryAfterSeconds: 900 },
  });
  const response = await handler(request('GET', 'Bearer segredo'));
  assert.equal(response.status, 429);
  assert.equal(response.headers.get('retry-after'), '900');
  assert.deepEqual(await response.json(), { error: 'rate_limited' });
  assert.deepEqual(calls.finished, []);
});

test('controle de limite indisponível falha fechado com 503', async () => {
  const { handler } = makeHandler({
    reserve: { reserved: false, reason: 'unavailable' },
  });
  const response = await handler(request('GET', 'Bearer segredo'));
  assert.equal(response.status, 503);
  assert.deepEqual(await response.json(), {
    error: 'rate_limit_unavailable',
  });
});

test('todas as seções indisponíveis respondem 502 e liberam a reserva', async () => {
  const { handler, calls } = makeHandler({
    exportData: {
      payload: {},
      failedSections: 13,
      totalSections: 13,
      truncatedSections: [],
      unavailableSections: ['profile'],
    },
  });
  const response = await handler(request('GET', 'Bearer segredo'));
  assert.equal(response.status, 502);
  assert.deepEqual(await response.json(), {
    error: 'export_unavailable',
    unavailableSections: ['profile'],
  });
  assert.equal(calls.released.length, 1);
  assert.deepEqual(calls.finished, []);
});

test('exportação acima de 10 MiB é recusada e libera a reserva', async () => {
  const { handler, calls } = makeHandler({
    exportData: {
      payload: { blob: 'a'.repeat(10 * 1024 * 1024 + 16) },
      failedSections: 0,
      totalSections: 13,
      truncatedSections: [],
      unavailableSections: [],
    },
  });
  const response = await handler(request('GET', 'Bearer segredo'));
  assert.equal(response.status, 413);
  const body = await response.json();
  assert.equal(body.error, 'export_too_large');
  assert.equal(calls.released.length, 1);
});

test('falha interna responde 500 sem vazar detalhes e libera a reserva', async () => {
  const { handler, calls } = makeHandler({ failExport: true });
  const response = await handler(request('GET', 'Bearer segredo'));
  assert.equal(response.status, 500);
  assert.deepEqual(await response.json(), { error: 'internal_error' });
  assert.equal(calls.released.length, 1);
});

test('GET é o único método aceito; OPTIONS responde 204', async () => {
  const { handler } = makeHandler();
  assert.equal((await handler(request('POST', 'Bearer segredo'))).status, 405);
  assert.equal((await handler(request('OPTIONS'))).status, 204);
});

test('origem fora da allowlist é recusada com 403', async () => {
  const { handler } = makeHandler();
  const forged = new Request('https://example.test/export-user-data', {
    method: 'GET',
    headers: { authorization: 'Bearer segredo', origin: 'https://evil.example' },
  });
  const response = await handler(forged);
  assert.equal(response.status, 403);
  assert.deepEqual(await response.json(), { error: 'origin_not_allowed' });
});
