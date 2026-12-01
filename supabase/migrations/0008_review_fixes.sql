-- Çizle: son inceleme düzeltmeleri.
-- 1) Kilit sırası her yerde aynı: önce oda, sonra tur (submit_guess / choose_word ile tick kilitlenmesin).
-- 2) choose_word kilit altında aşamayı yeniden kontrol eder (çift dokunuş tek seçim).
-- 3) Özel kelime: sahibi tek tahmin eden olacaksa sunulmaz; kolay seçeneğin yerine hiç geçmez.
-- 4) Raunt sonunda da oda sahipliği devredilir (sahip ayrılınca oda kilitli kalmasın).
-- 5) Cron: ikinci ipucu da kapsanır; bir odadaki hata diğerlerini durdurmaz.

create or replace function private.lock_room_of_turn(p_turn_id uuid) returns uuid
language plpgsql set search_path = '' as $$
declare rid uuid;
begin
  select room_id into rid from public.turns where id = p_turn_id;
  if rid is null then perform private.err('TURN_NOT_FOUND'); end if;
  perform 1 from public.rooms where id = rid for update;
  return rid;
end $$;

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
    -- Sahibi çizen değilse, çizen ve sahip dışında en az bir etkin oyuncu olmalı;
    -- yoksa kimsenin tahmin edemediği bir tur çıkar.
    select rw.word, rw.added_by into cw from private.room_words rw
     where rw.room_id = p_room_id and rw.word <> all(chosen)
       and (rw.added_by is not distinct from p_drawer_id
            or exists (select 1 from private.active_players(p_room_id) ap
                        where ap.id is distinct from p_drawer_id and ap.id <> rw.added_by))
     order by (rw.word = any(recent)), random() limit 1;
    if found then
      slot := 1 + floor(random() * 2)::int;  -- kolay seçenek (0) yerinde kalır
      opts := jsonb_set(opts, array[slot::text],
                        jsonb_build_object('word', cw.word, 'difficulty', 2, 'custom_owner', cw.added_by));
    end if;
  end if;
  return opts;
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
  if tr.phase <> 'choosing' then perform private.err('WRONG_PHASE'); end if;
  select * into sec from private.turn_secrets where turn_id = p_turn_id;
  opt := sec.options -> p_index;
  w := opt ->> 'word';
  if w is null then perform private.err('INVALID_INDEX'); end if;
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

create or replace function public.choose_word(p_turn_id uuid, p_index int) returns void
language plpgsql security definer set search_path = '' as $$
declare
  rid uuid := private.lock_room_of_turn(p_turn_id);
  tr public.turns;
  me public.players := private.me(rid);
begin
  select * into tr from public.turns where id = p_turn_id for update;
  if tr.drawer_player_id is distinct from me.id then perform private.err('NOT_DRAWER'); end if;
  if tr.phase <> 'choosing' or private.now() > tr.phase_deadline then perform private.err('WRONG_PHASE'); end if;
  if p_index is null or p_index < 0 or p_index > 2 then perform private.err('INVALID_INDEX'); end if;
  perform private.begin_drawing(p_turn_id, p_index);
end $$;

create or replace function public.submit_guess(p_turn_id uuid, p_guess text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  rid uuid := private.lock_room_of_turn(p_turn_id);
  tr public.turns;
  me public.players;
  secret text;
  g text;
  used int;
  max_att int := (private.cfg() ->> 'max_attempts')::int;
  pat text;
  is_solved boolean;
  pts int := 0;
  drawer_add int;
  t timestamptz := private.now();
begin
  -- Kilit sırası: oda (yukarıda), sonra tur.
  select * into tr from public.turns where id = p_turn_id for update;
  me := private.me(rid);
  if tr.phase <> 'drawing' or t >= tr.drawing_deadline then perform private.err('WRONG_PHASE'); end if;
  if me.id = tr.drawer_player_id or me.id = tr.watcher_player_id then perform private.err('NOT_GUESSER'); end if;
  if exists (select 1 from public.guesses where turn_id = tr.id and player_id = me.id and solved) then
    perform private.err('ALREADY_SOLVED');
  end if;
  select count(*) into used from public.guesses where turn_id = tr.id and player_id = me.id;
  if used >= max_att then perform private.err('NO_ATTEMPTS'); end if;

  g := private.normalize_word(p_guess);
  if g is null then return jsonb_build_object('status', 'invalid', 'reason', 'BAD_CHARS'); end if;
  if char_length(g) <> tr.word_length then return jsonb_build_object('status', 'invalid', 'reason', 'LENGTH'); end if;
  if exists (select 1 from public.guesses where turn_id = tr.id and player_id = me.id and guess = g) then
    return jsonb_build_object('status', 'invalid', 'reason', 'REPEAT');
  end if;
  if not private.is_valid_word(tr.room_id, g) then
    return jsonb_build_object('status', 'invalid', 'reason', 'NOT_A_WORD');
  end if;

  select word into secret from private.turn_secrets where turn_id = tr.id;
  pat := private.evaluate_guess(secret, g);
  is_solved := pat = repeat('G', tr.word_length);

  if is_solved then
    pts := (private.cfg() -> 'attempt_points' ->> used)::int + private.speed_bonus(tr, t);
    update public.players set score = score + pts where id = me.id;
    drawer_add := least((private.cfg() ->> 'drawer_per_solver')::int,
                        (private.cfg() ->> 'drawer_cap')::int - tr.drawer_points);
    if drawer_add > 0 and tr.drawer_player_id is not null then
      update public.players set score = score + drawer_add where id = tr.drawer_player_id;
    else
      drawer_add := 0;
    end if;
    if tr.watcher_player_id is not null then
      update public.players set score = score + (private.cfg() ->> 'watcher_per_solver')::int
       where id = tr.watcher_player_id;
    end if;
    update public.turns set solved_count = solved_count + 1, drawer_points = drawer_points + drawer_add
     where id = tr.id;
  end if;

  insert into public.guesses(turn_id, player_id, attempt, guess, pattern, solved, points, created_at)
  values (tr.id, me.id, used + 1, g, pat, is_solved, pts, t);

  perform private.notify(tr.room_id, 'guess_pattern',
                         jsonb_build_object('player_id', me.id, 'attempt', used + 1, 'pattern', pat));
  if is_solved then
    perform private.notify(tr.room_id, 'player_solved', jsonb_build_object('player_id', me.id, 'points', pts));
  end if;

  select * into tr from public.turns where id = tr.id;
  if private.all_guessers_done(tr) then perform private.end_drawing(tr.id, 'all_done'); end if;
  perform private.bump(tr.room_id);

  return jsonb_build_object('status', 'ok', 'attempt', used + 1, 'pattern', pat, 'solved', is_solved,
                            'points', pts, 'attempts_left', max_att - used - 1);
end $$;

create or replace function public.heartbeat(p_room_id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me public.players := private.me(p_room_id);
  r public.rooms;
  owner public.players;
  t timestamptz := private.now();
  next_owner uuid;
begin
  update public.players set last_seen_at = t where id = me.id;
  update public.rooms set last_activity_at = t where id = p_room_id returning * into r;
  -- Oyun sürerken sahiplik devredilmez; lobide ve raunt sonunda devredilir.
  if r.status in ('lobby', 'finished') then
    select * into owner from public.players where id = r.owner_player_id;
    if owner.id is null
       or owner.left_at is not null
       or owner.last_seen_at < t - make_interval(secs => (private.cfg() ->> 'owner_handover_seconds')::int) then
      next_owner := private.oldest_active(p_room_id, owner.id);
      if next_owner is not null and next_owner is distinct from owner.id then
        update public.rooms set owner_player_id = next_owner where id = p_room_id;
        perform private.bump(p_room_id);
      end if;
    end if;
  end if;
  return jsonb_build_object('server_now', t);
end $$;

create or replace function private.tick_due_rooms() returns int
language plpgsql set search_path = '' as $$
declare
  rid uuid;
  n int := 0;
  t timestamptz := private.now();
  slack interval := interval '3 seconds';
  grace interval := make_interval(secs => (private.cfg() ->> 'drawer_grace_seconds')::int);
  h1 numeric := (private.cfg() -> 'hint_fractions' ->> 0)::numeric;
  h2 numeric := (private.cfg() -> 'hint_fractions' ->> 1)::numeric;
  min_len int := (private.cfg() ->> 'second_hint_min_length')::int;
begin
  for rid in
    select r.id from public.rooms r
      join public.turns tr on tr.id = r.current_turn_id
      left join public.players d on d.id = tr.drawer_player_id
     where r.status = 'playing'
       and (tr.phase_deadline <= t - slack
            or (tr.phase in ('choosing', 'drawing')
                and (d.id is null or d.left_at is not null or d.last_seen_at <= t - grace - slack))
            or (tr.phase = 'drawing'
                and jsonb_array_length(tr.revealed) = 0
                and t >= tr.drawing_started_at + (tr.drawing_deadline - tr.drawing_started_at) * h1 + slack)
            or (tr.phase = 'drawing'
                and tr.word_length >= min_len
                and jsonb_array_length(tr.revealed) < 2
                and t >= tr.drawing_started_at + (tr.drawing_deadline - tr.drawing_started_at) * h2 + slack))
  loop
    begin
      perform private.tick_room(rid, slack);
      n := n + 1;
    exception when others then
      raise warning 'cizle tick_room % başarısız: %', rid, sqlerrm;
    end;
  end loop;
  return n;
end $$;

revoke all on all functions in schema private from public, anon, authenticated;
grant execute on function private.can_use_topic(text) to authenticated;
