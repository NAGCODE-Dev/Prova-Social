-- Exportação de dados do servidor (LGPD): registra a janela de 1 hora por
-- usuário usada pela Edge Function `export-user-data`. A tabela existe para
-- limitar abuso, não para servir o cliente: RLS fica ligada sem nenhuma policy
-- e o acesso é exclusivo da service role, no servidor.
create table if not exists public.user_data_exports (
  id bigint generated always as identity primary key,
  user_id uuid not null references public.profiles(id) on delete cascade,
  window_start timestamptz not null,
  status text not null default 'pending'
    check (status in ('pending', 'completed', 'too_large', 'failed')),
  bytes integer check (bytes is null or bytes >= 0),
  requested_at timestamptz not null default now(),
  -- Duas requisições simultâneas no mesmo relógio de hora colidem aqui, então
  -- o limite é atômico e não depende de checar-e-inserir no cliente.
  unique (user_id, window_start)
);

create index if not exists user_data_exports_user_requested_idx
  on public.user_data_exports(user_id, requested_at desc);

alter table public.user_data_exports enable row level security;

-- A migration 20261201131729 já revoga privilégios padrão de anon/authenticated
-- em tabelas novas; o revoke explícito documenta a intenção e cobre replay.
revoke all privileges on table public.user_data_exports from anon, authenticated;
grant select, insert, update, delete on table public.user_data_exports
  to service_role;
grant usage, select on sequence public.user_data_exports_id_seq
  to service_role;
