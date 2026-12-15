---
tipo: adr
area: privacidade, direitos de dados e backend
status: ACEITO
classificacao: IMPLEMENTADO
nivel: {correcao: 4, testes: 3, acoplamento: 2, clareza: 4, seguranca: 4, robustez: 3, aderencia: 3, portabilidade: 4}
fonte_codigo: [supabase/functions/export-user-data, lib/core/backend/auth_repository.dart, lib/features/home/privacy_data_page.dart, supabase/migrations/202612140001_user_data_export_requests.sql]
confianca: alta
atualizado: 2026-12-14
---

# ADR-0021 — Exportação de dados da conta via Edge Function

- **Status:** aceito
- **Data:** 2026-12-14
- **Responsáveis:** pessoa responsável pelo projeto; escopo definido no pedido
  de 2026-12-14 e implementação sem commit até autorização

## Contexto

A página “Privacidade e seus dados” exportava somente o escopo local
(`lib/core/backend/user_data_export.dart`) e a própria nota admitia que os dados
da conta ficavam de fora. O `AGENTS.md` §20 e §21 exigem caminho de acesso e
portabilidade, e `Validação Atual.md` registrava “exportação de dados cobre
somente escopo `local`” como limite conhecido. A exclusão de conta já existia
via Edge Function `delete-account`; faltava o caminho de leitura.

## Decisão

Criar a Edge Function `export-user-data`, autenticada pelo JWT da própria
pessoa, com as restrições aprovadas:

- **Escopo (opção B enxuta):** perfil, favoritos, assuntos e fontes seguidos,
  follows de perfil, tentativas com respostas, comentários, votos, coleções com
  itens, membresias de comunidade, provas e questões publicadas pelo próprio
  usuário, metadados de mídia e de pacotes.
- **Sem dados de terceiros:** apenas IDs técnicos estritamente necessários à
  integridade referencial (`followed_id`, `parent_id`, `community_id`). Nomes,
  e-mails e handles de outras pessoas não entram.
- **Sem soft-deleted:** linhas com `status = 'deleted'` (comentários e pacotes)
  ficam fora.
- **Sem binários e sem gabaritos:** BLOBs do Turso/Storage não entram (o app já
  baixa o pacote), e `private.question_keys` não é exposto pelo Data API. As
  omissões são declaradas no próprio JSON, em `omissions`.
- **Limites:** 1 exportação por hora por usuário (tabela
  `public.user_data_exports` com `unique (user_id, window_start)`, escrita
  atômica que devolve 409) e teto de 10 MiB (413). Sem controle de limite
  disponível, a função falha fechada (503).
- **Resiliência a drift:** cada seção falha isoladamente e é listada em
  `unavailableSections`; se todas falharem, a resposta é 502. Isso evita que um
  remoto atrasado derrube a exportação inteira e deixa a causa visível.

## Alternativas

- **Exportar no cliente, tabela por tabela:** repetiria as consultas em cada
  tela, exporia mais superfície de RLS ao app e não teria como aplicar o teto de
  tamanho nem o limite por hora.
- **Exportar BLOBs do Turso:** estouraria o teto de payload e duplicaria o
  caminho de download já existente.
- **Incluir gabaritos:** exigiria expor `private.question_keys` ou criar RPC
  nova; a decisão de escopo manteve a chave fora do Data API.
- **Limite em memória:** não sobrevive a cold start nem a múltiplas instâncias;
  seria um limite apenas cosmético.

## Consequências

- Nova migration `202612140001_user_data_export_requests.sql` (tabela de
  controle, RLS sem policy, acesso só da service role). Ela entra na fila das
  migrations pendentes do remoto; ver
  [[../../05 - Qualidade/Runbook — diff do schema remoto|runbook do schema]].
- `delete-account` não precisou de alteração: o cascade de `profiles` remove as
  linhas de controle.
- **Atualização 2026-12-15:** `delete-account` passou a usar um único `DELETE`
  administrativo do usuário no Auth, apoiado na cascata
  `auth.users → profiles`; a limpeza manual anterior apagava comentários e
  denúncias que o schema preserva com `ON DELETE SET NULL`. A migration
  `202612150003_profile_deletion_cleanup.sql` adiciona trigger em
  `public.profiles` para remover resíduos sem FK (`private.turso_*` de
  quotas/rate limit e sinais da conta em `community_candidates.intent_signals`).
  Em 2026-12-15 a `export-user-data` foi publicada (v1, `verify_jwt: true`);
  continua retornando 503 fail-closed até a migration `202612140001` ser
  aplicada no remoto. Ver
  [[../../09 - Auditoria/Áreas/12 - Supabase, schema, RLS e RPCs|Área 12]].
- A página de privacidade ganhou o botão “Exportar dados da conta” e mensagens
  específicas para 401, 413, 429, 502 e 503.
- Limite conhecido: a exportação de provas publicadas não inclui gabarito; isso
  está declarado em `omissions` no próprio arquivo.
