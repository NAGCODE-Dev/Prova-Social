#!/bin/sh
set -eu

repo_dir=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
pg_bindir=$(pg_config --bindir)

if [ ! -x "$pg_bindir/psql" ]; then
  echo "Cliente psql ausente em $pg_bindir. Instale o pacote PostgreSQL correspondente." >&2
  exit 1
fi
PATH="$pg_bindir:$PATH"
export PATH
cluster_root=/tmp/prova_social_postgres_5433_local
socket_dir="$cluster_root/socket"
port=5433
database=prova_social_test
admin_uri="host=$socket_dir port=$port user=postgres"
test_uri="$admin_uri dbname=$database"

if [ "$database" != prova_social_test ] ||
   [ "$cluster_root" != /tmp/prova_social_postgres_5433_local ] ||
   [ "$port" -ne 5433 ]; then
  echo "Configuração de segurança inesperada; teste recusado." >&2
  exit 1
fi

"$repo_dir/scripts/local_db_start.sh"

# DROP DATABASE is fixed to the dedicated test name. No data directory is ever
# removed by this script.
psql "$admin_uri dbname=postgres" -v ON_ERROR_STOP=1 <<'SQL'
select pg_terminate_backend(pid)
from pg_stat_activity
where datname = 'prova_social_test' and pid <> pg_backend_pid();
drop database if exists prova_social_test;
create database prova_social_test;
SQL

psql "$admin_uri dbname=postgres" -v ON_ERROR_STOP=1 <<'SQL'
do $$
begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then
    create role anon nologin;
  end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then
    create role authenticated nologin;
  end if;
  if not exists (select 1 from pg_roles where rolname = 'service_role') then
    create role service_role nologin bypassrls;
  end if;
end
$$;
SQL

# Minimal local Supabase compatibility. This is deliberately not an Auth/JWT
# emulator: auth.uid() trusts a session setting controlled by these tests.
psql "$test_uri" -v ON_ERROR_STOP=1 <<'SQL'
create schema auth;
create table auth.users (
  id uuid primary key,
  raw_user_meta_data jsonb not null default '{}'::jsonb
);
create function auth.uid()
returns uuid
language sql
stable
as $$
  select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid
$$;
revoke all on schema auth from public, anon, authenticated;
grant usage on schema auth to anon, authenticated;
grant execute on function auth.uid() to anon, authenticated;
SQL

# Match Supabase's extension schema so SECURITY DEFINER functions resolve
# extension functions with an explicit, fixed schema.
psql "$test_uri" -v ON_ERROR_STOP=1 <<'SQL'
create schema if not exists extensions;
create extension if not exists pgcrypto with schema extensions;
SQL

# Minimal local Supabase Storage compatibility. The migrations create bucket
# policies and insert the bucket; no table grants are added here, so this stub
# does not emulate Storage behavior.
psql "$test_uri" -v ON_ERROR_STOP=1 <<'SQL'
create schema if not exists storage;
create table if not exists storage.buckets (
  id text primary key,
  name text not null unique,
  public boolean not null default false,
  file_size_limit bigint,
  allowed_mime_types text[],
  created_at timestamptz not null default now()
);
create table if not exists storage.objects (
  id uuid primary key,
  bucket_id text not null references storage.buckets(id),
  name text not null,
  owner uuid,
  created_at timestamptz not null default now(),
  unique (bucket_id, name)
);
create or replace function storage.foldername(name text)
returns text[]
language sql
immutable
as $$
  select case
    when array_length(string_to_array(name, '/'), 1) > 1 then
      (string_to_array(name, '/'))[
        1:array_length(string_to_array(name, '/'), 1) - 1
      ]
    else array[]::text[]
  end
$$;
SQL

for migration in "$repo_dir"/supabase/migrations/*.sql; do
  echo "Aplicando $(basename "$migration")"
  psql "$test_uri" -v ON_ERROR_STOP=1 -f "$migration"
  if [ "$(basename "$migration")" = 202609210001_core.sql ]; then
    psql "$test_uri" -v ON_ERROR_STOP=1 \
      -f "$repo_dir/supabase/tests/legacy_attempt_schema.sql"
  fi
done

echo "Executando testes de quota e reserva de pacotes Turso"
psql "$test_uri" -v ON_ERROR_STOP=1 \
  -f "$repo_dir/supabase/tests/turso_package_limits.sql"

echo "Executando testes do schema social e de pacotes"
psql "$test_uri" -v ON_ERROR_STOP=1 \
  -f "$repo_dir/supabase/tests/social_schema.sql"

echo "Executando testes de hardening do banco"
psql "$test_uri" -v ON_ERROR_STOP=1 \
  -f "$repo_dir/supabase/tests/db_hardening.sql"

echo "Executando testes de exclusão de conta"
psql "$test_uri" -v ON_ERROR_STOP=1 \
  -f "$repo_dir/supabase/tests/account_deletion.sql"

echo "Executando testes da busca pública de provas"
psql "$test_uri" -v ON_ERROR_STOP=1 \
  -f "$repo_dir/supabase/tests/search_exams.sql"

echo "Executando testes SQL sequenciais, RLS e rollback"
psql "$test_uri" -v ON_ERROR_STOP=1 \
  -f "$repo_dir/supabase/tests/attempt_idempotency.sql"

echo "Executando teste concorrente em duas sessões"
concurrent_id=33333333-3333-4333-8333-333333333333
result_a="$cluster_root/concurrent_a.txt"
result_b="$cluster_root/concurrent_b.txt"
rm -f "$result_a" "$result_b"

psql "$test_uri" -Atq -v ON_ERROR_STOP=1 >"$result_a" <<SQL &
begin;
set local role authenticated;
select set_config('request.jwt.claim.sub', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', true);
select public.submit_exam_attempt(
  'cccccccc-cccc-4ccc-8ccc-cccccccccccc',
  jsonb_build_object('dddddddd-dddd-4ddd-8ddd-dddddddddddd', 1),
  '{}'::uuid[], 45, '$concurrent_id'
) ->> 'attempt_id';
select pg_sleep(2);
commit;
SQL
pid_a=$!
sleep 1
psql "$test_uri" -Atq -v ON_ERROR_STOP=1 >"$result_b" <<SQL &
set role authenticated;
select set_config('request.jwt.claim.sub', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', false);
select public.submit_exam_attempt(
  'cccccccc-cccc-4ccc-8ccc-cccccccccccc',
  jsonb_build_object('dddddddd-dddd-4ddd-8ddd-dddddddddddd', 1),
  '{}'::uuid[], 45, '$concurrent_id'
) ->> 'attempt_id';
SQL
pid_b=$!
wait "$pid_a"
wait "$pid_b"

id_a=$(sed -n '2p' "$result_a")
id_b=$(sed -n '2p' "$result_b")
if [ -z "$id_a" ] || [ "$id_a" != "$id_b" ]; then
  echo "Falha: chamadas concorrentes retornaram tentativas diferentes." >&2
  exit 1
fi

psql "$test_uri" -v ON_ERROR_STOP=1 <<SQL
do \$\$
begin
  if (select count(*) from public.attempts
      where client_attempt_id = '$concurrent_id') <> 1 then
    raise exception 'concurrent delivery created duplicate attempts';
  end if;
  if (select count(*) from public.attempt_answers aa
      join public.attempts a on a.id = aa.attempt_id
      where a.client_attempt_id = '$concurrent_id') <> 1 then
    raise exception 'concurrent delivery created duplicate answers';
  end if;
end
\$\$;
SQL

echo "Executando teste concorrente de reserva de pacote Turso"
package_owner=99999999-9999-4999-8999-999999999999
package_hash=eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee
psql "$test_uri" -v ON_ERROR_STOP=1 <<SQL
insert into auth.users (id, raw_user_meta_data)
values ('$package_owner', '{"display_name":"Turso concurrency test"}');
SQL
package_exam_id=$(psql "$test_uri" -Atq -v ON_ERROR_STOP=1 <<SQL
set role authenticated;
select set_config('request.jwt.claim.sub', '$package_owner', false) as jwt \gset
select public.publish_exam(
  'Turso concurrency fixture',
  'Teste',
  'Fixture local',
  'community',
  2026,
  30,
  '[{"statement":"Questão concorrente?","options":["A","B"],"correct_index":0}]'
) as exam_id \gset
select :'exam_id';
SQL
)
package_version_id=$(psql "$test_uri" -Atq -v ON_ERROR_STOP=1 \
  -c "select current_version_id from public.exams where id = '$package_exam_id'")
if [ -z "$package_exam_id" ] || [ -z "$package_version_id" ]; then
  echo "Falha: não foi possível preparar a fixture de pacote Turso." >&2
  exit 1
fi

package_a="$cluster_root/package_concurrent_a.txt"
package_b="$cluster_root/package_concurrent_b.txt"
usage_before=$(psql "$test_uri" -Atq -v ON_ERROR_STOP=1 \
  -c "select package_count || ':' || compressed_bytes from private.turso_global_package_usage where singleton")
psql "$test_uri" -Atq -v ON_ERROR_STOP=1 >"$package_a" <<SQL &
begin;
set local role service_role;
select public.reserve_turso_package_upload(
  '$package_owner', '$package_exam_id', '$package_version_id',
  'questions.json.gz', '$package_hash', 100, 1000
) ->> 'result';
select pg_sleep(2);
commit;
SQL
package_pid_a=$!
sleep 1
psql "$test_uri" -Atq -v ON_ERROR_STOP=1 >"$package_b" <<SQL &
begin;
set local role service_role;
select public.reserve_turso_package_upload(
  '$package_owner', '$package_exam_id', '$package_version_id',
  'questions.json.gz', '$package_hash', 100, 1000
) ->> 'result';
commit;
SQL
package_pid_b=$!
wait "$package_pid_a"
wait "$package_pid_b"

package_result_a=$(sed -n '1p' "$package_a")
package_result_b=$(sed -n '1p' "$package_b")
if [ "$package_result_a" != reserved ] ||
   [ "$package_result_b" != existing ]; then
  echo "Falha: reservas concorrentes não foram idempotentes." >&2
  exit 1
fi

package_slot_count=$(psql "$test_uri" -Atq -v ON_ERROR_STOP=1 \
  -c "select count(*) from public.content_files where owner_id = '$package_owner' and exam_id = '$package_exam_id' and exam_version_id = '$package_version_id' and original_name = 'questions.json.gz' and provider = 'turso'")
usage_after=$(psql "$test_uri" -Atq -v ON_ERROR_STOP=1 \
  -c "select package_count || ':' || compressed_bytes from private.turso_global_package_usage where singleton")
usage_before_count=$(printf '%s' "$usage_before" | cut -d: -f1)
usage_before_bytes=$(printf '%s' "$usage_before" | cut -d: -f2)
usage_after_count=$(printf '%s' "$usage_after" | cut -d: -f1)
usage_after_bytes=$(printf '%s' "$usage_after" | cut -d: -f2)
if [ "$package_slot_count" -ne 1 ] ||
   [ "$usage_after_count" -ne "$((usage_before_count + 1))" ] ||
   [ "$usage_after_bytes" -ne "$((usage_before_bytes + 100))" ]; then
  echo "Falha: concorrência duplicou pacote ou consumiu quota mais de uma vez." >&2
  exit 1
fi

rm -f "$result_a" "$result_b"
rm -f "$package_a" "$package_b"
echo "Todos os testes PostgreSQL locais passaram."
