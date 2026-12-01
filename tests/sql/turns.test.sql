\set A '''00000000-0000-0000-0000-00000000000a'''
\set B '''00000000-0000-0000-0000-00000000000b'''
begin;
select test.set_now('2030-01-01 12:00:00+00');
select test.as_user(:A);
select public.create_room('Ayşe', '#ff8800') as r \gset
select set_config('test.code', :'r'::jsonb ->> 'room_code', false);
select (:'r'::jsonb ->> 'room_id') as room_id, (:'r'::jsonb ->> 'room_code') as code, (:'r'::jsonb ->> 'player_id') as pa \gset

-- start_game_requires_two_active_players
select test.raises(format($$ select public.start_game(%L) $$, :'room_id'), 'NOT_ENOUGH_PLAYERS', 'start_needs_two');

select test.as_user(:B);
select (public.join_room(:'code', 'Ali', '#00aa00') ->> 'player_id') as pb \gset
select test.raises(format($$ select public.start_game(%L) $$, :'room_id'), 'NOT_OWNER', 'start_not_owner');

-- start_game_resets_scores_and_creates_choosing_turn
update public.players set score = 5 where id = :'pb';
select test.as_user(:A);
select public.update_settings(:'room_id', 90, 120, array['hayvan']);
select public.start_game(:'room_id');
select test.eq((select status from public.rooms where id = :'room_id'), 'playing', 'start_status_playing');
select test.eq((select score from public.players where id = :'pb'), 0, 'start_resets_scores');
select current_turn_id as t1 from public.rooms where id = :'room_id' \gset
select test.eq((select phase from public.turns where id = :'t1'), 'choosing', 'start_phase_choosing');
select test.eq((select turn_no from public.turns where id = :'t1'), 1, 'start_turn_no');
select test.eq((select drawer_player_id from public.turns where id = :'t1'), :'pa'::uuid, 'start_drawer_seat_one');
select test.eq((select phase_deadline from public.turns where id = :'t1'), '2030-01-01 12:00:15+00'::timestamptz, 'start_choose_deadline');
select test.raises(format($$ select public.start_game(%L) $$, :'room_id'), 'WRONG_STATUS', 'start_twice');

-- options_are_one_per_difficulty_and_from_room_categories
select test.eq((select jsonb_agg((o ->> 'difficulty')::int order by ord)
                  from private.turn_secrets s, jsonb_array_elements(s.options) with ordinality x(o, ord)
                 where s.turn_id = :'t1'), '[1,2,3]'::jsonb, 'options_difficulties');
select test.ok((select bool_and(w.category = 'hayvan')
                  from private.turn_secrets s, jsonb_array_elements(s.options) o
                  join private.word_pool w on w.word = o ->> 'word'
                 where s.turn_id = :'t1'), 'options_from_room_categories');

-- options_skip_recently_used_words
insert into private.room_used_words(room_id, word) values (:'room_id', 'KEDİ');
do $$ begin
  for i in 1..15 loop
    perform test.eq(private.pick_options((select id from public.rooms where code = current_setting('test.code')), null) -> 0 ->> 'word', 'BALIK', 'options_skip_used');
  end loop;
end $$;
-- pool exhaustion falls back to used words
insert into private.room_used_words(room_id, word) values (:'room_id', 'BALIK');
select test.ok(private.pick_options(:'room_id', null) -> 0 ->> 'word' in ('KEDİ', 'BALIK'), 'options_fallback_when_exhausted');

-- add_room_word_accepts_non_dictionary_word
select test.eq(public.add_room_word(:'room_id', ' minnoş ') ->> 'word', 'MİNNOŞ', 'add_word_normalizes');
select test.raises(format($$ select public.add_room_word(%L, 'ab') $$, :'room_id'), 'INVALID_WORD', 'add_word_too_short');
select test.raises(format($$ select public.add_room_word(%L, 'kelime1') $$, :'room_id'), 'INVALID_WORD', 'add_word_digit');
select test.raises(format($$ select public.add_room_word(%L, 'sekizharf') $$, :'room_id'), 'INVALID_WORD', 'add_word_too_long');
select test.raises(format($$ select public.add_room_word(%L, 'MİNNOŞ') $$, :'room_id'), 'DUPLICATE_WORD', 'add_word_duplicate');

-- options_contain_at_most_one_custom_word
select test.as_user(:B);
select public.add_room_word(:'room_id', 'pamuk');
select public.add_room_word(:'room_id', 'tombik');
do $$
declare o jsonb; n int; seen int := 0;
begin
  for i in 1..40 loop
    o := private.pick_options((select id from public.rooms where code = current_setting('test.code')), null);
    select count(*) into n from jsonb_array_elements(o) e where e ->> 'custom_owner' is not null;
    perform test.ok(n <= 1, 'options_at_most_one_custom');
    perform test.eq(jsonb_array_length(o), 3, 'options_three');
    seen := seen + n;
  end loop;
  perform test.ok(seen > 0, 'options_custom_sometimes_offered');
end $$;

-- room_words_visible_only_to_adder
select public.get_room_state(:'room_id') as sb \gset
select test.eq(:'sb'::jsonb -> 'me' -> 'my_words', '["PAMUK", "TOMBİK"]'::jsonb, 'my_words_only_own');
select test.eq((:'sb'::jsonb -> 'me' ->> 'room_word_count')::int, 3, 'room_word_count');
select public.remove_room_word(:'room_id', 'MİNNOŞ');
select test.eq((select count(*)::int from private.room_words where room_id = :'room_id'), 3, 'remove_others_word_noop');

-- only_drawer_sees_options
select test.ok(:'sb'::jsonb -> 'me' -> 'options' = 'null'::jsonb, 'guesser_no_options');
select test.ok(position('custom_owner' in :'sb') = 0, 'state_hides_custom_owner_from_guesser');
select test.as_user(:A);
select public.get_room_state(:'room_id') as sa \gset
select test.eq(jsonb_array_length(:'sa'::jsonb -> 'me' -> 'options'), 3, 'drawer_sees_options');
select test.ok(position('custom_owner' in :'sa') = 0, 'state_hides_custom_owner_from_drawer');
select test.eq((:'sa'::jsonb -> 'me' ->> 'is_drawer')::boolean, true, 'me_is_drawer');
select test.eq(:'sa'::jsonb -> 'turn' ->> 'phase', 'choosing', 'state_turn_phase');

-- choose_word_moves_to_drawing_and_sets_length
update private.turn_secrets set options = '[{"word":"KEDİ","difficulty":1,"custom_owner":null},{"word":"KAPLAN","difficulty":2,"custom_owner":null},{"word":"PENGUEN","difficulty":3,"custom_owner":null}]' where turn_id = :'t1';
select test.as_user(:B);
select test.raises(format($$ select public.choose_word(%L, 1) $$, :'t1'), 'NOT_DRAWER', 'choose_not_drawer');
select test.as_user(:A);
select test.raises(format($$ select public.choose_word(%L, 5) $$, :'t1'), 'INVALID_INDEX', 'choose_bad_index');
select public.choose_word(:'t1', 1);
select test.eq((select phase from public.turns where id = :'t1'), 'drawing', 'choose_phase_drawing');
select test.eq((select word_length from public.turns where id = :'t1'), 6, 'choose_word_length');
select test.eq((select drawing_deadline from public.turns where id = :'t1'), '2030-01-01 12:01:30+00'::timestamptz, 'choose_drawing_deadline');
select test.eq((select word from private.turn_secrets where turn_id = :'t1'), 'KAPLAN', 'choose_secret_word');
select test.eq((select cardinality(hint_positions) from private.turn_secrets where turn_id = :'t1'), 2, 'choose_hint_positions');
select test.ok((select hint_positions[1] <> hint_positions[2] and hint_positions[1] between 1 and 6 and hint_positions[2] between 1 and 6 from private.turn_secrets where turn_id = :'t1'), 'choose_hint_positions_distinct');
select test.ok(exists(select 1 from private.room_used_words where room_id = :'room_id' and word = 'KAPLAN'), 'choose_marks_used');
select test.raises(format($$ select public.choose_word(%L, 0) $$, :'t1'), 'WRONG_PHASE', 'choose_twice');
select test.eq(public.get_room_state(:'room_id') -> 'me' ->> 'word', 'KAPLAN', 'drawer_sees_word');
select test.as_user(:B);
select public.get_room_state(:'room_id') as sb2 \gset
select test.ok(position('KAPLAN' in :'sb2') = 0, 'guesser_never_sees_word');
select test.eq((:'sb2'::jsonb -> 'turn' ->> 'word_length')::int, 6, 'guesser_sees_length');

-- custom_word_makes_adder_watcher
select private.start_turn(:'room_id', :'pa') as t2 \gset
update private.turn_secrets set options = format('[{"word":"PAMUK","difficulty":2,"custom_owner":"%s"},{"word":"KAPLAN","difficulty":2,"custom_owner":null},{"word":"PENGUEN","difficulty":3,"custom_owner":null}]', :'pb')::jsonb where turn_id = :'t2';
select private.begin_drawing(:'t2', 0);
select test.eq((select watcher_player_id from public.turns where id = :'t2'), :'pb'::uuid, 'custom_word_adder_watches');
select test.eq((public.get_room_state(:'room_id') -> 'me' ->> 'is_watcher')::boolean, true, 'state_me_is_watcher');
select private.start_turn(:'room_id', :'pb') as t3 \gset
update private.turn_secrets set options = format('[{"word":"TOMBİK","difficulty":2,"custom_owner":"%s"},{"word":"KAPLAN","difficulty":2,"custom_owner":null},{"word":"PENGUEN","difficulty":3,"custom_owner":null}]', :'pb')::jsonb where turn_id = :'t3';
select private.begin_drawing(:'t3', 0);
select test.eq((select watcher_player_id from public.turns where id = :'t3'), null::uuid, 'own_custom_word_no_watcher');
rollback;
