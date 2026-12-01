-- Son incelemede bulunan sorunların testleri.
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

-- Oda 1: A (sahip) ve B, iki kişilik.
select pg_temp.as_('A');
select public.create_room('A', '#111111') as r \gset
select (:'r'::jsonb ->> 'room_id') as room_id, (:'r'::jsonb ->> 'room_code') as code \gset
select set_config('test.c', :'code', false);
update u set pid = (:'r'::jsonb ->> 'player_id')::uuid where name = 'A';
select pg_temp.join_(:'code', 'B');
select pg_temp.as_('B');
select public.add_room_word(:'room_id', 'pamuk');
select public.add_room_word(:'room_id', 'tombi');

-- custom_word_skipped_when_owner_would_be_only_guesser (A çizer, tek tahmin eden B; B'nin kelimesi gelmemeli)
do $$ declare o jsonb; begin
  for i in 1..40 loop
    o := private.pick_options((select id from public.rooms where code = current_setting('test.c')),
                              (select pid from u where name = 'A'));
    perform test.ok(not exists (select 1 from jsonb_array_elements(o) e where e ->> 'custom_owner' is not null), 'custom_word_skipped_when_owner_is_only_guesser');
  end loop;
end $$;

-- custom_word_never_replaces_easy_option (B çizerken kendi kelimesi gelebilir; kolay seçenek hep 0. sırada)
do $$ declare o jsonb; seen int := 0; begin
  for i in 1..60 loop
    o := private.pick_options((select id from public.rooms where code = current_setting('test.c')),
                              (select pid from u where name = 'B'));
    perform test.eq((o -> 0 ->> 'difficulty')::int, 1, 'easy_option_stays_first');
    perform test.ok(o -> 0 ->> 'custom_owner' is null, 'custom_not_in_easy_slot');
    if exists (select 1 from jsonb_array_elements(o) e where e ->> 'custom_owner' is not null) then seen := seen + 1; end if;
  end loop;
  perform test.ok(seen > 0, 'own_custom_word_still_offered_to_drawer');
end $$;

-- finished_room_hands_over_owner (sahip raunt sonunda ayrılırsa yeni sahip "Tekrar oyna" diyebilir)
update public.rooms set status = 'finished' where id = :'room_id';
select test.set_now('2030-01-01 12:02:01+00');
select pg_temp.as_('B');
select public.heartbeat(:'room_id');
select test.eq((select owner_player_id from public.rooms where id = :'room_id'), pg_temp.pid('B'), 'finished_room_hands_over_owner');
select public.play_again(:'room_id');
select test.eq((select status from public.rooms where id = :'room_id'), 'lobby', 'new_owner_can_play_again');

-- choose_word_double_tap_runs_once
select pg_temp.as_('A'); select public.heartbeat(:'room_id');
select pg_temp.as_('B');
select public.start_game(:'room_id');
select current_turn_id as t1 from public.rooms where id = :'room_id' \gset
select drawer_player_id = pg_temp.pid('A') as a_draws from public.turns where id = :'t1' \gset
select pg_temp.as_(case when :'a_draws' then 'A' else 'B' end);
select public.choose_word(:'t1', 1);
select test.raises(format($$ select public.choose_word(%L, 2) $$, :'t1'), 'WRONG_PHASE', 'choose_word_second_tap_rejected');
select test.eq((select count(*)::int from private.room_used_words where room_id = :'room_id'), 1, 'choose_word_used_once');

-- tick_due_rooms_covers_second_hint (6+ harfli kelime, sürenin %76'sı, 1 ipucu açık)
select pg_temp.as_('X');
select public.create_room('X', '#111111') as r2 \gset
select (:'r2'::jsonb ->> 'room_id') as room2, (:'r2'::jsonb ->> 'room_code') as code2 \gset
update u set pid = (:'r2'::jsonb ->> 'player_id')::uuid where name = 'X';
select pg_temp.join_(:'code2', 'Y');
select pg_temp.as_('X');
select public.start_game(:'room2');
select current_turn_id as t2 from public.rooms where id = :'room2' \gset
update private.turn_secrets set options = '[{"word":"KAPLAN","difficulty":1,"custom_owner":null},{"word":"KAPLAN","difficulty":2,"custom_owner":null},{"word":"KAPLAN","difficulty":3,"custom_owner":null}]' where turn_id = :'t2';
select private.begin_drawing(:'t2', 0);
update public.turns set revealed = '[{"i":0,"ch":"K"}]', drawing_started_at = private.now() - interval '50 seconds',
       drawing_deadline = private.now() + interval '10 seconds', phase_deadline = private.now() + interval '10 seconds' where id = :'t2';
update public.players set last_seen_at = private.now() where room_id = :'room2';
select private.tick_due_rooms();
select test.eq(jsonb_array_length((select revealed from public.turns where id = :'t2')), 2, 'tick_due_rooms_covers_second_hint');

-- tick_due_rooms_survives_a_broken_room (bozuk bir oda diğerlerini durdurmamalı)
update public.turns set phase = 'reveal', phase_deadline = private.now() - interval '10 seconds' where id = :'t2';
select current_turn_id as t1b from public.rooms where id = :'room_id' \gset
update public.rooms set status = 'playing', current_turn_id = :'t1' where id = :'room_id';
update public.turns set phase = 'choosing', phase_deadline = private.now() - interval '10 seconds' where id = :'t1';
update private.turn_secrets set options = '[null, null, null]' where turn_id = :'t1';
update public.players set last_seen_at = private.now();
select private.tick_due_rooms();
select test.eq((select phase from public.turns where id = :'t2'), 'done', 'tick_due_rooms_survives_a_broken_room');
rollback;
