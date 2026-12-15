-- Regressões de public.search_exams (busca pública de provas).
-- Roda apenas no banco descartável criado por scripts/local_db_test.sh.
-- Nunca execute em produção.

\set ON_ERROR_STOP on

begin;

insert into auth.users (id, raw_user_meta_data) values
  ('55555555-5555-4555-8555-555555555555', '{"display_name":"Autora da busca"}'),
  ('66666666-6666-4666-8666-666666666666', '{"display_name":"Outro autor"}');

set role authenticated;
select set_config(
  'request.jwt.claim.sub',
  '55555555-5555-4555-8555-555555555555',
  false
);
select set_config('test.search_exam', public.publish_exam(
  'ENEM 2024 — Matemática', 'ENEM', 'INEP', 'official', 2024, 180,
  '[{"statement":"Quanto é 2+2?","topic":"Matemática","options":["3","4"],"correct_index":1}]'
)::text, false);
select set_config('test.search_other_exam', public.publish_exam(
  'Concurso Banco do Brasil', 'Concurso', 'CESGRANRIO', 'community', 2023, 120,
  '[{"statement":"Questão de português?","topic":"Português","options":["A","B"],"correct_index":0}]'
)::text, false);
reset role;

-- 1. Consulta com resultados, filtros e rank.
do $$
declare
  v_row record;
  v_count integer;
begin
  select count(*) into v_count from public.search_exams('Matemática');
  if v_count < 1 then
    raise exception 'busca com termo conhecido não retornou resultados';
  end if;

  select * into v_row from public.search_exams('Matemática') limit 1;
  if v_row.title <> 'ENEM 2024 — Matemática' then
    raise exception 'busca retornou prova inesperada: %', v_row.title;
  end if;
  if v_row.year <> 2024 then
    raise exception 'ano divergente no resultado: %', v_row.year;
  end if;
  if v_row.rank is null or v_row.rank <= 0 then
    raise exception 'rank inválido no resultado: %', v_row.rank;
  end if;

  select count(*) into v_count from public.search_exams('Matemática', p_year => 2023);
  if v_count <> 0 then
    raise exception 'filtro p_year ignorado (% linhas)', v_count;
  end if;

  select count(*) into v_count from public.search_exams('Matemática', p_year => 2024);
  if v_count < 1 then
    raise exception 'filtro p_year descartou o ano correto';
  end if;

  select count(*) into v_count from public.search_exams('Matemática', p_disciplina => 'Português');
  if v_count <> 0 then
    raise exception 'filtro p_disciplina ignorado (% linhas)', v_count;
  end if;

  select count(*) into v_count from public.search_exams('Matemática', p_limit => 0);
  if v_count < 1 then
    raise exception 'p_limit=0 deveria ser elevado ao piso de 1';
  end if;
end
$$;

-- 2. Consulta sem resultados e consulta vazia não podem falhar.
do $$
declare
  v_count integer;
begin
  select count(*) into v_count from public.search_exams('zzztermoinesistenteqqq');
  if v_count <> 0 then
    raise exception 'busca sem correspondência retornou % linhas', v_count;
  end if;

  select count(*) into v_count from public.search_exams('');
  if v_count <> 0 then
    raise exception 'consulta vazia retornou % linhas', v_count;
  end if;

  select count(*) into v_count from public.search_exams('   ');
  if v_count <> 0 then
    raise exception 'consulta em branco retornou % linhas', v_count;
  end if;

  select count(*) into v_count from public.search_exams(null);
  if v_count <> 0 then
    raise exception 'consulta nula retornou % linhas', v_count;
  end if;
end
$$;

-- 3. Contrato consumido por SupabaseSearchRepository.
do $$
declare
  v_row record;
begin
  select * into v_row from public.search_exams('Matemática') limit 1;
  if v_row.id is null then
    raise exception 'contrato sem linha para validar';
  end if;

  if pg_typeof(v_row.year) <> 'integer'::regtype then
    raise exception 'year deveria ser integer, veio %', pg_typeof(v_row.year);
  end if;
  if pg_typeof(v_row.duration_minutes) <> 'integer'::regtype then
    raise exception 'duration_minutes deveria ser integer, veio %', pg_typeof(v_row.duration_minutes);
  end if;
  if pg_typeof(v_row.attempts_count) <> 'integer'::regtype then
    raise exception 'attempts_count deveria ser integer, veio %', pg_typeof(v_row.attempts_count);
  end if;
  if pg_typeof(v_row.created_at) <> 'timestamp with time zone'::regtype then
    raise exception 'created_at deveria ser timestamptz, veio %', pg_typeof(v_row.created_at);
  end if;
  if pg_typeof(v_row.rank) <> 'real'::regtype then
    raise exception 'rank deveria ser real, veio %', pg_typeof(v_row.rank);
  end if;
  if pg_typeof(v_row.author_display_name) <> 'text'::regtype then
    raise exception 'author_display_name deveria ser text, veio %', pg_typeof(v_row.author_display_name);
  end if;

  if v_row.title is null or v_row.description is null
     or v_row.category is null or v_row.source_name is null
     or v_row.source_type is null then
    raise exception 'colunas obrigatórias do contrato vieram nulas';
  end if;
end
$$;

-- 4. Regressão do 42804 observado no remoto (exams.year smallint).
--
-- Este PostgreSQL 18 aplica coerção implícita na saída de funções SQL, então
-- alterar a coluna para smallint não reproduz o erro aqui. O que impede a
-- remoção do cast é a checagem estrutural abaixo; a chamada funcional garante
-- que a busca continua respondendo com a coluna no tipo divergente.
do $$
declare
  v_count integer;
  v_type regtype;
  v_definition text := pg_get_functiondef(
    'public.search_exams(text,text,integer,text,text,text,text,text,text,integer,integer)'::regprocedure
  );
begin
  if position('::integer as year' in v_definition) = 0 then
    raise exception 'search_exams voltou a projetar year sem cast explícito';
  end if;

  alter table public.exams alter column year type smallint;

  select count(*) into v_count from public.search_exams('Matemática');
  if v_count < 1 then
    raise exception 'busca falhou com exams.year smallint (% linhas)', v_count;
  end if;

  select pg_typeof(year) into v_type from public.search_exams('Matemática') limit 1;
  if v_type <> 'integer'::regtype then
    raise exception 'com exams.year smallint a busca devolveu year %', v_type;
  end if;

  alter table public.exams alter column year type integer;
end
$$;

-- 4b. Controle: o erro de estrutura continua detectável neste PostgreSQL.
-- Prova que a suíte enxergaria um 42804 de verdade, em vez de confiar só na
-- coerção implícita das funções SQL.
create temp table search_exams_smallint_probe (year smallint);
insert into search_exams_smallint_probe values (2024);

create or replace function public.search_exams_smallint_probe()
returns table (year integer)
language plpgsql
stable
as $$
begin
  return query select p.year from search_exams_smallint_probe p;
end
$$;

do $$
begin
  begin
    perform count(*) from public.search_exams_smallint_probe();
    raise exception 'controle falhou: 42804 não foi reproduzido';
  exception
    when datatype_mismatch then
      null;
  end;
end
$$;

drop function public.search_exams_smallint_probe();

-- 5. Estado final: reconciliação deixou year como integer.
do $$
declare
  v_type text;
begin
  select data_type into v_type
  from information_schema.columns
  where table_schema = 'public' and table_name = 'exams' and column_name = 'year';

  if v_type <> 'integer' then
    raise exception 'reconciliação incompleta: exams.year é %', v_type;
  end if;
end
$$;

-- 6. Grants: anon e authenticated executam; public não.
do $$
declare
  v_count integer;
begin
  if not has_function_privilege(
    'anon',
    'public.search_exams(text,text,integer,text,text,text,text,text,text,integer,integer)',
    'EXECUTE'
  ) or not has_function_privilege(
    'authenticated',
    'public.search_exams(text,text,integer,text,text,text,text,text,text,integer,integer)',
    'EXECUTE'
  ) then
    raise exception 'busca pública sem EXECUTE para anon/authenticated';
  end if;

  set local role anon;
  select count(*) into v_count from public.search_exams('Matemática');
  reset role;
  if v_count < 1 then
    raise exception 'anon não encontrou a prova pública (% linhas)', v_count;
  end if;
end
$$;

\echo 'Testes de busca pública passaram'

rollback;
