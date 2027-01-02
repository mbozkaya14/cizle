-- Çizle: zaman içinde süren çizim kartları.
-- Kilit sırası: işlem yapan profil → çember → kart. Çember kilidi üyelik
-- değişikliklerini, tahminleri ve kart kapanışını aynı sıraya sokar.

create table public.cards (
  id uuid primary key default gen_random_uuid(),
  circle_id uuid not null references public.circles(id) on delete cascade,
  drawer_profile_id uuid not null references public.profiles(id) on delete cascade,
  watcher_profile_id uuid references public.profiles(id) on delete set null,
  source text not null default 'async' check (source in ('async','live')),
  status text not null check (status in ('choosing','drawing','open','closed','hidden')),
  word_length int,
  created_at timestamptz not null default now(),
  draw_deadline timestamptz,
  opened_at timestamptz,
  closes_at timestamptz,
  closed_at timestamptz,
  solved_count int not null default 0,
  drawer_points int not null default 0,
  hidden_by uuid references public.profiles(id) on delete set null
);
create index cards_circle_idx on public.cards(circle_id, status, created_at);
create index cards_drawer_idx on public.cards(drawer_profile_id);
create unique index cards_one_open_per_circle_profile
  on public.cards(circle_id, drawer_profile_id)
  where status in ('choosing','drawing','open');

create table private.card_secrets (
  card_id uuid primary key references public.cards(id) on delete cascade,
  word text,
  options jsonb not null default '[]'::jsonb,
  hint_positions int[]
);
create table private.card_strokes (
  card_id uuid primary key references public.cards(id) on delete cascade,
  data jsonb not null,
  bytes int not null
);
create table public.card_guesses (
  card_id uuid not null references public.cards(id) on delete cascade,
  profile_id uuid not null references public.profiles(id) on delete cascade,
  attempt smallint not null check (attempt > 0),
  guess text not null,
  pattern text not null,
  solved boolean not null default false,
  points int not null default 0,
  created_at timestamptz not null default now(),
  unique(card_id, profile_id, attempt),
  unique(card_id, profile_id, guess)
);
create index card_guesses_profile_idx on public.card_guesses(profile_id);
create table public.card_eligible (
  card_id uuid not null references public.cards(id) on delete cascade,
  profile_id uuid not null references public.profiles(id) on delete cascade,
  withdrawn_at timestamptz,
  primary key(card_id, profile_id)
);
create index card_eligible_profile_idx on public.card_eligible(profile_id);
create table private.circle_words (
  circle_id uuid not null references public.circles(id) on delete cascade,
  word text not null,
  added_by uuid not null references public.profiles(id) on delete cascade,
  primary key(circle_id, word)
);

alter table public.cards enable row level security;
alter table private.card_secrets enable row level security;
alter table private.card_strokes enable row level security;
alter table public.card_guesses enable row level security;
alter table public.card_eligible enable row level security;
alter table private.circle_words enable row level security;
revoke all on public.cards, private.card_secrets, private.card_strokes, public.card_guesses,
  public.card_eligible, private.circle_words from public, anon, authenticated;

-- Çağıran profil denetlendikten sonra çağrılır. Üyelik çember kilidi altında doğrulanır.
create or replace function private.lock_member_circle(p_circle_id uuid, p_profile_id uuid) returns void
language plpgsql set search_path = '' as $$
begin
  perform 1 from public.circles where id = p_circle_id for update;
  if not found or not private.is_member(p_circle_id, p_profile_id) then
    perform private.err('NOT_IN_CIRCLE');
  end if;
end $$;

create or replace function private.card_circle(p_card_id uuid) returns uuid
language plpgsql set search_path = '' as $$
declare cid uuid;
begin
  select circle_id into cid from public.cards where id = p_card_id;
  if not found then perform private.err('CARD_NOT_FOUND'); end if;
  return cid;
end $$;

create or replace function private.lock_card(p_card_id uuid) returns public.cards
language plpgsql set search_path = '' as $$
declare c public.cards;
begin
  select * into c from public.cards where id = p_card_id for update;
  if not found then perform private.err('CARD_NOT_FOUND'); end if;
  return c;
end $$;

-- Odalardaki üç seçenek kuralı. Kullanılmış seçenekler yalnızca bu çembere aittir.
create or replace function private.pick_options_for(p_circle_id uuid, p_drawer_profile uuid) returns jsonb
language plpgsql volatile set search_path = '' as $$
declare
  recent text[];
  chosen text[] := '{}';
  opts jsonb := '[]'::jsonb;
  w text;
  cw record;
  slot int;
begin
  select coalesce(array_agg(word), '{}'::text[]) into recent from (
    select s.word from public.cards c join private.card_secrets s on s.card_id = c.id
    where c.circle_id = p_circle_id and s.word is not null
    order by c.created_at desc, c.id desc limit (private.cfg() ->> 'used_words_window')::int
  ) x;

  for d in 1..3 loop
    select word into w from private.word_pool
     where difficulty = d and word <> all(recent) and word <> all(chosen)
     order by random() limit 1;
    if w is null then
      select word into w from private.word_pool
       where difficulty = d and word <> all(chosen) order by random() limit 1;
    end if;
    if w is null then perform private.err('NO_WORD_OPTIONS'); end if;
    chosen := chosen || w;
    opts := opts || jsonb_build_array(jsonb_build_object('word', w, 'difficulty', d, 'custom_owner', null));
    w := null;
  end loop;

  if random() < (private.cfg() ->> 'custom_word_chance')::numeric then
    select cw0.word, cw0.added_by into cw from private.circle_words cw0
     where cw0.circle_id = p_circle_id and cw0.word <> all(chosen)
       and (cw0.added_by = p_drawer_profile
            or exists (select 1 from public.circle_members m
                        where m.circle_id = p_circle_id and m.left_at is null
                          and m.profile_id <> p_drawer_profile and m.profile_id <> cw0.added_by))
     order by (cw0.word = any(recent)), random() limit 1;
    if found then
      slot := 1 + floor(random() * 2)::int;
      opts := jsonb_set(opts, array[slot::text],
              jsonb_build_object('word', cw.word, 'difficulty', 2, 'custom_owner', cw.added_by));
    end if;
  end if;
  return opts;
end $$;

create or replace function private.card_hints(p_card_id uuid, p_profile_id uuid) returns jsonb
language plpgsql set search_path = '' as $$
declare
  s private.card_secrets;
  wrong_count int;
  n int;
  first_after int := (private.cfg() -> 'card_hint_after_wrong' ->> 0)::int;
  second_after int := (private.cfg() -> 'card_hint_after_wrong' ->> 1)::int;
  hints jsonb := '[]'::jsonb;
begin
  select count(*) into wrong_count from public.card_guesses
   where card_id = p_card_id and profile_id = p_profile_id and not solved;
  if wrong_count < first_after then return hints; end if;
  select * into s from private.card_secrets where card_id = p_card_id;
  n := char_length(s.word);
  if s.hint_positions[1] is not null then
    hints := hints || jsonb_build_array(jsonb_build_object('i', s.hint_positions[1] - 1,
                                                         'ch', substr(s.word, s.hint_positions[1], 1)));
  end if;
  if wrong_count >= second_after and n >= (private.cfg() ->> 'second_hint_min_length')::int
      and s.hint_positions[2] is not null then
    hints := hints || jsonb_build_array(jsonb_build_object('i', s.hint_positions[2] - 1,
                                                         'ch', substr(s.word, s.hint_positions[2], 1)));
  end if;
  return hints;
end $$;

create or replace function private.card_player_done(p_card_id uuid, p_profile_id uuid) returns boolean
language sql stable set search_path = '' as $$
  select coalesce(bool_or(solved), false) or count(*) >= (private.cfg() ->> 'max_attempts')::int
  from public.card_guesses where card_id = p_card_id and profile_id = p_profile_id
$$;

-- Kapanma koşulu yalnızca açılış anındaki ve hâlâ üye olan tahminciler.
create or replace function private.card_all_done(p_card_id uuid) returns boolean
language sql stable set search_path = '' as $$
  select not exists (
    select 1 from public.card_eligible e
      join public.cards c on c.id = e.card_id
      join public.circle_members m on m.circle_id = c.circle_id and m.profile_id = e.profile_id and m.left_at is null
    where e.card_id = p_card_id and e.withdrawn_at is null and not private.card_player_done(e.card_id, e.profile_id))
$$;

-- Çember kilidi zaten alınmış olsa da bu yardımcı tek başına da güvenli çağrılabilir.
create or replace function private.close_card(p_card_id uuid) returns void
language plpgsql set search_path = '' as $$
declare cid uuid;
begin
  select circle_id into cid from public.cards where id = p_card_id;
  if not found then return; end if;
  perform 1 from public.circles where id = cid for update;
  update public.cards set status = 'closed', closed_at = coalesce(closed_at, private.now())
    where id = p_card_id and status = 'open';
  if found then perform private.circle_bump(cid); end if;
end $$;

-- Cron sonraki görevde kapsanacak; bir çembere erişim de süresi dolan kartı kapatır.
create or replace function private.close_ready_cards(p_circle_id uuid) returns void
language plpgsql set search_path = '' as $$
declare k uuid;
begin
  for k in select id from public.cards where circle_id = p_circle_id and status = 'open'
       and (closes_at <= private.now() or private.card_all_done(id)) order by id
  loop
    perform private.close_card(k);
  end loop;
end $$;

-- Görev 2'deki üyelik bitişi korunur; artık bekleyen kartları da değerlendirir.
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
  -- Açılıştaki liste geçmişi korunur; ayrılan üye tekrar onaylansa da bu kartı bekletmez.
  update public.card_eligible e set withdrawn_at = private.now()
    from public.cards c
   where e.card_id=c.id and c.circle_id=p_circle_id and e.profile_id=p_profile_id and e.withdrawn_at is null
     and (c.status='open' or (c.status='hidden' and c.closed_at is null));
  -- Üyeliği olmayan çizen bitmemiş taslağı artık gönderemez; açık kartları defter için koru.
  delete from public.cards where circle_id = p_circle_id and drawer_profile_id = p_profile_id
    and status in ('choosing','drawing');
  perform private.close_ready_cards(p_circle_id);
  perform private.circle_bump(p_circle_id);
end $$;

create or replace function public.start_card(p_profile_id uuid, p_circle_id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare cid uuid; opts jsonb;
begin
  perform private.acting_profile(p_profile_id);
  perform private.lock_member_circle(p_circle_id, p_profile_id);
  perform private.close_ready_cards(p_circle_id);
  if exists (select 1 from public.cards where circle_id = p_circle_id and drawer_profile_id = p_profile_id
             and status in ('choosing','drawing','open')) then
    perform private.err('OPEN_CARD_EXISTS');
  end if;
  opts := private.pick_options_for(p_circle_id, p_profile_id);
  insert into public.cards(circle_id, drawer_profile_id, status, created_at)
    values(p_circle_id, p_profile_id, 'choosing', private.now()) returning id into cid;
  insert into private.card_secrets(card_id, options) values(cid, opts);
  perform private.circle_bump(p_circle_id);
  -- Özel kelimenin sahibi yalnızca sunucu tarafında tutulur.
  return jsonb_build_object('card_id', cid, 'options',
    (select jsonb_agg(jsonb_build_object('word', x->>'word','difficulty',(x->>'difficulty')::int) order by i)
       from jsonb_array_elements(opts) with ordinality as v(x,i)));
end $$;

create or replace function public.choose_card_word(p_profile_id uuid, p_card_id uuid, p_index int) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  cid uuid; c public.cards; s private.card_secrets; opt jsonb; w text; watcher uuid;
  p1 int; p2 int; n int; deadline timestamptz;
begin
  perform private.acting_profile(p_profile_id);
  cid := private.card_circle(p_card_id);
  perform private.lock_member_circle(cid, p_profile_id);
  c := private.lock_card(p_card_id);
  if c.drawer_profile_id <> p_profile_id then perform private.err('NOT_DRAWER'); end if;
  if c.status <> 'choosing' then perform private.err('WRONG_STATUS'); end if;
  select * into s from private.card_secrets where card_id = p_card_id;
  if p_index is null or p_index < 0 or p_index >= jsonb_array_length(s.options) then
    perform private.err('INVALID_INDEX');
  end if;
  opt := s.options -> p_index;
  w := opt ->> 'word';
  if w is null then perform private.err('INVALID_INDEX'); end if;
  n := char_length(w);
  p1 := 1 + floor(random() * n)::int;
  p2 := 1 + floor(random() * (n-1))::int;
  if p2 >= p1 then p2 := p2 + 1; end if;
  watcher := nullif(opt ->> 'custom_owner', '')::uuid;
  -- Üyelikten ayrılma izleyici rolünü kaldırmaz; kişi yeniden katılabilir.
  -- Silinen bir profil ise artık yabancı anahtarda tutulamaz.
  if watcher = p_profile_id or not exists (select 1 from public.profiles where id=watcher) then
    watcher := null;
  end if;
  deadline := private.now() + make_interval(secs => (private.cfg() ->> 'card_draw_seconds')::int);
  update private.card_secrets set word = w, hint_positions = array[p1,p2] where card_id = p_card_id;
  update public.cards set status = 'drawing', word_length = n, watcher_profile_id = watcher, draw_deadline = deadline
   where id = p_card_id;
  perform private.circle_bump(cid);
  return jsonb_build_object('word', w, 'draw_deadline', deadline);
end $$;

-- v1 kayıt biçimi: serbest alan yok, tüm koordinatlar ve süreler sınırlı.
-- Başarılı bir kayıtta metinler yalnızca hex renk ve araç adıdır. Bu nedenle
-- jsonb'nin eklediği ayırıcı boşluklarının kaldırılması JSON.stringify ile
-- aynı UTF-8 boyutunu verir; geçersiz bir kayda asla depolama izni verilmez.
create or replace function private.card_recording_bytes(p_recording jsonb) returns int
language sql immutable set search_path = '' as $$
  select octet_length(replace(p_recording::text, ' ', ''))
$$;

create or replace function private.validate_card_recording(p_recording jsonb) returns void
language plpgsql set search_path = '' as $$
declare
  stroke jsonb;
  point jsonb;
  duration_ms int;
  max_ms int := (private.cfg()->>'card_draw_seconds')::int * 1000;
  i int;
  v int;
  x int;
  y int;
  ts int;
begin
  if jsonb_typeof(p_recording) is distinct from 'object' then
    perform private.err('INVALID_RECORDING');
  end if;
  if not (p_recording ?& array['v','d','s'])
     or p_recording - array['v','d','s'] <> '{}'::jsonb
     or jsonb_typeof(p_recording->'v') is distinct from 'number'
     or p_recording->>'v' <> '1'
     or jsonb_typeof(p_recording->'d') is distinct from 'number'
     or p_recording->>'d' !~ '^[0-9]{1,5}$'
     or jsonb_typeof(p_recording->'s') is distinct from 'array' then
    perform private.err('INVALID_RECORDING');
  end if;
  duration_ms := (p_recording->>'d')::int;
  if duration_ms > max_ms then perform private.err('INVALID_RECORDING'); end if;
  for stroke in select value from jsonb_array_elements(p_recording->'s') loop
    if jsonb_typeof(stroke) is distinct from 'object' then perform private.err('INVALID_RECORDING'); end if;
    if not (stroke ?& array['c','w','t','p'])
       or stroke - array['c','w','t','p'] <> '{}'::jsonb
       or jsonb_typeof(stroke->'c') is distinct from 'string'
       or stroke->>'c' !~ '^#[0-9a-fA-F]{6}$'
       or jsonb_typeof(stroke->'w') is distinct from 'number'
       or stroke->>'w' !~ '^[012]$'
       or jsonb_typeof(stroke->'t') is distinct from 'string'
       or stroke->>'t' not in ('pen','eraser')
       or jsonb_typeof(stroke->'p') is distinct from 'array' then
      perform private.err('INVALID_RECORDING');
    end if;
    if jsonb_array_length(stroke->'p') < 3 or jsonb_array_length(stroke->'p') % 3 <> 0 then
      perform private.err('INVALID_RECORDING');
    end if;
    -- İlk üçlü 0'dan başlayan mutlak değerlerdir, devamı delta.
    -- Akış halinde denetlenir; büyük bir çizgi dizisine tekrarlı indeksleme yok.
    i := 0; x := 0; y := 0; ts := 0;
    for point in select value from jsonb_array_elements(stroke->'p') loop
      if jsonb_typeof(point) is distinct from 'number' or point::text !~ '^-?[0-9]{1,5}$' then
        perform private.err('INVALID_RECORDING');
      end if;
      v := point::text::int;
      case i % 3
        when 0 then
          x := x + v;
          if x < 0 or x > 10000 then perform private.err('INVALID_RECORDING'); end if;
        when 1 then
          y := y + v;
          if y < 0 or y > 10000 then perform private.err('INVALID_RECORDING'); end if;
        when 2 then
          if v < 0 then perform private.err('INVALID_RECORDING'); end if;
          ts := ts + v;
          if ts > duration_ms then perform private.err('INVALID_RECORDING'); end if;
      end case;
      i := i + 1;
    end loop;
  end loop;
end $$;

create or replace function public.submit_card_drawing(p_profile_id uuid, p_card_id uuid, p_recording jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  cid uuid; c public.cards; t timestamptz; deadline timestamptz; size_bytes int;
begin
  perform private.acting_profile(p_profile_id);
  cid := private.card_circle(p_card_id);
  perform private.lock_member_circle(cid, p_profile_id);
  c := private.lock_card(p_card_id);
  if c.drawer_profile_id <> p_profile_id then perform private.err('NOT_DRAWER'); end if;
  -- İlk gönderim başarıya ulaşıp yanıt kaybolmuş olabilir. Aynı kayıt
  -- daha sonra (süre payı dolsa bile) tekrar gelirse yazma işlemi yapma.
  if c.status <> 'drawing' then
    if c.status in ('open','closed','hidden') and exists (
      select 1 from private.card_strokes where card_id=p_card_id and data=p_recording
    ) then
      return jsonb_build_object('status',c.status,'closes_at',c.closes_at);
    end if;
    perform private.err('WRONG_STATUS');
  end if;
  t := private.now();
  if t > c.draw_deadline + make_interval(secs => (private.cfg() ->> 'card_upload_grace_seconds')::int) then
    perform private.err('DRAW_TIME_OVER');
  end if;
  size_bytes := private.card_recording_bytes(p_recording);
  if size_bytes > (private.cfg() ->> 'card_max_bytes')::int then perform private.err('DRAWING_TOO_LARGE'); end if;
  perform private.validate_card_recording(p_recording);
  deadline := t + make_interval(hours => (private.cfg() ->> 'card_open_hours')::int);
  insert into private.card_strokes(card_id,data,bytes) values (p_card_id,p_recording,size_bytes);
  update public.cards set status = 'open', opened_at = t, closes_at = deadline where id = p_card_id;
  insert into public.card_eligible(card_id,profile_id)
    select p_card_id, profile_id from public.circle_members
    where circle_id = cid and left_at is null and profile_id <> c.drawer_profile_id
      and profile_id is distinct from c.watcher_profile_id;
  if private.card_all_done(p_card_id) then
    perform private.close_card(p_card_id);
    return jsonb_build_object('status','closed','closes_at',deadline);
  end if;
  perform private.circle_bump(cid);
  return jsonb_build_object('status','open','closes_at',deadline);
end $$;

create or replace function public.add_circle_word(p_profile_id uuid,p_circle_id uuid,p_word text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare w text;
begin
  perform private.acting_profile(p_profile_id);
  perform private.lock_member_circle(p_circle_id,p_profile_id);
  w := private.normalize_word(p_word);
  if w is null or char_length(w) < (private.cfg()->>'min_word_length')::int
       or char_length(w) > (private.cfg()->>'max_word_length')::int then perform private.err('INVALID_WORD'); end if;
  if exists (select 1 from private.circle_words where circle_id=p_circle_id and word=w) then
    perform private.err('DUPLICATE_WORD');
  end if;
  insert into private.circle_words(circle_id,word,added_by) values(p_circle_id,w,p_profile_id);
  perform private.circle_bump(p_circle_id);
  return jsonb_build_object('word',w);
end $$;

create or replace function public.remove_circle_word(p_profile_id uuid,p_circle_id uuid,p_word text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform private.acting_profile(p_profile_id);
  perform private.lock_member_circle(p_circle_id,p_profile_id);
  delete from private.circle_words where circle_id=p_circle_id and word=private.normalize_word(p_word) and added_by=p_profile_id;
  if found then perform private.circle_bump(p_circle_id); end if;
end $$;

create or replace function public.submit_card_guess(p_profile_id uuid,p_card_id uuid,p_guess text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  cid uuid; c public.cards; secret text; g text; used int; pat text; is_solved boolean;
  max_att int := (private.cfg()->>'max_attempts')::int; pts int := 0; drawer_add int; t timestamptz;
begin
  perform private.acting_profile(p_profile_id);
  cid := private.card_circle(p_card_id);
  perform private.lock_member_circle(cid,p_profile_id);
  c := private.lock_card(p_card_id);
  t := private.now();
  if c.status <> 'open' or t >= c.closes_at then perform private.err('WRONG_STATUS'); end if;
  if p_profile_id = c.drawer_profile_id or p_profile_id = c.watcher_profile_id then perform private.err('NOT_GUESSER'); end if;
  if exists (select 1 from public.card_guesses where card_id=p_card_id and profile_id=p_profile_id and solved) then
    perform private.err('ALREADY_SOLVED');
  end if;
  select count(*) into used from public.card_guesses where card_id=p_card_id and profile_id=p_profile_id;
  if used >= max_att then perform private.err('NO_ATTEMPTS'); end if;
  g := private.normalize_word(p_guess);
  if g is null then return jsonb_build_object('status','invalid','reason','BAD_CHARS'); end if;
  if char_length(g) <> c.word_length then return jsonb_build_object('status','invalid','reason','LENGTH'); end if;
  if exists (select 1 from public.card_guesses where card_id=p_card_id and profile_id=p_profile_id and guess=g) then
    return jsonb_build_object('status','invalid','reason','REPEAT');
  end if;
  select word into secret from private.card_secrets where card_id=p_card_id;
  if g <> secret and not exists (select 1 from private.dictionary where word=g)
      and not exists (select 1 from private.word_pool where word=g)
      and not exists (select 1 from private.circle_words where circle_id=cid and word=g) then
    return jsonb_build_object('status','invalid','reason','NOT_A_WORD');
  end if;
  pat := private.evaluate_guess(secret,g);
  is_solved := pat = repeat('G',c.word_length);
  if is_solved then
    pts := (private.cfg()->'attempt_points'->>used)::int;
    drawer_add := greatest(0,least((private.cfg()->>'drawer_per_solver')::int,
                                  (private.cfg()->>'drawer_cap')::int-c.drawer_points));
    update public.cards set solved_count=solved_count+1,drawer_points=drawer_points+drawer_add where id=p_card_id;
  end if;
  insert into public.card_guesses(card_id,profile_id,attempt,guess,pattern,solved,points,created_at)
    values(p_card_id,p_profile_id,used+1,g,pat,is_solved,pts,t);
  if private.card_all_done(p_card_id) then perform private.close_card(p_card_id);
  else perform private.circle_bump(cid); end if;
  return jsonb_build_object('status','ok','attempt',used+1,'pattern',pat,'solved',is_solved,
    'points',pts,'attempts_left',max_att-used-1,'hints',private.card_hints(p_card_id,p_profile_id));
end $$;

create or replace function public.get_card(p_profile_id uuid,p_card_id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  cid uuid; c public.cards; s private.card_secrets; is_owner boolean;
  used int; me_solved boolean; my_guesses jsonb; others jsonb; result_rows jsonb;
  rec jsonb; visible_word text; people jsonb;
begin
  perform private.acting_profile(p_profile_id);
  cid := private.card_circle(p_card_id);
  perform private.lock_member_circle(cid,p_profile_id);
  perform private.close_ready_cards(cid);
  c := private.lock_card(p_card_id);
  select owner_profile_id is not distinct from p_profile_id into is_owner from public.circles where id=cid;
  if c.status in ('choosing','drawing') and c.drawer_profile_id <> p_profile_id then perform private.err('NOT_DRAWER'); end if;
  if c.status = 'hidden' and not is_owner and c.drawer_profile_id <> p_profile_id then perform private.err('NOT_OWNER'); end if;
  select * into s from private.card_secrets where card_id=p_card_id;
  if c.status='closed' or c.drawer_profile_id=p_profile_id then visible_word := s.word; end if;
  if c.status in ('open','closed','hidden') then
    select data into rec from private.card_strokes where card_id=p_card_id;
  end if;
  select count(*),coalesce(bool_or(solved),false),coalesce(jsonb_agg(jsonb_build_object('guess',guess,'pattern',pattern) order by attempt),'[]'::jsonb)
    into used,me_solved,my_guesses from public.card_guesses where card_id=p_card_id and profile_id=p_profile_id;
  select coalesce(jsonb_object_agg(profile_id,patterns),'{}'::jsonb) into others from (
    select profile_id,jsonb_agg(pattern order by attempt) as patterns from public.card_guesses
      where card_id=p_card_id and profile_id<>p_profile_id group by profile_id
  ) p;
  if c.status='closed' then
    select coalesce(jsonb_agg(jsonb_build_object('profile_id',g.profile_id,'nickname',case when m.left_at is null and m.profile_id is not null then p.nickname end,
      'former',m.profile_id is null or m.left_at is not null,'solved',g.solved,'attempts',g.attempts,'points',g.points)
      order by g.profile_id),'[]'::jsonb) into result_rows
    from (select profile_id,bool_or(solved) solved,count(*) attempts,sum(points) points from public.card_guesses where card_id=p_card_id group by profile_id) g
      join public.profiles p on p.id=g.profile_id left join public.circle_members m on m.circle_id=cid and m.profile_id=g.profile_id;
  end if;
  select coalesce(jsonb_object_agg(p.id::text,jsonb_build_object('nickname',case when m.profile_id is not null and m.left_at is null then p.nickname end,
    'former',m.profile_id is null or m.left_at is not null)),'{}'::jsonb) into people from public.profiles p
    left join public.circle_members m on m.circle_id=cid and m.profile_id=p.id
    where p.id in (c.drawer_profile_id,c.watcher_profile_id) or exists(select 1 from public.card_guesses g where g.card_id=p_card_id and g.profile_id=p.id);
  return jsonb_build_object('id',c.id,'circle_id',c.circle_id,'status',c.status,'source',c.source,
    'drawer_profile_id',c.drawer_profile_id,'watcher_profile_id',c.watcher_profile_id,'word_length',c.word_length,
    'opened_at',c.opened_at,'closes_at',c.closes_at,'word',visible_word,'recording',rec,
    'options',case when c.status='choosing' and c.drawer_profile_id=p_profile_id then
      (select jsonb_agg(jsonb_build_object('word',x->>'word','difficulty',(x->>'difficulty')::int) order by i)
       from jsonb_array_elements(s.options) with ordinality as v(x,i)) end,
    'draw_deadline',case when c.status='drawing' and c.drawer_profile_id=p_profile_id then c.draw_deadline end,
    'upload_deadline',case when c.status='drawing' and c.drawer_profile_id=p_profile_id then
      c.draw_deadline + make_interval(secs => (private.cfg()->>'card_upload_grace_seconds')::int) end,
    'solved_count',c.solved_count,'drawer_points',c.drawer_points,
    'watcher_points',case when c.watcher_profile_id is not null then c.solved_count * (private.cfg()->>'watcher_per_solver')::int else 0 end,
    'me',jsonb_build_object('guesses',my_guesses,'attempts_left',(private.cfg()->>'max_attempts')::int-used,
      'solved',me_solved,'hints',private.card_hints(p_card_id,p_profile_id),
      'is_eligible',exists(select 1 from public.card_eligible where card_id=p_card_id and profile_id=p_profile_id and withdrawn_at is null)),
    'patterns',others,'results',result_rows,'people',people);
end $$;

create or replace function public.hide_card(p_profile_id uuid,p_card_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare cid uuid; c public.cards;
begin
  perform private.acting_profile(p_profile_id);
  cid:=private.card_circle(p_card_id);
  perform private.lock_member_circle(cid,p_profile_id);
  c:=private.lock_card(p_card_id);
  if c.status not in ('open','closed') then perform private.err('WRONG_STATUS'); end if;
  update public.cards set status='hidden',hidden_by=p_profile_id where id=p_card_id;
  perform private.circle_bump(cid);
end $$;

create or replace function public.restore_card(p_profile_id uuid,p_card_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare cid uuid; c public.cards;
begin
  perform private.acting_profile(p_profile_id);
  cid:=private.card_circle(p_card_id);
  perform private.lock_owned_circle(cid,p_profile_id);
  c:=private.lock_card(p_card_id);
  if c.status<>'hidden' then perform private.err('WRONG_STATUS'); end if;
  if c.closed_at is null and c.closes_at > private.now() and not private.card_all_done(c.id) and exists (
      select 1 from public.cards k where k.circle_id=cid and k.drawer_profile_id=c.drawer_profile_id and k.status in ('choosing','drawing','open')
  ) then perform private.err('OPEN_CARD_EXISTS'); end if;
  update public.cards set status=case when closed_at is not null or closes_at<=private.now() or private.card_all_done(id) then 'closed' else 'open' end,
      closed_at=case when closed_at is not null or closes_at<=private.now() or private.card_all_done(id) then coalesce(closed_at,private.now()) else null end,
      hidden_by=null where id=p_card_id;
  perform private.close_ready_cards(cid);
  perform private.circle_bump(cid);
end $$;

create or replace function public.delete_card(p_profile_id uuid,p_card_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare cid uuid; c public.cards; owner_id uuid;
begin
  perform private.acting_profile(p_profile_id);
  cid:=private.card_circle(p_card_id);
  select owner_profile_id into owner_id from public.circles where id=cid for update;
  c:=private.lock_card(p_card_id);
  if c.drawer_profile_id<>p_profile_id and owner_id is distinct from p_profile_id then perform private.err('NOT_OWNER'); end if;
  delete from public.cards where id=p_card_id;
  perform private.circle_bump(cid);
end $$;

create or replace function public.delete_my_profile(p_profile_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare cid uuid; affected uuid[];
begin
  perform private.acting_profile(p_profile_id);
  select coalesce(array_agg(distinct circle_id order by circle_id),'{}'::uuid[]) into affected from (
    select circle_id from public.circle_members where profile_id=p_profile_id
    union select circle_id from public.cards where drawer_profile_id=p_profile_id or watcher_profile_id=p_profile_id
    union select c.circle_id from public.cards c join public.card_guesses g on c.id=g.card_id where g.profile_id=p_profile_id
  ) q;
  foreach cid in array affected loop
    perform 1 from public.circles where id=cid for update;
    if private.is_member(cid,p_profile_id) then perform private.end_membership(cid,p_profile_id); end if;
  end loop;
  delete from public.profiles where id=p_profile_id;
  foreach cid in array affected loop
    -- Kalan tahminlerden toplu puanları yeniden hesapla.
    update public.cards c set solved_count=(select count(*) from public.card_guesses g where g.card_id=c.id and g.solved),
      drawer_points=least((private.cfg()->>'drawer_cap')::int,(private.cfg()->>'drawer_per_solver')::int *
                          (select count(*) from public.card_guesses g where g.card_id=c.id and g.solved))
      where c.circle_id=cid and c.source='async';
    perform private.close_ready_cards(cid);
    perform private.circle_bump(cid);
  end loop;
end $$;

-- Görev 2 arayüzü korunur; sadece kart alanları doldurulur.
create or replace function public.list_my_circles(p_profile_id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare cid uuid;
begin
  perform private.acting_profile(p_profile_id);
  for cid in select circle_id from public.circle_members where profile_id=p_profile_id and left_at is null order by circle_id
  loop
    perform 1 from public.circles where id=cid for update;
    if private.is_member(cid,p_profile_id) then perform private.close_ready_cards(cid); end if;
  end loop;
  return (
    select coalesce(jsonb_agg(jsonb_build_object(
      'id',c.id,'name',c.name,'emoji',c.emoji,'is_owner',c.owner_profile_id is not distinct from p_profile_id,
      'member_count',(select count(*) from public.circle_members x where x.circle_id=c.id and x.left_at is null),
      'pending_requests',case when private.is_approver(c.id,p_profile_id) then
        (select count(*) from public.circle_requests r where r.circle_id=c.id and r.status='pending') else 0 end,
      'open_cards_to_play',(select count(*) from public.cards k where k.circle_id=c.id and k.status='open'
        and k.drawer_profile_id<>p_profile_id and k.watcher_profile_id is distinct from p_profile_id
        and not private.card_player_done(k.id,p_profile_id))) order by m.joined_at,c.id),'[]'::jsonb)
    from public.circle_members m join public.circles c on c.id=m.circle_id
    where m.profile_id=p_profile_id and m.left_at is null);
end $$;

create or replace function public.get_circle_state(p_profile_id uuid,p_circle_id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare c public.circles; owner boolean; approver boolean;
begin
  perform private.acting_profile(p_profile_id);
  perform private.lock_member_circle(p_circle_id,p_profile_id);
  perform private.close_ready_cards(p_circle_id);
  update public.circles set last_activity_at=private.now() where id=p_circle_id returning * into c;
  owner:=c.owner_profile_id is not distinct from p_profile_id;
  approver:=private.is_approver(p_circle_id,p_profile_id);
  return jsonb_build_object(
    'version',c.version,
    'circle',jsonb_build_object('id',c.id,'name',c.name,'emoji',c.emoji,'owner_profile_id',c.owner_profile_id,
      'invite_token',case when owner then c.invite_token end,'invite_expires_at',c.invite_expires_at),
    'members',(select jsonb_agg(jsonb_build_object('profile_id',p.id,'nickname',p.nickname,'color',p.color,
      'is_me',p.id=p_profile_id,'is_owner',p.id is not distinct from c.owner_profile_id) order by m.joined_at,p.id)
      from public.circle_members m join public.profiles p on p.id=m.profile_id where m.circle_id=c.id and m.left_at is null),
    'can_approve',approver,
    'pending_request_count',case when approver then (select count(*) from public.circle_requests where circle_id=c.id and status='pending') else 0 end,
    'cards',(select coalesce(jsonb_agg(jsonb_build_object('id',k.id,'status',k.status,'drawer_profile_id',k.drawer_profile_id,
      'word_length',k.word_length,'opened_at',k.opened_at,'closes_at',k.closes_at,
      'played_by_me',private.card_player_done(k.id,p_profile_id),
      'my_solved',exists(select 1 from public.card_guesses g where g.card_id=k.id and g.profile_id=p_profile_id and g.solved),
      'is_mine',k.drawer_profile_id=p_profile_id) order by k.created_at,k.id),'[]'::jsonb)
      from public.cards k where k.circle_id=c.id and (k.status='open' or
        (k.status in ('choosing','drawing') and k.drawer_profile_id=p_profile_id)))
  );
end $$;

revoke all on function public.start_card(uuid,uuid), public.choose_card_word(uuid,uuid,int),
  public.submit_card_drawing(uuid,uuid,jsonb), public.add_circle_word(uuid,uuid,text), public.remove_circle_word(uuid,uuid,text),
  public.get_card(uuid,uuid), public.submit_card_guess(uuid,uuid,text), public.hide_card(uuid,uuid),
  public.restore_card(uuid,uuid), public.delete_card(uuid,uuid), public.delete_my_profile(uuid) from public, anon, authenticated;
grant execute on function public.start_card(uuid,uuid), public.choose_card_word(uuid,uuid,int),
  public.submit_card_drawing(uuid,uuid,jsonb), public.add_circle_word(uuid,uuid,text), public.remove_circle_word(uuid,uuid,text),
  public.get_card(uuid,uuid), public.submit_card_guess(uuid,uuid,text), public.hide_card(uuid,uuid),
  public.restore_card(uuid,uuid), public.delete_card(uuid,uuid), public.delete_my_profile(uuid) to authenticated;
revoke all on all functions in schema private from public, anon, authenticated;
grant execute on function private.can_use_topic(text) to authenticated;
