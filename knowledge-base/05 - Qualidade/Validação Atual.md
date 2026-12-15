---
tipo: area
area: qualidade e validação
status: ATUALIZADO
classificacao: NÃO VERIFICÁVEL
nivel: {correcao: 0, testes: 0, acoplamento: 0, clareza: 0, seguranca: 0, robustez: 0, aderencia: 0, portabilidade: 0}
fonte_codigo: [test/, qa/, .github/workflows/flutter-ci.yml]
sha: fbaabd1
confianca: alta
atualizado: 2026-12-15
---

# Qualidade e Validação Atual

Resultados de verificação mais recentes e limites. Histórico detalhado por
rodada permanece nos registros de auditoria; esta nota consolida o estado vigente.

## Verificação mais recente — 2026-12-04

- **Comandos executados:** `dart format` 0 alterações; `flutter analyze` sem
  issues; `flutter test` **660 aprovados / 4 ignorados**; `bash qa/run_static.sh`
  exit 0.
- **Novos testes:** `test/ux/publish_choice_test.dart`,
  `test/ux/profile_responsive_test.dart`, `test/ux/exam_details_responsive_test.dart`,
  `test/ux/sync_sheet_local_test.dart`, `test/focus_timer_setup_test.dart`,
  `test/community_repository_test.dart`, `test/ux/privacy_data_test.dart`.
- **Banco:** `bash scripts/local_db_test.sh` passou (migrations, RLS, quotas,
  reservas, concorrência) no PostgreSQL local dedicado. Nenhuma migration aplicada
  ao Supabase hospedado.
- **Site:** 12 testes Node verdes (simulador, fallback de ABI, rotas, paleta AA).
- **Release:** workflow gera APK universal + ABIs + Web; gate universal ≤ 90 MiB.

## Limites (não verificado)

- A folha de sincronização é validada **apenas** com store local em memória; sem
  backend real.
- Tablet 800×1280, TalkBack/VoiceOver, offline real e atualização real continuam
  `NÃO VERIFICADO` na [[Matriz Manual de Validação]].
- Build Android/Web e deploy Cloudflare só executam no runner.
- RLS com JWT real e estado remoto do Supabase não exercidos; harness usa
  `auth.uid()` local via `request.jwt.claim.sub`.
- Exportação de dados agora cobre escopo `local` e escopo `account` (Edge
  Function `export-user-data`, ADR-0021), mas a função ainda não foi publicada
  nem exercitada com JWT real. Exclusão de conta existe via Edge Function;
  limpeza de objetos do Storage/Turso permanece pendente.

## Cobertura por área (resumo)

- **Scanner/OCR (área 9/13):** 105 testes do scanner; benchmark sintético
  PaddleOCR 80/80 questões, 400/400 alternativas (8.862 ms/página); ML Kit 80/80,
  371/400 (14.468 ms/página). Fixture sintética não mede acurácia em prova real.
- **Persistência local:** 32 testes (round-trip discursivo, metadados, backup,
  contagem de imagens, rejeição de base64 malformado).
- **Fluxo discursivo:** 28 testes direcionados; resposta textual ainda não é
  capturada/persistida.
- **CI:** `main` verde no upstream (PR #19, merge `2c62e30`); `qa-full` no
  schedule; testes do site no gate estático.

## Rodada 2026-12-05 — personalidade dos cards

- `dart format --set-exit-if-changed lib test`: 0 alterações pendentes.
- `flutter analyze`: sem issues.
- `flutter test`: 746 aprovados, 4 ignorados. Inclui
  `test/ux/exam_card_personality_test.dart` (4 casos: oficial, concluída, em
  andamento, neutro) e `test/ux/discovery_test.dart` alinhado ao botão de
  filtros `explore-filters-button` após o redesign da busca.
- `bash qa/run_static.sh`: exit 0 (16 testes do site; matriz de dependências
  regenerada do `pubspec.lock`; disciplina de tokens sem violações).
- Correções de base desta rodada: `AppTypography.small` no rodapé da
  NavigationBar (`home_page.dart`) e matriz de dependências atualizada.
- Não verificado nesta rodada: aparência do novo card em aparelho (USB caiu
  antes da captura), leitor de tela e contraste renderizado.

## Rodada 2026-12-05 — página da prova e seguir fonte

- `flutter analyze`: sem issues. `dart format --set-exit-if-changed`: 0 alterações.
- `flutter test`: 755 aprovados, 4 ignorados. Novos:
  `test/source_follows_test.dart` (5 casos de RBAC/normalização do cliente) e
  `test/ux/exam_details_source_test.dart` (4 casos: posição do selo, fonte
  clicável pelo botão e pelo selo, prévia sem gabarito).
- `bash qa/run_static.sh`: exit 0.
- `bash scripts/local_db_test.sh`: exit 0. Migration
  `202612050004_source_follows.sql` aplicada; `supabase/tests/social_schema.sql`
  verifica policies de leitura/inserção/exclusão e rejeita escrita em nome de
  outro usuário. Nenhuma migration foi aplicada ao Supabase remoto.
- Não verificado: aparência no aparelho, leitor de tela e contraste renderizado.

## Rodada 2026-12-05 — página da prova sem sobrecarga

- `flutter analyze`: sem issues; `dart format --set-exit-if-changed`: 0 alterações.
- `flutter test`: 758 aprovados, 4 ignorados. `test/ux/exam_details_source_test.dart`
  passou a 7 casos (destaque do título, posição do selo, toque no selo, grid
  2×2 em telas larga/intermediária, prévia sem gabarito). O limite de colunas
  foi ajustado para 340 × escala de texto após captura no aparelho em 90%.
- `bash qa/run_static.sh`: exit 0.
- Correção de overflow real: pílula da disciplina a 320 px / texto 2× estourava
  66 px; limitada por `LayoutBuilder` com `Flexible` + ellipsis. Teste de
  regressão existente `prompt_redesign_test.dart` voltou a passar sem relaxar
  a asserção `takeException() isNull`.
- Correção visual do card de fonte: `Expanded` ao redor do `SourceBadge`
  tingia o card inteiro; trocado por `SizedBox(width: double.infinity)` +
  `Flexible(fit: loose)`/`spaceBetween`. Testes de 320 px / texto 2× e de
  toque no selo permaneceram verdes sem relaxar asserções.
- Não verificado: aparência final no aparelho após esta correção (USB caiu no
  restart do servidor), leitor de tela e contraste renderizado.

## Rodada 2026-12-14 — hardening de CI, deep link, link de release e export da conta

- **CI:** `.github/workflows/flutter-ci.yml` deixou de usar tags móveis; as
  cinco ocorrências restantes (`upload-artifact`, `checkout`, `setup-java`,
  `subosito/flutter-action`) foram fixadas nos SHAs já presentes no próprio
  arquivo. Nenhum `@v*` permanece.
- **Deep link:** `ShareLinkService.parse` passou a aceitar somente rota interna
  path-only (`/provas/...`) e HTTPS do host oficial, sem userinfo e na porta
  443. `provasocial://` continua exclusivo do callback de autenticação e é
  rejeitado como rota de conteúdo. Dois testes novos cobrem 8 formas forjadas.
- **Atualização:** `GithubReleaseService.isTrustedReleaseUri` exige HTTPS,
  `github.com`, sem userinfo/porta alternativa e caminho sob
  `/NAGCODE-Dev/Prova-Social/releases/`. `findUpdate` descarta release com link
  fora da allowlist e não usa download não confiável; `UpdateGate` repete a
  checagem antes de exibir o banner. Três testes novos (serviço e banner).
- **Verificação:** `dart format` 0 alterações; `flutter analyze` sem issues;
  `flutter test` **798 aprovados / 4 ignorados** (792 antes dos testes de
  release e privacidade). `flutter test test/share_link_service_test.dart` 7/7,
  `test/github_release_service_test.dart` 6/6,
  `test/ux/update_banner_test.dart` 4/4 e `test/ux/privacy_data_test.dart` 7/7.
- **Exportação da conta (ADR-0021):** Edge Function `export-user-data`
  (handler + coletor), migration `202612140001_user_data_export_requests`,
  `AuthRepository.exportAccountData`, botão na página de privacidade. Escopo B
  enxuta: sem dados de terceiros (só IDs técnicos), sem soft-deleted, sem
  binários e sem gabaritos; 1 exportação por hora e teto de 10 MiB.
- **Testes Node das Edge Functions:** `node --test` em `delete-account`,
  `turso-packages` e `export-user-data` → **29/29**. Os 15 novos cobrem 401,
  403 de origem, 429 com `retry-after`, 503 fail-closed, 502 com liberação da
  reserva, 413, filtros por usuário, exclusão de `deleted`, paginação e seção
  ausente no remoto.
- **Migration validada em PostgreSQL 18 local isolado:** RLS ligada,
  `anon`/`authenticated` sem privilégio, `service_role` com acesso, duplicata na
  mesma hora recusada (`unique_violation`) e cascade ao excluir o perfil. Não
  aplicada ao Supabase local nem remoto; o container local
  `supabase_db_Prova-Social` estava `unhealthy`/em loop de restart e foi parado.
- **Não verificado:** deploy real da Edge Function, chamada com JWT real e
  comportamento do app contra o remoto; a função depende da migration nova no
  remoto e do pipeline de deploy de functions.
- **Docs:** README alinhado (site escuro, comunidades, APK universal) e nota
  sobre `LICENSE` no [[../00 - Central/Estado Atual|Estado Atual]]; runbook
  [[Runbook — diff do schema remoto]] criado.
- **Pendente:** o remoto Supabase não foi comparado com as migrations nesta
  rodada (credenciais ausentes). Ver o runbook.

## Rodada 2026-12-15 — busca pública quebrada e drift de `exams.year`

- **Origem:** sondagem somente leitura da Data API depois de o projeto voltar a
  resolver DNS. `supabase migration list --linked` continua inexequível
  (sem token/senha), então a evidência é indireta.
- **Falha confirmada em produção:** `rpc/search_exams` respondia
  `42804: Returned type smallint does not match expected type integer in column 7`
  para qualquer termo, inclusive sem correspondência. Causa: `public.exams.year`
  é `smallint` no remoto (`year=eq.40000` → `22003 out of range`) e `integer` no
  schema versionado. `SupabaseSearchRepository` não tem fallback.
- **Correção local (não aplicada no remoto):**
  `202612150001_search_exams_type_safe.sql` projeta `year::integer` e
  `202612150002_reconcile_exams_year_type.sql` alarga a coluna para `integer`
  apenas se estiver `smallint`, falhando em tipos inesperados.
- **Testes:** novo `supabase/tests/search_exams.sql`, ligado a
  `scripts/local_db_test.sh`, cobre busca com resultados, sem resultados,
  consulta vazia/branca/nula, filtros `p_year`/`p_disciplina`/`p_limit`,
  contrato de tipos lido por `SupabaseSearchRepository`, grants `anon`,
  regressão do cast e um probe `plpgsql` que reproduz o `42804`.
  `bash scripts/local_db_test.sh` → **exit 0**. O teste falha de propósito
  (exit 3) quando o cast é removido da função, o que valida a guarda.
- **Dart:** `test/search_repository_contract_test.dart` valida a leitura do RPC
  pelo repositório e os parâmetros enviados (`p_query`, `p_year`, `p_limit`,
  `p_offset`).
- **Limite do harness:** o PostgreSQL 18 aplica coerção implícita na saída de
  funções SQL; o `42804` só é reproduzível em `plpgsql`. Por isso a regressão é
  protegida por checagem estrutural (`e.year::integer`), não apenas pela chamada.
- **Keepalive:** execução manual `49453006582` (2026-12-15 03:11 UTC) passou. As
  falhas de 13/12 22:50 e 14/12 10:44 foram `curl` exit 6 por DNS, não defeito
  do workflow.
- **Estado em produção:** a busca continua quebrada até a migration ser
  aplicada no remoto; nada foi alterado lá.
- **Não verificado:** aplicação das migrations no remoto, `db diff --linked`,
  histórico oficial de migrations e comportamento da busca corrigida contra
  produção.

## Rodada 2026-12-15 — exclusão de conta e anonimização

- **Auditoria local:** `delete-account` fazia limpeza manual de 9 tabelas via
  REST antes de apagar o perfil e o usuário Auth. O schema declara
  `question_comments.author_id` e `question_reports.reporter_id` como
  `ON DELETE SET NULL` para preservar discussão/moderação sem autoria; a
  função apagava essas linhas e ainda podia ficar parcial em caso de erro no
  meio.
- **Correção local (não publicada):** `purge.ts` substitui a limpeza manual
  por um único `DELETE /auth/v1/admin/users/{id}`; a cascata
  `auth.users → profiles` remove dados com `ON DELETE CASCADE` e anonimiza o
  que usa `SET NULL` na mesma transação.
- **Testes:** `node --test` em `supabase/functions/delete-account` → **8/8**
  (4 do handler + 4 novos de `purge.ts`); suíte das funções → 25/25;
  novo `supabase/tests/account_deletion.sql` ligado a
  `scripts/local_db_test.sh` → **exit 0** (perfil/dados pessoais removidos;
  comentário e denúncia preservados anonimizados; prova de terceiro intacta).
- **Limites ainda abertos após a limpeza local:** excluir a conta ainda
  cascateia e apaga provas publicadas e comunidades próprias (com dados de
  terceiros), pois `exams.author_id` e `communities.owner_id` são `NOT NULL ON
  DELETE CASCADE`; objetos no Storage/Turso também permanecem. A nova migration
  `202612150003_profile_deletion_cleanup.sql` adiciona trigger em
  `public.profiles` que limpa `private.turso_owner_package_usage`,
  `private.turso_upload_rate_limit` e os sinais da conta excluída em
  `community_candidates.intent_signals` (preservando os de terceiros). Ela
  também não foi aplicada no remoto; falta autorização para migrations.
- **Publicação em 2026-12-15:** `delete-account` (v3) e `export-user-data`
  (v1) foram publicadas com `verify_jwt: true` via
  `supabase functions deploy --use-api`; smoke test sem auth retorna 401 em
  ambas. `delete-account` já usa a cascata do Auth; `export-user-data`
  responde 503 fail-closed até `202612140001` ser aplicada no remoto. O site
  não foi publicado localmente: o deploy do workflow depende do build Flutter
  Web + páginas SEO + `assetlinks.json` a partir de `main`.

## Rodada 2026-12-15 — allowlist de links de release no site e pinning de Actions

- **Site (`site/app.js`):** `trustedReleaseUrl` só aceita HTTPS, host exato
  `github.com`, sem userinfo ou porta alternativa, e caminho sob
  `/NAGCODE-Dev/Prova-Social/releases`. `html_url` e cada
  `browser_download_url` são validados antes de virar `href`; se o asset não
  for confiável, o botão usa a página oficial de releases e exibe o fallback
  com os três ABIs. `site/tests/site.test.cjs` ganhou 3 testes (allowlist com
  URLs forjadas; metadados de release não confiáveis; página confiável pareada
  com asset não confiável) → **19/19**.
- **CI (`tool/test_supabase_build_config.py`):** teste novo garante que toda
  linha `uses:` de `.github/workflows/flutter-ci.yml` termina em SHA de 40
  hexadecimais → **8/8**.
- **Links externos no app:** revisados `exam_details.dart` e `result_page.dart`
  (usam `exam.safeSourceUrl`, que só admite HTTPS com host) e
  `search_page.dart` (monta `Uri.https` fixo em `www.google.com`). Não há
  `launchUrl` com URL bruta de servidor nesses pontos.
- **Verificação:** `dart format --set-exit-if-changed` 0 alterações;
  `flutter analyze` sem issues; `flutter test` **799 aprovados / 4
  ignorados**; `bash qa/run_static.sh` exit 0; `node --test` das funções
  **33/33**; `sh scripts/local_db_test.sh` exit 0.
- **Não verificado:** deploy real das funções/migrations e comportamento dos
  links em navegador/dispositivo físico.

## Baseline histórica

- **2026-11-11 (`1a2b3c4`):** 502 aprovados, 1 ignorado, 4 falhas (fixtures não
  versionadas). `flutter analyze` sem erros; `dart format` exit 0.
- **2026-11-30:** 561 aprovados, 4 ignorados.
- **2026-12-02:** 583 aprovados, 4 ignorados; 28 direcionados; Python 55/55.
- **2026-12-04:** 660 aprovados, 4 ignorados (estado atual).

## Não verificado

Mobile/desktop real, navegador real, leitores de tela, execução offline após
crash, fluxo completo de publicação autenticada e direitos de redistribuição.
Migrations remotas do Supabase e Edge Function do Turso permanecem pendentes.

## Links

- [[../00 - Central/Estado Atual|Estado Atual]]
- [[../00 - Central/Plano Mestre|Plano Mestre]]
- [[Matriz Manual de Validação]]
- [[Benchmark de OCR]]
- [[../09 - Auditoria/Auditoria Geral 2026-11-30|Auditoria Geral 2026-11-30]]