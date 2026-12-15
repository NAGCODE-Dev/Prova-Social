-- Exclusão de conta: remove resíduos que não têm FK para profiles, mas guardam
-- o UUID da conta. Roda na mesma transação do DELETE de auth.users -> profiles
-- (cascata) e preserva os dados de outras contas:
-- - quotas internas de pacotes Turso e rate limit de upload por usuário;
-- - sinais de intenção em community_candidates.intent_signals (JSONB). Quando
--   o último sinal some, a candidata órfã também é removida.
--
-- Comentários e denúncias continuam com ON DELETE SET NULL; provas e
-- comunidades seguem o cascade declarado em suas FKs (decisão de produto
-- pendente para preservar conteúdo publicado sem autoria).

create or replace function private.remove_deleted_profile_data()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog
as $$
begin
  delete from private.turso_owner_package_usage
  where owner_id = old.id;

  delete from private.turso_upload_rate_limit
  where user_id = old.id;

  delete from public.community_candidates as candidate
  where exists (
    select 1
      from jsonb_array_elements(candidate.intent_signals) as signal
     where signal ->> 'user_id' = old.id::text
  )
  and not exists (
    select 1
      from jsonb_array_elements(candidate.intent_signals) as signal
     where signal ->> 'user_id' is distinct from old.id::text
  );

  update public.community_candidates as candidate
     set intent_signals = (
       select coalesce(jsonb_agg(signal), '[]'::jsonb)
         from jsonb_array_elements(candidate.intent_signals) as signal
        where signal ->> 'user_id' is distinct from old.id::text
     )
   where exists (
     select 1
       from jsonb_array_elements(candidate.intent_signals) as signal
      where signal ->> 'user_id' = old.id::text
   );

  return old;
end;
$$;

revoke all on function private.remove_deleted_profile_data()
  from public, anon, authenticated;

drop trigger if exists remove_deleted_profile_data on public.profiles;
create trigger remove_deleted_profile_data
  after delete on public.profiles
  for each row execute function private.remove_deleted_profile_data();
