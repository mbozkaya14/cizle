begin;
select test.set_now('2030-01-01 12:00:00+00');
create temp table u(name text primary key, uid uuid, pid uuid);
insert into u(name, uid) values
 ('A','00000000-0000-0000-0000-00000000000a'),('B','00000000-0000-0000-0000-00000000000b'),
 ('C','00000000-0000-0000-0000-00000000000c'),('D','00000000-0000-0000-0000-00000000000d'),
 ('E','00000000-0000-0000-0000-00000000000e'),('F','00000000-0000-0000-0000-00000000000f'),
 ('G','00000000-0000-0000-0000-000000000010'),('H','00000000-0000-0000-0000-000000000011'),
 ('X','00000000-0000-0000-0000-000000000020'),('Y','00000000-0000-0000-0000-000000000021'),
 ('Z','00000000-0000-0000-0000-000000000022'),('W','00000000-0000-0000-0000-000000000023');
create or replace function pg_temp.as_(n text) returns void language sql as $$ select test.as_user((select uid from u where name = n)) $$;
create or replace function pg_temp.pid(n text) returns uuid language sql as $$ select pid from u where name = n $$;
create or replace function pg_temp.score(n text) returns int language sql as $$ select score from public.players where id = (select pid from u where name = n) $$;
create or replace function pg_temp.join_(code text, n text) returns void language sql as $$
  select pg_temp.as_(n);
  update u set pid = (public.join_room(code, n, '#222222') ->> 'player_id')::uuid where name = n;
$$;

-- Oda 1: A çizer (KALEM), B..H tahmin eder.
select pg_temp.as_('A');
select public.create_room('A', '#111111') as r \gset
select (:'r'::jsonb ->> 'room_id') as room_id, (:'r'::jsonb ->> 'room_code') as code \gset
update u set pid = (:'r'::jsonb ->> 'player_id')::uuid where name = 'A';
select pg_temp.join_(:'code', n) from unnest(array['B','C','D','E','F','G','H']) n;
select pg_temp.as_('A');
select public.start_game(:'room_id');
select current_turn_id as t1 from public.rooms where id = :'room_id' \gset
update private.turn_secrets set options = '[{"word":"KALEM","difficulty":1,"custom_owner":null},{"word":"KAPLAN","difficulty":2,"custom_owner":null},{"word":"PENGUEN","difficulty":3,"custom_owner":null}]' where turn_id = :'t1';
select public.choose_word(:'t1', 0);
select public.add_room_word(:'room_id', 'tombi');

-- drawer_cannot_guess
select test.raises(format($$ select public.submit_guess(%L, 'kalem') $$, :'t1'), 'NOT_GUESSER', 'drawer_cannot_guess');

-- first_attempt_fast_solve_scores_12 (sürenin %10'u)
select test.set_now('2030-01-01 12:00:09+00');
select pg_temp.as_('B');
select public.submit_guess(:'t1', 'kalem') as g \gset
select test.eq(:'g'::jsonb, '{"status":"ok","attempt":1,"pattern":"GGGGG","solved":true,"points":12,"attempts_left":5}'::jsonb, 'first_attempt_fast_solve_scores_12');
select test.eq(pg_temp.score('B'), 12, 'solver_score_written');
select test.eq(pg_temp.score('A'), 2, 'drawer_gets_2');
select test.ok(exists(select 1 from realtime.sent_log where event = 'player_solved' and payload ->> 'player_id' = pg_temp.pid('B')::text), 'player_solved_broadcast');
select test.ok(exists(select 1 from realtime.sent_log where event = 'guess_pattern' and payload ->> 'pattern' = 'GGGGG'), 'guess_pattern_broadcast');
select test.ok(not exists(select 1 from realtime.sent_log where payload::text like '%KALEM%'), 'broadcast_never_contains_word');
select test.raises(format($$ select public.submit_guess(%L, 'melek') $$, :'t1'), 'ALREADY_SOLVED', 'already_solved');

-- speed_bonus_boundaries
select test.set_now('2030-01-01 12:00:29.7+00'); select pg_temp.as_('D');
select test.eq((public.submit_guess(:'t1', 'KALEM') ->> 'points')::int, 12, 'bonus_at_33pct');
select test.set_now('2030-01-01 12:00:30.6+00'); select pg_temp.as_('E');
select test.eq((public.submit_guess(:'t1', 'KALEM') ->> 'points')::int, 11, 'bonus_at_34pct');
select test.set_now('2030-01-01 12:01:00.3+00'); select pg_temp.as_('F');
select test.eq((public.submit_guess(:'t1', 'KALEM') ->> 'points')::int, 10, 'bonus_at_67pct');

-- invalid_guess_does_not_consume_attempt
select pg_temp.as_('H');
select test.eq(public.submit_guess(:'t1', 'kedi'), '{"status":"invalid","reason":"LENGTH"}'::jsonb, 'invalid_length');
select test.eq(public.submit_guess(:'t1', 'zzzzz'), '{"status":"invalid","reason":"NOT_A_WORD"}'::jsonb, 'invalid_not_a_word');
select test.eq(public.submit_guess(:'t1', 'kal3m'), '{"status":"invalid","reason":"BAD_CHARS"}'::jsonb, 'invalid_bad_chars');
select test.eq((select count(*)::int from public.guesses where player_id = pg_temp.pid('H')), 0, 'invalid_not_stored');

-- custom_word_is_valid_guess_in_its_room
select test.eq((public.submit_guess(:'t1', 'tombi') ->> 'attempts_left')::int, 5, 'custom_word_valid_guess');

-- repeat_guess_is_invalid_and_free
select test.eq((public.submit_guess(:'t1', 'melek') ->> 'attempts_left')::int, 4, 'repeat_first');
select test.eq(public.submit_guess(:'t1', 'MELEK'), '{"status":"invalid","reason":"REPEAT"}'::jsonb, 'repeat_guess_is_invalid_and_free');
select test.eq((public.get_room_state(:'room_id') -> 'me' ->> 'attempts_left')::int, 4, 'repeat_keeps_attempts');
select test.eq(jsonb_array_length(public.get_room_state(:'room_id') -> 'me' -> 'guesses'), 2, 'me_guesses_listed');

-- sixth_attempt_late_solve_scores_3 (sürenin %89'u)
select test.set_now('2030-01-01 12:01:20+00');
select pg_temp.as_('C');
select public.submit_guess(:'t1', w) from unnest(array['melek','masal','elmas','aslan','balık']) w;
select test.eq((public.submit_guess(:'t1', 'kalem') ->> 'points')::int, 3, 'sixth_attempt_late_solve_scores_3');

-- drawer_gets_2_per_solver_capped_at_10 (B, D, E, F, C çözdü = 10; G de çözünce 10'da kalır)
select pg_temp.as_('G');
select public.submit_guess(:'t1', 'kalem');
select test.eq(pg_temp.score('A'), 10, 'drawer_capped_at_10');
select test.eq((select drawer_points from public.turns where id = :'t1'), 10, 'drawer_points_tracked');

-- all_done_moves_turn_to_reveal (H kalan 4 hakkını bitirir)
select pg_temp.as_('H');
select public.submit_guess(:'t1', w) from unnest(array['elmas','aslan','balık']) w;
select test.eq((select phase from public.turns where id = :'t1'), 'drawing', 'not_done_before_last');
select public.submit_guess(:'t1', 'şeker');
select test.eq((select phase from public.turns where id = :'t1'), 'reveal', 'all_done_moves_turn_to_reveal');
select test.eq((select ended_reason from public.turns where id = :'t1'), 'all_done', 'all_done_reason');
select test.raises(format($$ select public.submit_guess(%L, 'kalem') $$, :'t1'), 'WRONG_PHASE', 'guess_after_reveal');

-- Oda 2: X çizer, Y'nin özel kelimesi PAMUK; Y izleyici, Z ve W tahmin eder.
select pg_temp.as_('X');
select public.create_room('X', '#111111') as r2 \gset
select (:'r2'::jsonb ->> 'room_id') as room2, (:'r2'::jsonb ->> 'room_code') as code2 \gset
update u set pid = (:'r2'::jsonb ->> 'player_id')::uuid where name = 'X';
select pg_temp.join_(:'code2', n) from unnest(array['Y','Z','W']) n;
select pg_temp.as_('Y'); select public.add_room_word(:'room2', 'pamuk');
select pg_temp.as_('X'); select public.start_game(:'room2');
select current_turn_id as t2 from public.rooms where id = :'room2' \gset
update private.turn_secrets set options = format('[{"word":"PAMUK","difficulty":2,"custom_owner":"%s"},{"word":"KAPLAN","difficulty":2,"custom_owner":null},{"word":"PENGUEN","difficulty":3,"custom_owner":null}]', pg_temp.pid('Y'))::jsonb where turn_id = :'t2';
select public.choose_word(:'t2', 0);

-- custom_word_is_valid_guess_in_its_room_only
select pg_temp.as_('Z');
select test.eq(public.submit_guess(:'t2', 'tombi'), '{"status":"invalid","reason":"NOT_A_WORD"}'::jsonb, 'custom_word_not_valid_elsewhere');

-- watcher_cannot_guess
select pg_temp.as_('Y');
select test.raises(format($$ select public.submit_guess(%L, 'pamuk') $$, :'t2'), 'NOT_GUESSER', 'watcher_cannot_guess');
select test.eq(public.get_room_state(:'room2') -> 'me' -> 'attempts_left', 'null'::jsonb, 'watcher_no_attempts_left');

-- seventh_guess_raises_no_attempts
select pg_temp.as_('W');
select public.submit_guess(:'t2', w) from unnest(array['melek','masal','elmas','aslan','balık','kalem']) w;
select test.raises(format($$ select public.submit_guess(%L, 'şeker') $$, :'t2'), 'NO_ATTEMPTS', 'seventh_guess_raises_no_attempts');

-- others_see_pattern_not_text
select pg_temp.as_('Z');
select public.get_room_state(:'room2') as sz \gset
select test.eq(jsonb_array_length(:'sz'::jsonb -> 'patterns' -> pg_temp.pid('W')::text), 6, 'others_see_patterns');
select test.ok(position('MELEK' in :'sz') = 0 and position('MASAL' in :'sz') = 0, 'others_do_not_see_text');
select test.eq(:'sz'::jsonb -> 'me' -> 'guesses', '[]'::jsonb, 'invalid_guess_absent_from_me');

-- watcher_gets_1_per_solver; Z çözünce tur biter (izleyici beklenmez)
select test.eq((public.submit_guess(:'t2', 'pamuk') ->> 'solved')::boolean, true, 'z_solves');
select test.eq(pg_temp.score('Y'), 1, 'watcher_gets_1_per_solver');
select test.eq((select phase from public.turns where id = :'t2'), 'reveal', 'watcher_not_counted_for_all_done');

-- guess_after_deadline_raises_wrong_phase (oda 1'de yeni tur)
select private.start_turn(:'room_id', pg_temp.pid('B')) as t3 \gset
select private.begin_drawing(:'t3', 0);
select test.set_now('2030-01-01 12:30:00+00');
select pg_temp.as_('C');
select test.raises(format($$ select public.submit_guess(%L, 'kalem') $$, :'t3'), 'WRONG_PHASE', 'guess_after_deadline_raises_wrong_phase');
rollback;
