-- Candidate migration. No production execution without review and verified credential enrollment.
begin;
create schema tw_pin_private;
revoke all on schema tw_pin_private from public, anon, authenticated, service_role;
create table tw_pin_private.credentials(
 user_id uuid primary key references public.team_users(id) on delete cascade,
 pin_hash text not null, enabled boolean not null default true,
 failures integer not null default 0, blocked_until timestamptz
);
create table tw_pin_private.sessions(
 token_hash text primary key, user_id uuid not null references tw_pin_private.credentials(user_id) on delete cascade,
 expires_at timestamptz not null
);
alter table tw_pin_private.credentials enable row level security;
alter table tw_pin_private.sessions enable row level security;
revoke all on all tables in schema tw_pin_private from public, anon, authenticated, service_role;
-- Precondition: pgcrypto functions are in extensions schema. Enrollment is a separate secure owner action.
create function public.tw_pin_login(p_username text,p_pin text,p_token_hash text)
returns boolean language plpgsql security definer set search_path='' as $$
declare c tw_pin_private.credentials%rowtype;
begin
 if p_username is null or length(p_username) not between 1 and 80 or p_pin is null or p_pin !~ '^[0-9]{6,12}$' or p_token_hash is null or p_token_hash !~ '^[a-f0-9]{64}$' then return false; end if;
 select cr.* into strict c from tw_pin_private.credentials cr join public.team_users u on u.id=cr.user_id
 where lower(trim(u.username))=lower(trim(p_username)) and cr.enabled for update of cr;
 if c.blocked_until > clock_timestamp() then return false; end if;
 if extensions.crypt(p_pin,c.pin_hash) is distinct from c.pin_hash then
   update tw_pin_private.credentials set failures=case when c.blocked_until is not null then 1 else c.failures+1 end,
   blocked_until=case when c.blocked_until is null and c.failures>=4 then clock_timestamp()+interval '15 minutes' else null end where user_id=c.user_id;
   return false;
 end if;
 update tw_pin_private.credentials set failures=0, blocked_until=null where user_id=c.user_id;
 delete from tw_pin_private.sessions where user_id=c.user_id or expires_at<=clock_timestamp();
 insert into tw_pin_private.sessions values(p_token_hash,c.user_id,clock_timestamp()+interval '30 minutes');
 return true;
exception when no_data_found or too_many_rows then return false;
end $$;
create function public.tw_pin_tasks(p_token_hash text)
returns table(id uuid,content text,assignee text,assigner text,due_time text,status text,reply_note text)
language plpgsql security definer set search_path='' as $$
declare v_user uuid;
begin
 select s.user_id into v_user from tw_pin_private.sessions s join tw_pin_private.credentials c on c.user_id=s.user_id
 where s.token_hash=p_token_hash and s.expires_at>clock_timestamp() and c.enabled for share of s,c;
 if not found then raise exception 'NOT_AUTHORIZED' using errcode='42501'; end if;
 return query select t.id,coalesce(nullif(t.content,''),t.task_title),coalesce(nullif(t.assignee,''),t.assignee_name),coalesce(nullif(t.assigner,''),t.assigned_by),coalesce(nullif(t.due_time,''),t.due_date),t.status,t.reply_note
 from public.team_tasks t where t.assignee_user_id=v_user order by t.created_at desc nulls last;
end $$;
create function public.tw_pin_action(p_token_hash text,p_id uuid,p_expected_status text,p_expected_note text,p_action text,p_note text)
returns table(id uuid,status text,reply_note text)
language plpgsql security definer set search_path='' as $$
declare v_user uuid; v_target text; v_note text;
begin
 select s.user_id into v_user from tw_pin_private.sessions s join tw_pin_private.credentials c on c.user_id=s.user_id
 where s.token_hash=p_token_hash and s.expires_at>clock_timestamp() and c.enabled for share of s,c;
 if not found then raise exception 'NOT_AUTHORIZED' using errcode='42501'; end if;
 if p_action='ACCEPT' and p_expected_status='PENDING' then v_target='IN_PROGRESS';
 elsif p_action='COMPLETE' and p_expected_status='IN_PROGRESS' then v_target='WAITING_REVIEW';
 elsif p_action='REJECT' and p_expected_status='PENDING' then v_target='REJECTED';
 elsif p_action='NOTE' and p_expected_status in ('PENDING','IN_PROGRESS') and length(trim(coalesce(p_note,'')))>0 then v_target=p_expected_status;
 else raise exception 'INVALID_TRANSITION' using errcode='22023'; end if;
 if length(coalesce(p_note,''))>1000 then raise exception 'NOTE_TOO_LONG' using errcode='22023'; end if;
 v_note='[Cloud] '||p_action||case when length(trim(coalesce(p_note,'')))>0 then ': '||trim(p_note) else '' end;
 return query update public.team_tasks t set status=v_target,reply_note=v_note where t.id=p_id and t.assignee_user_id=v_user and t.status=p_expected_status and t.reply_note is not distinct from p_expected_note returning t.id,t.status,t.reply_note;
 if not found then raise exception 'STALE_OR_NOT_AUTHORIZED' using errcode='42501'; end if;
end $$;
create function public.tw_pin_logout(p_token_hash text)
returns boolean language sql security definer set search_path='' as $$ with removed as(delete from tw_pin_private.sessions where token_hash=p_token_hash returning 1) select exists(select 1 from removed) $$;
revoke all on function public.tw_pin_login(text,text,text),public.tw_pin_tasks(text),public.tw_pin_action(text,uuid,text,text,text,text),public.tw_pin_logout(text) from public,anon,authenticated,service_role;
grant execute on function public.tw_pin_login(text,text,text),public.tw_pin_tasks(text),public.tw_pin_action(text,uuid,text,text,text,text),public.tw_pin_logout(text) to service_role;
commit;
