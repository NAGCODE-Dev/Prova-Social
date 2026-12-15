-- Reconciliação do tipo físico de public.exams.year.
--
-- O schema versionado declara integer (202609210001_core.sql) e nenhuma
-- migration local usa smallint, mas o ambiente remoto respondeu
-- "value 40000 is out of range for type smallint" em 2026-12-15, ou seja, a
-- coluna está divergente do histórico. A divergência quebrava o RPC de busca
-- antes da correção tolerante em 202612150001.
--
-- Esta migration normaliza a coluna apenas quando o tipo físico é smallint:
-- integer é um alargamento sem perda de dados (1900..2200 cabe em ambos) e não
-- cria nem remove coluna. Se o tipo já for integer, é no-op. Se for qualquer
-- outro tipo, falha explicitamente em vez de adivinhar.
set lock_timeout = '5s';
set statement_timeout = '120s';

do $$
declare
  v_type text;
begin
  select data_type into v_type
  from information_schema.columns
  where table_schema = 'public'
    and table_name = 'exams'
    and column_name = 'year';

  if v_type is null then
    raise exception 'public.exams.year não existe; reconciliação abortada';
  end if;

  if v_type = 'smallint' then
    alter table public.exams alter column year type integer;
  elsif v_type <> 'integer' then
    raise exception 'tipo inesperado para public.exams.year: %', v_type;
  end if;
end
$$;

notify pgrst, 'reload schema';
