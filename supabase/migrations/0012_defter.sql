-- Çizle: kapanmış kartlardan çembere özel defter ve ayın albümü.
-- Ay sınırları Türkiye saatine göre [başlangıç, sonraki ay başlangıcı).
create index cards_defter_month_idx on public.cards(circle_id,closed_at,id)
  where status='closed';

-- 0011'deki kapanış kaydı, defterin ay sınırı için mantıksal zamana bağlanır.
-- Erken tamamlanan kart gerçek tamamlanma anını, süresi dolan kart son
-- tahmin süresini alır. Cron veya ilk okuma geç kalsa da ay değişmez.
create or replace function private.close_card(p_card_id uuid) returns void
language plpgsql set search_path = '' as $$
declare cid uuid; t timestamptz;
begin
  select circle_id into cid from public.cards where id=p_card_id;
  if not found then return; end if;
  perform 1 from public.circles where id=cid for update;
  t := private.now();
  update public.cards set status='closed',closed_at=coalesce(closed_at,least(t,closes_at))
    where id=p_card_id and status='open';
  if found then perform private.circle_bump(cid); end if;
end $$;

-- Gizli kartlar kendiliğinden görünür olmaz; geri getirme aynı zaman kuralını
-- kullanır ve önceden kapanmış kartın tarihini korur.
create or replace function public.restore_card(p_profile_id uuid,p_card_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare cid uuid; c public.cards; t timestamptz; should_close boolean;
begin
  perform private.acting_profile(p_profile_id);
  cid := private.card_circle(p_card_id);
  perform private.lock_owned_circle(cid,p_profile_id);
  c := private.lock_card(p_card_id);
  if c.status<>'hidden' then perform private.err('WRONG_STATUS'); end if;
  t := private.now();
  should_close := c.closed_at is not null or c.closes_at<=t or private.card_all_done(c.id);
  if not should_close and exists (
    select 1 from public.cards k where k.circle_id=cid and k.drawer_profile_id=c.drawer_profile_id
      and k.status in ('choosing','drawing','open')
  ) then perform private.err('OPEN_CARD_EXISTS'); end if;
  update public.cards set status=case when should_close then 'closed' else 'open' end,
    closed_at=case when should_close then coalesce(c.closed_at,least(t,c.closes_at)) else null end,
    hidden_by=null where id=p_card_id;
  perform private.close_ready_cards(cid);
  perform private.circle_bump(cid);
end $$;

-- Çağıranın çember yetkisi ve kilidi doğrulanmış olmalıdır. Okuma gerçek
-- etkinliktir, fakat tek başına Realtime sürümünü artırmaz.
create or replace function private.touch_defter_circle(p_circle_id uuid) returns void
language sql set search_path = '' as $$
  update public.circles set last_activity_at=greatest(last_activity_at,private.now())
  where id=p_circle_id
$$;

create or replace function private.prepare_defter_read(p_circle_id uuid) returns void
language plpgsql set search_path = '' as $$
begin
  perform private.close_ready_cards(p_circle_id);
  perform private.touch_defter_circle(p_circle_id);
end $$;

create or replace function private.defter_month_bounds(p_month text)
returns table(start_at timestamptz,end_at timestamptz)
language plpgsql stable set search_path = '' as $$
declare local_month date;
begin
  if p_month is null or p_month !~ '^[0-9]{4}-(0[1-9]|1[0-2])$'
     or substr(p_month,1,4)='0000' then
    perform private.err('INVALID_MONTH');
  end if;
  local_month := make_date(substr(p_month,1,4)::int,substr(p_month,6,2)::int,1);
  return query select local_month::timestamp at time zone 'Europe/Istanbul',
    (local_month + interval '1 month') at time zone 'Europe/Istanbul';
end $$;

-- Çağıran önce çember yetkisini doğrular. Ebeveyn gözü de bu liste mantığını kullanabilir.
create or replace function private.defter_rows(p_circle_id uuid,p_start timestamptz,p_end timestamptz)
returns jsonb
language sql stable set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object(
    'id',c.id,'source',c.source,'drawer_profile_id',c.drawer_profile_id,
    'word',s.word,'closed_at',c.closed_at,'solved_count',c.solved_count,
    'eligible_count',(select count(*) from public.card_eligible e where e.card_id=c.id),
    'nickname',case when m.left_at is null and m.profile_id is not null then p.nickname end,
    'color',case when m.left_at is null and m.profile_id is not null then p.color end,
    'former',m.profile_id is null or m.left_at is not null
  ) order by c.closed_at desc,c.id desc),'[]'::jsonb)
  from public.cards c
  join private.card_secrets s on s.card_id=c.id
  join public.profiles p on p.id=c.drawer_profile_id
  left join public.circle_members m on m.circle_id=c.circle_id and m.profile_id=c.drawer_profile_id
  where c.circle_id=p_circle_id and c.status='closed' and c.closed_at>=p_start and c.closed_at<p_end
$$;

create or replace function public.get_defter(p_profile_id uuid,p_circle_id uuid,p_month text)
returns jsonb
language plpgsql security definer set search_path = '' as $$
declare bounds record;
begin
  perform private.acting_profile(p_profile_id);
  perform private.lock_member_circle(p_circle_id,p_profile_id);
  select * into bounds from private.defter_month_bounds(p_month);
  perform private.prepare_defter_read(p_circle_id);
  return private.defter_rows(p_circle_id,bounds.start_at,bounds.end_at);
end $$;

create or replace function public.get_card_recordings(p_profile_id uuid,p_card_ids uuid[])
returns jsonb
language plpgsql security definer set search_path = '' as $$
declare cid uuid; allowed uuid[] := '{}'::uuid[];
begin
  perform private.acting_profile(p_profile_id);
  -- Tekrarlanan veya bilinmeyen kimlikler de istek sınırına dahildir.
  if cardinality(p_card_ids)>12 then perform private.err('TOO_MANY'); end if;
  -- Çok çemberli okuma diğer çok çemberli RPC'lerle aynı sırada kilitlenir.
  -- Süresi dolmuş açık kartlar kapanabilir; gizli/yetkisiz kartlar yok sayılır.
  for cid in select distinct c.circle_id from public.cards c
      where c.id=any(p_card_ids) and c.status in ('open','closed') and private.is_member(c.circle_id,p_profile_id)
      order by c.circle_id
  loop
    perform 1 from public.circles where id=cid for update;
    if not private.is_member(cid,p_profile_id) then continue; end if;
    perform private.close_ready_cards(cid);
    -- Gerçekten dönülebilen kayıt varsa ziyaret say. Bilinmeyen/açık/gizli
    -- kimliklerle başka bir çemberin etkinlik süresi uzatılamaz.
    if exists (select 1 from public.cards c join private.card_strokes s on s.card_id=c.id
        where c.circle_id=cid and c.id=any(p_card_ids) and c.status='closed') then
      perform private.touch_defter_circle(cid);
      allowed := array_append(allowed,cid);
    end if;
  end loop;
  return (
    select coalesce(jsonb_object_agg(c.id::text,s.data),'{}'::jsonb)
    from public.cards c join private.card_strokes s on s.card_id=c.id
    where c.id=any(p_card_ids) and c.status='closed' and c.circle_id=any(allowed)
      and private.is_member(c.circle_id,p_profile_id)
  );
end $$;

create or replace function public.list_defter_months(p_profile_id uuid,p_circle_id uuid)
returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  perform private.acting_profile(p_profile_id);
  perform private.lock_member_circle(p_circle_id,p_profile_id);
  perform private.prepare_defter_read(p_circle_id);
  return (
    select coalesce(jsonb_agg(month_key order by month_key desc),'[]'::jsonb)
    from (select distinct to_char(c.closed_at at time zone 'Europe/Istanbul','YYYY-MM') as month_key
          from public.cards c where c.circle_id=p_circle_id and c.status='closed' and c.closed_at is not null) m
  );
end $$;

-- Sıralamalar yalnızca sunucuda tutulur; istemciye en fazla beş seçilmiş başlık döner.
-- Aynı ayın kapanmış kartlarından hesaplanır, albüm için ayrı kayıt oluşturulmaz.
create or replace function private.album_titles(p_circle_id uuid,p_start timestamptz,p_end timestamptz)
returns jsonb
language plpgsql stable set search_path = '' as $$
declare
  candidates jsonb;
  result jsonb := '[]'::jsonb;
  assigned uuid[] := '{}'::uuid[];
  title_key text;
  candidate jsonb;
  recipient uuid;
  person record;
begin
  with month_cards as materialized (
    select c.id,c.drawer_profile_id,c.watcher_profile_id,c.source,c.closed_at,c.solved_count,c.drawer_points,s.word
    from public.cards c join private.card_secrets s on s.card_id=c.id
    where c.circle_id=p_circle_id and c.status='closed' and c.closed_at>=p_start and c.closed_at<p_end
  ), solves as materialized (
    -- Yalnızca bulanların başarılı deneme numaraları; başarısız oyuncular ortalamaya girmez.
    select g.card_id,avg(g.attempt::numeric) as mean_attempt,min(g.created_at) as first_solved
    from public.card_guesses g join month_cards c on c.id=g.card_id
    where g.solved group by g.card_id
  ), point_events as (
    select g.profile_id,g.points::bigint as points,g.created_at as earned_at
    from public.card_guesses g join month_cards c on c.id=g.card_id
    where c.source='async' and g.points>0
    union all
    select c.drawer_profile_id,c.drawer_points::bigint,coalesce(s.first_solved,c.closed_at)
    from month_cards c left join solves s on s.card_id=c.id
    where c.source='async' and c.drawer_points>0
    union all
    select c.watcher_profile_id,c.solved_count::bigint*(private.cfg()->>'watcher_per_solver')::int,
      coalesce(s.first_solved,c.closed_at)
    from month_cards c left join solves s on s.card_id=c.id
    where c.source='async' and c.watcher_profile_id is not null and c.solved_count>0
  ), totals as (
    select profile_id,sum(points) as total,min(earned_at) as first_point
    from point_events group by profile_id having sum(points)>0
  ), drawings as (
    select drawer_profile_id as profile_id,count(*) as n,min(closed_at) as first_card
    from month_cards group by drawer_profile_id
  ), ranked as (
    select 'puan_sampiyonu'::text as key,profile_id,null::uuid as card_id,to_jsonb(total) as value,
      row_number() over (order by total desc,first_point,profile_id) as rank from totals
    union all
    select 'ayin_cizeri',profile_id,null::uuid,to_jsonb(n),
      row_number() over (order by n desc,first_card,profile_id) from drawings
    union all
    select 'goz_acip_kapayinca',c.drawer_profile_id,c.id,to_jsonb(round(s.mean_attempt,2)),
      row_number() over (order by s.mean_attempt,c.closed_at,c.id)
    from month_cards c join solves s on s.card_id=c.id
    union all
    select 'bilmece_ustasi',c.drawer_profile_id,c.id,to_jsonb(round(s.mean_attempt,2)),
      row_number() over (order by s.mean_attempt desc,c.closed_at,c.id)
    from month_cards c join solves s on s.card_id=c.id
    union all
    select 'cemberin_kelimesi',c.drawer_profile_id,c.id,to_jsonb(c.word),
      row_number() over (order by c.closed_at,c.id)
    from month_cards c where c.word is not null
  )
  select coalesce(jsonb_agg(to_jsonb(ranked)),'[]'::jsonb) into candidates from ranked;

  foreach title_key in array array['puan_sampiyonu','ayin_cizeri','goz_acip_kapayinca','bilmece_ustasi','cemberin_kelimesi'] loop
    select x into candidate from jsonb_array_elements(candidates) x
      where x->>'key'=title_key
      order by (x->>'profile_id')::uuid=any(assigned),(x->>'rank')::bigint
      limit 1;
    if not found then continue; end if;
    recipient := (candidate->>'profile_id')::uuid;
    select case when m.profile_id is not null and m.left_at is null then p.nickname end as nickname,
      case when m.profile_id is not null and m.left_at is null then p.color end as color,
      m.profile_id is null or m.left_at is not null as former
    into person from public.profiles p
    left join public.circle_members m on m.circle_id=p_circle_id and m.profile_id=p.id
    where p.id=recipient;
    result := result || jsonb_build_array((candidate-'rank') || jsonb_build_object(
      'nickname',person.nickname,'color',person.color,'former',person.former));
    assigned := array_append(assigned,recipient);
  end loop;
  return result;
end $$;

create or replace function public.get_album(p_profile_id uuid,p_circle_id uuid,p_month text)
returns jsonb
language plpgsql security definer set search_path = '' as $$
declare bounds record;
begin
  perform private.acting_profile(p_profile_id);
  perform private.lock_member_circle(p_circle_id,p_profile_id);
  select * into bounds from private.defter_month_bounds(p_month);
  perform private.prepare_defter_read(p_circle_id);
  if private.now()<bounds.end_at then
    return jsonb_build_object('month',p_month,'ready',false,'titles','[]'::jsonb);
  end if;
  return jsonb_build_object('month',p_month,'ready',true,
    'titles',private.album_titles(p_circle_id,bounds.start_at,bounds.end_at));
end $$;

revoke all on function public.get_defter(uuid,uuid,text),public.get_card_recordings(uuid,uuid[]),
  public.list_defter_months(uuid,uuid),public.get_album(uuid,uuid,text) from public,anon,authenticated;
grant execute on function public.get_defter(uuid,uuid,text),public.get_card_recordings(uuid,uuid[]),
  public.list_defter_months(uuid,uuid),public.get_album(uuid,uuid,text) to authenticated;
revoke all on all functions in schema private from public,anon,authenticated;
grant execute on function private.can_use_topic(text) to authenticated;
