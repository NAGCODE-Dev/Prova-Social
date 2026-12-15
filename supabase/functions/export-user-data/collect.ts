// Coleta os dados de conta do próprio usuário para o direito de acesso e
// portabilidade (LGPD). Roda só no servidor: usa a service role para ler as
// tabelas do dono sem depender de sessão do cliente, mas toda consulta é
// filtrada por `user_id`/`author_id`/`owner_id` da identidade autenticada.
//
// Regras de escopo aprovadas em 2026-12-14:
// - nada de outros usuários além de IDs técnicos necessários à integridade
//   referencial (ex.: `followed_id`, `parent_id`, `community_id`);
// - linhas marcadas como excluídas (`status = 'deleted'`) ficam de fora;
// - BLOBs binários (Turso/Storage) não entram; só metadados;
// - chaves de gabarito não são exportadas porque vivem em
//   `private.question_keys`, fora do Data API.
//
// Cada seção falha de forma isolada: um remoto atrasado (relação ausente) é
// reportado em `unavailableSections` em vez de derrubar a exportação inteira.

export const MAX_EXPORT_BYTES = 10 * 1024 * 1024;
const PAGE_SIZE = 1000;
const MAX_ROWS_PER_SECTION = 50000;

export type FetchLike = (
  input: string,
  init?: RequestInit,
) => Promise<Response>;

type SectionSpec = {
  key: string;
  path: string;
  paginate: boolean;
};

type SectionResult = {
  rows: unknown[];
  truncated: boolean;
};

export type AccountExport = {
  payload: Record<string, unknown>;
  failedSections: number;
  totalSections: number;
  truncatedSections: string[];
  unavailableSections: string[];
};

function sectionSpecs(userId: string): SectionSpec[] {
  const id = encodeURIComponent(userId);
  return [
    {
      key: 'profile',
      path: `profiles?id=eq.${id}&select=*`,
      paginate: false,
    },
    {
      key: 'favorites',
      path: `favorites?user_id=eq.${id}&select=exam_id,created_at&order=created_at.asc`,
      paginate: true,
    },
    {
      key: 'topicFollows',
      path: `topic_follows?user_id=eq.${id}&select=topic_id,created_at&order=created_at.asc`,
      paginate: true,
    },
    {
      key: 'sourceFollows',
      path: `source_follows?user_id=eq.${id}&select=source_name,created_at&order=created_at.asc`,
      paginate: true,
    },
    {
      key: 'profileFollows',
      path: `profile_follows?follower_id=eq.${id}&select=followed_id,created_at&order=created_at.asc`,
      paginate: true,
    },
    {
      key: 'attempts',
      path: `attempts?user_id=eq.${id}&select=*,attempt_answers(*)&order=completed_at.asc`,
      paginate: true,
    },
    {
      key: 'comments',
      path: `question_comments?author_id=eq.${id}&status=neq.deleted&select=id,question_id,parent_id,body,status,created_at,updated_at&order=created_at.asc`,
      paginate: true,
    },
    {
      key: 'commentVotes',
      path: `comment_votes?user_id=eq.${id}&select=comment_id,created_at&order=created_at.asc`,
      paginate: true,
    },
    {
      key: 'collections',
      path: `collections?owner_id=eq.${id}&select=*,collection_exams(exam_id,position,added_at)&order=created_at.asc`,
      paginate: true,
    },
    {
      key: 'communities',
      path: `community_members?user_id=eq.${id}&select=community_id,role,created_at&order=created_at.asc`,
      paginate: true,
    },
    {
      key: 'publishedExams',
      path: `exams?author_id=eq.${id}&select=*,questions(*)&order=created_at.asc`,
      paginate: true,
    },
    {
      key: 'mediaAssets',
      path: `media_assets?owner_id=eq.${id}&select=*&order=created_at.asc`,
      paginate: true,
    },
    {
      key: 'contentPackages',
      path: `content_files?owner_id=eq.${id}&status=neq.deleted&select=*&order=created_at.asc`,
      paginate: true,
    },
  ];
}

async function requestJson(
  fetchImpl: FetchLike,
  url: string,
  headers: Record<string, string>,
): Promise<unknown[]> {
  const response = await fetchImpl(url, { headers });
  if (!response.ok) {
    throw new Error(`rest_${response.status}`);
  }
  const body: unknown = await response.json();
  if (!Array.isArray(body)) throw new Error('rest_shape');
  return body;
}

async function loadSection(
  spec: SectionSpec,
  baseUrl: string,
  headers: Record<string, string>,
  fetchImpl: FetchLike,
): Promise<SectionResult> {
  if (!spec.paginate) {
    const rows = await requestJson(
      fetchImpl,
      `${baseUrl}/rest/v1/${spec.path}`,
      headers,
    );
    return { rows, truncated: false };
  }
  const rows: unknown[] = [];
  for (let offset = 0; ; offset += PAGE_SIZE) {
    if (rows.length >= MAX_ROWS_PER_SECTION) {
      return { rows, truncated: true };
    }
    const page = await requestJson(
      fetchImpl,
      `${baseUrl}/rest/v1/${spec.path}&limit=${PAGE_SIZE}&offset=${offset}`,
      headers,
    );
    rows.push(...page);
    if (page.length < PAGE_SIZE) return { rows, truncated: false };
  }
}

export async function collectUserData({
  userId,
  supabaseUrl,
  serviceKey,
  fetchImpl = fetch,
  now = () => new Date(),
}: {
  userId: string;
  supabaseUrl: string;
  serviceKey: string;
  fetchImpl?: FetchLike;
  now?: () => Date;
}): Promise<AccountExport> {
  const baseUrl = supabaseUrl.replace(/\/$/, '');
  const headers = {
    apikey: serviceKey,
    Authorization: `Bearer ${serviceKey}`,
  };
  const specs = sectionSpecs(userId);
  const sections: Record<string, unknown> = {};
  const unavailableSections: string[] = [];
  const truncatedSections: string[] = [];

  for (const spec of specs) {
    try {
      const result = await loadSection(spec, baseUrl, headers, fetchImpl);
      sections[spec.key] = result.rows;
      if (result.truncated) truncatedSections.push(spec.key);
    } catch {
      unavailableSections.push(spec.key);
      sections[spec.key] = null;
    }
  }

  const payload: Record<string, unknown> = {
    app: 'Prova Social',
    schemaVersion: 1,
    scope: 'account',
    userId,
    exportedAt: now().toISOString(),
    limits: { maxBytes: MAX_EXPORT_BYTES, requestsPerHour: 1 },
    omissions: [
      {
        path: 'publishedExams.questions.answerKeys',
        reason:
          'gabaritos vivem em private.question_keys e não são expostos pelo Data API',
      },
      {
        path: 'mediaAssets.bytes, contentPackages.bytes',
        reason: 'binários não entram na exportação; apenas metadados',
      },
      {
        path: 'deletedRows',
        reason: "linhas com status 'deleted' ficam fora por decisão de escopo",
      },
    ],
    sections,
    truncatedSections,
    unavailableSections,
  };

  return {
    payload,
    failedSections: unavailableSections.length,
    totalSections: specs.length,
    truncatedSections,
    unavailableSections,
  };
}
