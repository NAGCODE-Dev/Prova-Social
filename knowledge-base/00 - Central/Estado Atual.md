---
tipo: area
area: estado atual
status: ATUALIZADO
classificacao: NÃO VERIFICÁVEL
nivel: {correcao: 0, testes: 0, acoplamento: 0, clareza: 0, seguranca: 0, robustez: 0, aderencia: 0, portabilidade: 0}
fonte_codigo: [pubspec.yaml, lib/, test/, supabase/, .github/workflows/flutter-ci.yml]
sha: dafc7cc68d95c4358500f8f48b6b341537704cc7
confianca: alta
atualizado: 2026-12-05
---

# Estado Atual

Fotografia consolidada do checkout. Baseline histórica detalhada (2026-11-11) e
os complementos datados permanecem nos registros de auditoria; esta nota traz
apenas o estado vigente e um histórico curto.

## Identidade do checkout

| Medida | Resultado |
|---|---|
| Data | 2026-12-05 |
| Branch | `feat/adrs-2026-11` |
| HEAD | `dafc7cc` (origin/feat/adrs-2026-11) |
| Versão do app | `0.7.5+15` |
| Última tag | `v0.7.5` |
| Worktree | alterações locais não commitadas (docs + `attempt_sync_service.dart`) |

Comandos de evidência: `git rev-parse HEAD`, `git status --short --branch`,
`git describe --tags`, `grep '^version:' pubspec.yaml`.

## Estado vigente — revisão integrada 2026-12-04

- **Marca:** `BrandMark`/`BrandIcon` usam o desenho aprovado (livro aberto em
  camadas, moldura verde única). Ícones Android e web regenerados da mesma arte.
- **Busca:** `search_exams` + índice GIN cobrem título, metadados e texto das
  questões; filtros de banca/ano/categoria/procedência/assunto/instituição/etapa/
  autor no servidor; páginas de 20.
- **Banco/comunidades:** schema e RPCs alinhados ao app; banco impede
  autoatribuição de proprietário, protege leitura de candidatos e bloqueia
  entrada em comunidades arquivadas. Promoção automática (Edge Function/cron)
  **não existe**; P3.4 parcial.
- **Linguagem:** removidas mensagens de cópia local/armazenamento no aparelho;
  resultados distinguem “Sem gabarito” e revisão discursiva manual.
- **Verificações locais:** harness PostgreSQL passou busca/RLS; `flutter analyze`
  e `dart format --set-exit-if-changed` passaram; `flutter test` 660 aprovados /
  4 ignorados; `flutter build web --release` passou. Nenhuma migration aplicada ao
  Supabase remoto.
- **Entrega:** commit `dafc7cc` em `origin/feat/adrs-2026-11`.

## Capacidades implementadas (resumo)

- **Cronômetro pré-prova:** `FocusSetupPage` + `FocusTimerEditor`
  (`lib/features/quiz/`); escolha persistida com `FocusTimerSettings.save()`.
- **Perfil (fatia local):** `ProfileStats` com contagens locais reais
  (`started/completed/saved/offline`).
- **Comunidades (app):** `CommunityStore`/`SupabaseCommunityRepository` +
  `CommunitiesPage` (listar/criar/entrar/sair, status, membros).
- **Banco backend:** migrations `202612040001_communities.sql` e
  `202612040002_media_rights.sql`; RLS funcional testada no harness local.
- **Site/PWA/release:** `site/` com simulador/CTAs (12 testes Node);
  `web/manifest.json` + ícones da marca; workflow gera APK universal + ABIs + Web
  (gate universal ≤ 90 MiB).
- **Direitos de dados (LGPD/GDPR):** “Privacidade e seus dados” em `ProfilePage`
  com export local (`buildLocalUserDataExport()`, escopo `local`).
- **Cards (2026-12-05):** `ExamListTile` com bloco inicial por estado/procedência
  e sombra suave; ver [[../01 - Produto/Study Surface|Study Surface]]. Suíte
  746/4 e `qa/run_static.sh` exit 0; demonstração em aparelho pendente (USB).
- **Página da prova (2026-12-05):** fonte perto de “Sobre”, prévia sem gabarito,
  fonte clicável → Explorar e “Seguir fonte” com `source_follows` + RLS.
  Suíte 755/4; migration validada no harness PostgreSQL local. Depois do
  feedback de sobrecarga, a página passou a grid 2×2 de ações secundárias,
  selo-card clicável e cabeçalho com disciplina realçada; suíte 758/4.
  Ver [[../01 - Produto/Study Surface|Study Surface]].

## Pendências reais

- Cronômetro pré-prova: concluído; Perfil completo (temas seguidos, publicados,
  coleções) depende de backend/RLS.
- Aba de imagens de provas (ADR-0006/0007); comunidades dinâmicas/moderação
  (ADR-0010); reescrita parser/OCR com ground truth real de 80 questões;
  revisão site/PWA além dos testes.
- Exclusão de conta/dados do servidor e export de dados da conta (perfil,
  salvos, follows, publicações) — depende de Edge Function autorizada (Lote 6).
- Validação em aparelho físico, leitor de tela, offline real e atualização real:
  ver [[../05 - Qualidade/Matriz Manual de Validação|Matriz Manual de Validação]].

## Correção datada (2026-12-14)

- A afirmação histórica de que "não há `LICENSE` na raiz", registrada em
  [[../09 - Auditoria/Síntese da Refatoração|Síntese da Refatoração]] (linhas
  119/265/331, baseline `1a2b3c4`), está defasada. `LICENSE` existe na raiz
  desde 2026-11-07 (ADR-0007, alternativa C) e `README.md:173-181` descreve o
  regime de distribuição restrita. A nota histórica permanece como evidência;
  esta correção prevalece sobre ela conforme a precedência documental do
  `AGENTS.md` §25.

## Histórico curto

- **2026-12-04:** revisão integrada (marca, busca, banco), lotes 1/2/4/6,
  direitos de dados. Ver [[../05 - Qualidade/Validação Atual|Validação Atual]].
- **2026-12-03:** lotes A–D de UX de primeiro contato (onboarding, confiança/
  visitante, hierarquia). Ver [[../00 - Central/Plano Mestre|Plano Mestre]].
- **2026-12-02:** fluxo discursivo (catálogo, download, revisão idempotente).
- **2026-12-01/02:** validação Android (AVD Pixel 2/API 36), benchmark OCR
  sintético, update gate.
- **2026-11-10/11:** lotes P0/P1, migration `20261110220000`, fonte Inter,
  `ExamListTile`, auditoria das 18 áreas (baseline `1a2b3c4`, hoje HEAD `dafc7cc`).

## Verificação e limites

Ver [[../05 - Qualidade/Validação Atual|Validação Atual]] para comandos e
resultados. Não verificado: Supabase remoto/RLS em produção, aparelho físico,
navegador real, leitor de tela, deploy e publicação. Plano vigente:
[[Plano Mestre]]. Síntese da refatoração: [[../09 - Auditoria/Síntese da Refatoração|Síntese da Refatoração]].