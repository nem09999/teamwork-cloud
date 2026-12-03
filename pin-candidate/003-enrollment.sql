-- Candidate: apply after 002. No real credentials or invitation tokens in this file.
begin;
create table tw_pin_private.enrollments(
 user_id uuid primary key references public.team_users(id) on delete cascade,
 code_hash text unique not null check(code_hash ~ '^[a-f0-9]{64}$'),
 expires_at timestamptz not null
);
alter table tw_pin_private.enrollments enable row level security;
revoke all on tw_pin_private.enrollments from public,anon,authenticated,service_role;
-- Owner invokes privately; result is a one-time bearer code, never commit/log/share publicly.
create function tw_pin_private.issue_enrollment(p_user_id uuid)
returns text language plpgsql security invoker set search_path='' as $$
declare v_code text;
begin
 if not exists(select 1 from public.team_users u where u.id=p_user_id and u.username is not null and length(trim(u.username))>0 and (select count(*) from public.team_users x where lower(trim(x.username))=lower(trim(u.username)))=1) then raise exception 'INVALID_IDENTITY'; end if;
 perform pg_advisory_xact_lock(hashtextextended(p_user_id::text,7321));
 v_code=encode(extensions.gen_random_bytes(32),'hex');
 insert into tw_pin_private.enrollments(user_id,code_hash,expires_at)
 values(p_user_id,encode(extensions.digest(v_code,'sha256'),'hex'),clock_timestamp()+interval '30 minutes')
 on conflict(user_id) do update set code_hash=excluded.code_hash,expires_at=excluded.expires_at;
 return v_code;
end $$;
revoke all on function tw_pin_private.issue_enrollment(uuid) from public,anon,authenticated,service_role;
create function public.tw_pin_enroll(p_code_hash text,p_pin text)
returns boolean language plpgsql security definer set search_path='' as $$
declare v_user uuid;
begin
 if p_code_hash is null or p_code_hash !~ '^[a-f0-9]{64}$' or p_pin is null or p_pin !~ '^[0-9]{6,12}$' or p_pin ~ '^([0-9])\1+$' or p_pin in ('123456','654321','1234567','12345678','123456789','1234567890','012345','000000') then return false; end if;
 select e.user_id into v_user from tw_pin_private.enrollments e where e.code_hash=p_code_hash and e.expires_at>clock_timestamp();
 if not found then return false; end if;
 perform pg_advisory_xact_lock(hashtextextended(v_user::text,7321));
 delete from tw_pin_private.enrollments e where e.code_hash=p_code_hash and e.expires_at>clock_timestamp() returning e.user_id into v_user;
 if not found then return false; end if;
 insert into tw_pin_private.credentials(user_id,pin_hash,enabled,failures,blocked_until)
 values(v_user,extensions.crypt(p_pin,extensions.gen_salt('bf',12)),true,0,null)
 on conflict(user_id) do update set pin_hash=excluded.pin_hash,enabled=true,failures=0,blocked_until=null;
 delete from tw_pin_private.sessions where user_id=v_user;
 return true;
end $$;
revoke all on function public.tw_pin_enroll(text,text) from public,anon,authenticated,service_role;
grant execute on function public.tw_pin_enroll(text,text) to service_role;
create function tw_pin_private.revoke_identity(p_user_id uuid)
returns void language plpgsql security invoker set search_path='' as $$
begin
 perform pg_advisory_xact_lock(hashtextextended(p_user_id::text,7321));
 delete from tw_pin_private.enrollments where user_id=p_user_id;
 update tw_pin_private.credentials set enabled=false where user_id=p_user_id;
 delete from tw_pin_private.sessions where user_id=p_user_id;
end $$;
revoke all on function tw_pin_private.revoke_identity(uuid) from public,anon,authenticated,service_role;
commit;
