-- Çizle: tahmin gönderme ve puanlama.

-- Bir tahmin bu odada geçerli bir kelime mi? (sözlük, çizim havuzu, odanın özel kelimeleri)
create or replace function private.is_valid_word(p_room_id uuid, p_word text) returns boolean
language sql stable set search_path = '' as $$
  select exists (select 1 from private.dictionary where word = p_word)
      or exists (select 1 from private.word_pool where word = p_word)
      or exists (select 1 from private.room_words where room_id = p_room_id and word = p_word)
$$;

-- Etkin tahmin edenlerin hepsi buldu ya da haklarını bitirdi mi?
create or replace function private.all_guessers_done(p_turn public.turns) returns boolean
language sql stable set search_path = '' as $$
  select not exists (
    select 1 from private.active_players(p_turn.room_id) p
     where p.id is distinct from p_turn.drawer_player_id
       and p.id is distinct from p_turn.watcher_player_id
       and not exists (select 1 from public.guesses g where g.turn_id = p_turn.id and g.player_id = p.id and g.solved)
       and (select count(*) from public.guesses g where g.turn_id = p_turn.id and g.player_id = p.id)
           < (private.cfg() ->> 'max_attempts')::int)
$$;

-- Çizim aşamasını bitirir (0005 genişletir).
create or replace function private.end_drawing(p_turn_id uuid, p_reason text) returns void
language plpgsql set search_path = '' as $$
begin
  update public.turns
     set phase = 'reveal', ended_reason = p_reason,
         phase_deadline = private.now() + make_interval(secs => (private.cfg() ->> 'reveal_seconds')::int)
   where id = p_turn_id and phase = 'drawing';
end $$;

create or replace function private.speed_bonus(p_turn public.turns, p_at timestamptz) returns int
language sql stable set search_path = '' as $$
  select case
    when frac < 1.0 / 3 then (private.cfg() -> 'speed_bonus' ->> 0)::int
    when frac < 2.0 / 3 then (private.cfg() -> 'speed_bonus' ->> 1)::int
    else (private.cfg() -> 'speed_bonus' ->> 2)::int end
  from (select extract(epoch from (p_at - p_turn.drawing_started_at))
             / nullif(extract(epoch from (p_turn.drawing_deadline - p_turn.drawing_started_at)), 0) as frac) x
$$;

create or replace function public.submit_guess(p_turn_id uuid, p_guess text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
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
  -- Tur satırı kilitlenir: aynı turdaki tahminler sırayla işlenir.
  select * into tr from public.turns where id = p_turn_id for update;
  if not found then perform private.err('TURN_NOT_FOUND'); end if;
  me := private.me(tr.room_id);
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

-- ---------------------------------------------------------------------------
-- Durum parçaları: desenler herkese, tahmin metni yalnızca sahibine.
-- ---------------------------------------------------------------------------

create or replace function private.state_patterns(p_room public.rooms) returns jsonb
language sql stable set search_path = '' as $$
  select coalesce(jsonb_object_agg(player_id, pats), '{}'::jsonb)
    from (select player_id::text, jsonb_agg(pattern order by attempt) pats
            from public.guesses where turn_id = p_room.current_turn_id group by player_id) x
$$;

create or replace function private.state_me(p_room public.rooms, p_me public.players) returns jsonb
language sql stable set search_path = '' as $$
  select jsonb_build_object(
    'player_id', p_me.id,
    'is_drawer', coalesce(t.drawer_player_id = p_me.id, false),
    'is_watcher', coalesce(t.watcher_player_id = p_me.id, false),
    'guesses', coalesce((select jsonb_agg(jsonb_build_object('guess', g.guess, 'pattern', g.pattern) order by g.attempt)
                           from public.guesses g where g.turn_id = t.id and g.player_id = p_me.id), '[]'::jsonb),
    'solved', exists (select 1 from public.guesses g where g.turn_id = t.id and g.player_id = p_me.id and g.solved),
    'attempts_left', case when t.id is null or t.drawer_player_id = p_me.id or t.watcher_player_id = p_me.id then null
                          else (private.cfg() ->> 'max_attempts')::int
                               - (select count(*) from public.guesses g where g.turn_id = t.id and g.player_id = p_me.id) end,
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

revoke all on function public.submit_guess(uuid, text) from public, anon;
grant execute on function public.submit_guess(uuid, text) to authenticated;
revoke all on all functions in schema private from public, anon, authenticated;
grant execute on function private.can_use_topic(text) to authenticated;
