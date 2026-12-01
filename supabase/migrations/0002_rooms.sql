-- Çizle: oda ve oyuncu fonksiyonları, oda durumu, Realtime yetkisi.

-- ---------------------------------------------------------------------------
-- İç yardımcılar
-- ---------------------------------------------------------------------------

create or replace function private.err(p_code text) returns void
language plpgsql set search_path = '' as $$
begin
  raise exception '%', p_code using errcode = 'P0001';
end $$;

create or replace function private.uid() returns uuid
language plpgsql stable set search_path = '' as $$
declare u uuid := auth.uid();
begin
  if u is null then perform private.err('NOT_AUTHENTICATED'); end if;
  return u;
end $$;

create or replace function private.is_active(p_last_seen timestamptz, p_left timestamptz) returns boolean
language sql stable set search_path = '' as $$
  select p_left is null
     and p_last_seen > private.now() - make_interval(secs => (private.cfg() ->> 'active_window_seconds')::int)
$$;

-- Çağıranın bu odadaki oyuncu kaydı; yoksa NOT_IN_ROOM.
create or replace function private.me(p_room_id uuid) returns public.players
language plpgsql stable set search_path = '' as $$
declare p public.players;
begin
  select * into p from public.players where room_id = p_room_id and user_id = private.uid();
  if not found then perform private.err('NOT_IN_ROOM'); end if;
  return p;
end $$;

create or replace function private.require_owner(p_room_id uuid) returns public.players
language plpgsql stable set search_path = '' as $$
declare p public.players;
begin
  p := private.me(p_room_id);
  if not exists (select 1 from public.rooms where id = p_room_id and owner_player_id = p.id) then
    perform private.err('NOT_OWNER');
  end if;
  return p;
end $$;

create or replace function private.notify(p_room_id uuid, p_event text, p_payload jsonb) returns void
language sql set search_path = '' as $$
  select realtime.send(p_payload, p_event, 'room:' || p_room_id::text, true)
$$;

create or replace function private.bump(p_room_id uuid) returns bigint
language plpgsql set search_path = '' as $$
declare v bigint;
begin
  update public.rooms set version = version + 1, last_activity_at = private.now()
   where id = p_room_id returning version into v;
  perform private.notify(p_room_id, 'state_changed', jsonb_build_object('version', v));
  return v;
end $$;

create or replace function private.clean_nickname(p text) returns text
language plpgsql immutable set search_path = '' as $$
declare s text := regexp_replace(normalize(coalesce(p, ''), NFC), '^\s+|\s+$', '', 'g');
begin
  if char_length(s) < 1 or char_length(s) > (private.cfg() ->> 'nickname_max')::int then
    perform private.err('INVALID_NICKNAME');
  end if;
  return s;
end $$;

create or replace function private.check_color(p text) returns text
language plpgsql immutable set search_path = '' as $$
begin
  if p is null or p !~ '^#[0-9a-fA-F]{6}$' then perform private.err('INVALID_COLOR'); end if;
  return lower(p);
end $$;

create or replace function private.new_room_code() returns text
language plpgsql volatile set search_path = '' as $$
declare
  alphabet constant text := 'ABCDEFGHJKLMNPRSTUVYZ23456789';
  c text;
begin
  loop
    c := '';
    for i in 1..5 loop
      c := c || substr(alphabet, 1 + floor(random() * length(alphabet))::int, 1);
    end loop;
    exit when not exists (select 1 from public.rooms where code = c);
  end loop;
  return c;
end $$;

-- Etkin oyuncular arasında en eski katılan (sahiplik devri için).
create or replace function private.oldest_active(p_room_id uuid, p_except uuid) returns uuid
language sql stable set search_path = '' as $$
  select id from public.players
   where room_id = p_room_id and id is distinct from p_except and private.is_active(last_seen_at, left_at)
   order by joined_at, seat limit 1
$$;

-- ---------------------------------------------------------------------------
-- Durum parçaları (sonraki göçler genişletir)
-- ---------------------------------------------------------------------------

create or replace function private.state_players(p_room public.rooms, p_me public.players) returns jsonb
language sql stable set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', p.id, 'nickname', p.nickname, 'color', p.color, 'score', p.score, 'seat', p.seat,
           'active', private.is_active(p.last_seen_at, p.left_at), 'is_me', p.id = p_me.id)
         order by p.seat), '[]'::jsonb)
    from public.players p where p.room_id = p_room.id
$$;

create or replace function private.state_turn(p_room public.rooms, p_me public.players) returns jsonb
language sql stable set search_path = '' as $$ select null::jsonb $$;

create or replace function private.state_patterns(p_room public.rooms) returns jsonb
language sql stable set search_path = '' as $$ select '{}'::jsonb $$;

create or replace function private.state_me(p_room public.rooms, p_me public.players) returns jsonb
language sql stable set search_path = '' as $$
  select jsonb_build_object('player_id', p_me.id, 'is_drawer', false, 'is_watcher', false,
                            'guesses', '[]'::jsonb, 'attempts_left', null,
                            'my_words', '[]'::jsonb, 'room_word_count', 0)
$$;

create or replace function private.state_leaderboard(p_room public.rooms) returns jsonb
language sql stable set search_path = '' as $$ select null::jsonb $$;

-- ---------------------------------------------------------------------------
-- Herkese açık fonksiyonlar (RPC)
-- ---------------------------------------------------------------------------

create or replace function public.server_now() returns timestamptz
language sql security definer set search_path = '' as $$ select private.now() $$;

create or replace function public.create_room(p_nickname text, p_color text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  u uuid := private.uid();
  nick text := private.clean_nickname(p_nickname);
  col text := private.check_color(p_color);
  r public.rooms;
  pid uuid;
  t timestamptz := private.now();
begin
  insert into public.rooms(code, created_at, last_activity_at)
  values (private.new_room_code(), t, t) returning * into r;
  insert into public.players(room_id, user_id, nickname, color, seat, joined_at, last_seen_at)
  values (r.id, u, nick, col, 1, t, t) returning id into pid;
  update public.rooms set owner_player_id = pid where id = r.id;
  perform private.bump(r.id);
  return jsonb_build_object('room_id', r.id, 'room_code', r.code, 'player_id', pid);
end $$;

create or replace function public.join_room(p_code text, p_nickname text, p_color text, p_reclaim boolean default false)
returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  u uuid := private.uid();
  r public.rooms;
  existing public.players;
  match public.players;
  nick text;
  col text;
  t timestamptz := private.now();
  pid uuid;
begin
  select * into r from public.rooms where code = upper(btrim(coalesce(p_code, ''))) for update;
  if not found then perform private.err('ROOM_NOT_FOUND'); end if;

  select * into existing from public.players where room_id = r.id and user_id = u;
  if found then
    update public.players set last_seen_at = t, left_at = null where id = existing.id;
    perform private.bump(r.id);
    return jsonb_build_object('room_id', r.id, 'player_id', existing.id);
  end if;

  nick := private.clean_nickname(p_nickname);
  col := private.check_color(p_color);

  select * into match from public.players where room_id = r.id and nick_key = private.nick_key(nick);
  if found then
    if private.is_active(match.last_seen_at, match.left_at) then perform private.err('NICKNAME_TAKEN'); end if;
    if not coalesce(p_reclaim, false) then
      return jsonb_build_object('needs_reclaim', true, 'nickname', match.nickname);
    end if;
    update public.players set user_id = u, last_seen_at = t, left_at = null where id = match.id;
    perform private.bump(r.id);
    return jsonb_build_object('room_id', r.id, 'player_id', match.id);
  end if;

  if (select count(*) from public.players
       where room_id = r.id and private.is_active(last_seen_at, left_at)) >= (private.cfg() ->> 'max_players')::int then
    perform private.err('ROOM_FULL');
  end if;

  insert into public.players(room_id, user_id, nickname, color, seat, joined_at, last_seen_at)
  values (r.id, u, nick, col,
          coalesce((select max(seat) from public.players where room_id = r.id), 0) + 1, t, t)
  returning id into pid;
  if r.owner_player_id is null then update public.rooms set owner_player_id = pid where id = r.id; end if;
  perform private.bump(r.id);
  return jsonb_build_object('room_id', r.id, 'player_id', pid);
end $$;

create or replace function public.leave_room(p_room_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
  me public.players := private.me(p_room_id);
  r public.rooms;
begin
  select * into r from public.rooms where id = p_room_id for update;
  if r.owner_player_id = me.id then
    update public.rooms set owner_player_id = private.oldest_active(p_room_id, me.id) where id = p_room_id;
  end if;
  if r.status = 'lobby' then
    delete from public.players where id = me.id;
  else
    update public.players set left_at = private.now() where id = me.id;
  end if;
  perform private.bump(p_room_id);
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
  if r.status = 'lobby' then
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

create or replace function public.update_settings(p_room_id uuid, p_turn_seconds int, p_target_score int, p_categories text[])
returns void
language plpgsql security definer set search_path = '' as $$
declare
  known constant text[] := array['hayvan','yiyecek','esya','meslek','doga','ulasim','spor','mekan','giyim','vucut','muzik','teknoloji'];
begin
  perform private.require_owner(p_room_id);
  if (select status from public.rooms where id = p_room_id) <> 'lobby' then perform private.err('WRONG_STATUS'); end if;
  if p_turn_seconds is null
     or not (private.cfg() -> 'turn_seconds_allowed') @> to_jsonb(p_turn_seconds)
     or p_target_score is null or p_target_score < 20 or p_target_score > 500
     or p_categories is null or cardinality(p_categories) = 0
     or not (p_categories <@ known) then
    perform private.err('INVALID_SETTINGS');
  end if;
  update public.rooms
     set turn_seconds = p_turn_seconds, target_score = p_target_score,
         categories = (select array_agg(distinct c order by c) from unnest(p_categories) c)
   where id = p_room_id;
  perform private.bump(p_room_id);
end $$;

create or replace function public.transfer_owner(p_room_id uuid, p_player_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_owner(p_room_id);
  if not exists (select 1 from public.players where id = p_player_id and room_id = p_room_id) then
    perform private.err('PLAYER_NOT_FOUND');
  end if;
  update public.rooms set owner_player_id = p_player_id where id = p_room_id;
  perform private.bump(p_room_id);
end $$;

create or replace function public.kick_player(p_room_id uuid, p_player_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
  me public.players := private.require_owner(p_room_id);
  target public.players;
begin
  select * into target from public.players where id = p_player_id and room_id = p_room_id;
  if not found or target.id = me.id then perform private.err('PLAYER_NOT_FOUND'); end if;
  if private.is_active(target.last_seen_at, target.left_at) then perform private.err('PLAYER_ACTIVE'); end if;
  delete from public.players where id = target.id;
  perform private.bump(p_room_id);
end $$;

create or replace function public.get_room_state(p_room_id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me public.players := private.me(p_room_id);
  r public.rooms;
begin
  select * into r from public.rooms where id = p_room_id;
  return jsonb_build_object(
    'version', r.version,
    'server_now', private.now(),
    'room', jsonb_build_object('id', r.id, 'code', r.code, 'status', r.status, 'owner_player_id', r.owner_player_id,
                               'turn_seconds', r.turn_seconds, 'target_score', r.target_score, 'categories', to_jsonb(r.categories)),
    'players', private.state_players(r, me),
    'turn', private.state_turn(r, me),
    'patterns', private.state_patterns(r),
    'me', private.state_me(r, me),
    'leaderboard', private.state_leaderboard(r)
  );
end $$;

-- ---------------------------------------------------------------------------
-- Realtime: yalnızca oda üyeleri kendi odasının kanalını dinleyip yayın yapabilir.
-- ---------------------------------------------------------------------------

create or replace function private.can_use_topic(p_topic text) returns boolean
language plpgsql stable security definer set search_path = '' as $$
declare rid uuid;
begin
  if p_topic is null or p_topic !~ '^room:[0-9a-f-]{36}$' then return false; end if;
  rid := substr(p_topic, 6)::uuid;
  return exists (select 1 from public.players where room_id = rid and user_id = auth.uid());
end $$;

grant usage on schema private to authenticated;
revoke all on function private.can_use_topic(text) from public;
grant execute on function private.can_use_topic(text) to authenticated;

drop policy if exists "cizle_room_members_receive" on realtime.messages;
create policy "cizle_room_members_receive" on realtime.messages
  for select to authenticated using (private.can_use_topic(realtime.topic()));
drop policy if exists "cizle_room_members_send" on realtime.messages;
create policy "cizle_room_members_send" on realtime.messages
  for insert to authenticated with check (private.can_use_topic(realtime.topic()));

-- ---------------------------------------------------------------------------
-- Yetkiler
-- ---------------------------------------------------------------------------
revoke all on function public.server_now(), public.create_room(text, text), public.join_room(text, text, text, boolean),
  public.leave_room(uuid), public.heartbeat(uuid), public.update_settings(uuid, int, int, text[]),
  public.transfer_owner(uuid, uuid), public.kick_player(uuid, uuid), public.get_room_state(uuid) from public, anon;
grant execute on function public.create_room(text, text), public.join_room(text, text, text, boolean),
  public.leave_room(uuid), public.heartbeat(uuid), public.update_settings(uuid, int, int, text[]),
  public.transfer_owner(uuid, uuid), public.kick_player(uuid, uuid), public.get_room_state(uuid) to authenticated;
grant execute on function public.server_now() to anon, authenticated;
revoke all on all functions in schema private from public, anon, authenticated;
grant execute on function private.can_use_topic(text) to authenticated;
