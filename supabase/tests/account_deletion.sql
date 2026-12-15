-- Garante que a exclusão de conta via DELETE admin no Auth remove os dados
-- pessoais por cascata de profiles e anonimiza o que o schema preserva
-- (comentários e denúncias). Roda apenas no banco descartável criado por
-- scripts/local_db_test.sh. Nunca execute em produção.

\set ON_ERROR_STOP on

begin;

insert into auth.users (id, raw_user_meta_data) values
  ('77777777-7777-4777-8777-777777777777', '{"display_name":"Conta excluída"}'),
  ('88888888-8888-4888-8888-888888888888', '{"display_name":"Outra conta"}');

-- A outra pessoa publica uma prova; a conta excluída comenta e denuncia nela.
select set_config(
  'request.jwt.claim.sub',
  '88888888-8888-4888-8888-888888888888',
  false
);
select public.publish_exam(
  'Prova de terceiro', 'Direito', 'Fonte', 'community', 2026, 60,
  '[{"statement":"Questão preservada?","options":["A","B"],"correct_index":0}]'
);

select set_config(
  'request.jwt.claim.sub',
  '77777777-7777-4777-8777-777777777777',
  false
);
insert into public.favorites (user_id, exam_id)
select auth.uid(), id from public.exams where title = 'Prova de terceiro';

insert into public.topics (slug, name)
values ('topico-exclusao-conta', 'Tópico exclusão');
insert into public.topic_follows (user_id, topic_id)
select auth.uid(), id from public.topics where slug = 'topico-exclusao-conta';
insert into public.source_follows (user_id, source_name)
values (auth.uid(), 'Fonte exclusão');
insert into public.collections (owner_id, title)
values (auth.uid(), 'Coleção exclusão');
insert into public.profile_follows (follower_id, followed_id)
values (auth.uid(), '88888888-8888-4888-8888-888888888888');

insert into public.question_comments (question_id, author_id, body)
select q.id, auth.uid(), 'Comentário da conta excluída'
from public.questions q
where q.exam_id = (select id from public.exams where title = 'Prova de terceiro');

insert into public.question_comments (question_id, author_id, body)
values (
  (select q.id from public.questions q
   join public.exams e on e.id = q.exam_id
   where e.title = 'Prova de terceiro' limit 1),
  '88888888-8888-4888-8888-888888888888',
  'Comentário da outra pessoa'
);

insert into public.question_reports (comment_id, reporter_id, reason)
select c.id, auth.uid(), 'spam'
from public.question_comments c
where c.author_id = '88888888-8888-4888-8888-888888888888';

reset request.jwt.claim.sub;

-- Dados internos sem FK para profiles e sinais de intenção em JSONB: a
-- exclusão precisa removê-los sem afetar outras contas.
insert into private.turso_owner_package_usage
  (owner_id, usage_month, package_count, compressed_bytes)
values
  ('77777777-7777-4777-8777-777777777777', current_date, 1, 100),
  ('88888888-8888-4888-8888-888888888888', current_date, 2, 200);

insert into private.turso_upload_rate_limit
  (user_id, window_started_at, request_count)
values
  ('77777777-7777-4777-8777-777777777777', now(), 1),
  ('88888888-8888-4888-8888-888888888888', now(), 2);

insert into public.community_candidates
  (entity_type, entity_key, entity_name, intent_signals)
values
  (
    'intent',
    'intent:account-deletion-compartilhado',
    'Intenção compartilhada',
    jsonb_build_array(
      jsonb_build_object(
        'user_id', '77777777-7777-4777-8777-777777777777',
        'signal_type', 'search'
      ),
      jsonb_build_object(
        'user_id', '88888888-8888-4888-8888-888888888888',
        'signal_type', 'open'
      )
    )
  ),
  (
    'intent',
    'intent:account-deletion-exclusivo',
    'Intenção da conta excluída',
    jsonb_build_array(
      jsonb_build_object(
        'user_id', '77777777-7777-4777-8777-777777777777',
        'signal_type', 'search'
      )
    )
  );

-- Simula o DELETE administrativo do usuário no Auth (service role).
delete from auth.users where id = '77777777-7777-4777-8777-777777777777';

do $$
declare
  v_owner constant uuid := '77777777-7777-4777-8777-777777777777';
  v_other constant uuid := '88888888-8888-4888-8888-888888888888';
begin
  if exists (select 1 from public.profiles where id = v_owner) then
    raise exception 'perfil da conta excluída permaneceu';
  end if;
  if exists (select 1 from public.favorites where user_id = v_owner)
     or exists (select 1 from public.topic_follows where user_id = v_owner)
     or exists (select 1 from public.source_follows where user_id = v_owner)
     or exists (select 1 from public.collections where owner_id = v_owner)
     or exists (
       select 1 from public.profile_follows
       where follower_id = v_owner or followed_id = v_owner
     ) then
    raise exception 'dados pessoais com FK cascade permaneceram';
  end if;
  if not exists (
    select 1 from public.exams
    where title = 'Prova de terceiro' and author_id = v_other
  ) then
    raise exception 'prova de outra pessoa foi removida';
  end if;
  if not exists (
    select 1 from public.question_comments
    where body = 'Comentário da conta excluída' and author_id is null
  ) then
    raise exception 'comentário público não foi preservado de forma anônima';
  end if;
  if not exists (
    select 1 from public.question_comments
    where body = 'Comentário da outra pessoa' and author_id = v_other
  ) then
    raise exception 'comentário de outra pessoa foi afetado';
  end if;
  if not exists (
    select 1 from public.question_reports
    where reporter_id is null and reason = 'spam'
  ) then
    raise exception 'denúncia não foi preservada com repórter anônimo';
  end if;
  if exists (
    select 1 from private.turso_owner_package_usage where owner_id = v_owner
  ) or exists (
    select 1 from private.turso_upload_rate_limit where user_id = v_owner
  ) then
    raise exception 'dados internos sem FK da conta excluída permaneceram';
  end if;
  if not exists (
    select 1 from private.turso_owner_package_usage where owner_id = v_other
  ) or not exists (
    select 1 from private.turso_upload_rate_limit where user_id = v_other
  ) then
    raise exception 'dados internos de outra conta foram removidos';
  end if;
  if exists (
    select 1 from public.community_candidates
    where entity_type = 'intent'
      and entity_key = 'intent:account-deletion-exclusivo'
  ) then
    raise exception 'candidato com apenas sinais da conta excluída permaneceu';
  end if;
  if not exists (
    select 1 from public.community_candidates
    where entity_type = 'intent'
      and entity_key = 'intent:account-deletion-compartilhado'
      and jsonb_array_length(intent_signals) = 1
      and intent_signals -> 0 ->> 'user_id' = v_other::text
      and intent_signals -> 0 ->> 'signal_type' = 'open'
  ) then
    raise exception 'sinal da conta excluída não foi removido ou sinal de terceiro se perdeu';
  end if;
  if exists (
    select 1 from public.community_candidates
    where intent_signals::text like '%' || v_owner::text || '%'
  ) then
    raise exception 'UUID da conta excluída permaneceu em intent_signals';
  end if;
end
$$;

rollback;
