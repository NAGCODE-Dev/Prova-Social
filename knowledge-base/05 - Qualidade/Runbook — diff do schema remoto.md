---
tipo: runbook
status: PARCIALMENTE VERIFICADO (Data API, 2026-12-15)
classificacao: PARCIAL — histórico do CLI ainda não executado
fonte_codigo: [supabase/migrations, supabase/config.toml, scripts/local_db_test.sh]
sha: fbaabd1
confianca: alta
atualizado: 2026-12-15
---

# Runbook — diff do schema remoto

Fechar o único risco **Alto** restante da auditoria de 2026-12-14: as policies,
RPCs e grants que existem no repositório não foram comparados com o projeto
Supabase remoto. A verificação é **somente leitura**. Não aplicar SQL remoto sem
revisão e autorização explícita (`AGENTS.md` §2.14, §23).

## Evidência local que motiva o runbook (2026-12-14)

- `supabase` CLI instalado (`~/.local/bin/supabase`) e projeto linkado
  (`supabase/.temp/linked-project.json` contém `ref`).
- `SUPABASE_DB_PASSWORD` e `SUPABASE_ACCESS_TOKEN` **não definidos** neste
  ambiente. `.env.supabase.json` tem apenas `SUPABASE_URL` e
  `SUPABASE_PUBLISHABLE_KEY`. Por isso `db diff --linked` não é executável aqui.
- A última versão remota confirmada por `supabase migration list --linked` foi
  `20261201131729` (registro em
  [[../09 - Auditoria/Áreas/12 - Supabase, schema, RLS e RPCs|Área 12]]).
- Existem **14 migrations** locais posteriores a essa versão. A sonda de
  2026-12-15 (acima) confirma que parte delas já está aplicada; a lista completa
  segue pendente do CLI:

  `20261201160000_turso_package_provider`,
  `20261202002736_turso_package_write_limits`,
  `20261202012326_discursive_attempt_review_and_question_kind`,
  `202612040001_communities`,
  `202612040002_media_rights`,
  `202612040003_question_urls`,
  `202612040004_search`,
  `202612050001_catalog_questions_stable_id_grant`,
  `202612050002_my_graded_attempts`,
  `202612050003_revoke_my_graded_attempts_anon`,
  `202612050004_source_follows`,
  `202612140001_user_data_export_requests`,
  `202612150001_search_exams_type_safe`,
  `202612150002_reconcile_exams_year_type`.

- O código Dart desta árvore de trabalho depende de objetos dessas migrations:
  `my_graded_attempts` (`lib/core/backend/attempt_repository.dart:144`) e
  tabelas/RPCs de comunidades (`lib/core/backend/community_repository.dart`).
  A sonda de 2026-12-15 mostra que **ambos já existem no remoto**, então a
  hipótese de quebra nessas telas contra produção está descartada por
  evidência — o que resta é confirmar o histórico e o diff exato.

## Evidência coletada em 2026-12-15 (somente leitura, via Data API)

O `migration list --linked` continua bloqueado (sem `SUPABASE_ACCESS_TOKEN`/
`SUPABASE_DB_PASSWORD`), mas o projeto voltou a responder e foi possível sondar
o schema exposto pela Data API com a chave publicável. A sonda é indireta:
mostra o que existe para `anon`/`authenticated`, não o histórico de migrations.

- O host `kpjcwpdnzsbgypdefrpz.supabase.co` resolve (Cloudflare) e
  `GET /rest/v1/profiles?select=id&limit=1` responde **200 com linha real**;
  `GET /auth/v1/health` responde **200** (GoTrue `v2.199.0`). O keepalive manual
  `49453006582` passou em 2026-12-15 03:11 UTC. As duas falhas de 13/12 22:50 e
  14/12 10:44 foram `curl` exit 6 (DNS), não erro de lógica do workflow.
- Objetos **presentes**: `communities`, `community_members`,
  `community_candidates`, `questions.question_type`, `questions.stable_id`,
  `questions_stable_id_log`, `exams.search_vector` e o RPC
  `my_graded_attempts` (que responde `42501` para `anon`, efeito de
  `202612050003`).
- Objetos **ausentes**: `media_assets.license`/`author_name`
  (`202612040002`), `source_follows` (`202612050004`) e
  `user_data_exports` (`202612140001`).
- Conclusão por evidência: o remoto está **pelo menos em `202612050003`**, não em
  `20261201131729`. A lista “12 pendentes” está desatualizada; a contagem exata
  depende do CLI, porque as migrations de `private` (Turso) não são observáveis
  pela Data API.

### Drift confirmado: `public.exams.year`

- O schema versionado declara `year integer` (`202609210001_core.sql:27`) e
  nenhuma migration local usa `smallint`.
- O remoto responde `22003: value "40000" is out of range for type smallint` em
  `GET /rest/v1/exams?year=eq.40000`, ou seja, a coluna é `smallint` lá.
- Efeito real: `POST /rest/v1/rpc/search_exams` falhava **sempre** com
  `42804: Returned type smallint does not match expected type integer in column 7`,
  inclusive com termo sem correspondência. A busca do app
  (`lib/core/backend/search_repository.dart:77`) não tem fallback.
- Correção local preparada em `202612150001_search_exams_type_safe.sql` (projeta
  `year::integer`, independente do tipo físico) e
  `202612150002_reconcile_exams_year_type.sql` (alarga `smallint → integer` só se
  necessário). **Nenhuma das duas foi aplicada no remoto.**
- Limite do teste local: o PostgreSQL 18 do harness aplica coerção implícita na
  saída de funções SQL, então o `42804` não é reproduzível com a definição real
  de `search_exams`. A regressão é protegida por checagem estrutural do cast e
  por um probe `plpgsql` de controle em `supabase/tests/search_exams.sql`.

## Pré-requisitos

- `supabase` CLI atualizado.
- `SUPABASE_ACCESS_TOKEN` e `SUPABASE_DB_PASSWORD` exportados **apenas na
  sessão local**. Nunca colar valores em arquivo versionado, issue, log ou
  chat.
- Confirmar o projeto alvo antes de qualquer comando destrutivo:
  `supabase projects list` e `cat supabase/.temp/project-ref`.

## Procedimento (somente leitura)

1. **Confirmar alinhamento de histórico**

   ```bash
   supabase migration list --linked
   ```

   Esperado: todas as 34 migrations locais (`ls supabase/migrations | wc -l`)
   com par remoto preenchido. Qualquer `Remote` vazio indica drift de histórico.

2. **Diff de schema**

   ```bash
   supabase db diff --linked --schema public
   ```

   Salvar a saída em `/tmp/opencode/` (não no repositório). Diff vazio = schema
   remoto igual às migrations.

3. **Lint e advisors remotos**

   ```bash
   supabase db lint --linked --fail-on error
   supabase db advisors --linked --type all --level warn
   ```

4. **Contagem de policies e grants** (para o número de 94 policies)

   ```sql
   select schemaname, tablename, policyname, cmd, roles
   from pg_policies
   where schemaname in ('public', 'internal', 'private')
   order by 1, 2, 3;
   ```

   ```sql
   select table_name, grantee, privilege_type
   from information_schema.role_table_grants
   where table_schema = 'public' and grantee in ('anon', 'authenticated')
   order by 1, 2, 3;
   ```

5. **Assinaturas de RPC de tentativa/publicação** — comparar com
   `grep -h "function public\.\|function private\." supabase/migrations/*.sql`.

## Critério de aceite

- `migration list --linked` sem lacuna.
- `db diff --linked` vazio (ou diff revisado item a item e explicado).
- `db lint --linked` sem erro.
- Contagem de policies e grants registrada na
  [[../09 - Auditoria/Áreas/12 - Supabase, schema, RLS e RPCs|Área 12]] com
  data e saída resumida.
- Se houver diferença: **não** rodar `db push` nem aplicar o SQL do diff como
  migration. A Área 12 registra que o diff automático já propôs remoções de
  constraints e mudança de chave primária. Reconciliar objeto por objeto, com
  inventário e revisão de dependências.

## O que este runbook não faz

- Não aplica migrations, não altera produção e não imprime credenciais.
- Não substitui teste com dados reais: `pg_policies` e grants provam estado do
  schema, não comportamento de RLS com dados de produção.
- Não cobre Storage, Auth (proteção de senha vazada) nem quotas do plano — cada
  um exige verificação própria no Dashboard.
