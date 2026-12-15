import assert from 'node:assert/strict';
import test from 'node:test';
import { createHandler } from './handler.ts';

function makeHandler({
  userId = 'user-1',
  failPurge = false,
} = {}) {
  const purged = [];
  const handler = createHandler({
    authenticate: async (request) =>
      request.headers.get('authorization') === 'Bearer segredo'
        ? userId
        : null,
    purgeUser: async (id) => {
      if (failPurge) throw new Error('falha simulada');
      purged.push(id);
    },
  });
  return { handler, purged };
}

function request(method = 'POST', authorization) {
  return new Request('https://example.test/delete-account', {
    method,
    headers: authorization ? { authorization } : {},
  });
}

test('sem sessão válida responde 401 e não apaga nada', async () => {
  const { handler, purged } = makeHandler();
  const response = await handler(request('POST'));
  assert.equal(response.status, 401);
  assert.deepEqual(await response.json(), { error: 'unauthorized' });
  assert.deepEqual(purged, []);
});

test('sessão válida apaga apenas o próprio usuário', async () => {
  const { handler, purged } = makeHandler();
  const response = await handler(request('POST', 'Bearer segredo'));
  assert.equal(response.status, 200);
  assert.deepEqual(await response.json(), { deleted: true });
  assert.deepEqual(purged, ['user-1']);
});

test('falha na limpeza responde 500 sem vazar detalhes', async () => {
  const { handler } = makeHandler({ failPurge: true });
  const response = await handler(request('POST', 'Bearer segredo'));
  assert.equal(response.status, 500);
  assert.deepEqual(await response.json(), { error: 'internal_error' });
});

test('GET é recusado e OPTIONS responde 204', async () => {
  const { handler, purged } = makeHandler();
  assert.equal((await handler(request('GET', 'Bearer segredo'))).status, 405);
  assert.equal((await handler(request('OPTIONS'))).status, 204);
  assert.deepEqual(purged, []);
});
