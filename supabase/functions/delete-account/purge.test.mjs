import assert from 'node:assert/strict';
import test from 'node:test';
import { createPurgeUser } from './purge.ts';

const base = {
  supabaseUrl: 'https://project.test/',
  serviceKey: 'service-key',
};

test('sem configuração falha antes de chamar a rede', async () => {
  let calls = 0;
  const purge = createPurgeUser({
    supabaseUrl: '',
    serviceKey: 'service-key',
    fetchImpl: async () => {
      calls++;
      return new Response(null, { status: 204 });
    },
  });

  await assert.rejects(purge('user-1'), /service_not_configured/);
  assert.equal(calls, 0);
});

test('exclui o usuário no Auth em uma única chamada com a service role', async () => {
  const calls = [];
  const purge = createPurgeUser({
    ...base,
    fetchImpl: async (url, init) => {
      calls.push({ url, init });
      return new Response(null, { status: 200 });
    },
  });

  await purge('11111111-1111-4111-8111-111111111111');

  assert.equal(calls.length, 1);
  assert.equal(
    calls[0].url,
    'https://project.test/auth/v1/admin/users/11111111-1111-4111-8111-111111111111',
  );
  assert.equal(calls[0].init.method, 'DELETE');
  assert.equal(calls[0].init.headers.apikey, 'service-key');
  assert.equal(calls[0].init.headers.Authorization, 'Bearer service-key');
});

test('erro do Auth propaga sem tentar limpeza parcial via REST', async () => {
  const calls = [];
  const purge = createPurgeUser({
    ...base,
    fetchImpl: async (url) => {
      calls.push(url);
      return new Response('{"message":"falha"}', { status: 500 });
    },
  });

  await assert.rejects(purge('user-1'), /delete auth user failed with 500/);
  assert.equal(calls.length, 1);
  assert.match(calls[0], /\/auth\/v1\/admin\/users\/user-1$/);
});

test('id é codificado no caminho da chamada administrativa', async () => {
  const calls = [];
  const purge = createPurgeUser({
    ...base,
    fetchImpl: async (url) => {
      calls.push(url);
      return new Response(null, { status: 204 });
    },
  });

  await purge('user/1?x=1');

  assert.equal(
    calls[0],
    'https://project.test/auth/v1/admin/users/user%2F1%3Fx%3D1',
  );
});
