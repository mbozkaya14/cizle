\set A '''00000000-0000-0000-0000-00000000000a'''
\set B '''00000000-0000-0000-0000-00000000000b'''
\set C '''00000000-0000-0000-0000-00000000000c'''
begin;
select test.set_now('2030-01-01 12:00:00+00');

-- anon_cannot_call_rpcs
select test.raises($$ set local role anon; select public.create_room('X', '#112233') $$, 'permission denied%', 'anon_cannot_call_rpcs');
reset role;

-- create_room_returns_5char_code_and_owner
select test.as_user(:A);
select public.create_room('  Ayşe ', '#ff8800') as r \gset
select (:'r'::jsonb ->> 'room_id') as room_id, (:'r'::jsonb ->> 'room_code') as code, (:'r'::jsonb ->> 'player_id') as pa \gset
select test.ok(:'code' ~ '^[ABCDEFGHJKLMNPRSTUVYZ2-9]{5}$', 'create_room_code_format');
select test.eq((select owner_player_id from public.rooms where id = :'room_id'), :'pa'::uuid, 'create_room_owner');
select test.eq((select nickname from public.players where id = :'pa'), 'Ayşe', 'create_room_trims_nickname');
select test.raises($$ select public.create_room('', '#ff8800') $$, 'INVALID_NICKNAME', 'create_room_empty_nickname');
select test.raises($$ select public.create_room('Uzunadlıbirisiburada', '#ff8800') $$, 'INVALID_NICKNAME', 'create_room_long_nickname');
select test.raises($$ select public.create_room('Ali', 'red') $$, 'INVALID_COLOR', 'create_room_bad_color');

-- join_room_adds_second_player_with_next_seat
select test.as_user(:B);
select public.join_room(lower(:'code'), 'Ali', '#00aa00') as jb \gset
select (:'jb'::jsonb ->> 'player_id') as pb \gset
select test.eq((select seat from public.players where id = :'pb'), 2, 'join_next_seat');
select test.raises(format($$ select public.join_room('ZZZZZ', 'Can', '#00aa00') $$), 'ROOM_NOT_FOUND', 'join_unknown_room');

-- join_room_same_user_is_idempotent
select test.eq((public.join_room(:'code', 'Başka', '#00aa00') ->> 'player_id'), :'pb', 'join_idempotent');

-- join_room_nickname_case_insensitive_taken
select test.as_user(:C);
select test.raises(format($$ select public.join_room(%L, 'AYŞE', '#0000ff') $$, :'code'), 'NICKNAME_TAKEN', 'join_nickname_taken_case_insensitive');

-- join_room_reclaim_flow: Ali 121 sn etkinsiz kalır, C onun adını alır
update public.players set score = 42 where id = :'pb';
select test.set_now('2030-01-01 12:02:01+00');
select test.as_user(:A);
select public.heartbeat(:'room_id');
select test.as_user(:C);
select public.join_room(:'code', 'ali', '#0000ff') as jc \gset
select test.eq((:'jc'::jsonb ->> 'needs_reclaim')::boolean, true, 'join_needs_reclaim');
select test.eq((select count(*)::int from public.players where room_id = :'room_id'), 2, 'reclaim_prompt_does_not_insert');
select test.eq((public.join_room(:'code', 'ali', '#0000ff', true) ->> 'player_id'), :'pb', 'reclaim_returns_same_player');
select test.eq((select score from public.players where id = :'pb'), 42, 'reclaim_keeps_score');
select test.eq((select user_id from public.players where id = :'pb'), :C::uuid, 'reclaim_moves_user');

-- get_room_state shape
select test.as_user(:A);
select public.get_room_state(:'room_id') as st \gset
select test.eq(:'st'::jsonb -> 'room' ->> 'code', :'code', 'state_room_code');
select test.eq(jsonb_array_length(:'st'::jsonb -> 'players'), 2, 'state_players_count');
select test.eq((:'st'::jsonb -> 'players' -> 0 ->> 'is_me')::boolean, true, 'state_is_me_first_seat');
select test.eq(:'st'::jsonb -> 'me' ->> 'player_id', :'pa', 'state_me_player');
select test.ok((:'st'::jsonb ->> 'version')::bigint > 0, 'state_version');

-- get_room_state_hides_other_rooms
select test.as_user('00000000-0000-0000-0000-0000000000ff');
select test.raises(format($$ select public.get_room_state(%L) $$, :'room_id'), 'NOT_IN_ROOM', 'state_not_in_room');

-- update_settings_rejects_non_owner_and_bad_values
select test.as_user(:C);
select test.raises(format($$ select public.update_settings(%L, 60, 100, array['hayvan']) $$, :'room_id'), 'NOT_OWNER', 'settings_not_owner');
select test.as_user(:A);
select test.raises(format($$ select public.update_settings(%L, 75, 100, array['hayvan']) $$, :'room_id'), 'INVALID_SETTINGS', 'settings_bad_seconds');
select test.raises(format($$ select public.update_settings(%L, 60, 100, array[]::text[]) $$, :'room_id'), 'INVALID_SETTINGS', 'settings_empty_categories');
select test.raises(format($$ select public.update_settings(%L, 60, 100, array['uzay']) $$, :'room_id'), 'INVALID_SETTINGS', 'settings_unknown_category');
select public.update_settings(:'room_id', 60, 100, array['hayvan', 'esya']);
select test.eq((select turn_seconds from public.rooms where id = :'room_id'), 60, 'settings_saved');

-- kick_player_rejects_active_target
select test.raises(format($$ select public.kick_player(%L, %L) $$, :'room_id', :'pb'), 'PLAYER_ACTIVE', 'kick_active');

-- heartbeat_hands_over_owner_in_lobby_after_120s
select test.as_user(:C);
select public.heartbeat(:'room_id');
select test.set_now('2030-01-01 12:04:02+00');
select public.heartbeat(:'room_id');
select test.eq((select owner_player_id from public.rooms where id = :'room_id'), :'pb'::uuid, 'owner_handover');

-- kick inactive player works (A now inactive)
select public.kick_player(:'room_id', :'pa');
select test.eq((select count(*)::int from public.players where id = :'pa'), 0, 'kick_inactive');

-- transfer_owner
select test.as_user(:B);
select public.join_room(:'code', 'Bora', '#123456') as jb2 \gset
select test.as_user(:C);
select public.transfer_owner(:'room_id', (:'jb2'::jsonb ->> 'player_id')::uuid);
select test.eq((select owner_player_id from public.rooms where id = :'room_id'), (:'jb2'::jsonb ->> 'player_id')::uuid, 'transfer_owner');

-- bump_increments_version_and_sends_state_changed
select test.ok(exists(select 1 from realtime.sent_log where topic = 'room:' || :'room_id' and event = 'state_changed'), 'bump_sends_state_changed');

-- topic_policy_allows_member_only
select test.eq(private.can_use_topic('room:' || :'room_id'), true, 'topic_member');
select test.as_user('00000000-0000-0000-0000-0000000000ff');
select test.eq(private.can_use_topic('room:' || :'room_id'), false, 'topic_non_member');
select test.eq(private.can_use_topic('baska:kanal'), false, 'topic_garbage');

-- join_room_full_counts_only_active
select test.as_user(:C);
select public.leave_room(:'room_id');
do $$
declare i int; rid uuid; code text;
begin
  perform test.as_user('10000000-0000-0000-0000-000000000000');
  select r ->> 'room_code', (r ->> 'room_id')::uuid into code, rid from (select public.create_room('P0', '#111111') r) x;
  for i in 1..7 loop
    perform test.as_user(('10000000-0000-0000-0000-00000000000' || i)::uuid);
    perform public.join_room(code, 'P' || i, '#111111');
  end loop;
  perform test.as_user('10000000-0000-0000-0000-000000000009');
  perform test.raises(format('select public.join_room(%L, %L, %L)', code, 'P9', '#111111'), 'ROOM_FULL', 'room_full');
  perform test.set_now('2030-01-01 12:06:03+00');
  perform test.as_user('10000000-0000-0000-0000-000000000000');
  perform public.heartbeat(rid);
  perform test.as_user('10000000-0000-0000-0000-000000000009');
  perform test.ok(public.join_room(code, 'P9', '#111111') ? 'player_id', 'room_full_counts_only_active');
end $$;
rollback;
