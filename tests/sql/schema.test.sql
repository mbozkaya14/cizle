begin;
-- anon_cannot_select_rooms
select test.raises($$ set local role anon; select * from public.rooms $$, 'permission denied%', 'anon_cannot_select_rooms');
reset role;
-- authenticated_cannot_select_rooms_or_guesses
select test.raises($$ set local role authenticated; select * from public.guesses $$, 'permission denied%', 'authenticated_cannot_select_guesses');
reset role;
-- authenticated_cannot_touch_private_schema
select test.raises($$ set local role authenticated; select * from private.turn_secrets $$, 'permission denied%', 'authenticated_cannot_touch_private_schema');
reset role;
-- rls_enabled_on_public_tables
select test.eq((select count(*)::int from pg_tables where schemaname = 'public' and not rowsecurity), 0, 'rls_enabled_on_public_tables');
-- now_respects_fake_now
select test.set_now('2030-01-01 12:00:00+00');
select test.eq(private.now(), '2030-01-01 12:00:00+00'::timestamptz, 'now_respects_fake_now');
-- cfg_has_attempt_points
select test.eq(private.cfg() -> 'attempt_points', '[10,8,6,5,4,3]'::jsonb, 'cfg_has_attempt_points');
select test.eq((private.cfg() ->> 'max_players')::int, 8, 'cfg_max_players');
-- nick_key_is_turkish_upper
select test.eq(private.nick_key('  ayşe '), 'AYŞE', 'nick_key_trims_and_uppercases');
select test.eq(private.nick_key('ilknur'), 'İLKNUR', 'nick_key_dotted_i');
-- server_now_is_security_invoker (anon çağırabilir, ayrıcalık yükseltmez)
select test.eq((select prosecdef from pg_proc where oid = 'public.server_now()'::regprocedure), false, 'server_now_is_security_invoker');
select test.eq((select count(*)::int from pg_proc p join pg_namespace n on n.oid = p.pronamespace
                 where n.nspname = 'private' and has_function_privilege('authenticated', p.oid, 'execute')), 1, 'authenticated_executes_only_can_use_topic');
rollback;
