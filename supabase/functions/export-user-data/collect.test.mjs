import assert from 'node:assert/strict';
import test from 'node:test';
import { collectUserData, MAX_EXPORT_BYTES } from './collect.ts';

const base = {
  userId: 'user-1',
  supabaseUrl: 'https://project.test/',
  serviceKey: 'service-key',
  now: () => new Date('2026-12-14T22:30:00.000Z'),
};

function ok(body) {
  return new Response(JSON.stringify(body), { status: 200 });
}

test('toda seção filtra pelo próprio usuário', async () => {
  const urls = [];
  const fetchImpl = async (url) => {
    urls.push(url);
    return ok([]);
  };

  await collectUserData({ ...base, fetchImpl });

  assert.ok(urls.length >= 13);
  for (const url of urls) {
    assert.match(url, /user_id=eq\.user-1|author_id=eq\.user-1|owner_id=eq\.user-1|follower_id=eq\.user-1|id=eq\.user-1/);
  }
  assert.ok(urls.some((url) => url.includes('source_follows')));
  assert.ok(urls.some((url) => url.includes('community_members')));
});

test('linhas excluídas ficam fora e o filtro é explícito na URL', async () => {
  const urls = [];
  const fetchImpl = async (url) => {
    urls.push(url);
    return ok([]);
  };

  const result = await collectUserData({ ...base, fetchImpl });

  const comments = urls.find((url) => url.includes('question_comments'));
  const packages = urls.find((url) => url.includes('content_files'));
  assert.match(comments, /status=neq\.deleted/);
  assert.match(packages, /status=neq\.deleted/);
  assert.deepEqual(result.unavailableSections, []);
});

test('seção ausente no remoto não derruba a exportação', async () => {
  const fetchImpl = async (url) => {
    if (url.includes('/rest/v1/source_follows')) {
      return new Response('{"message":"relation not found"}', { status: 404 });
    }
    return ok([]);
  };

  const result = await collectUserData({ ...base, fetchImpl });

  assert.deepEqual(result.unavailableSections, ['sourceFollows']);
  assert.equal(result.failedSections, 1);
  assert.equal(result.totalSections, 13);
  assert.equal(result.payload.sections.sourceFollows, null);
  assert.notEqual(result.payload.sections.profile, null);
});

test('pagina seções grandes e marca truncamento no teto', async () => {
  let attemptsCalls = 0;
  const fetchImpl = async (url) => {
    if (!url.includes('/rest/v1/attempts')) return ok([]);
    attemptsCalls++;
    if (url.includes('offset=0')) {
      return ok(Array.from({ length: 1000 }, (_, index) => ({ id: index })));
    }
    return ok([{ id: 'ultima' }]);
  };

  const result = await collectUserData({ ...base, fetchImpl });

  assert.equal(attemptsCalls, 2);
  assert.equal(result.payload.sections.attempts.length, 1001);
  assert.deepEqual(result.truncatedSections, []);
});

test('metadados do export documentam escopo e omissões', async () => {
  const fetchImpl = async () => ok([]);
  const result = await collectUserData({ ...base, fetchImpl });

  assert.equal(result.payload.scope, 'account');
  assert.equal(result.payload.userId, 'user-1');
  assert.equal(result.payload.exportedAt, '2026-12-14T22:30:00.000Z');
  assert.equal(result.payload.limits.maxBytes, MAX_EXPORT_BYTES);
  assert.equal(result.payload.limits.requestsPerHour, 1);
  const paths = result.payload.omissions.map((item) => item.path);
  assert.ok(paths.includes('publishedExams.questions.answerKeys'));
  assert.ok(paths.some((path) => path.includes('contentPackages')));
});

test('todas as seções falhando é reportado para o handler decidir', async () => {
  const fetchImpl = async () =>
    new Response('{"message":"unauthorized"}', { status: 401 });
  const result = await collectUserData({ ...base, fetchImpl });
  assert.equal(result.failedSections, result.totalSections);
  assert.equal(result.unavailableSections.length, result.totalSections);
});
