begin;
select test.set_now('2030-01-01 12:00:00+00');
create temp table u(name text primary key, uid uuid, pid uuid);
insert into u(name, uid) values
 ('A','00000000-0000-0000-0000-00000000000a'),('B','00000000-0000-0000-0000-00000000000b'),
 ('C','00000000-0000-0000-0000-00000000000c'),('X','00000000-0000-0000-0000-000000000020'),
 ('Y','00000000-0000-0000-0000-000000000021');
create or replace function pg_temp.as_(n text) returns void language sql as $$ select test.as_user((select uid from u where name = n)) $$;
create or replace function pg_temp.pid(n text) returns uuid language sql as $$ select pid from u where name = n $$;
create or replace function pg_temp.join_(code text, n text) returns void language sql as $$
  select pg_temp.as_(n);
  update u set pid = (public.join_room(code, n, '#222222') ->> 'player_id')::uuid where name = n;
$$;
-- Herkes "şimdi" sinyal göndermiş gibi.
create or replace function pg_temp.hb(room uuid) returns void language sql as $$
  update public.players set last_seen_at = private.now() where room_id = room and left_at is null
$$;
create or replace function pg_temp.at(ts text, room uuid) returns void language sql as $$
  select test.set_now(ts::timestamptz); select pg_temp.hb(room);
$$;
create or replace function pg_temp.cur(room uuid) returns public.turns language sql as $$
  select t.* from public.turns t join public.rooms r on r.current_turn_id = t.id where r.id = room
$$;
create or replace function pg_temp.set_opts(turn uuid, opts text) returns void language sql as $$
  update private.turn_secrets set options = opts::jsonb where turn_id = turn
$$;

select pg_temp.as_('A');
select public.create_room('A', '#111111') as r \gset
select (:'r'::jsonb ->> 'room_id') as room_id, (:'r'::jsonb ->> 'room_code') as code \gset
update u set pid = (:'r'::jsonb ->> 'player_id')::uuid where name = 'A';
select pg_temp.join_(:'code', n) from unnest(array['B','C']) n;
select pg_temp.as_('A');
select public.update_settings(:'room_id', 60, 120, array['hayvan']);
select public.start_game(:'room_id');
select (pg_temp.cur(:'room_id')).id as t1 \gset
select pg_temp.set_opts(:'t1', '[{"word":"KAPLAN","difficulty":2,"custom_owner":null},{"word":"KALEM","difficulty":1,"custom_owner":null},{"word":"PENGUEN","difficulty":3,"custom_owner":null}]');

-- tick_by_non_member
select test.as_user('00000000-0000-0000-0000-0000000000ff');
select test.raises(format($$ select public.tick(%L) $$, :'room_id'), 'NOT_IN_ROOM', 'tick_non_member');
select pg_temp.as_('B');

-- tick_before_deadline_changes_nothing
select pg_temp.at('2030-01-01 12:00:10+00', :'room_id');
select version as v0 from public.rooms where id = :'room_id' \gset
select public.tick(:'room_id');
select test.eq((select version from public.rooms where id = :'room_id'), :'v0'::bigint, 'tick_before_deadline_changes_nothing');

-- choosing_timeout_autopicks_easy
select pg_temp.at('2030-01-01 12:00:16+00', :'room_id');
select public.tick(:'room_id');
select test.eq((pg_temp.cur(:'room_id')).phase, 'drawing', 'choosing_timeout_moves_to_drawing');
select test.eq((select word from private.turn_secrets where turn_id = :'t1'), 'KALEM', 'choosing_timeout_autopicks_easy');

-- hint_reveals_at_half (5 harf: yalnızca 1 ipucu). Çizim 12:00:16'da başladı, 60 sn.
select pg_temp.at('2030-01-01 12:00:45+00', :'room_id');
select public.tick(:'room_id');
select test.eq(jsonb_array_length((pg_temp.cur(:'room_id')).revealed), 0, 'no_hint_before_half');
select pg_temp.at('2030-01-01 12:00:46+00', :'room_id');
select public.tick(:'room_id');
select test.eq(jsonb_array_length((pg_temp.cur(:'room_id')).revealed), 1, 'hint_at_half');
select test.ok((select (pg_temp.cur(:'room_id')).revealed -> 0 ->> 'ch' = substr('KALEM', (s.hint_positions[1]), 1)
                  and ((pg_temp.cur(:'room_id')).revealed -> 0 ->> 'i')::int = s.hint_positions[1] - 1
                  from private.turn_secrets s where s.turn_id = :'t1'), 'hint_letter_matches_word');
select pg_temp.at('2030-01-01 12:01:02+00', :'room_id');
select public.tick(:'room_id');
select test.eq(jsonb_array_length((pg_temp.cur(:'room_id')).revealed), 1, 'short_word_only_one_hint');

-- reveal_shows_word_and_results: B bulur, süre dolar
select pg_temp.as_('B');
select public.submit_guess(:'t1', 'kalem');
select pg_temp.at('2030-01-01 12:01:16+00', :'room_id');
select public.tick(:'room_id');
select test.eq((pg_temp.cur(:'room_id')).phase, 'reveal', 'timeout_moves_to_reveal');
select test.eq((pg_temp.cur(:'room_id')).ended_reason, 'timeout', 'timeout_reason');
select public.get_room_state(:'room_id') as st \gset
select test.eq(:'st'::jsonb -> 'turn' ->> 'word', 'KALEM', 'reveal_shows_word');
select test.ok(exists(select 1 from jsonb_array_elements(:'st'::jsonb -> 'turn' -> 'results') e
                       where e ->> 'player_id' = pg_temp.pid('B')::text and (e ->> 'solved')::boolean
                         and (e ->> 'attempts')::int = 1), 'reveal_results');

-- tick_twice_advances_once
select pg_temp.at('2030-01-01 12:01:23+00', :'room_id');
select public.tick(:'room_id');
select public.tick(:'room_id');
select test.eq((select count(*)::int from public.turns where room_id = :'room_id'), 2, 'tick_twice_advances_once');
select test.eq((select phase from public.turns where id = :'t1'), 'done', 'old_turn_done');
select test.eq((pg_temp.cur(:'room_id')).drawer_player_id, pg_temp.pid('B'), 'rotation_next_seat');

-- hint_reveals_at_three_quarters_for_long_words
select (pg_temp.cur(:'room_id')).id as t2 \gset
select pg_temp.set_opts(:'t2', '[{"word":"KAPLAN","difficulty":2,"custom_owner":null},{"word":"KALEM","difficulty":1,"custom_owner":null},{"word":"PENGUEN","difficulty":3,"custom_owner":null}]');
select pg_temp.as_('B');
select public.choose_word(:'t2', 0);
select pg_temp.at('2030-01-01 12:02:09+00', :'room_id');
select public.tick(:'room_id');
select test.eq(jsonb_array_length((pg_temp.cur(:'room_id')).revealed), 2, 'long_word_two_hints');
select test.ok((select (pg_temp.cur(:'room_id')).revealed -> 0 ->> 'i' <> (pg_temp.cur(:'room_id')).revealed -> 1 ->> 'i'), 'hints_distinct');

-- drawer_silent_15s_ends_turn_and_keeps_points (çizen B; C bulur, sonra B susar)
select pg_temp.as_('C');
select public.submit_guess(:'t2', 'kaplan');
select score as c_score from public.players where id = pg_temp.pid('C') \gset
select test.set_now('2030-01-01 12:02:25+00');
update public.players set last_seen_at = private.now() where id in (pg_temp.pid('A'), pg_temp.pid('C'));
select public.tick(:'room_id');
select test.eq((pg_temp.cur(:'room_id')).phase, 'reveal', 'drawer_silent_ends_turn');
select test.eq((pg_temp.cur(:'room_id')).ended_reason, 'drawer_left', 'drawer_left_reason');
select test.eq((select score from public.players where id = pg_temp.pid('C')), :'c_score'::int, 'points_kept_after_drawer_left');

-- rotation_skips_inactive_players_and_wraps: B sessiz kalmaya devam ederse sıra C'ye geçer, sonra A'ya döner
select test.set_now('2030-01-01 12:02:32+00');
update public.players set last_seen_at = private.now() where id in (pg_temp.pid('A'), pg_temp.pid('C'));
select public.tick(:'room_id');
select test.eq((pg_temp.cur(:'room_id')).drawer_player_id, pg_temp.pid('C'), 'rotation_after_b');
update public.players set left_at = private.now() where id = pg_temp.pid('B');
update public.turns set phase = 'reveal', phase_deadline = private.now() where id = (pg_temp.cur(:'room_id')).id;
select test.set_now('2030-01-01 12:02:33+00');
update public.players set last_seen_at = private.now() where id in (pg_temp.pid('A'), pg_temp.pid('C'));
select public.tick(:'room_id');
select test.eq((pg_temp.cur(:'room_id')).drawer_player_id, pg_temp.pid('A'), 'rotation_wraps_and_skips_left');

-- reaching_target_finishes_with_ranked_leaderboard
update public.players set left_at = null, last_seen_at = private.now() where id = pg_temp.pid('B');
update public.players set score = 120 where id in (pg_temp.pid('A'), pg_temp.pid('B'));
update public.players set score = 50 where id = pg_temp.pid('C');
update public.turns set phase = 'reveal', phase_deadline = private.now() where id = (pg_temp.cur(:'room_id')).id;
select public.tick(:'room_id');
select test.eq((select status from public.rooms where id = :'room_id'), 'finished', 'target_finishes');
select public.get_room_state(:'room_id') as fin \gset
select test.eq((select jsonb_agg((e ->> 'rank')::int order by ord) from jsonb_array_elements(:'fin'::jsonb -> 'leaderboard') with ordinality x(e, ord)),
               '[1,1,3]'::jsonb, 'leaderboard_ranks_ties');
select test.eq(:'fin'::jsonb -> 'leaderboard' -> 2 ->> 'player_id', pg_temp.pid('C')::text, 'leaderboard_order');

-- play_again_resets_to_lobby
select pg_temp.as_('B');
select test.raises(format($$ select public.play_again(%L) $$, :'room_id'), 'NOT_OWNER', 'play_again_not_owner');
select pg_temp.as_('A');
select public.play_again(:'room_id');
select test.eq((select status from public.rooms where id = :'room_id'), 'lobby', 'play_again_lobby');
select test.eq((select sum(score)::int from public.players where room_id = :'room_id'), 0, 'play_again_scores_zero');
select test.eq((select current_turn_id from public.rooms where id = :'room_id'), null::uuid, 'play_again_clears_turn');
select test.raises(format($$ select public.play_again(%L) $$, :'room_id'), 'WRONG_STATUS', 'play_again_wrong_status');

-- too_few_active_players_finishes
select public.start_game(:'room_id');
update public.players set left_at = private.now() where id in (pg_temp.pid('B'), pg_temp.pid('C'));
update public.turns set phase = 'reveal', phase_deadline = private.now() where id = (pg_temp.cur(:'room_id')).id;
select public.tick(:'room_id');
select test.eq((select status from public.rooms where id = :'room_id'), 'finished', 'too_few_players_finishes');

-- tick_due_rooms_only_touches_overdue_rooms
select pg_temp.as_('X');
select public.create_room('X', '#111111') as r2 \gset
select (:'r2'::jsonb ->> 'room_id') as room2, (:'r2'::jsonb ->> 'room_code') as code2 \gset
select pg_temp.join_(:'code2', 'Y');
select pg_temp.as_('X');
select public.start_game(:'room2');
select pg_temp.as_('A');
select public.play_again(:'room_id');
update public.players set left_at = null where room_id = :'room_id';
select public.start_game(:'room_id');
update public.turns set phase_deadline = private.now() - interval '4 seconds' where id = (pg_temp.cur(:'room_id')).id;
update public.turns set phase_deadline = private.now() - interval '1 second' where id = (pg_temp.cur(:'room2')).id;
select version as v2 from public.rooms where id = :'room2' \gset
select test.eq(private.tick_due_rooms(), 1, 'tick_due_rooms_count');
select test.eq((select version from public.rooms where id = :'room2'), :'v2'::bigint, 'tick_due_rooms_skips_not_overdue');
select test.eq((pg_temp.cur(:'room_id')).phase, 'drawing', 'tick_due_rooms_advanced_overdue');

-- cleanup removes stale rooms
select test.set_now('2030-03-15 12:00:00+00');
select private.cleanup();
select test.eq((select count(*)::int from public.rooms where id in (:'room_id', :'room2')), 0, 'cleanup_removes_stale_rooms');
rollback;
