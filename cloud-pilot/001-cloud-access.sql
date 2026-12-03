-- CANDIDATE ONLY: apply after independent review and explicit verified identity mapping.
-- No existing table grants, policies or rows are changed. No anonymous access.
begin;
create schema tw_private;
revoke all on schema tw_private from public, anon, authenticated;
create table tw_private.auth_identity (
 auth_user_id uuid primary key references auth.users(id) on delete cascade,
 team_user_id uuid unique not null references public.team_users(id) on delete restrict,
 enabled boolean not null default true
);
alter table tw_private.auth_identity enable row level security;
revoke all on tw_private.auth_identity from public, anon, authenticated;
create function public.tw_cloud_my_tasks()
returns table(id uuid, content text, assignee text, assigner text, due_time text, status text, reply_note text)
language sql stable security definer set search_path = ''
as $$
 select t.id, coalesce(nullif(t.content,''),t.task_title),coalesce(nullif(t.assignee,''),t.assignee_name),coalesce(nullif(t.assigner,''),t.assigned_by),coalesce(nullif(t.due_time,''),t.due_date),t.status,t.reply_note
 from public.team_tasks t
 join tw_private.auth_identity i on i.team_user_id=t.assignee_user_id
 where i.auth_user_id=auth.uid() and i.enabled
 order by t.created_at desc nulls last
$$;
revoke all on function public.tw_cloud_my_tasks() from public, anon, authenticated;
grant execute on function public.tw_cloud_my_tasks() to authenticated;
create function public.tw_cloud_task_action(p_id uuid,p_expected_status text,p_expected_note text,p_action text,p_note text default '')
returns table(id uuid,status text,reply_note text)
language plpgsql security definer set search_path = ''
as $$
declare v_user uuid; v_target text; v_note text;
begin
 select i.team_user_id into v_user from tw_private.auth_identity i where i.auth_user_id=auth.uid() and i.enabled for share;
 if v_user is null then raise exception 'NOT_AUTHORIZED' using errcode='42501'; end if;
 if p_action='ACCEPT' and p_expected_status='PENDING' then v_target='IN_PROGRESS';
 elsif p_action='COMPLETE' and p_expected_status='IN_PROGRESS' then v_target='WAITING_REVIEW';
 elsif p_action='REJECT' and p_expected_status='PENDING' then v_target='REJECTED';
 elsif p_action='NOTE' and p_expected_status in ('PENDING','IN_PROGRESS') and length(trim(coalesce(p_note,'')))>0 then v_target=p_expected_status;
 else raise exception 'INVALID_TRANSITION' using errcode='22023'; end if;
 if length(coalesce(p_note,''))>1000 then raise exception 'NOTE_TOO_LONG' using errcode='22023'; end if;
 v_note='[Cloud] '||p_action||case when length(trim(coalesce(p_note,'')))>0 then ': '||trim(p_note) else '' end;
 return query update public.team_tasks t set status=v_target,reply_note=v_note
 where t.id=p_id and t.assignee_user_id=v_user and t.status=p_expected_status and t.reply_note is not distinct from p_expected_note
 returning t.id,t.status,t.reply_note;
 if not found then raise exception 'STALE_OR_NOT_AUTHORIZED' using errcode='42501'; end if;
end
$$;
revoke all on function public.tw_cloud_task_action(uuid,text,text,text,text) from public, anon, authenticated;
grant execute on function public.tw_cloud_task_action(uuid,text,text,text,text) to authenticated;
commit;
