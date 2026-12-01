-- Çizle: oyunu başlatma, kelime seçenekleri, kelime seçimi, odanın özel kelimeleri.

-- Etkin oyuncular, oturma sırasıyla.
create or replace function private.active_players(p_room_id uuid) returns setof public.players
language sql stable set search_path = '' as $$
  select * from public.players
   where room_id = p_room_id and private.is_active(last_seen_at, left_at)
   order by seat
$$;

-- Çizene sunulacak 3 seçenek: [{word, difficulty, custom_owner}], sırasıyla kolay/orta/zor.
-- Bir turda en fazla 1 özel kelime (rastgele bir seçeneğin yerine geçer).
create or replace function private.pick_options(p_room_id uuid, p_drawer_id uuid) returns jsonb
language plpgsql volatile set search_path = '' as $$
declare
  cats text[];
  recent text[];
  chosen text[] := '{}';
  opts jsonb := '[]'::jsonb;
  w text;
  cw record;
  slot int;
begin
  select categories into cats from public.rooms where id = p_room_id;
  select coalesce(array_agg(word), '{}') into recent from (
    select word from private.room_used_words where room_id = p_room_id
     order by used_at desc limit (private.cfg() ->> 'used_words_window')::int) x;

  for d in 1..3 loop
    -- 1) kategoride, yakın zamanda kullanılmamış  2) kategoride, herhangi  3) her kategoriden
    select word into w from private.word_pool
     where difficulty = d and category = any(cats) and word <> all(recent) and word <> all(chosen)
     order by random() limit 1;
    if w is null then
      select word into w from private.word_pool
       where difficulty = d and category = any(cats) and word <> all(chosen) order by random() limit 1;
    end if;
    if w is null then
      select word into w from private.word_pool
       where difficulty = d and word <> all(chosen) order by random() limit 1;
    end if;
    chosen := chosen || w;
    opts := opts || jsonb_build_array(jsonb_build_object('word', w, 'difficulty', d, 'custom_owner', null));
    w := null;
  end loop;

  if random() < (private.cfg() ->> 'custom_word_chance')::numeric then
    select rw.word, rw.added_by into cw from private.room_words rw
     where rw.room_id = p_room_id and rw.word <> all(chosen)
     order by (rw.word = any(recent)), random() limit 1;
    if found then
      slot := floor(random() * 3)::int;
      opts := jsonb_set(opts, array[slot::text],
                        jsonb_build_object('word', cw.word, 'difficulty', 2, 'custom_owner', cw.added_by));
    end if;
  end if;
  return opts;
end $$;

create or replace function private.start_turn(p_room_id uuid, p_drawer_id uuid) returns uuid
language plpgsql set search_path = '' as $$
declare
  tid uuid;
  t timestamptz := private.now();
begin
  insert into public.turns(room_id, turn_no, drawer_player_id, phase, phase_deadline, created_at)
  values (p_room_id,
          coalesce((select max(turn_no) from public.turns where room_id = p_room_id), 0) + 1,
          p_drawer_id, 'choosing',
          t + make_interval(secs => (private.cfg() ->> 'choose_seconds')::int), t)
  returning id into tid;
  insert into private.turn_secrets(turn_id, options) values (tid, private.pick_options(p_room_id, p_drawer_id));
  update public.rooms set current_turn_id = tid where id = p_room_id;
  perform private.bump(p_room_id);
  return tid;
end $$;

create or replace function private.begin_drawing(p_turn_id uuid, p_index int) returns void
language plpgsql set search_path = '' as $$
declare
  tr public.turns;
  sec private.turn_secrets;
  opt jsonb;
  w text;
  n int;
  p1 int;
  p2 int;
  watcher uuid;
  secs int;
  t timestamptz := private.now();
begin
  select * into tr from public.turns where id = p_turn_id for update;
  select * into sec from private.turn_secrets where turn_id = p_turn_id;
  opt := sec.options -> p_index;
  w := opt ->> 'word';
  n := char_length(w);
  p1 := 1 + floor(random() * n)::int;
  p2 := 1 + floor(random() * (n - 1))::int;
  if p2 >= p1 then p2 := p2 + 1; end if;
  watcher := nullif(opt ->> 'custom_owner', '')::uuid;
  if watcher = tr.drawer_player_id then watcher := null; end if;
  select turn_seconds into secs from public.rooms where id = tr.room_id;

  update private.turn_secrets set word = w, hint_positions = array[p1, p2] where turn_id = p_turn_id;
  update public.turns
     set phase = 'drawing', word_length = n, watcher_player_id = watcher,
         drawing_started_at = t, drawing_deadline = t + make_interval(secs => secs),
         phase_deadline = t + make_interval(secs => secs)
   where id = p_turn_id;
  insert into private.room_used_words(room_id, word, used_at) values (tr.room_id, w, t);
  perform private.bump(tr.room_id);
end $$;

create or replace function public.start_game(p_room_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
  r public.rooms;
  first_drawer uuid;
begin
  perform private.require_owner(p_room_id);
  select * into r from public.rooms where id = p_room_id for update;
  if r.status <> 'lobby' then perform private.err('WRONG_STATUS'); end if;
  if (select count(*) from private.active_players(p_room_id)) < (private.cfg() ->> 'min_players')::int then
    perform private.err('NOT_ENOUGH_PLAYERS');
  end if;
  update public.players set score = 0 where room_id = p_room_id;
  update public.rooms set status = 'playing' where id = p_room_id;
  select id into first_drawer from private.active_players(p_room_id) limit 1;
  perform private.start_turn(p_room_id, first_drawer);
end $$;

create or replace function public.choose_word(p_turn_id uuid, p_index int) returns void
language plpgsql security definer set search_path = '' as $$
declare
  tr public.turns;
  me public.players;
begin
  select * into tr from public.turns where id = p_turn_id;
  if not found then perform private.err('TURN_NOT_FOUND'); end if;
  me := private.me(tr.room_id);
  if tr.drawer_player_id is distinct from me.id then perform private.err('NOT_DRAWER'); end if;
  if tr.phase <> 'choosing' or private.now() > tr.phase_deadline then perform private.err('WRONG_PHASE'); end if;
  if p_index is null or p_index < 0 or p_index > 2 then perform private.err('INVALID_INDEX'); end if;
  perform private.begin_drawing(p_turn_id, p_index);
end $$;

create or replace function public.add_room_word(p_room_id uuid, p_word text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me public.players := private.me(p_room_id);
  w text := private.normalize_word(p_word);
begin
  if w is null
     or char_length(w) < (private.cfg() ->> 'min_word_length')::int
     or char_length(w) > (private.cfg() ->> 'max_word_length')::int then
    perform private.err('INVALID_WORD');
  end if;
  if exists (select 1 from private.room_words where room_id = p_room_id and word = w) then
    perform private.err('DUPLICATE_WORD');
  end if;
  insert into private.room_words(room_id, word, added_by, created_at) values (p_room_id, w, me.id, private.now());
  perform private.bump(p_room_id);
  return jsonb_build_object('word', w);
end $$;

create or replace function public.remove_room_word(p_room_id uuid, p_word text) returns void
language plpgsql security definer set search_path = '' as $$
declare me public.players := private.me(p_room_id);
begin
  delete from private.room_words
   where room_id = p_room_id and word = private.normalize_word(p_word) and added_by = me.id;
  if found then perform private.bump(p_room_id); end if;
end $$;

-- ---------------------------------------------------------------------------
-- Durum parçaları
-- ---------------------------------------------------------------------------

create or replace function private.state_turn(p_room public.rooms, p_me public.players) returns jsonb
language sql stable set search_path = '' as $$
  select jsonb_build_object(
           'id', t.id, 'turn_no', t.turn_no, 'phase', t.phase,
           'drawer_player_id', t.drawer_player_id, 'watcher_player_id', t.watcher_player_id,
           'word_length', t.word_length, 'revealed', t.revealed,
           'phase_deadline', t.phase_deadline, 'drawing_started_at', t.drawing_started_at,
           'drawing_deadline', t.drawing_deadline, 'ended_reason', t.ended_reason,
           'word', case when t.phase in ('reveal', 'done') then s.word end)
    from public.turns t join private.turn_secrets s on s.turn_id = t.id
   where t.id = p_room.current_turn_id
$$;

create or replace function private.state_me(p_room public.rooms, p_me public.players) returns jsonb
language sql stable set search_path = '' as $$
  select jsonb_build_object(
    'player_id', p_me.id,
    'is_drawer', coalesce(t.drawer_player_id = p_me.id, false),
    'is_watcher', coalesce(t.watcher_player_id = p_me.id, false),
    'guesses', '[]'::jsonb,
    'attempts_left', null,
    'options', case when t.drawer_player_id = p_me.id and t.phase = 'choosing' then
                 (select jsonb_agg(jsonb_build_object('word', o ->> 'word', 'difficulty', (o ->> 'difficulty')::int) order by ord)
                    from jsonb_array_elements(s.options) with ordinality x(o, ord)) end,
    'word', case when t.drawer_player_id = p_me.id and t.phase in ('drawing', 'reveal') then s.word end,
    'my_words', coalesce((select jsonb_agg(word order by word) from private.room_words
                           where room_id = p_room.id and added_by = p_me.id), '[]'::jsonb),
    'room_word_count', (select count(*) from private.room_words where room_id = p_room.id))
  from (select 1) one
  left join public.turns t on t.id = p_room.current_turn_id
  left join private.turn_secrets s on s.turn_id = t.id
$$;

revoke all on function public.start_game(uuid), public.choose_word(uuid, int),
  public.add_room_word(uuid, text), public.remove_room_word(uuid, text) from public, anon;
grant execute on function public.start_game(uuid), public.choose_word(uuid, int),
  public.add_room_word(uuid, text), public.remove_room_word(uuid, text) to authenticated;
revoke all on all functions in schema private from public, anon, authenticated;
grant execute on function private.can_use_topic(text) to authenticated;
