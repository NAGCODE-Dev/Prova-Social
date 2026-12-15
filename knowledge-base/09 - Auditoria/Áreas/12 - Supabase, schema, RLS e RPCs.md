---
tipo: area
area: Supabase, schema, RLS e RPCs
status: PARCIAL
classificacao: REFATORAR
nivel: {correcao: 4, testes: 3, acoplamento: 3, clareza: 3, seguranca: 4, robustez: 3, aderencia: 2, portabilidade: 4}
fonte_codigo: [supabase/migrations, supabase/tests, scripts/local_db_test.sh, docs/historico/sql]
sha: fbaabd1
confianca: alta
atualizado: 2026-12-15
---

## Atualização 2026-12-15 — exclusão de conta

- **Auditoria local contra o schema completo (PostgreSQL 18 descartável,
  migrations aplicadas):** a limpeza manual anterior do Edge Function
  `delete-account` apagava `question_comments` e `question_reports` por
  `author_id`/`reporter_id`, mas essas FKs são `ON DELETE SET NULL` desde
  `202611070003_moderation.sql` justamente para preservar discussão e
  moderação de forma anônima. Também fazia nove `DELETE`s REST antes do
  perfil, sem transação: falha no meio deixava estado parcial.
- **Mudança local:** `delete-account` agora usa uma única chamada
  `DELETE /auth/v1/admin/users/{id}` com a service role; no Postgres isso
  cascateia `auth.users → profiles` na mesma transação, removendo dados com
  `ON DELETE CASCADE` (favoritos, respostas, coleções, follows, fontes,
  comunidades, `user_data_exports`, mídia/pacotes) e anonimizando comentários
  e denúncias com `SET NULL`. Novo `purge.ts`/`purge.test.mjs` (4 casos) e
  `supabase/tests/account_deletion.sql` no `local_db_test.sh`.
- **Resíduos sem FK (migration local
  `202612150003_profile_deletion_cleanup.sql`):** trigger
  `private.remove_deleted_profile_data()` em `AFTER DELETE ON public.profiles`
  remove `private.turso_owner_package_usage.owner_id`,
  `private.turso_upload_rate_limit.user_id` e os sinais da conta excluída em
  `community_candidates.intent_signals` (JSONB), preservando os sinais de
  terceiros e apagando a candidata quando o último sinal some. Função
  `security definer` com `search_path = pg_catalog` e execução revogada de
  `public`/`anon`/`authenticated`. O teste `account_deletion.sql` cobre
  remoção, preservação de outra conta e ausência do UUID excluído nos sinais.
- **Evidência local:** exclusão de `auth.users` remove perfil, favoritos,
  follows, coleções e mídias; comentário em prova de terceiro permanece com
  `author_id NULL`; denúncia permanece com `reporter_id NULL`; quotas/rate
  limit da conta excluída somem e as de terceiros permanecem. Testes Node das
  funções: 33/33; `node --test supabase/functions/delete-account` → 8/8;
  `local_db_test.sh` exit 0.
- **Limites reais ainda abertos (decisão de produto/arquitetura):**
  - `exams.author_id` e `communities.owner_id` são `NOT NULL ... ON DELETE
    CASCADE`: excluir a conta ainda apaga provas publicadas e comunidades
    próprias, incluindo tentativas/comentários/favoritos de terceiros ligados
    a elas. Isso contradiz o texto de privacidade/termos (“conteúdo publicado
    permanece, sem a sua autoria”) e o comentário anterior da função.
  - Objetos no Storage e BLOBs no Turso não são removidos (`media_assets` e
    `content_files` só perdem metadados); a limpeza de binários exige decisão
    de retenção/arquitetura.
  - **Deploy em 2026-12-15:** `delete-account` corrigido publicado (versão 3,
    `verify_jwt: true`) e `export-user-data` publicado (versão 1,
    `verify_jwt: true`) via `supabase functions deploy --use-api` (o bundle
    Docker local falhou por problema de overlay do daemon). Smoke test sem
    `Authorization` → 401 nos dois; `OPTIONS` em `delete-account` → 204. A
    migration `202612150003` continua **não aplicada** no remoto:
    `delete-account` já opera com a cascata de Auth (`profiles`) e só deixa de
    limpar os resíduos sem FK até a migration. `export-user-data` responde 503
    fail-closed até `202612140001` ser aplicada. A trigger pressupõe as
    tabelas `private.turso_*` das migrations locais anteriores, então qualquer
    aplicação remota precisa reconciliar essas migrations antes ou em ordem.

## Sondagem somente leitura em 2026-12-15

- `supabase migration list --linked` e `db diff --linked` continuam
  inexequíveis neste ambiente (sem `SUPABASE_ACCESS_TOKEN`/`SUPABASE_DB_PASSWORD`).
  A evidência abaixo veio da Data API com a chave publicável e mostra o que
  `anon`/`authenticated` enxergam — não é o histórico de migrations.
- O projeto voltou a responder: `GET /rest/v1/profiles?select=id&limit=1` → 200
  com linha real e `/auth/v1/health` → 200 (GoTrue `v2.199.0`).
- Presentes no remoto: `communities`, `community_members`,
  `community_candidates`, `questions.question_type`, `questions.stable_id`,
  `questions_stable_id_log`, `exams.search_vector` e `my_graded_attempts`
  (retorna `42501` para `anon`, efeito de `202612050003`). Ausentes:
  `media_assets.license`/`author_name` (`202612040002`), `source_follows`
  (`202612050004`) e `user_data_exports` (`202612140001`).
- Portanto o remoto está **pelo menos em `202612050003`**, e não em
  `20261201131729` como registrava a revalidação de 2026-12-01. As migrations de
  `private` (Turso) não são observáveis pela Data API; a contagem exata segue
  pendente do CLI. Ver
  [[../../05 - Qualidade/Runbook — diff do schema remoto|runbook do schema]].
- **Drift confirmado em `public.exams.year`:** remoto `smallint`, repositório
  `integer` (`202609210001_core.sql:27`), e nenhuma migration local usa
  `smallint`. Isso quebrava `public.search_exams` com
  `42804: Returned type smallint does not match expected type integer in column 7`.
  Correção preparada em `202612150001_search_exams_type_safe.sql` e
  `202612150002_reconcile_exams_year_type.sql`, ainda **não aplicadas**.

## Revalidação em 2026-12-01

- Na auditoria anterior, o projeto remoto `Prova Social` registrava migrations
  até `20261201013523_scale_safety_and_index_cleanup.sql`. Em 2026-12-01, após
  pedido explícito para executar, as cinco migrations pendentes foram aplicadas
  em sequência; a versão remota agora é `20261201131729`.
- As cinco migrations remotas foram recuperadas para o checkout e renomeadas
  para as versões registradas (`20261201131658`–`20261201131729`). A SQL da
  última versão foi comparada byte a byte; `supabase migration list --linked`
  mostra somente `20261201160000_turso_package_provider.sql` pendente.
  `supabase db push --dry-run --linked` não conecta sem
  `SUPABASE_DB_PASSWORD`. A tentativa de aplicação via Management API foi
  cancelada na confirmação do cliente; nenhuma SQL foi executada.
- Turso `prova-social-content`, schema e secrets foram provisionados; um teste
  HTTPS real de escrita/leitura passou e o BLOB temporário foi removido.
  A migration Postgres do provedor ainda não foi aplicada e a Edge Function
  ainda não foi publicada.
- A consulta atual dos advisors completou os checks de segurança, performance
  e saúde. Permanecem avisos: proteção contra senhas vazadas desabilitada,
  seis RPCs `SECURITY DEFINER` acessíveis a `authenticated` (contratos de
  publicação/tentativa já descritos acima) e dois pares de índices duplicados
  em `attempt_answers` e `favorites`. Não removi índices remotamente sem
  revisão de dependências e migration própria.
- O banco Supabase local estava uma migration atrás; `supabase db lint --local`
  apontou `publish_exam` referindo `correct_index` diretamente em `questions`,
  coluna removida quando o gabarito foi movido para `private.question_keys`.
  O banco local estava vazio (sem provas, questões, tentativas ou respostas).
  Apliquei localmente a migration pendente já existente e confirmei que o erro
  desapareceu.
- A revalidação encontrou um defeito funcional em
  `publish_exam_with_metadata`: o parâmetro `p_media` era ignorado. O caminho do
  app que publica prova com banca/instituição/instância e imagens perdia as
  associações de mídia. A migration
  `20261201131658_fix_metadata_publication_media.sql` agora delega a publicação
  à RPC validada `publish_exam_with_media`, preservando os metadados numa etapa
  transacional posterior. `supabase/tests/social_schema.sql` cobre asset,
  posição, questão e texto alternativo.
- `sh scripts/local_db_test.sh`: passou aplicando todas as migrations e rodando
  os testes de schema/RLS, hardening, idempotência e concorrência, incluindo a
  regressão de mídia com metadados.
- Após aplicar as duas migrations pendentes ao Supabase local: `supabase db lint
  --local --fail-on error` não encontrou erros de schema;
  `supabase db advisors --local --type all --level warn` não encontrou avisos.
- Na consulta remota anterior, os advisors relatavam seis RPCs `SECURITY DEFINER` executáveis
  por `authenticated` (esperado para publicação e entrega autenticadas), RLS
  sem policy em `private.question_keys` (intencional: acesso só pelas RPCs),
  proteção de senha vazada desativada e 26 índices sem uso observado. Não removi
  índices com base em estatísticas de um ambiente de baixo tráfego. Essas
  observações são da consulta anterior à aplicação remota das migrations.

## Atualização 2026-12-01 — privilégios explícitos por ação

A leitura do catálogo remoto mostrou que as policies de RLS filtravam linhas,
mas várias tabelas ainda davam `INSERT`, `UPDATE`, `DELETE`, `TRIGGER` e
`REFERENCES` amplos às roles `anon` e `authenticated`. RLS protege linhas, não
quais colunas um cliente pode alterar nem se ele pode chamar a operação.

A migration `20261201131729_restrict_client_database_permissions.sql` revoga
esses grants e os repõe por ação e coluna. Novas tabelas públicas criadas por
`postgres` passam a nascer sem acesso da API. Provas, questões, versões de
conteúdo, tentativas e respostas só mudam pelos RPCs validados; gabaritos
continuam no schema privado. Perfis permitem alterar apenas os campos de
perfil, favoritos e follows mantêm operações próprias, coleções e comentários
respeitam o dono, e moderação altera só status e auditoria. Metadados de pacote
são insert-only para o dono da prova. Votos individuais deixaram de ser
públicos; uma contagem pública deverá usar agregação sem expor eleitores.

Também bloqueei excluir mídia ainda vinculada a uma prova, tanto na tabela
`media_assets` quanto na policy de exclusão de objetos do Storage. Objetos sem
referência ainda podem ser removidos pelo dono para permitir limpeza de upload
incompleto.

### Contrato de ações por perfil

| Perfil | Pode fazer | Limites aplicados no banco |
|---|---|---|
| Visitante (`anon`) | Ler catálogo público, questões permitidas, tópicos, comentários visíveis, coleções públicas, mídias publicadas e pacotes prontos | Sem grants de escrita; RLS esconde rascunhos, dados privados e registros pendentes. Não lê tentativas, denúncias, gabaritos nem votos individuais |
| Usuário (`authenticated`) | Editar campos do próprio perfil; salvar prova; seguir tópico/perfil; criar e organizar coleções; comentar, votar e denunciar; ler própria atividade | RLS restringe linhas ao dono. Grants limitam colunas; comentário público só aceita estado visível, voto só grava o próprio usuário |
| Autor de prova | Publicar e validar prova por RPC; anexar mídia própria à prova; registrar pacote da própria prova/versão | Sem escrita direta em `exams`, `questions`, `exam_versions`, `attempts` ou `attempt_answers`; pacote é insert-only; mídia referenciada não pode ser apagada |
| Moderador | Consultar denúncias e alterar campos de moderação | `private.is_moderator()` valida papel; update concede só status e trilha de auditoria, e a policy exige que o moderador assine a ação |
| Serviço confiável | Criar perfis por trigger e operações de manutenção | `service_role` e credenciais privilegiadas ficam fora do app; não são usadas como atalho para requests de usuário |

As permissões do autor somam-se às do usuário autenticado; os perfis não
concedem uma operação genérica de edição. A interface precisa mostrar somente
as ações correspondentes e tratar falha da policy como erro, sem simular
sucesso. A auditoria de telas e transições fica para a etapa posterior do fluxo.

A migration foi aplicada ao Supabase local e, após autorização explícita do
usuário em 2026-12-01, ao projeto remoto junto das quatro migrations anteriores
pendentes (`fix_metadata_publication_media`, `optimize_comment_read_rls`,
`index_referencing_foreign_keys` e `content_package_versioning`). O remoto
continua com 13 MB e 0 provas, 0 mídias e 0 pacotes; a verificação confirmou que
`anon` e `authenticated` não podem atualizar provas, o cliente não pode alterar
metadados de pacotes, votos não são legíveis por visitantes e a policy do
Storage protege objetos referenciados. `scripts/local_db_test.sh` cobre
operações permitidas e negadas, privilégio de coluna, gabarito, votos privados,
pacote imutável e mídia anexada. A suíte,
`supabase db lint --local --fail-on error` e advisors locais passaram. O banco
local continuou com 450 provas, 16.130 questões e 117 MB após a aplicação.
Os seis avisos remotos sobre RPCs `SECURITY DEFINER` seguem intencionais: cada
RPC autenticada valida o usuário e é o caminho de publicação/tentativa; não
foram removidos nesta alteração. A proteção de senha vazada é configuração de
Auth remota e ainda está desativada.

> **Atualização 2026-11-08.** O SQL social e o de pacotes foram promovidos a
> `supabase/migrations/202611070001_social_graph.sql` e
> `supabase/migrations/202611070002_content_delivery.sql`, aplicados e testados
> por `scripts/local_db_test.sh` com `supabase/tests/social_schema.sql`.
> `digitalization_v1.sql` não gerou migration nova porque `media_assets` e
> `exam_media` já existem em `20261101002428_exam_media_publication.sql`; o
> arquivo original está congelado em `docs/historico/sql/` como evidência.
> **Nenhuma migration foi aplicada no projeto Supabase remoto.** O texto de
> auditoria abaixo descreve o estado em `05a8fc1` e foi corrigido apenas nos
> caminhos e nos pontos marcados.

# Supabase, schema, RLS e RPCs

## Revalidação local 2026-12-04 — busca e comunidades

O lote local adiciona `202612040004_search.sql`: vetor gerado em português e
índice GIN em metadados de provas, índice de texto em questões e RPC
`search_exams` com filtros nomeados, limite máximo e offset limitado. A RPC é
`SECURITY INVOKER`, e seu filtro exige `published` + `is_public`; a coluna
derivada usada pela busca recebe grant de leitura para que a execução respeite
as permissões de coluna existentes.

`202612040001_communities.sql` foi alinhada aos campos e operações chamados por
`SupabaseCommunityRepository`: atividade/arquivamento, intenção agrupada e RPCs
para registrar sinais, promover, dispensar, fundir e atualizar atividade. A
leitura de candidatos exige moderador. A inserção de papel `owner` exige que o
usuário seja dono da comunidade; membros não podem entrar em comunidades
arquivadas. As RPCs conferem identidade e papel no servidor. O teste de schema
confere vetor/index/RPC e rejeita promoção de membro a proprietário.

**Verificação:** `bash scripts/local_db_test.sh` aplicou todas as migrations e
passou nos testes PostgreSQL locais, incluindo RLS, concorrência e os novos
contratos de busca/comunidades. `flutter analyze` passou. As migrations novas
continuam somente no checkout; nenhuma alteração foi aplicada ao Supabase
remoto. A busca não foi exercitada contra dados de produção e ainda precisa de
avaliação de relevância/tempo com catálogo real.

## Resumo

O núcleo do backend é sólido: chaves de gabarito separadas em schema privado,
RLS em todas as tabelas expostas, RPCs `security definer` com `search_path`
restrito, publicação validada no servidor, entrega idempotente com índice único e
testes SQL que exercitam RLS, privilégios e rollback. O problema é de
**organização e cobertura do domínio**: em `05a8fc1`, o repositório tinha três
SQLs soltos (`prova_social_backend_v1.sql`, `content_delivery_v1.sql`,
`digitalization_v1.sql`) fora das migrations. O social e os pacotes foram
promovidos em 2026-11-08; faltam entidades centrais (`exam_versions`, `sources`, comunidades,
denúncia); `exam_topics` nunca é alimentado; a procedência oficial é
autodeclarada; e os testes SQL não rodam no GitHub Actions. Classificação:
**REFATORAR** — o que existe é bom, mas o schema precisa ser consolidado e
versionado antes de crescer.

## Escopo e método

- Leitura das nove migrations em `supabase/migrations/` (1.506 linhas somadas),
  com foco em `202609210001_core.sql` (420), `20260926160028_secure_attempt_delivery.sql`
  (234), `202609210003_attempt_idempotency.sql` (212),
  `20260929110000_harden_exam_publication.sql` (159),
  `20261008181438_require_authenticated_attempts.sql` (203) e
  `20261101002428_exam_media_publication.sql` (209).
- Leitura dos SQLs históricos congelados em `docs/historico/sql/`:
  `prova_social_backend_v1.sql` (158), `content_delivery_v1.sql` (140) e
  `digitalization_v1.sql` (147, incluindo o banner de congelamento).
- Leitura dos testes `supabase/tests/attempt_idempotency.sql` (452),
  `deployed_attempt_smoke.sql` (139) e `legacy_attempt_schema.sql` (18), e do
  script `scripts/local_db_test.sh`.
- Não foi executado `supabase db reset`, nem os testes SQL, nem consulta ao
  projeto remoto. A análise é estática.

## O que faz de fato

| Comportamento | Estado | Evidência |
|---|---|---|
| Tabelas centrais com constraints | Funcional | `202609210001_core.sql:8-112` |
| RLS em todas as tabelas expostas do núcleo | Funcional | `202609210001_core.sql:125-210` |
| Gabarito em schema privado | Funcional | `202609210001_core.sql:6, 52-56`; `202609210002_private_keys_rls.sql` |
| Leitura pública só de prova publicada | Funcional | `202609210001_core.sql:142-145, 159-168` |
| Autor só altera a própria prova | Funcional | `202609210001_core.sql:146-158` |
| Favoritos só do dono | Funcional | `202609210001_core.sql:199-202` |
| Tentativas legíveis só pelo dono | Funcional | `202609210001_core.sql:204-210` |
| Publicação validada no servidor | Funcional | `20260929110000...sql:24-147` |
| Publicação com mídia transacional | Funcional | `202611...sql:98-168` |
| Entrega idempotente com índice único | Funcional | `202609210003...sql:7-13`; `20261008181438...sql:96-136` |
| Auth obrigatória na entrega | Funcional | `20261008181438...sql:27-29` |
| Contagem de tentativas só em insert real | Funcional | `20261008181438...sql:116-117` |
| Testes SQL de RLS e privilégios | Funcional | `supabase/tests/attempt_idempotency.sql:232-450` |
| Smoke test transacional | Funcional | `supabase/tests/deployed_attempt_smoke.sql:1-139` |
| Social em migration | Funcional (local) | `202611070001_social_graph.sql`; testado por `supabase/tests/social_schema.sql` |
| Pacotes em migration | Funcional (local) | `202611070002_content_delivery.sql`; bucket e políticas incluídos |
| Digitalização em migration | Funcional | `20261101002428_exam_media_publication.sql`; original congelado em `docs/historico/sql/` |
| `exam_versions` | Ausente | nenhuma tabela de versão |
| `sources` | Ausente | procedência em colunas de `exams` |
| Comunidades e denúncia | Ausente | nenhuma tabela |
| `exam_topics` alimentado | Ausente | nenhum insert no app ou RPC |
| Procedência oficial verificada | Ausente | `p_source_type` vem do cliente |
| Testes SQL no CI | Ausente | nenhum workflow chama `local_db_test.sh` |

## O que funciona

1. **Gabarito fora do alcance do cliente.** `questions` não tem `correct_index`;
   a chave vive em `private.question_keys`, schema sem grant para `anon` ou
   `authenticated`, com RLS sem política
   (`202609210001_core.sql:6, 52-56`; `202609210002_private_keys_rls.sql`).
   Apenas as RPCs `security definer` leem a chave. O teste verifica que
   `authenticated` não acessa o schema privado
   (`attempt_idempotency.sql:196-206`).
2. **RLS coerente no núcleo.** Provas públicas ou do autor, questões da prova
   visível, favoritos do dono, tentativas e respostas do dono. Visitante não vê
   rascunho alheio nem tentativa de outro usuário
   (`202609210001_core.sql:142-210`). O teste confirma que RLS não expõe
   tentativa/respostas de outra conta (`attempt_idempotency.sql:307-324`).
3. **Publicação validada no banco.** `publish_exam` recusa metadados inválidos,
   lista fora de 1–300, mais de 8 MB, campo desconhecido, enunciado curto,
   alternativas fora de 2–8, índice de resposta inválido e alternativa vazia
   (`20260929110000...sql:24-147`). O cliente é apenas conveniência.
4. **Publicação atômica com mídia.** `publish_exam_with_media` valida
   propriedade do asset, posição da questão, papel e alt text antes de publicar;
   insere as relações e confere se todas entraram (`202611...sql:128-166`). O
   teste cobre asset de outra conta e rollback sem prova parcial
   (`attempt_idempotency.sql:121-158`).
5. **Entrega idempotente.** Índice único parcial em `client_attempt_id`, `on
   conflict do nothing`, comparação de payload e rejeição de reutilização
   divergente (`202609210003...sql:7-13`; `20261008181438...sql:96-136`). O
   teste cobre primeira entrega, retry, payload diferente e acesso de outra conta.
6. **Privilégios mínimos em tentativas.** `revoke all` em `attempts` e
   `attempt_answers`, `grant select` só para autenticado, insert apenas via RPC
   (`20260926160028...sql:10-18`). O teste verifica que `PUBLIC` não executa a
   RPC e que não há escrita direta (`attempt_idempotency.sql:364-427`).
7. **`search_path` restrito e grants explícitos nas RPCs.** As funções usam
   `pg_catalog` (e `auth` onde necessário), e o execute é revogado de `public`,
   `anon` e `authenticated`, sendo devolvido só a `authenticated`
   (`20260929110000...sql:154-156`; `20261008181438...sql:191-200`;
   `202611...sql:169-173`). Isso reduz risco de sequestro de função.
8. **Constraints de domínio úteis.** `exams.status`, `source_type`, duração,
   ano, contagem de questões; `questions.position`; `attempt_answers.selected_index`;
   `media_assets.mime_type`, `byte_size`, `sha256`
   (`202609210001_core.sql:17-56`; `202611...sql:3-14`). O banco recusa lixo
   estrutural.
9. **Testes SQL relevantes.** `attempt_idempotency.sql` cobre publicação,
   mídia, origem, chave privada, RLS, idempotência, privilégios e rollback;
   `deployed_attempt_smoke.sql` valida o projeto de staging em transação. É uma
   base melhor que a média.
10. **Script local reproduz o núcleo.** `scripts/local_db_test.sh` sobe Postgres
    local, aplica migrations em ordem e roda os testes SQL, incluindo concorrência
    em duas sessões.

## O que está parcial

### Três subsistemas fora das migrations (histórico)

Em `05a8fc1`, o script local aplicava **apenas** `supabase/migrations/*.sql`
(`scripts/local_db_test.sh:72-78`). Ficavam de fora:

- `prova_social_backend_v1.sql` — tópicos, follows, coleções, comentários, votos;
- `content_delivery_v1.sql` — `content_files`, bucket e políticas de pacote;
- `digitalization_v1.sql` — tabelas auxiliares de digitalização.

Consequências naquele estado:

- um ambiente criado por migrations não tinha `question_comments`,
  `topic_follows` nem `content_files`;
- o app social e o pacote offline quebravam nesse ambiente;
- não havia histórico de quando/por que essas tabelas foram aplicadas em
  produção;
- `supabase db reset` não reproduzia o estado real;
- o teste local não cobria as partes que mais dependem de RLS.

**Resolvido em 2026-11-08 para o social e os pacotes.** O script local agora
aplica `202611070001_social_graph.sql` e `202611070002_content_delivery.sql` e
executa `supabase/tests/social_schema.sql`. A aplicação no remoto continua
pendente de autorização; `digitalization_v1.sql` permanece apenas como
evidência histórica porque seu conteúdo já está coberto pelas migrations de
mídia.

### `exam_topics` nunca é alimentado

A tabela existe, tem índice e política
(`docs/historico/sql/prova_social_backend_v1.sql:12-20, 82, 94`), mas nenhum código Dart ou RPC
insere nela. A publicação grava `questions.topic`, não `exam_topics`; a seed de
tópicos tem apenas seis linhas (`docs/historico/sql/prova_social_backend_v1.sql:157-165`). Portanto:

- seguir assunto não tem catálogo real;
- busca por tópico usa `questions.topic` diretamente;
- não há vínculo entre prova e tópico para feed ou recomendação.

### Procedência oficial é autodeclarada

`publish_exam` aceita `p_source_type` do cliente e o grava sem verificação
(`20260929110000...sql:36-41, 46-52`). O autor pode publicar como `official` sem
provar que é a banca. Não há:

- verificação de domínio da URL da fonte;
- papel de verificador;
- estado “oficial pendente de revisão”;
- auditoria de quem marcou como oficial.

O selo “Fonte oficial” é, hoje, uma escolha do usuário. Isso conflita com a
promessa de procedência confiável.

### Invariante de gabarito não é garantida para provas antigas

`publish_exam` exige chave para toda questão, mas o banco permite publicação por
update direto do autor (`exams_owner_update`) e mantém provas antigas sem chave.
A RPC de entrega faz `join private.question_keys` e simplesmente exclui questões
sem chave do total e do review (`20261008181438...sql:62-86`). O cliente espera
o mesmo número de questões e rejeita. Resultado: prova publicada sem gabarito
completo só falha na entrega, como erro permanente (área 8). O banco não tem
constraint nem trigger que impeça `status='published'` sem chave para todas as
questões.

### Entidades do domínio ausentes

O `AGENTS.md` §14 lista entidades mínimas esperadas. Comparando com o schema:

| Entidade esperada | Estado |
|---|---|
| profiles | Existe |
| topics | Migrado em `202611070001_social_graph.sql` |
| follows | `topic_follows` e `profile_follows` migrados; `exam_topics` sem uso |
| exams | Existe |
| exam_versions | **Ausente** |
| questions | Existe |
| alternatives | Embutidas em `questions.options` (jsonb) |
| answer_keys | Em `private.question_keys` |
| sources | **Ausente** (colunas em `exams`) |
| media | `media_assets` + `exam_media` |
| collections | Migrado; sem uso no app |
| collection_items | `collection_exams`, sem uso |
| attempts | Existe |
| attempt_answers | Existe |
| bookmarks | `favorites` |
| posts/discussions | `question_comments` |
| comments | `question_comments` |
| community_candidates | **Ausente** |
| communities | **Ausente** |
| community_members | **Ausente** |
| reports | **Ausente** |

A ausência de `exam_versions` é particularmente importante: a correção usa as
questões atuais, sem versão. A ausência de `reports` impede moderação. A
ausência de `sources` impede histórico de procedência e licença.

### Sem RLS para o que não existe

Não há política para comunidades, denúncia, notificação ou versão de prova
porque as tabelas não existem. Quando forem criadas, precisarão nascer com RLS,
testes e grants mínimos. O padrão atual do núcleo é bom, mas não há um checklist
automatizado que impeça uma tabela nova de ficar sem RLS.

### Testes SQL fora do CI

Os testes SQL são bons, mas **nenhum workflow do GitHub Actions os executa**.
O CI roda `flutter analyze`, `flutter test`, builds e deploy; o banco é validado
apenas manualmente via `scripts/local_db_test.sh`. Isso significa que uma
migration que quebra RLS, grant ou RPC pode chegar à `main` sem falha. Também não
há `supabase db lint`, `pgTAP` nem verificação de que toda tabela pública tem RLS.

### Migrations não idempotentes em todos os casos

Algumas migrations usam `create table if not exists`, mas outras fazem
`alter table ... add column` sem `if not exists` ou recriam funções com
assinatura antiga. O histórico foi desenhado para rodar uma vez em ordem, não
para ser reaplicado. Isso é normal em migrations, mas dificulta recuperar um
ambiente com drift (que foi o caso dos SQLs soltos até 2026-11-08).

### `attempts_count` sem reconciliação

A contagem sobe apenas quando uma tentativa nova é inserida
(`20261008181438...sql:116-117`), o que é correto para idempotência. Mas não há
reconciliação com a quantidade real de `attempts` se uma linha for apagada por
cascade (exclusão de usuário ou prova). O número pode ficar maior que o real.

## O que está ausente ou quebrado

- `exam_versions`, `sources`, comunidades, membros, candidatos e denúncia.
- Alimentação de `exam_topics`.
- Verificação de procedência oficial.
- Invariante de gabarito completo para prova publicada.
- Testes SQL no CI.
- Checklist/lint de RLS por tabela.
- Reconcilição de `attempts_count`.
- Teste de RLS para mídia e pacotes no fluxo real.
- Teste de `content_files` update malicioso.
- Política de retenção e exclusão de dados do usuário no Storage.

## Divergências documentação × código

| Afirmação | Realidade no SHA | Evidência |
|---|---|---|
| “Toda tabela com dados de usuário tem RLS coerente” | Núcleo, social e pacotes testados no banco local; CI ainda não roda os testes SQL | `scripts/local_db_test.sh` |
| “Entidades mínimas incluem exam_versions, sources, communities, reports” | Nenhuma delas existe | schema |
| “Procedência oficial confiável” | `source_type` vem do cliente | `20260929110000...sql:36-41` |
| “Schema evolui por migrations” | Social e pacotes promovidos em 2026-11-08; nenhuma migration aplicada no remoto | `supabase/migrations/20261107000*.sql` |
| “Testes de RLS” | Existem, mas não rodam no CI | `.github/workflows` |
| “Gabarito completo para publicar” | Só a RPC garante; update direto e provas antigas não | `202609210001_core.sql:150-153` |
| “Tópicos e follows” | Migrados; `exam_topics` continua sem uso | `202611070001_social_graph.sql` |
| “Pacotes com metadados” | `content_files` migrado; update ainda não valida hash no servidor | `202611070002_content_delivery.sql` |

## Evidência de testes

- `supabase/tests/attempt_idempotency.sql:25-190` cobre validação de publicação,
  origem, mídia, asset de outra conta e rollback.
- `:196-206` cobre acesso ao schema privado.
- `:232-324` cobre entrega autenticada, retry idempotente, payload divergente e
  RLS entre contas.
- `:333-360` cobre visitante sem chave de gabarito.
- `:364-450` cobre privilégios de RPC, escrita direta e regressão legada.
- `supabase/tests/deployed_attempt_smoke.sql` cobre o projeto de staging em
  transação.
- `scripts/local_db_test.sh` cobre concorrência em duas sessões.
- Não há teste SQL para `question_comments`, `topic_follows`, `content_files`,
  `media_assets` (além da publicação), comunidades ou denúncia.
- Não há execução desses testes no CI.

## Riscos

1. **Ambiente irreprodutível.** `db reset` não recria o schema que o app usa.
2. **Migração quebrada passa.** Sem testes SQL no CI, RLS/grants podem regredir.
3. **Selo oficial falso.** Qualquer autor pode se declarar fonte oficial.
4. **Prova sem gabarito.** Publicação direta permite prova que nunca sincroniza.
5. **Comunidade sem base.** Criar comunidades sem tabelas, moderação e lifecycle
   tende a gerar duplicata e perda de histórico.
6. **Exclusão de conta incompleta.** Cascatas removem linhas, mas não objetos do
   Storage.
7. **Drift de bucket.** O `on conflict do nothing` pode manter bucket antigo com
   limites diferentes.
8. **Contagem inflada.** `attempts_count` não reconcilia exclusões.

## Plano de refatoração da área

### Lote 1 — Consolidar migrations

- ~~Converter os SQLs soltos em migrations idempotentes.~~ **Feito em 2026-11-08**
  para o social e os pacotes; a digitalização já estava coberta pela migration
  de mídia.
- Fazer `scripts/local_db_test.sh` aplicar exatamente o que produção aplica.
  **Feito para as migrations locais; falta aplicar no remoto.**
- Adicionar verificação que toda tabela em `public` tem RLS e pelo menos uma
  política, exceto as explicitamente privadas.
- Critério de aceite: `supabase db reset` reproduz o app completo; nenhuma
  tabela pública sem RLS; script local passa.

### Lote 2 — CI de banco

- Rodar `scripts/local_db_test.sh` (ou `supabase test db`) no GitHub Actions.
- Rodar `supabase db lint` e um teste de drift entre migrations e schema remoto.
- Critério de aceite: PR com migration que quebra RLS falha no CI; tempo de
  execução aceitável.

### Lote 3 — Procedência e versão

- Criar `sources` com URL, autoria, licença, verificação e histórico.
- Criar `exam_versions` e vincular tentativas à versão resolvida.
- Adicionar estado de verificação de procedência e papel de verificador.
- Critério de aceite: prova oficial exige fonte verificada; submissão carrega
  versão; teste cobre versão antiga.

### Lote 4 — Invariantes de publicação

- Trigger/constraint que impede `status='published'` sem chave para todas as
  questões e sem posição única.
- Reconciliação de `attempts_count` por contagem real.
- Critério de aceite: update direto para publicado sem chave falha; contagem
  confere após exclusão.

### Lote 5 — Entidades sociais e moderação

- Criar `communities`, `community_members`, `community_candidates`, `reports` e
  notificações com RLS e lifecycle.
- Alimentar `exam_topics` na publicação.
- Critério de aceite: cada tabela nova tem política, teste de RLS e grant mínimo;
  publicação cria vínculo de tópico.

### Lote 6 — Exclusão e retenção

- Definir o que acontece com mídia e pacotes ao excluir conta/prova.
- Criar rotina de limpeza de Storage e metadados órfãos.
- Critério de aceite: excluir conta remove dados relacionais e objetos; auditoria
  confirma que nada público permanece.

## Classificação por critério

| Critério | Nota | Justificativa |
|---|---:|---|
| Correção | 4 | Núcleo correto e validado; faltam invariantes e entidades. |
| Testes | 3 | Testes SQL fortes, mas fora do CI e sem cobertura social/pacotes. |
| Acoplamento | 3 | Funções coesas; schema agora em migrations, com histórico congelado. |
| Clareza | 3 | Nomes e comentários bons; drift e ordem pouco claros. |
| Segurança | 4 | Chave privada, RLS, definer e grants; procedência e update de pacote frágeis. |
| Robustez | 3 | Idempotência e constraints; migrations não reprodutíveis. |
| Aderência | 2 | Faltam versões, fontes, comunidades, denúncia e tópicos reais. |
| Portabilidade | 4 | Postgres/Supabase padrão. |

Classificação resultante: **REFATORAR** — a base de segurança é boa e deve ser
preservada, mas o schema precisa ser reunificado em migrations, coberto no CI e
completado com as entidades que o produto exige.

## Dependências

- Área 2 para versões, fontes e tipos.
- Área 8 para contrato de entrega e conflito.
- Área 10 para pacotes e mídia.
- Área 11 para comunidades, denúncia e moderação.
- Área 14 para CI, testes SQL e caos.
- Decisão de produto sobre verificação de fonte, retenção e exclusão de conta.

## O que não foi verificado na auditoria inicial (2026-11-30)

- Estado real do projeto Supabase (quais migrations foram aplicadas no remoto).
- `supabase db reset` e `supabase test db` neste repositório.
- Execução dos testes SQL no ambiente local.
- Performance das consultas com volume real.
- Limites e quotas do plano Supabase.
- Drift entre migrations e schema remoto.
- Exclusão de conta e limpeza de Storage.

## Links

- [[02 - Domínio, modelos e regras|Área 2 — Domínio]]
- [[08 - Sincronização, offline, idempotência e conflitos|Área 8 — Sincronização]]
- [[10 - Publicação, pacotes, mídia e Storage|Área 10 — Publicação]]
- [[11 - Social, discussões, comunidades e denúncia|Área 11 — Social]]
- [[14 - Testes, QA e benchmark|Área 14 — Testes]]
- [[../../02 - Arquitetura/Mapa de Módulos|Mapa de Módulos]]
- [[Mapa das Áreas|Mapa das Áreas]]

## Atualização — auditoria de escala, 2026-11-30

### Escopo e limite da evidência

Executados `supabase db advisors --local --type all --level info`,
`supabase migration list --local` e consultas somente de leitura ao catálogo
PostgreSQL local. As 14 migrations versionadas aparecem aplicadas localmente.
As tabelas de aplicação estão vazias (`n_live_tup = 0`), sem estatísticas de
análise. Nenhuma consulta foi feita ao projeto remoto. Portanto, os resultados
identificam problemas estruturais, não capacidade, latência ou plano de
execução em produção.

### Achados priorizados

#### P0 — corrigir antes de aumentar tráfego

1. **Busca sem índice escalável.** `ExamRepository.search` emite sete consultas
   `ILIKE '%termo%'` paralelas sobre metadados, outra sobre `questions.topic` e
   depois uma consulta de detalhes. Não há `pg_trgm` nem full-text search.
   Padrões com curinga inicial não usam os índices B-tree existentes. Definir
   uma busca única, com ranking e cursor, apoiada por `tsvector`/GIN para termos
   e trigramas se busca parcial fizer parte do produto.
2. **Catálogo carrega conteúdo completo.** A página do catálogo busca provas
   mais questões, opções e mídia embutidas para até 100 provas. A publicação
   aceita até 300 questões por prova; o tamanho de resposta cresce como
   provas × questões, embora a tela de lista precise sobretudo de metadados.
   Separar consulta compacta do catálogo e carregamento paginado do detalhe /
   pacote de conteúdo.
3. **Índices redundantes geram custo de escrita.** O catálogo local confirma
   índices duplicados em `attempt_answers` (`PRIMARY KEY (attempt_id,
   question_id)` e índice único equivalente) e em `questions` (constraint
   única `(exam_id, position)` mais índice não único igual). `exam_versions`
   também tem índice simples em `exam_id` coberto pelo prefixo do índice único
   `(exam_id, content_hash)`. Remover redundâncias por migration, depois de
   validar dependências; não remover índices apenas porque o advisor marcou
   “unused” em um banco vazio.
4. **Contrato das RPCs de tentativa divergiu.** O schema local contém
   `submit_exam_attempt` com quatro e cinco parâmetros. O app envia
   `p_client_attempt_id` e chama a versão de cinco parâmetros; a migration de
   questões discursivas atualiza a versão de quatro parâmetros. A versão
   idempotente chamada pelo app não foi atualizada com a lógica de versão/
   discursiva. Além disso, `attempt_answers.is_correct` continua `NOT NULL`,
   enquanto a nova RPC de quatro parâmetros tenta gravar `NULL` para
   discursivas. Consolidar em uma assinatura canônica e testar tentativa
   objetiva, discursiva, retry idempotente e vínculo à versão antes de crescer.

#### P1 — reduzir contenção e custo de manutenção

- **Chaves estrangeiras sem índice.** Advisor local sinalizou
  `attempt_answers.question_id`, `exams.author_id`, `favorites.exam_id`,
  `question_comments.moderated_by`, `question_reports.reporter_id`,
  `question_reports.reviewed_by` e `user_roles.granted_by`. Priorizar
  `attempt_answers.question_id`, `exams.author_id` e `favorites.exam_id` para
  joins e cascatas; avaliar as de moderação conforme volume.
- **Linha quente em provas populares.** Cada nova tentativa incrementa
  `exams.attempts_count`, serializando escritas na mesma linha de prova. Medir
  contenção; se necessário, mover a contagem para agregação assíncrona ou
  contador particionado, preservando a idempotência.
- **Paginação desigual.** O catálogo já usa keyset, mas busca não pagina,
  biblioteca carrega todos os favoritos com questões embutidas e comentários
  retornam os 100 mais antigos sem cursor. Adotar cursores estáveis e
  respostas limitadas nessas superfícies.
- **Políticas RLS permissivas sobrepostas.** Advisor advertiu múltiplas
  políticas `SELECT`/`UPDATE` em comentários e `SELECT` em denúncias e papéis.
  Elas são combinadas por `OR`; consolidar somente após testes de autorização
  preservarem autor, moderador e visitante.

### O que já ajuda

- O catálogo público tem paginação por cursor e índice parcial correspondente.
- Entrega de tentativa tem chave idempotente e teste concorrente existente.
- Gabaritos permanecem fora do schema público.
- Há constraints e RLS para os fluxos principais.

### Próximo lote recomendado

1. Unificar a RPC de tentativa e cobrir a matriz objetivo/discursiva/versão.
2. Criar uma migration para índices FK prioritários e remover índices
   comprovadamente redundantes.
3. Separar catálogo de conteúdo e substituir a busca por contrato paginado e
   indexado.
4. Executar `scripts/local_db_test.sh` no GitHub Actions e adicionar benchmarks
   com dados sintéticos representativos, sem dados pessoais.
5. Só então comparar `EXPLAIN (ANALYZE, BUFFERS)`, `pg_stat_statements`,
   latência p95/p99, locks e conexões no ambiente remoto/staging.

Para fechar capacidade real ainda faltam métricas do projeto remoto, volume
esperado, concorrência de leitura/escrita, limites do plano e metas de latência.

## Atualização — primeiro lote aplicado local e remoto, 2026-12-01

### Migration executada

A migration `20261201013523_scale_safety_and_index_cleanup.sql` foi criada,
reproduzida no banco isolado e aplicada ao projeto Supabase **Prova Social**.
O `supabase db push --linked --dry-run` listou somente essa migration; depois
do push, o histórico local/remoto contém 15 versões alinhadas. A aplicação foi
incremental: não se tentou reconciliar o schema remoto inteiro com o diff
automático, que anteriormente propunha remoções de constraints e mudança de
chave primária.

O lote:

- remove execução `anon` da RPC legada de quatro parâmetros; as versões de
  quatro e cinco parâmetros continuam disponíveis apenas para
  `authenticated`;
- substitui `public.is_moderator(uuid)` por
  `private.is_moderator()`, que só consulta o papel do usuário atual, e
  consolida policies redundantes de comentários, denúncias, papéis, favoritos
  e questões sem ampliar as permissões;
- permite resposta discursiva sem correção automática: `is_correct` aceita
  `NULL`, `total_count` aceita zero e `options` pode ser um array vazio para
  questões discursivas; a RPC legada conta apenas questões objetivas;
- corrige o hash de publicação para consultar o gabarito em
  `private.question_keys` e qualifica `extensions.digest`, compatível com o
  schema de extensões do projeto;
- remove índices comprovadamente duplicados (PK/unique equivalente ou índice
  de prefixo) e adiciona índices nas FKs de moderação sem índice.

### Verificação pós-rollout

`./scripts/local_db_test.sh` passou integralmente: replay de migrations,
testes sociais, teste novo de discursiva sem alternativas, grants/RLS,
idempotência, rollback e concorrência. A verificação remota confirmou que
`anon` não executa nenhuma assinatura de `submit_exam_attempt`, que
`authenticated` mantém ambas, que o helper antigo não existe no schema público,
que as constraints estão validadas e que os índices/policies esperados ficaram
instalados. Um smoke test transacional remoto publicou uma prova discursiva
com `options: []`, submeteu a tentativa pela RPC legada, confirmou total e
pontuação zero e `is_correct = NULL`; a transação foi revertida e não deixou
fixtures no projeto.

O advisor remoto deixou de reportar execução anônima da RPC e helper público.
Ainda aponta seis RPCs `SECURITY DEFINER` executáveis por usuários
autenticados (publicação e tentativas), que são contratos intencionais e devem
continuar cobertos por validação de payload e testes de autorização. Também
aponta a proteção contra senhas vazadas desabilitada, uma configuração de Auth
no Dashboard, e `private.question_keys` com RLS sem policies; este último é
intencional: o schema/tabela não é exposto para leitura direta.

### Limites e próximos lotes

O advisor remoto estima zero provas, questões, tentativas e comentários, e
uma linha em `profiles`; os índices ainda classificados como “unused” não são
evidência para removê-los. Ainda não há carga real para medir latência,
contenção ou capacidade. O remoto também mantém drift histórico em colunas,
constraints e chave primária de `attempt_answers`; ele não foi removido nem
sobrescrito por esta migration.

Próximos passos, nesta ordem:

1. **P0 — contrato de tentativa:** alinhar a RPC idempotente de cinco
   parâmetros e o cliente para respostas discursivas e vínculo de versão; a
   mudança deste lote corrige a assinatura legada de quatro parâmetros, não
   altera o payload atual do app.
2. **P0 — leitura de catálogo e busca:** separar metadados do pacote completo,
   paginar detalhes e substituir as consultas `ILIKE '%termo%'` por um
   contrato de busca indexado.
3. **P1 — operação:** executar o teste PostgreSQL dedicado no GitHub Actions e
   coletar métricas/planos com dados sintéticos representativos antes de
   remover qualquer índice marcado como não utilizado.
4. **P1 — drift remoto:** reconciliar objetos extras individualmente, com
   inventário e revisão de dependências; não aplicar o SQL de `db diff` como
   migration de produção.

## 2026-12-01 — carga sintética local com corpus

A lacuna de carga foi coberta **somente no Supabase local**. O utilitário
`scripts/local_db_corpus_loadtest.py` consome os JSONs normalizados do corpus,
replica 100 vezes os 45 documentos elegíveis e marca títulos/descrições como
`[LOCAL LOADTEST]`. Resultado: 20.000 usuários, 4.500 provas públicas com
fonte não verificada, 161.300 questões, 500.000 tentativas sem pontuação,
1.877.777 respostas com correção `NULL`, 160.000 favoritos, 80.000 follows de
tópicos, 100.000 follows de perfis, 20.000 coleções, 200.000 itens, 100.000
comentários, 400.000 votos e 10.000 denúncias. O banco ficou em 1.100 MB.

O corpus não tinha revisão humana ou gabaritos confiáveis: portanto esta carga
não inventa acertos, notas nem explicações. PDFs não foram copiados. Os
documentos seguem como não verificados e a carga não deve ser publicada como
conteúdo real. Para remover apenas as linhas geradas por este utilitário,
execute `python3 scripts/local_db_corpus_loadtest.py --clear` com o Supabase
local ativo.

O plano público de leitura de comentários exibia varredura sequencial em
`questions` por causa da RLS. A migration local
`20261201131705_optimize_comment_read_rls.sql` adiciona
`internal.is_public_question(uuid)` como helper `SECURITY DEFINER`, com busca
por chave e sem conceder uso do schema `private`; a policy usa o helper. Após
a carga, feed de 50 provas usou `exams_catalog_idx` (0,256 ms), questões
selecionadas usaram índice único por prova/posição (0,085 ms), comentários
usaram `question_comments_question_created_idx` sem varrer a tabela inteira
de questões (1,012 ms), histórico de tentativas usou índice do usuário
(0,129 ms). São medições pontuais locais, não SLOs.

Um `pgbench` de leitura com 32 clientes por 15 s completou 43.899 transações,
com 2.930 TPS, latência média de 10,912 ms e zero falhas; as consultas
individuais ficaram entre 0,555 e 2,179 ms no relatório. `supabase db lint
--local --fail-on error`, advisors local e `scripts/local_db_test.sh`
passaram. O banco local está populado; a lista de migrations ainda mostra as
duas migrations de dezembro somente na instalação local. Nenhum carregamento
ou aplicação dessas migrations foi feito no Supabase remoto. Esta carga mede
um cenário sintético de leitura/volume, não substitui teste de pico com
clientes reais nem valida o contrato de publicação do corpus.

## 2026-12-01 — perfil compacto e espaço recuperável

A carga de 100 réplicas acima era desproporcional para o uso contínuo local:
os mesmos textos do corpus eram repetidos 100 vezes, elevando o banco a
1.100 MB. O carregador agora oferece `--profile compact` (padrão) e
`--profile full`. O perfil compacto mantém 50 mil tentativas e 187.777
respostas, com 5 mil usuários, 450 provas (10 réplicas), 16.130 questões e
10 mil comentários. Após substituir a carga grande, o banco local ficou em
117 MB — redução aproximada de 89% —, preservando volume útil de tentativas e
respostas. `full` continua disponível para testes locais intencionais de
escala maior.

A troca revelou FKs sem índice de suporte em `attempt_answers.question_id`,
`exams.author_id` e `favorites.exam_id`. A migration
`20261201131712_index_referencing_foreign_keys.sql` adiciona esses índices;
sem eles, a exclusão em cascata da carga demorou vários minutos. A limpeza
apaga tentativas e respostas em lote e executa `VACUUM FULL` nas tabelas de
maior volume, recuperando espaço físico: a base caiu de 1.100 MB para 19 MB
vazia antes da carga compacta. `--clear` remove somente os registros
identificados pelo utilitário e recupera espaço local. Não aplicar essas
migrations no remoto como parte desta rodada.

Verificação do perfil compacto: contagens conferidas no Supabase local;
`supabase db lint --local --fail-on error`, advisors local,
`scripts/local_db_test.sh`, `py_compile` e `git diff --check` passaram. O
advisor local não apontou problemas. Os 117 MB incluem índices e metadados do
banco local; não são estimativa direta do armazenamento de produção.

## 2026-12-01 — versionamento e provedor dos pacotes

A migration `20261201131720_content_package_versioning.sql` adiciona
`content_files.exam_version_id`; pacotes legados podem continuar com a coluna
nula, e novos pacotes Turso precisam apontar para uma versão existente da prova.
As migrations até `20261201131729` foram aplicadas ao Supabase remoto em rodada
anterior e verificadas por consulta read-only. A nova migration
`20261201160000_turso_package_provider.sql` ainda não foi aplicada remotamente.

A migration nova substitui a constraint de provedor e a policy de INSERT:
mantém `supabase_storage` para compatibilidade, aceita `turso` somente com
chave canônica `turso/<owner>/exams/<exam>/versions/<version>/content/<sha>.json.gz`
e não aceita provedores removidos. Ela aborta se houver metadados de um
provedor não suportado; nenhum dado será reclassificado silenciosamente.
`social_schema.sql` cobre aceitação Turso e rejeição do provedor removido.

`supabase/functions/turso-packages` autentica uploads pela API Auth e consulta
prova/versão usando a chave publicável e o JWT do chamador. Como clientes não
podem provar que um BLOB existe, a migration revoga INSERT direto em
`content_files`; a Edge Function usa `SUPABASE_SERVICE_ROLE_KEY` somente no
servidor para registrar metadados depois das verificações de Auth, autoria,
versão, gzip e hash. Para download de visitante, a função usa identidade anon
somente para a consulta de metadados: conteúdo privado continua invisível pela
RLS. Token Turso e service-role nunca chegam ao aplicativo. A configuração
`verify_jwt = false` é necessária para leitura pública com chave publicável; a
função valida sessão nos uploads e delega visibilidade de download ao Supabase.

Validação local: sete testes Node da função e a suíte PostgreSQL isolada
passaram após a última edição do schema. O banco/schema Turso e os secrets estão
configurados remotamente; o teste HTTPS real de escrita/leitura também passou.
O esquema independente está em `turso/migrations/0001_content_packages.sql`.
Ainda faltam aplicar a migration Postgres do provedor e publicar a função. A
tentativa de aplicação via Management API foi cancelada na confirmação do
cliente; não contornar essa confirmação por outro caminho.

A Edge Function mantém payload até 4 MiB comprimidos/16 MiB expandidos e
confere JSON, gzip, SHA-256, dono e versão. BLOBs não são apagados
automaticamente quando a linha Supabase é removida; limpeza confiável de conta
é requisito antes de liberar exclusão de usuários. No momento da primeira
redação, o plano Turso ainda não havia sido conferido; a consulta posterior
registrada abaixo confirmou `starter`, overages desabilitados e as cotas atuais.
Turso Database on Turso Cloud permanece em opt-in beta; usar libSQL estável até
uma decisão explícita em contrário. Ver
[[../../06 - Decisões/ADR/ADR-0018 - Entrega de pacotes estruturados pelo Turso|ADR-0018]].

## 2026-12-01 — carga máxima controlada

O perfil `full` do carregador local foi executado depois de limpar apenas as
linhas `LOADTEST` do perfil compacto. Foram carregados 20.000 usuários, 4.500
provas, 161.300 questões, 500.000 tentativas, 1.877.777 respostas, 160.000
favoritos, 80.000 follows de tópicos, 100.000 follows de perfis, 20.000
coleções, 200.000 itens, 100.000 comentários, 400.000 votos e 10.000 denúncias.
O banco local ficou em 856 MB. As questões mantêm procedência de extração
automática; o carregamento não cria gabaritos ou pontuações confiáveis. Para
limpar somente essa carga: `python3 scripts/local_db_corpus_loadtest.py --clear`.
`full` é o maior perfil definido pelo utilitário, não uma tentativa de ocupar
todo o disco ou encontrar o limite físico do host.

O script agora confirma o container local `supabase_db_Prova-Social`, a porta
Postgres 54322 e uma consulta via `supabase db query --local`. Isso substitui
`supabase status`, que falhava por procurar o container com nome em minúsculas
apesar da instância local ativa. O perfil `full --dry-run` confirmou o volume
antes da escrita.

Um workload de leitura somente, com catálogo, questões, comentários e histórico
de tentativas sob `anon`/`authenticated` e RLS, rodou por 15 s em cada nível:
8 clientes = 1.289,5 TPS / 6,19 ms; 16 = 1.367,9 TPS / 11,67 ms; 32 =
1.265,2 TPS / 25,21 ms; 48 = 1.317,6 TPS / 36,23 ms. Todas as transações
passaram. O plateau de ~1,3 mil TPS e a latência crescente mostram contenção
local; não são SLO de produção: teste curto, cache aquecido, máquina local
(8 CPUs, limite PostgreSQL de 100 conexões), sem tráfego de rede móvel. A
consulta de catálogo escolheu `exams_catalog_idx` com sort incremental; questões
e tentativas usaram seus índices por prova/posição e usuário/tempo, e
comentários usaram `question_comments_question_created_idx` com a policy
`internal.is_public_question`.

No Turso remoto, 32 BLOBs temporários de 4 MiB (limite por linha) totalizaram
128 MiB: inserção em 4,26 s e leitura completa de um BLOB em 5,36 s via CLI
(retorno hexadecimal de 16,8 MB). A carga foi removida em `finally` e a
verificação confirmou zero linhas/bytes, 16 kB de armazenamento. Os bytes eram
`zeroblob`, portanto isso mede a camada de armazenamento, não valida gzip,
upload pela Edge Function ou latência do app. O plano da conta Turso continua
não confirmado; por isso o teste foi limitado a 128 MiB. O Supabase hospedado
não recebeu dados sintéticos; uma leitura posterior confirmou 0 usuários e
provas sintéticas, 0 provas totais e 0 metadados em `content_files`. Somente o
banco local foi populado.

## 2026-12-01 — povoamento atual do corpus sem publicação

Após o ensaio de carga, o perfil `full` foi removido pelo comando seletivo
`--clear`. O perfil `corpus` do mesmo utilitário agora insere uma única cópia
dos 45 documentos elegíveis e 1.613 questões, com 45 versões. Dez itens
inválidos foram ignorados. O banco local ficou em 22 MB.

As provas têm `source_type=unverified`, título `[LOCAL LOADTEST]`, estado
`draft` e `is_public=false`; uma consulta sob o papel `anon` confirmou zero
linhas visíveis. Foram verificados zero gabaritos, tentativas, respostas,
comentários e favoritos; o perfil também desabilita follows e coleções. O
utilitário não copia PDFs. A extração não é ground truth e permissões de
redistribuição são desconhecidas para parte das fontes; por isso, esse
povoamento ficou somente no Supabase local, sem envio ao Supabase hospedado ou
ao Turso. As métricas do perfil `full` acima permanecem evidência histórica,
não descrevem o banco atual.

Validação: `python3 -m py_compile scripts/local_db_corpus_loadtest.py`,
`--profile corpus --dry-run`, consulta de contagens/proveniência e leitura sob
`anon` passaram. As 45 provas atuais estão marcadas como teste local; a consulta
confirmou que não há provas adicionais nessa base.

## 2026-12-01 — compactação do banco de teste

Depois de remover o perfil `full`, `public.question_reports` tinha zero linhas,
mas os índices retinham 4.464 kB. Um `VACUUM FULL ANALYZE` exclusivamente no
Supabase local reduziu a relação para 56 kB e o banco de 22 MB para 17 MB. A
causa era espaço de índice retido após excluir denúncias sintéticas, não
crescimento do corpus. `clear_sql()` agora também recompõe essa tabela.

`VACUUM FULL` obtém lock exclusivo; o uso aqui foi pontual e local. Não o tratar
como rotina de produção. Em produção, acompanhar bloat/autovacuum e programar
manutenção somente após medir impacto e janela.

## 2026-12-01 — cotas e reserva de escrita Turso

A migration local `20261202002736_turso_package_write_limits.sql` adiciona
configuração privada de limites, contadores por usuário e global, controle de
taxa e slots imutáveis para os pacotes. A função de reserva valida autenticação,
propriedade da prova e versão; a linha `pending` e os contadores de uso são
gravados atomicamente. Uma mesma chave/hash pode ser retomada; conteúdo diferente
no slot único é conflito. A Edge Function chama o RPC autenticado de rate limit,
reserva via `service_role`, escreve o BLOB no Turso e marca o metadado como
`ready` somente após sucesso. O estado `pending` não é visível por leitura
pública.

Os limites iniciais são 10 pedidos/minuto por usuário, 40 pacotes e 64 MiB por
usuário/mês-calendário UTC, além de 100.000 pacotes e 1 GiB globais. O tamanho
continua limitado a 4 MiB comprimidos e 16 MiB expandidos por pacote. São
valores provisórios, ajustáveis na configuração privada; a conta atual mostra
5 GB de armazenamento no Turso, mas a quota mede bytes comprimidos cumulativos,
não o espaço físico usado. Os contadores globais não diminuem automaticamente
porque o token atual não permite apagar BLOBs. Até existir limpeza segura e
reconciliação comprovada, uma falha depois da reserva pode deixar uma linha
`pending` ocupando quota; não se deve liberar contador manualmente sem confirmar
a remoção correspondente no Turso.

`sh scripts/local_db_test.sh` passou nesta rodada, incluindo quotas, privilégios,
visibilidade de `pending`, idempotência e corrida em duas sessões (um resultado
`reserved`, um `existing`, uma linha e um único incremento). `node --test
supabase/functions/turso-packages/handler.test.mjs` passou com 10 casos. A
migration e a função permanecem apenas no checkout: nenhum deploy ou migration
remota foi executado. Seguem pendentes reconciliação/alertas e teste em staging.

## 2026-12-01 — estado remoto e planos confirmados

Consultas somente de leitura confirmaram:

- Organização Supabase no plano `free`; o projeto `Prova Social` está
  `ACTIVE_HEALTHY`, região `sa-east-1`, com 13 MB de banco frente ao limite de
  500 MB. A organização lista dois projetos ativos, que usam a cota padrão de
  dois projetos Free. `content_files` não tem metadados Turso (`0` total, `0`
  `pending`), e a lista remota de Edge Functions está vazia.
- `supabase migration list --linked` mostra
  `20261201160000_turso_package_provider.sql` e
  `20261202002736_turso_package_write_limits.sql` sem versão remota. Não houve
  aplicação remota; o status descrito antes para apenas a migration do
  provedor era a fotografia anterior à nova migration local.
- Turso CLI `v1.0.34` mostra organização `personal`, plano `starter` e
  `Overages disabled`, com 16 kB de storage, menos de 0,1M rows read/written e
  zero BLOBs no banco. A documentação de uso diz que consultas acima das cotas
  resultam em `BLOCKED`; o limite impede overage financeiro configurado, mas
  ainda pode bloquear o serviço.

O gasto atual das duas features de entrega é zero porque a Edge Function não
está publicada. Na organização Free do Supabase, a cota documentada inclui
500 mil invocações mensais; cada status HTTP conta e OPTIONS não é cobrado. O
Spend Cap só existe no Pro, enquanto excesso contínuo no Free pode gerar
restrições de serviço. Como a função mista precisa permitir downloads públicos,
`verify_jwt=false`; logo o limite por usuário protege uploads válidos de Turso,
mas não limita invocações sem sessão. O handler também lê e interpreta JSON de
até 6 MiB antes de validar Auth. Antes do deploy, escolher uma proteção
upstream ou separar a rota de upload autenticado da rota pública de download.

Fontes: [billing Supabase](https://supabase.com/docs/guides/platform/billing-on-supabase),
[custo e Spend Cap](https://supabase.com/docs/guides/platform/cost-control),
[pricing de Edge Functions](https://supabase.com/docs/guides/functions/pricing),
[uso Turso](https://docs.turso.tech/help/usage-and-billing) e
[status de recursos Turso](https://docs.turso.tech/feature-status).
