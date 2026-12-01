-- Çizle: şemalar, tablolar, yardımcı fonksiyonlar.
-- Kural: istemci tablolara hiç dokunmaz. Bütün okuma ve yazma public şemadaki
-- SECURITY DEFINER fonksiyonlarla yapılır (0002 ve sonrası).

create schema if not exists private;
revoke all on schema private from public;
do $$ begin
  execute 'revoke all on schema private from anon, authenticated';
exception when undefined_object then null;
end $$;

-- ---------------------------------------------------------------------------
-- Yardımcılar
-- ---------------------------------------------------------------------------

-- Test için zaman sabitlenebilir: set_config('cizle.fake_now', ...).
create or replace function private.now() returns timestamptz
language sql volatile set search_path = '' as $$
  select coalesce(nullif(current_setting('cizle.fake_now', true), '')::timestamptz, clock_timestamp())
$$;

-- Oyunun bütün sayısal kuralları burada. Başka hiçbir yerde sabit sayı yok.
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
  )
$$;

-- Türkçe büyük harf (açık eşleme; upper() yerel ayara bağlı olduğu için kullanılmaz).
create or replace function private.tr_upper(p text) returns text
language sql immutable set search_path = '' as $$
  select translate(
    translate(p, 'âÂîÎûÛ', 'aAiİuU'),
    'abcçdefgğhıijklmnoöprsştuüvyzqwx',
    'ABCÇDEFGĞHIİJKLMNOÖPRSŞTUÜVYZQWX')
$$;

-- web/js/lib/turkish.js normalizeWord ile aynı kural.
create or replace function private.normalize_word(p text) returns text
language plpgsql immutable set search_path = '' as $$
declare s text;
begin
  if p is null then return null; end if;
  s := regexp_replace(normalize(p, NFC), '^\s+|\s+$', '', 'g');
  if s = '' then return null; end if;
  s := private.tr_upper(s);
  if s !~ '^[ABCÇDEFGĞHIİJKLMNOÖPRSŞTUÜVYZ]+$' then return null; end if;
  return s;
end $$;

-- Takma ad karşılaştırma anahtarı: kırpılmış, Türkçe büyük harf.
create or replace function private.nick_key(p text) returns text
language sql immutable set search_path = '' as $$
  select private.tr_upper(regexp_replace(normalize(coalesce(p, ''), NFC), '^\s+|\s+$', '', 'g'))
$$;

-- web/js/lib/wordle.js evaluateGuess ile aynı iki geçişli algoritma.
create or replace function private.evaluate_guess(p_secret text, p_guess text) returns text
language plpgsql immutable set search_path = '' as $$
declare
  s text[] := string_to_array(p_secret, null);
  g text[] := string_to_array(p_guess, null);
  res text[];
  remaining text[] := '{}';
  n int;
  pos int;
begin
  n := coalesce(array_length(s, 1), 0);
  if n <> coalesce(array_length(g, 1), 0) then
    raise exception 'LENGTH_MISMATCH' using errcode = 'P0001';
  end if;
  res := array_fill('B'::text, array[n]);
  for i in 1..n loop
    if g[i] = s[i] then res[i] := 'G'; else remaining := remaining || s[i]; end if;
  end loop;
  for i in 1..n loop
    if res[i] <> 'G' then
      pos := array_position(remaining, g[i]);
      if pos is not null then
        res[i] := 'Y';
        remaining[pos] := null;
      end if;
    end if;
  end loop;
  return array_to_string(res, '');
end $$;

-- ---------------------------------------------------------------------------
-- Tablolar
-- ---------------------------------------------------------------------------

create table public.rooms (
  id uuid primary key default gen_random_uuid(),
  code text not null unique,
  owner_player_id uuid,
  status text not null default 'lobby' check (status in ('lobby', 'playing', 'finished')),
  turn_seconds int not null default 90 check (turn_seconds in (60, 90, 120)),
  target_score int not null default 120 check (target_score between 20 and 500),
  categories text[] not null default array['hayvan','yiyecek','esya','meslek','doga','ulasim','spor','mekan','giyim','vucut','muzik','teknoloji'],
  current_turn_id uuid,
  version bigint not null default 0,
  created_at timestamptz not null default now(),
  last_activity_at timestamptz not null default now()
);

create table public.players (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references public.rooms(id) on delete cascade,
  user_id uuid not null,
  nickname text not null,
  nick_key text generated always as (private.nick_key(nickname)) stored,
  color text not null,
  score int not null default 0,
  seat int not null,
  joined_at timestamptz not null default now(),
  last_seen_at timestamptz not null default now(),
  left_at timestamptz,
  unique (room_id, user_id),
  unique (room_id, nick_key)
);
create index players_room_idx on public.players(room_id);

alter table public.rooms
  add constraint rooms_owner_fk foreign key (owner_player_id) references public.players(id) on delete set null;

create table public.turns (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references public.rooms(id) on delete cascade,
  turn_no int not null,
  drawer_player_id uuid references public.players(id) on delete set null,
  watcher_player_id uuid references public.players(id) on delete set null,
  phase text not null check (phase in ('choosing', 'drawing', 'reveal', 'done')),
  word_length int,
  revealed jsonb not null default '[]',
  phase_deadline timestamptz not null,
  drawing_started_at timestamptz,
  drawing_deadline timestamptz,
  ended_reason text check (ended_reason in ('all_done', 'timeout', 'drawer_left')),
  solved_count int not null default 0,
  drawer_points int not null default 0,
  created_at timestamptz not null default now(),
  unique (room_id, turn_no)
);

alter table public.rooms
  add constraint rooms_current_turn_fk foreign key (current_turn_id) references public.turns(id) on delete set null;

create table public.guesses (
  id uuid primary key default gen_random_uuid(),
  turn_id uuid not null references public.turns(id) on delete cascade,
  player_id uuid not null references public.players(id) on delete cascade,
  attempt smallint not null check (attempt between 1 and 6),
  guess text not null,
  pattern text not null,
  solved boolean not null default false,
  points int not null default 0,
  created_at timestamptz not null default now(),
  unique (turn_id, player_id, attempt),
  unique (turn_id, player_id, guess)
);
create index guesses_turn_idx on public.guesses(turn_id);

create table private.turn_secrets (
  turn_id uuid primary key references public.turns(id) on delete cascade,
  word text,
  options jsonb not null,
  hint_positions int[]
);

create table private.dictionary (word text primary key);

create table private.word_pool (
  word text primary key,
  category text not null,
  difficulty smallint not null check (difficulty between 1 and 3)
);
create index word_pool_cat_diff_idx on private.word_pool(category, difficulty);

create table private.room_words (
  room_id uuid not null references public.rooms(id) on delete cascade,
  word text not null,
  added_by uuid not null references public.players(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (room_id, word)
);

create table private.room_used_words (
  room_id uuid not null references public.rooms(id) on delete cascade,
  word text not null,
  used_at timestamptz not null default now()
);
create index room_used_words_idx on private.room_used_words(room_id, used_at desc);

-- ---------------------------------------------------------------------------
-- Yetkiler: RLS açık, politika yok. İstemci rolleri tablolara erişemez.
-- ---------------------------------------------------------------------------
alter table public.rooms enable row level security;
alter table public.players enable row level security;
alter table public.turns enable row level security;
alter table public.guesses enable row level security;
alter table private.turn_secrets enable row level security;
alter table private.dictionary enable row level security;
alter table private.word_pool enable row level security;
alter table private.room_words enable row level security;
alter table private.room_used_words enable row level security;

revoke all on public.rooms, public.players, public.turns, public.guesses from public, anon, authenticated;
revoke all on all tables in schema private from public, anon, authenticated;
revoke all on all functions in schema private from public, anon, authenticated;
