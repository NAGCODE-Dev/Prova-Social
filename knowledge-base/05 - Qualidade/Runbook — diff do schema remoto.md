---
tipo: runbook
status: PENDENTE DE EXECUÇÃO REMOTA
classificacao: NÃO VERIFICÁVEL NO AMBIENTE LOCAL
fonte_codigo: [supabase/migrations, supabase/config.toml, scripts/local_db_test.sh]
sha: 73f52c5
confianca: alta
atualizado: 2026-12-14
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
- Existem **11 migrations** locais posteriores a essa versão, sem confirmação de
  aplicação remota:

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
  `202612050004_source_follows`.

- O código Dart desta árvore de trabalho já depende de objetos dessas
  migrations: `my_graded_attempts` (`lib/core/backend/attempt_repository.dart:144`)
  e tabelas/RPCs de comunidades (`lib/core/backend/community_repository.dart`)
  vêm de `202612050002` e `202612040001`. Se o remoto estiver mesmo em
  `20261201131729`, essa versão do app falha nessas telas contra produção —
  hipótese a confirmar ou descartar com a etapa 1 abaixo.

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

   Esperado: todas as 31 migrations locais (`ls supabase/migrations | wc -l`)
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
