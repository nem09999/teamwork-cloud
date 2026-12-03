-- Run only after concatenating 002 and 003 inside a single BEGIN, omitting their COMMIT.
-- Uses known existing identities only in newly created private tables; no production task mutation.
do $$
declare a uuid; b uuid; ca text; cb text; ta text:=repeat('a',64); tb text:=repeat('b',64); ua text; ub text; bad uuid; victim_note text; n int;
begin
 select id,username into strict a,ua from public.team_users where lower(username)='admin';
 select id,username into strict b,ub from public.team_users where lower(username)='user1';
 if has_function_privilege('anon','public.tw_pin_login(text,text,text)','EXECUTE') or has_function_privilege('authenticated','public.tw_pin_tasks(text)','EXECUTE') or not has_function_privilege('service_role','public.tw_pin_enroll(text,text)','EXECUTE') then raise exception 'ACL_FAIL'; end if;
 if has_function_privilege('service_role','tw_pin_private.issue_enrollment(uuid)','EXECUTE') then raise exception 'ISSUANCE_ACL_FAIL'; end if;
 ca=tw_pin_private.issue_enrollment(a); cb=tw_pin_private.issue_enrollment(b);
 if public.tw_pin_enroll(encode(extensions.digest(ca,'sha256'),'hex'),'123456') then raise exception 'WEAK_PIN_ACCEPTED'; end if;
 if not public.tw_pin_enroll(encode(extensions.digest(ca,'sha256'),'hex'),'528193') or not public.tw_pin_enroll(encode(extensions.digest(cb,'sha256'),'hex'),'739281') then raise exception 'ENROLL_FAIL'; end if;
 if public.tw_pin_enroll(encode(extensions.digest(ca,'sha256'),'hex'),'739281') then raise exception 'REPLAY_ACCEPTED'; end if;
 if not public.tw_pin_login(ua,'528193',ta) or not public.tw_pin_login(ub,'739281',tb) then raise exception 'LOGIN_FAIL'; end if;
 if not exists(select 1 from public.tw_pin_tasks(ta)) or not exists(select 1 from public.tw_pin_tasks(tb)) then raise exception 'EMPTY_OWN_TASKS'; end if;
 select count(*) into n from public.tw_pin_tasks(ta) t join public.team_tasks x on x.id=t.id where x.assignee_user_id is distinct from a;
 if n<>0 then raise exception 'CROSS_USER_LEAK'; end if;
 select count(*) into n from public.tw_pin_tasks(tb) t join public.team_tasks x on x.id=t.id where x.assignee_user_id is distinct from b;
 if n<>0 then raise exception 'CROSS_USER_LEAK'; end if;
 select id,reply_note into bad,victim_note from public.team_tasks where assignee_user_id=a and status='PENDING' limit 1;
 if bad is null then raise exception 'MISSING_FIXTURE'; end if;
 begin perform public.tw_pin_action(tb,bad,'PENDING',victim_note,'ACCEPT',''); raise exception 'CROSS_USER_ACTION_ACCEPTED'; exception when insufficient_privilege then null; end;
 if not public.tw_pin_logout(ta) then raise exception 'LOGOUT_FAIL'; end if;
 begin perform public.tw_pin_tasks(ta); raise exception 'LOGOUT_SESSION_ACCEPTED'; exception when insufficient_privilege then null; end;
 for i in 1..5 loop if public.tw_pin_login(ub,'528193',tb) then raise exception 'WRONG_PIN_ACCEPTED'; end if; end loop;
 if public.tw_pin_login(ub,'739281',tb) then raise exception 'LOCKOUT_FAIL'; end if;
 cb=tw_pin_private.issue_enrollment(b); perform tw_pin_private.revoke_identity(b);
 if public.tw_pin_enroll(encode(extensions.digest(cb,'sha256'),'hex'),'739281') then raise exception 'REVOKED_CODE_ACCEPTED'; end if;
 begin perform public.tw_pin_tasks(tb); raise exception 'REVOKED_SESSION_ACCEPTED'; exception when insufficient_privilege then null; end;
end $$;
select 'PIN_ROLLBACK_TEST_PASS' as result;
rollback;
