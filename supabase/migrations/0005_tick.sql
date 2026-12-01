-- Çizle: aşama ilerletme (tick), ipuçları, raunt sonu, tekrar oyna, temizlik.

-- Sıradaki çizen: oturma sırasına göre bir sonraki etkin oyuncu, sona gelince başa döner.
create or replace function private.next_drawer(p_room_id uuid, p_prev_drawer uuid) returns uuid
language sql stable set search_path = '' as $$
  with prev as (select seat from public.players where id = p_prev_drawer),
       act as (select id, seat from private.active_players(p_room_id))
  select coalesce(
    (select id from act where seat > coalesce((select seat from prev), 0) order by seat limit 1),
    (select id from act order by seat limit 1))
$$;

-- Tur bittikten sonra: hedefe ulaşıldıysa ya da oyuncu kalmadıysa raunt biter, yoksa sıradaki tur.
create or replace function private.after_turn(p_room public.rooms, p_prev_drawer uuid) returns void
language plpgsql set search_path = '' as $$
begin
  if exists (select 1 from public.players where room_id = p_room.id and score >= p_room.target_score)
     or (select count(*) from private.active_players(p_room.id)) < (private.cfg() ->> 'min_players')::int then
    update public.rooms set status = 'finished' where id = p_room.id;
    perform private.bump(p_room.id);
  else
    perform private.start_turn(p_room.id, private.next_drawer(p_room.id, p_prev_drawer));
  end if;
end $$;

-- Odanın geçerli turunu, zamanı gelmiş her geçişle ilerletir. İdempotenttir:
-- oda satırı kilitlenir; zamanı gelmemiş hiçbir şey değişmez.
-- p_slack: cron için bitiş zamanlarına eklenen pay (istemcilerle yarışmamak için).
create or replace function private.tick_room(p_room_id uuid, p_slack interval default interval '0') returns boolean
language plpgsql set search_path = '' as $$
declare
  r public.rooms;
  tr public.turns;
  sec private.turn_secrets;
  drawer public.players;
  t timestamptz := private.now();
  grace interval := make_interval(secs => (private.cfg() ->> 'drawer_grace_seconds')::int);
  drawer_gone boolean;
  frac numeric;
  n_rev int;
  want int;
  pos int;
  rev jsonb;
  idx int;
  changed boolean := false;
begin
  select * into r from public.rooms where id = p_room_id for update;
  if not found or r.status <> 'playing' or r.current_turn_id is null then return false; end if;
  select * into tr from public.turns where id = r.current_turn_id for update;
  select * into sec from private.turn_secrets where turn_id = tr.id;
  select * into drawer from public.players where id = tr.drawer_player_id;
  drawer_gone := drawer.id is null or drawer.left_at is not null or drawer.last_seen_at <= t - grace;

  if tr.phase = 'choosing' then
    if drawer_gone then
      update public.turns set phase = 'done', ended_reason = 'drawer_left' where id = tr.id;
      perform private.after_turn(r, tr.drawer_player_id);
      return true;
    elsif t >= tr.phase_deadline + p_slack then
      select (ord - 1)::int into idx from jsonb_array_elements(sec.options) with ordinality x(o, ord)
       where (o ->> 'difficulty')::int = 1 order by ord limit 1;
      perform private.begin_drawing(tr.id, coalesce(idx, 0));
      return true;
    end if;
    return false;
  end if;

  if tr.phase = 'drawing' then
    frac := extract(epoch from (t - tr.drawing_started_at))
          / nullif(extract(epoch from (tr.drawing_deadline - tr.drawing_started_at)), 0);
    n_rev := jsonb_array_length(tr.revealed);
    want := 0;
    if frac >= (private.cfg() -> 'hint_fractions' ->> 0)::numeric then want := 1; end if;
    if frac >= (private.cfg() -> 'hint_fractions' ->> 1)::numeric
       and tr.word_length >= (private.cfg() ->> 'second_hint_min_length')::int then want := 2; end if;
    if want > n_rev then
      rev := tr.revealed;
      for k in n_rev + 1 .. want loop
        pos := sec.hint_positions[k];
        rev := rev || jsonb_build_array(jsonb_build_object('i', pos - 1, 'ch', substr(sec.word, pos, 1)));
      end loop;
      update public.turns set revealed = rev where id = tr.id;
      changed := true;
    end if;

    if drawer_gone then
      perform private.end_drawing(tr.id, 'drawer_left');
      changed := true;
    elsif t >= tr.drawing_deadline + p_slack then
      perform private.end_drawing(tr.id, 'timeout');
      changed := true;
    elsif private.all_guessers_done(tr) then
      perform private.end_drawing(tr.id, 'all_done');
      changed := true;
    end if;
    if changed then perform private.bump(r.id); end if;
    return changed;
  end if;

  if tr.phase = 'reveal' and t >= tr.phase_deadline + p_slack then
    update public.turns set phase = 'done' where id = tr.id;
    perform private.after_turn(r, tr.drawer_player_id);
    return true;
  end if;
  return false;
end $$;

create or replace function public.tick(p_room_id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  perform private.me(p_room_id);
  perform private.tick_room(p_room_id);
  return jsonb_build_object('version', (select version from public.rooms where id = p_room_id));
end $$;

create or replace function public.play_again(p_room_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_owner(p_room_id);
  if (select status from public.rooms where id = p_room_id for update) <> 'finished' then
    perform private.err('WRONG_STATUS');
  end if;
  update public.players set score = 0 where room_id = p_room_id;
  update public.rooms set status = 'lobby', current_turn_id = null where id = p_room_id;
  perform private.bump(p_room_id);
end $$;

-- Cron güvenlik ağı: bitiş zamanı en az 3 sn geçmiş ya da ipucu/kopma kontrolü gereken odalar.
create or replace function private.tick_due_rooms() returns int
language plpgsql set search_path = '' as $$
declare
  rid uuid;
  n int := 0;
  t timestamptz := private.now();
  slack interval := interval '3 seconds';
begin
  for rid in
    select r.id from public.rooms r
      join public.turns tr on tr.id = r.current_turn_id
      left join public.players d on d.id = tr.drawer_player_id
     where r.status = 'playing'
       and (tr.phase_deadline <= t - slack
            or (tr.phase in ('choosing', 'drawing')
                and (d.id is null or d.left_at is not null
                     or d.last_seen_at <= t - make_interval(secs => (private.cfg() ->> 'drawer_grace_seconds')::int) - slack))
            or (tr.phase = 'drawing'
                and jsonb_array_length(tr.revealed) = 0
                and t >= tr.drawing_started_at + (tr.drawing_deadline - tr.drawing_started_at)
                         * (private.cfg() -> 'hint_fractions' ->> 0)::numeric + slack))
  loop
    perform private.tick_room(rid, slack);
    n := n + 1;
  end loop;
  return n;
end $$;

create or replace function private.cleanup() returns void
language plpgsql set search_path = '' as $$
declare t timestamptz := private.now();
begin
  delete from public.rooms
   where last_activity_at < t - make_interval(days => (private.cfg() ->> 'room_expiry_days')::int);
  delete from public.players p using public.rooms r
   where r.id = p.room_id and r.status <> 'playing'
     and p.last_seen_at < t - make_interval(days => (private.cfg() ->> 'player_purge_days')::int);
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
           'drawer_points', t.drawer_points,
           'word', case when t.phase in ('reveal', 'done') then s.word end,
           'results', case when t.phase in ('reveal', 'done') then
             coalesce((select jsonb_agg(jsonb_build_object('player_id', x.player_id, 'solved', x.solved,
                                                           'attempts', x.attempts, 'points', x.points))
                         from (select g.player_id, bool_or(g.solved) solved, count(*) attempts, sum(g.points) points
                                 from public.guesses g where g.turn_id = t.id group by g.player_id) x), '[]'::jsonb) end)
    from public.turns t join private.turn_secrets s on s.turn_id = t.id
   where t.id = p_room.current_turn_id
$$;

create or replace function private.state_leaderboard(p_room public.rooms) returns jsonb
language sql stable set search_path = '' as $$
  select case when p_room.status = 'finished' then
    (select coalesce(jsonb_agg(jsonb_build_object('player_id', id, 'nickname', nickname, 'color', color,
                                                  'score', score, 'rank', rnk) order by score desc, seat), '[]'::jsonb)
       from (select id, nickname, color, score, seat, rank() over (order by score desc) rnk
               from public.players where room_id = p_room.id) x)
  end
$$;

revoke all on function public.tick(uuid), public.play_again(uuid) from public, anon;
grant execute on function public.tick(uuid), public.play_again(uuid) to authenticated;
revoke all on all functions in schema private from public, anon, authenticated;
grant execute on function private.can_use_topic(text) to authenticated;
