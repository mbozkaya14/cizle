-- Çizle: çemberler, üyelik, davet, katılma ve kurtarma istekleri.
-- Kilit sırası: işlemi yapan profil (acting_profile) → çember → cihaz.

-- ---------------------------------------------------------------------------
-- Tablolar
-- ---------------------------------------------------------------------------

create table public.circles (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  emoji text,
  owner_profile_id uuid references public.profiles(id) on delete set null,
  invite_token text unique,
  invite_expires_at timestamptz,
  created_at timestamptz not null default now(),
  last_activity_at timestamptz not null default now(),
  version bigint not null default 0
);

create table public.circle_members (
  circle_id uuid not null references public.circles(id) on delete cascade,
  profile_id uuid not null references public.profiles(id) on delete cascade,
  joined_at timestamptz not null default now(),
  left_at timestamptz,
  primary key (circle_id, profile_id)
);
create index circle_members_profile_idx on public.circle_members(profile_id);

create table public.circle_requests (
  id uuid primary key default gen_random_uuid(),
  circle_id uuid not null references public.circles(id) on delete cascade,
  kind text not null check (kind in ('join', 'recovery')),
  profile_id uuid references public.profiles(id) on delete cascade,
  nickname text,
  requester_user_id uuid not null,
  matched_profile_id uuid references public.profiles(id) on delete set null,
  status text not null default 'pending' check (status in ('pending', 'approved', 'rejected')),
  created_at timestamptz not null default now(),
  decided_at timestamptz
);
create index circle_requests_circle_idx on public.circle_requests(circle_id, status);

alter table public.circles enable row level security;
alter table public.circle_members enable row level security;
alter table public.circle_requests enable row level security;
revoke all on public.circles, public.circle_members, public.circle_requests from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- İç yardımcılar
-- ---------------------------------------------------------------------------

create or replace function private.clean_circle_name(p text) returns text
language plpgsql immutable set search_path = '' as $$
declare s text := regexp_replace(normalize(coalesce(p, ''), NFC), '^\s+|\s+$', '', 'g');
begin
  if char_length(s) < 1 or char_length(s) > (private.cfg() ->> 'circle_name_max')::int then
    perform private.err('INVALID_NAME');
  end if;
  return s;
end $$;

-- İsteğe bağlı tek emoji. Harf, rakam ve boşluk kabul edilmez: bu alanla yazı gönderilemesin.
-- 10 kod noktası, ten renkli aile emojileri gibi birleşik emojilere yeter.
create or replace function private.clean_emoji(p text) returns text
language plpgsql immutable set search_path = '' as $$
declare s text := nullif(btrim(p), '');
begin
  if s !~ '^[^\u0001-\u007F[:alnum:][:space:]]{1,10}$' then perform private.err('INVALID_EMOJI'); end if;
  return s;
end $$;

create or replace function private.is_member(p_circle_id uuid, p_profile_id uuid) returns boolean
language sql stable set search_path = '' as $$
  select exists (select 1 from public.circle_members
                  where circle_id = p_circle_id and profile_id = p_profile_id and left_at is null)
$$;

-- İstekleri onaylayabilen profiller: kurucu; kurucu owner_fallback_days boyunca görülmediyse
-- ayrıca bu süre içinde görülmüş üyelerin en eskisi.
create or replace function private.approver_ids(p_circle_id uuid) returns setof uuid
language sql stable set search_path = '' as $$
  with c as (
    select owner_profile_id as owner_id,
           private.now() - make_interval(days => (private.cfg() ->> 'owner_fallback_days')::int) as seen_after
      from public.circles where id = p_circle_id
  )
  select owner_id from c where owner_id is not null
  union all
  (select m.profile_id
     from c join public.circle_members m on m.circle_id = p_circle_id and m.left_at is null
            join public.profiles p on p.id = m.profile_id
    where m.profile_id is distinct from c.owner_id
      and p.last_seen_at > c.seen_after
      and not exists (select 1 from public.profiles o where o.id = c.owner_id and o.last_seen_at > c.seen_after)
    order by m.joined_at, m.profile_id limit 1)
$$;

create or replace function private.is_approver(p_circle_id uuid, p_profile_id uuid) returns boolean
language sql stable set search_path = '' as $$
  select p_profile_id in (select private.approver_ids(p_circle_id))
$$;

create or replace function private.circle_bump(p_circle_id uuid) returns void
language plpgsql set search_path = '' as $$
declare v bigint;
begin
  update public.circles set version = version + 1, last_activity_at = private.now()
   where id = p_circle_id returning version into v;
  perform realtime.send(jsonb_build_object('version', v), 'state_changed', 'circle:' || p_circle_id::text, true);
end $$;

-- Çemberi kilitler; p_profile_id kurucu değilse NOT_OWNER.
create or replace function private.lock_owned_circle(p_circle_id uuid, p_profile_id uuid) returns void
language plpgsql set search_path = '' as $$
begin
  perform 1 from public.circles where id = p_circle_id and owner_profile_id = p_profile_id for update;
  if not found then perform private.err('NOT_OWNER'); end if;
end $$;

-- Geçerli davetin çemberi (kilitli); yoksa INVITE_INVALID.
create or replace function private.circle_by_invite(p_token text) returns public.circles
language plpgsql set search_path = '' as $$
declare c public.circles;
begin
  select * into c from public.circles
   where invite_token = p_token and invite_expires_at > private.now() for update;
  if not found then perform private.err('INVITE_INVALID'); end if;
  return c;
end $$;

create or replace function private.new_invite(p_circle_id uuid) returns jsonb
language plpgsql set search_path = '' as $$
declare c public.circles;
begin
  update public.circles
     set invite_token = replace(gen_random_uuid()::text, '-', ''),
         invite_expires_at = private.now() + make_interval(hours => (private.cfg() ->> 'invite_hours')::int)
   where id = p_circle_id returning * into c;
  return jsonb_build_object('invite_token', c.invite_token, 'invite_expires_at', c.invite_expires_at);
end $$;

create or replace function private.check_profile_circle_limit(p_profile_id uuid) returns void
language plpgsql set search_path = '' as $$
begin
  if (select count(*) from public.circle_members where profile_id = p_profile_id and left_at is null)
     >= (private.cfg() ->> 'profile_max_circles')::int then
    perform private.err('PROFILE_CIRCLE_LIMIT');
  end if;
end $$;

-- Çağıran çemberi kilitlemiş olmalı.
-- shortcut: iki çember aynı profili aynı anda onaylarsa profil sınırı bir aşılabilir; sorun olursa profil kilidi eklenir.
create or replace function private.check_can_join(p_circle_id uuid, p_profile_id uuid) returns void
language plpgsql set search_path = '' as $$
begin
  if (select count(*) from public.circle_members where circle_id = p_circle_id and left_at is null)
     >= (private.cfg() ->> 'circle_max_members')::int then
    perform private.err('CIRCLE_FULL');
  end if;
  perform private.check_profile_circle_limit(p_profile_id);
end $$;

-- Üyeliği bitirir. Ayrılan kurucuysa sahiplik en eski üyeye geçer; kimse kalmadıysa
-- onaylayacak biri olmadığı için davet de kapanır. Çağıran çemberi kilitlemiş olmalı.
create or replace function private.end_membership(p_circle_id uuid, p_profile_id uuid) returns void
language plpgsql set search_path = '' as $$
declare next_owner uuid;
begin
  update public.circle_members set left_at = private.now()
   where circle_id = p_circle_id and profile_id = p_profile_id and left_at is null;
  select profile_id into next_owner from public.circle_members
   where circle_id = p_circle_id and left_at is null order by joined_at, profile_id limit 1;
  update public.circles set owner_profile_id = next_owner
   where id = p_circle_id and owner_profile_id = p_profile_id;
  if next_owner is null then
    update public.circles set invite_token = null, invite_expires_at = null where id = p_circle_id;
  end if;
  perform private.circle_bump(p_circle_id);
end $$;

-- ---------------------------------------------------------------------------
-- Herkese açık fonksiyonlar (RPC)
-- ---------------------------------------------------------------------------

create or replace function public.create_circle(p_profile_id uuid, p_name text, p_emoji text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  t timestamptz := private.now();
  cid uuid;
begin
  perform private.acting_profile(p_profile_id);
  perform private.check_profile_circle_limit(p_profile_id);
  insert into public.circles(name, emoji, owner_profile_id, created_at, last_activity_at)
  values (private.clean_circle_name(p_name), private.clean_emoji(p_emoji), p_profile_id, t, t) returning id into cid;
  insert into public.circle_members(circle_id, profile_id, joined_at) values (cid, p_profile_id, t);
  return jsonb_build_object('circle_id', cid) || private.new_invite(cid);
end $$;

-- Giriş yapmadan da çağrılır; üyelerle ilgili hiçbir bilgi içermez.
create or replace function public.get_circle_preview(p_token text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare c public.circles := private.circle_by_invite(p_token);
begin
  return jsonb_build_object('name', c.name, 'emoji', c.emoji);
end $$;

create or replace function public.request_join(p_token text, p_profile_id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  c public.circles;
  rid uuid;
begin
  perform private.acting_profile(p_profile_id);
  c := private.circle_by_invite(p_token);
  if private.is_member(c.id, p_profile_id) then
    return jsonb_build_object('status', 'member', 'circle_id', c.id);
  end if;
  select id into rid from public.circle_requests
   where circle_id = c.id and profile_id = p_profile_id and kind = 'join' and status = 'pending';
  if not found then
    perform private.check_can_join(c.id, p_profile_id);
    insert into public.circle_requests(circle_id, kind, profile_id, requester_user_id, created_at)
    values (c.id, 'join', p_profile_id, private.child_uid(), private.now()) returning id into rid;
    perform private.circle_bump(c.id);
  end if;
  return jsonb_build_object('request_id', rid, 'status', 'pending', 'circle_id', c.id);
end $$;

-- "Ben zaten bu çemberdeyim". Eşleşme olup olmadığı isteyene söylenmez.
create or replace function public.request_recovery(p_token text, p_nickname text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  u uuid := private.child_uid();
  nick text := private.clean_nickname(p_nickname);
  c public.circles := private.circle_by_invite(p_token);
  matches uuid[];
  matched uuid;
  rid uuid;
begin
  select array_agg(p.id) into matches
    from public.circle_members m join public.profiles p on p.id = m.profile_id
   where m.circle_id = c.id and m.left_at is null and private.nick_key(p.nickname) = private.nick_key(nick);
  -- Aynı adlı iki üye varsa kimin olduğu bilinemez; yanlış profile bağlamamak için eşleşme sayılmaz.
  if cardinality(matches) = 1 then matched := matches[1]; end if;

  update public.circle_requests set nickname = nick, matched_profile_id = matched
   where circle_id = c.id and requester_user_id = u and kind = 'recovery' and status = 'pending' returning id into rid;
  if not found then
    insert into public.circle_requests(circle_id, kind, nickname, requester_user_id, matched_profile_id, created_at)
    values (c.id, 'recovery', nick, u, matched, private.now()) returning id into rid;
  end if;
  perform private.circle_bump(c.id);
  return jsonb_build_object('request_id', rid, 'circle_id', c.id);
end $$;

create or replace function public.list_requests(p_profile_id uuid, p_circle_id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  perform private.acting_profile(p_profile_id);
  if not private.is_approver(p_circle_id, p_profile_id) then perform private.err('NOT_APPROVER'); end if;
  return (
    select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'kind', r.kind, 'nickname', coalesce(p.nickname, r.nickname),
             'matched', r.matched_profile_id is not null, 'created_at', r.created_at) order by r.created_at, r.id), '[]'::jsonb)
      from public.circle_requests r left join public.profiles p on p.id = r.profile_id
     where r.circle_id = p_circle_id and r.status = 'pending');
end $$;

create or replace function public.decide_request(p_profile_id uuid, p_request_id uuid, p_approve boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare
  r public.circle_requests;
  t timestamptz := private.now();
begin
  perform private.acting_profile(p_profile_id);
  select * into r from public.circle_requests where id = p_request_id;
  if not found then perform private.err('REQUEST_NOT_FOUND'); end if;
  perform 1 from public.circles where id = r.circle_id for update;
  if not private.is_approver(r.circle_id, p_profile_id) then perform private.err('NOT_APPROVER'); end if;
  -- Çember kilidi alındıktan sonra yeniden okunur: istek bu arada karara bağlanmış olabilir.
  select * into r from public.circle_requests where id = p_request_id and status = 'pending';
  if not found then perform private.err('REQUEST_NOT_FOUND'); end if;

  if p_approve and r.kind = 'join' then
    if not private.is_member(r.circle_id, r.profile_id) then
      perform private.check_can_join(r.circle_id, r.profile_id);
      insert into public.circle_members(circle_id, profile_id, joined_at) values (r.circle_id, r.profile_id, t)
      on conflict (circle_id, profile_id) do update set joined_at = excluded.joined_at, left_at = null;
    end if;
  elsif p_approve then
    if r.matched_profile_id is null or not private.is_member(r.circle_id, r.matched_profile_id) then
      perform private.err('NO_MATCH');
    end if;
    perform private.lock_device(r.requester_user_id);
    if not exists (select 1 from public.profile_devices
                    where profile_id = r.matched_profile_id and user_id = r.requester_user_id) then
      perform private.link_device(r.matched_profile_id, r.requester_user_id);
    end if;
  end if;

  update public.circle_requests set status = case when p_approve then 'approved' else 'rejected' end, decided_at = t
   where id = r.id;
  perform private.circle_bump(r.circle_id);
end $$;

create or replace function public.renew_invite(p_profile_id uuid, p_circle_id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  perform private.acting_profile(p_profile_id);
  perform private.lock_owned_circle(p_circle_id, p_profile_id);
  return private.new_invite(p_circle_id);
end $$;

create or replace function public.revoke_invite(p_profile_id uuid, p_circle_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform private.acting_profile(p_profile_id);
  perform private.lock_owned_circle(p_circle_id, p_profile_id);
  update public.circles set invite_token = null, invite_expires_at = null where id = p_circle_id;
end $$;

create or replace function public.transfer_circle_owner(p_profile_id uuid, p_circle_id uuid, p_new_owner_profile_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform private.acting_profile(p_profile_id);
  perform private.lock_owned_circle(p_circle_id, p_profile_id);
  if not private.is_member(p_circle_id, p_new_owner_profile_id) then perform private.err('MEMBER_NOT_FOUND'); end if;
  update public.circles set owner_profile_id = p_new_owner_profile_id where id = p_circle_id;
  perform private.circle_bump(p_circle_id);
end $$;

create or replace function public.remove_member(p_profile_id uuid, p_circle_id uuid, p_member_profile_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform private.acting_profile(p_profile_id);
  perform private.lock_owned_circle(p_circle_id, p_profile_id);
  if p_member_profile_id = p_profile_id or not private.is_member(p_circle_id, p_member_profile_id) then
    perform private.err('MEMBER_NOT_FOUND');
  end if;
  perform private.end_membership(p_circle_id, p_member_profile_id);
end $$;

create or replace function public.leave_circle(p_profile_id uuid, p_circle_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform private.acting_profile(p_profile_id);
  perform 1 from public.circles where id = p_circle_id for update;
  if not private.is_member(p_circle_id, p_profile_id) then perform private.err('NOT_IN_CIRCLE'); end if;
  perform private.end_membership(p_circle_id, p_profile_id);
end $$;

-- open_cards_to_play kartlar göçünde (0011) doldurulur.
create or replace function public.list_my_circles(p_profile_id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  perform private.acting_profile(p_profile_id);
  return (
    select coalesce(jsonb_agg(jsonb_build_object(
             'id', c.id, 'name', c.name, 'emoji', c.emoji, 'is_owner', c.owner_profile_id is not distinct from p_profile_id,
             'member_count', (select count(*) from public.circle_members x where x.circle_id = c.id and x.left_at is null),
             'pending_requests', case when private.is_approver(c.id, p_profile_id) then
               (select count(*) from public.circle_requests r where r.circle_id = c.id and r.status = 'pending') else 0 end,
             'open_cards_to_play', 0) order by m.joined_at, c.id), '[]'::jsonb)
      from public.circle_members m join public.circles c on c.id = m.circle_id
     where m.profile_id = p_profile_id and m.left_at is null);
end $$;

create or replace function public.get_circle_state(p_profile_id uuid, p_circle_id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  c public.circles;
  owner boolean;
  approver boolean;
begin
  perform private.acting_profile(p_profile_id);
  if not private.is_member(p_circle_id, p_profile_id) then perform private.err('NOT_IN_CIRCLE'); end if;
  -- Çember sayfasını açmak da "kullanım" sayılır (12 ay kullanılmayan çember silinir).
  update public.circles set last_activity_at = private.now() where id = p_circle_id returning * into c;
  owner := c.owner_profile_id is not distinct from p_profile_id;
  approver := private.is_approver(p_circle_id, p_profile_id);
  return jsonb_build_object(
    'version', c.version,
    'circle', jsonb_build_object('id', c.id, 'name', c.name, 'emoji', c.emoji, 'owner_profile_id', c.owner_profile_id,
                                 'invite_token', case when owner then c.invite_token end,
                                 'invite_expires_at', c.invite_expires_at),
    'members', (select jsonb_agg(jsonb_build_object('profile_id', p.id, 'nickname', p.nickname, 'color', p.color,
                                 'is_me', p.id = p_profile_id, 'is_owner', p.id is not distinct from c.owner_profile_id)
                                 order by m.joined_at, p.id)
                  from public.circle_members m join public.profiles p on p.id = m.profile_id
                 where m.circle_id = c.id and m.left_at is null),
    'can_approve', approver,
    'pending_request_count', case when approver then
      (select count(*) from public.circle_requests where circle_id = c.id and status = 'pending') else 0 end
  );
end $$;

-- ---------------------------------------------------------------------------
-- Realtime: çember üyeleri çember kanalını dinler ama yayın yapamaz. Yayın yalnızca
-- veritabanından gelir; istemci yayını serbest mesajlaşma kapısı olurdu.
-- ---------------------------------------------------------------------------

create or replace function private.can_use_topic(p_topic text) returns boolean
language plpgsql stable security definer set search_path = '' as $$
begin
  if p_topic ~ '^room:[0-9a-f-]{36}$' then
    return exists (select 1 from public.players where room_id = substr(p_topic, 6)::uuid and user_id = auth.uid());
  elsif p_topic ~ '^circle:[0-9a-f-]{36}$' then
    return exists (select 1 from public.circle_members m join public.profile_devices d on d.profile_id = m.profile_id
                    where m.circle_id = substr(p_topic, 8)::uuid and m.left_at is null and d.user_id = auth.uid());
  end if;
  return false;
end $$;

drop policy if exists "cizle_room_members_send" on realtime.messages;
create policy "cizle_room_members_send" on realtime.messages
  for insert to authenticated
  with check (realtime.topic() like 'room:%' and private.can_use_topic(realtime.topic()));

-- ---------------------------------------------------------------------------
-- Yetkiler
-- ---------------------------------------------------------------------------
revoke all on function public.create_circle(uuid, text, text), public.get_circle_preview(text), public.request_join(text, uuid),
  public.request_recovery(text, text), public.list_requests(uuid, uuid), public.decide_request(uuid, uuid, boolean),
  public.renew_invite(uuid, uuid), public.revoke_invite(uuid, uuid), public.transfer_circle_owner(uuid, uuid, uuid),
  public.remove_member(uuid, uuid, uuid), public.leave_circle(uuid, uuid), public.list_my_circles(uuid),
  public.get_circle_state(uuid, uuid) from public, anon;
grant execute on function public.create_circle(uuid, text, text), public.get_circle_preview(text), public.request_join(text, uuid),
  public.request_recovery(text, text), public.list_requests(uuid, uuid), public.decide_request(uuid, uuid, boolean),
  public.renew_invite(uuid, uuid), public.revoke_invite(uuid, uuid), public.transfer_circle_owner(uuid, uuid, uuid),
  public.remove_member(uuid, uuid, uuid), public.leave_circle(uuid, uuid), public.list_my_circles(uuid),
  public.get_circle_state(uuid, uuid) to authenticated;
grant execute on function public.get_circle_preview(text) to anon;
revoke all on all functions in schema private from public, anon, authenticated;
grant execute on function private.can_use_topic(text) to authenticated;
