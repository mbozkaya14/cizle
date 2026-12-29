-- Çizle: profiller (bir profil = bir kişi), cihaz bağları ve cihaz bağlama kodu.
-- Cihaz = anonim oturum (auth.uid()). Bir cihazda birden çok profil olabilir.

-- ---------------------------------------------------------------------------
-- Sayılar: 0001'deki anahtarlar aynen korunur, Çember Defteri anahtarları eklenir.
-- ---------------------------------------------------------------------------

create or replace function private.cfg() returns jsonb
language sql immutable set search_path = '' as $$
  select jsonb_build_object(
    'attempt_points', jsonb_build_array(10, 8, 6, 5, 4, 3),
    'max_attempts', 6,
    'speed_bonus', jsonb_build_array(2, 1, 0),
    'drawer_per_solver', 2,
    'drawer_cap', 10,
    'watcher_per_solver', 1,
    'choose_seconds', 15,
    'reveal_seconds', 6,
    'drawer_grace_seconds', 15,
    'active_window_seconds', 120,
    'owner_handover_seconds', 120,
    'used_words_window', 500,
    'min_players', 2,
    'max_players', 8,
    'hint_fractions', jsonb_build_array(0.5, 0.75),
    'second_hint_min_length', 6,
    'custom_word_chance', 0.34,
    'room_expiry_days', 60,
    'player_purge_days', 30,
    'min_word_length', 4,
    'max_word_length', 7,
    'turn_seconds_allowed', jsonb_build_array(60, 90, 120),
    'nickname_max', 16
  ) || jsonb_build_object(
    'circle_max_members', 12,
    'profile_max_circles', 10,
    'device_max_profiles', 6,
    'circle_name_max', 24,
    'invite_hours', 24,
    'guardian_invite_hours', 24,
    'circle_max_guardians', 2,
    'link_code_minutes', 10,
    'link_code_max_failures', 5,
    'link_code_failure_window_minutes', 10,
    'owner_fallback_days', 7,
    'card_draw_seconds', 90,
    'card_upload_grace_seconds', 15,
    'card_open_hours', 48,
    'card_max_bytes', 204800,
    'card_hint_after_wrong', jsonb_build_array(3, 5),
    'circle_expiry_months', 12,
    'circle_expiry_warning_days', 30,
    'quiet_start', '21:30',
    'quiet_end', '08:00',
    'quiet_tz', 'Europe/Istanbul'
  )
$$;

-- ---------------------------------------------------------------------------
-- Tablolar
-- ---------------------------------------------------------------------------

create table public.profiles (
  id uuid primary key default gen_random_uuid(),
  nickname text not null,
  color text not null,
  created_at timestamptz not null default now(),
  last_seen_at timestamptz not null default now()
);

create table public.profile_devices (
  profile_id uuid not null references public.profiles(id) on delete cascade,
  user_id uuid not null,
  created_at timestamptz not null default now(),
  primary key (profile_id, user_id)
);
create index profile_devices_user_idx on public.profile_devices(user_id);

create table private.link_codes (
  code text primary key,
  profile_id uuid not null references public.profiles(id) on delete cascade,
  created_by uuid not null,
  expires_at timestamptz not null,
  used_at timestamptz
);
create index link_codes_profile_idx on private.link_codes(profile_id);

create table private.link_failures (
  user_id uuid not null,
  at timestamptz not null
);
create index link_failures_user_idx on private.link_failures(user_id, at);

alter table public.profiles enable row level security;
alter table public.profile_devices enable row level security;
alter table private.link_codes enable row level security;
alter table private.link_failures enable row level security;
revoke all on public.profiles, public.profile_devices, private.link_codes, private.link_failures
  from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- İç yardımcılar
-- ---------------------------------------------------------------------------

-- Çocuk cihazının anonim oturumu. E-postayla giriş yapmış ebeveyn oturumu çocuk cihazı sayılmaz.
create or replace function private.child_uid() returns uuid
language plpgsql stable set search_path = '' as $$
declare u uuid := private.uid();
begin
  if (auth.jwt() ->> 'is_anonymous') is distinct from 'true' then perform private.err('CHILD_SESSION_REQUIRED'); end if;
  return u;
end $$;

-- İşlemi yapan profil. Çağıranın cihazına bağlı değilse NOT_YOUR_PROFILE.
create or replace function private.acting_profile(p_profile_id uuid) returns public.profiles
language plpgsql set search_path = '' as $$
declare
  u uuid := private.child_uid();
  p public.profiles;
begin
  update public.profiles set last_seen_at = private.now()
   where id = p_profile_id
     and exists (select 1 from public.profile_devices where profile_id = p_profile_id and user_id = u)
  returning * into p;
  if not found then perform private.err('NOT_YOUR_PROFILE'); end if;
  return p;
end $$;

-- Aynı cihazdan gelen paralel istekler sıraya girer; yoksa profil ve deneme sınırları aşılabilir.
create or replace function private.lock_device(p_user_id uuid) returns void
language sql set search_path = '' as $$
  select pg_advisory_xact_lock(hashtextextended('cizle:device:' || p_user_id::text, 0))
$$;

-- Profili cihaza bağlar. Çağıran önce private.lock_device almış olmalı.
create or replace function private.link_device(p_profile_id uuid, p_user_id uuid) returns void
language plpgsql set search_path = '' as $$
begin
  if (select count(*) from public.profile_devices where user_id = p_user_id)
     >= (private.cfg() ->> 'device_max_profiles')::int then
    perform private.err('DEVICE_PROFILE_LIMIT');
  end if;
  insert into public.profile_devices(profile_id, user_id, created_at) values (p_profile_id, p_user_id, private.now());
end $$;

-- ---------------------------------------------------------------------------
-- Herkese açık fonksiyonlar (RPC)
-- ---------------------------------------------------------------------------

create or replace function public.create_profile(p_nickname text, p_color text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  u uuid := private.child_uid();
  t timestamptz := private.now();
  pid uuid;
begin
  perform private.lock_device(u);
  insert into public.profiles(nickname, color, created_at, last_seen_at)
  values (private.clean_nickname(p_nickname), private.check_color(p_color), t, t) returning id into pid;
  perform private.link_device(pid, u);
  return jsonb_build_object('profile_id', pid);
end $$;

create or replace function public.list_my_profiles() returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'nickname', p.nickname, 'color', p.color)
                            order by d.created_at, p.id), '[]'::jsonb)
    from public.profile_devices d join public.profiles p on p.id = d.profile_id
   where d.user_id = private.child_uid()
$$;

-- Yalnızca bu cihazla bağı ve bu cihazın ürettiği bekleyen kodları siler; profil ve diğer cihazları kalır.
create or replace function public.forget_profile_on_device(p_profile_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform private.acting_profile(p_profile_id);
  delete from public.profile_devices where profile_id = p_profile_id and user_id = private.child_uid();
  delete from private.link_codes
   where profile_id = p_profile_id and created_by = private.child_uid() and used_at is null;
end $$;

create or replace function public.create_link_code(p_profile_id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  t timestamptz := private.now();
  exp timestamptz := t + make_interval(mins => (private.cfg() ->> 'link_code_minutes')::int);
  c text;
begin
  perform private.acting_profile(p_profile_id);
  delete from private.link_codes where profile_id = p_profile_id or expires_at <= t;
  loop
    -- gen_random_uuid güvenli rastgelelik kullanır; ilk 8 hanesi (32 bit) tümüyle rastgeledir.
    c := lpad((('x' || left(gen_random_uuid()::text, 8))::bit(32)::bigint % 1000000)::text, 6, '0');
    insert into private.link_codes(code, profile_id, created_by, expires_at)
    values (c, p_profile_id, private.child_uid(), exp) on conflict (code) do nothing;
    exit when found;
  end loop;
  return jsonb_build_object('code', c, 'expires_at', exp);
end $$;

-- Yanlış kod hata fırlatmaz, sonuç olarak döner: hata, deneme kaydını da geri alırdı.
create or replace function public.redeem_link_code(p_code text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  u uuid := private.child_uid();
  t timestamptz := private.now();
  window_start timestamptz := t - make_interval(mins => (private.cfg() ->> 'link_code_failure_window_minutes')::int);
  lc private.link_codes;
begin
  perform private.lock_device(u);
  delete from private.link_failures where user_id = u and at <= window_start;
  if (select count(*) from private.link_failures where user_id = u)
     >= (private.cfg() ->> 'link_code_max_failures')::int then
    perform private.err('TOO_MANY_ATTEMPTS');
  end if;

  select * into lc from private.link_codes
   where code = regexp_replace(p_code, '\s', '', 'g') and expires_at > t for update;
  if exists (select 1 from public.profile_devices where profile_id = lc.profile_id and user_id = u) then
    return jsonb_build_object('status', 'ok', 'profile_id', lc.profile_id);
  end if;
  if lc.code is null or lc.used_at is not null then
    insert into private.link_failures(user_id, at) values (u, t);
    return jsonb_build_object('status', 'invalid', 'reason', 'LINK_CODE_INVALID');
  end if;

  perform private.link_device(lc.profile_id, u);
  update private.link_codes set used_at = t where code = lc.code;
  return jsonb_build_object('status', 'ok', 'profile_id', lc.profile_id);
end $$;

-- ---------------------------------------------------------------------------
-- Yetkiler
-- ---------------------------------------------------------------------------
revoke all on function public.create_profile(text, text), public.list_my_profiles(), public.forget_profile_on_device(uuid),
  public.create_link_code(uuid), public.redeem_link_code(text) from public, anon;
grant execute on function public.create_profile(text, text), public.list_my_profiles(), public.forget_profile_on_device(uuid),
  public.create_link_code(uuid), public.redeem_link_code(text) to authenticated;
revoke all on all functions in schema private from public, anon, authenticated;
grant execute on function private.can_use_topic(text) to authenticated;
