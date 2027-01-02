\set A '''32000000-0000-0000-0000-000000000001'''
\set B '''32000000-0000-0000-0000-000000000002'''
\set C '''32000000-0000-0000-0000-000000000003'''
\set D '''32000000-0000-0000-0000-000000000004'''
\set E '''32000000-0000-0000-0000-000000000005'''
\set X '''32000000-0000-0000-0000-000000000006'''
begin;
select test.set_now('2026-12-15 12:00:00+00');
select test.as_user(:A);
select public.create_profile('Ayşe','#ff8800')->>'profile_id' as pa \gset
select public.create_circle(:'pa','Ailem',null) as circle \gset
select :'circle'::jsonb->>'circle_id' as cid, :'circle'::jsonb->>'invite_token' as tok \gset
select public.create_circle(:'pa','İkinci çember',null)->>'circle_id' as solo \gset
select test.as_user(:B);
select public.create_profile('Deniz','#00aa00')->>'profile_id' as pb \gset
select public.request_join(:'tok',:'pb')->>'request_id' as rb \gset
select test.as_user(:C);
select public.create_profile('Can','#0000ff')->>'profile_id' as pc \gset
select public.request_join(:'tok',:'pc')->>'request_id' as rc \gset
select test.as_user(:D);
select public.create_profile('Ece','#112233')->>'profile_id' as pd \gset
select public.request_join(:'tok',:'pd')->>'request_id' as rd \gset
select test.as_user(:E);
select public.create_profile('Elif','#abcdef')->>'profile_id' as pe \gset
select public.request_join(:'tok',:'pe')->>'request_id' as re \gset
select test.as_user(:X);
select public.create_profile('Dışarıdaki','#123456')->>'profile_id' as px \gset
select public.create_circle(:'px','Gizli çember',null)->>'circle_id' as other \gset
select public.request_join(:'tok',:'px')->>'request_id' as rx \gset
select test.as_user(:A);
select public.decide_request(:'pa',:'rb',true);
select public.decide_request(:'pa',:'rc',true);
select public.decide_request(:'pa',:'rd',true);
select public.decide_request(:'pa',:'re',true);

-- Tarihsel kartlar; canlı kartlar Görev 9'da üretilecek, burada sözleşmelerini test ediyoruz.
create temp table f(tag text primary key,id uuid default gen_random_uuid(),circle_id uuid,drawer uuid,
  watcher uuid,source text,status text,at timestamptz,word text,solved_count int,drawer_points int);
insert into f(tag,circle_id,drawer,watcher,source,status,at,word,solved_count,drawer_points) values
 ('nov',:'cid',:'pa',null,'async','closed','2026-11-30 20:59:59+00','ELMA',0,0),
 ('first',:'cid',:'pa',:'pe','async','closed','2026-11-30 21:30:00+00','KALEM',1,2),
 ('live1',:'cid',:'pd',null,'live','closed','2026-12-01 09:00:00+00','KAPLAN',1,2),
 ('fast',:'cid',:'pc',null,'async','closed','2026-12-02 09:00:00+00','MASAL',1,2),
 ('slow',:'cid',:'pe',null,'async','closed','2026-12-03 09:00:00+00','ELMAS',1,2),
 ('live2',:'cid',:'pd',null,'live','closed','2026-12-31 20:59:59+00','ASLAN',0,0),
 ('jan',:'cid',:'pa',null,'async','closed','2026-12-31 21:00:00+00','ARABA',0,0),
 ('hidden',:'cid',:'pd',null,'async','hidden','2026-12-04 09:00:00+00','MAYMUN',1,10),
 ('hidden_only',:'cid',:'pd',null,'async','hidden','2026-09-01 09:00:00+00','MAYMUN',0,0),
 ('open',:'cid',:'pa',null,'async','open','2026-12-31 20:00:00+00','TAVUK',0,0),
 ('drawing',:'cid',:'pb',null,'async','drawing','2026-12-31 20:00:00+00','PENGUEN',0,0),
 ('other',:'other',:'px',null,'async','closed','2026-12-02 07:00:00+00','KARPUZ',0,0),
 ('solo1',:'solo',:'pa',null,'async','closed','2026-12-05 09:00:00+00','KALEM',1,2),
 ('solo2',:'solo',:'pa',null,'async','closed','2026-12-06 09:00:00+00','MASAL',1,2),
 ('solo3',:'solo',:'pa',null,'async','closed','2026-12-07 09:00:00+00','ELMAS',1,2),
 ('tie1',:'cid',:'pa',null,'async','closed','2026-10-02 08:00:00+00','KALEM',1,2),
 ('tie2',:'cid',:'pa',null,'async','closed','2026-10-03 08:00:00+00','MASAL',1,2);
-- İkinci çemberde geçmiş tahminciler ayrılmış, tek etkin üye kalmış.
insert into public.circle_members(circle_id,profile_id,joined_at,left_at)
select :'solo',profile_id,'2026-12-01','2026-12-10' from (values (:'pb'::uuid),(:'pc'::uuid),(:'pd'::uuid)) v(profile_id);
insert into public.cards(id,circle_id,drawer_profile_id,watcher_profile_id,source,status,word_length,created_at,opened_at,closes_at,closed_at,solved_count,drawer_points)
select id,circle_id,drawer,watcher,source,status,char_length(word),at-interval '1 hour',at-interval '1 hour',
 at+interval '48 hours',case when status in ('closed','hidden') then at end,solved_count,drawer_points from f;
insert into private.card_secrets(card_id,word) select id,word from f;
insert into private.card_strokes(card_id,data,bytes)
select id,'{"v":1,"d":0,"s":[]}',20 from f where status<>'drawing';
insert into public.card_eligible(card_id,profile_id,withdrawn_at)
select id,:'pb'::uuid,null from f where tag='first'
union all select id,:'pc'::uuid,'2026-12-03'::timestamptz from f where tag='first'
union all select id,:'pb'::uuid,null from f where tag='open'; -- gerçek bir açık kartta beklenen tahminci
insert into public.card_guesses(card_id,profile_id,attempt,guess,pattern,solved,points,created_at)
select f.id,g.pid,g.attempt,f.word,repeat('G',char_length(f.word)),true,g.points,f.at-interval '5 minutes'
from f join (values
 ('first',:'pb'::uuid,1,10),
 ('live1',:'pc'::uuid,1,100),
 ('fast',:'pa'::uuid,1,10),
 ('slow',:'pb'::uuid,6,3),
 ('hidden',:'pd'::uuid,1,100),
 ('solo1',:'pb'::uuid,6,3),('solo2',:'pc'::uuid,6,3),('solo3',:'pd'::uuid,6,3),
 ('tie1',:'pb'::uuid,1,10),('tie2',:'pc'::uuid,1,10)
) g(tag,pid,attempt,points) using(tag);
-- Başlamış ama bulamamış oyuncunun 6. denemesi ortalamayı bozmaz.
insert into public.card_guesses(card_id,profile_id,attempt,guess,pattern,solved,points,created_at)
select id,:'pc',6,'MASAL','BBBBB',false,0,at-interval '1 minute' from f where tag='first';

-- Albüm Türkiye saatinde ay bitmeden açılmaz.
select test.eq(public.get_album(:'pa',:'cid','2026-12')->>'ready','false','album_not_ready_before_month_end');
select test.eq(public.get_album(:'pa',:'cid','2026-12')->'titles','[]'::jsonb,'not_ready_has_no_titles');
select test.set_now('2026-12-31 20:59:59+00');
select test.eq(public.get_album(:'pa',:'cid','2026-12')->>'ready','false','album_not_ready_one_second_before_istanbul_month_end');
select test.set_now('2026-12-31 21:00:00+00');
select test.eq(public.get_album(:'pa',:'cid','2026-12')->>'ready','true','album_ready_at_istanbul_month_end');

-- Defter: yalnızca ilgili ayda kapanmış görünür kartlar. Gizli kelime ve kart yok.
select public.get_defter(:'pa',:'cid','2026-12') as defter \gset
select test.eq(jsonb_array_length(:'defter'::jsonb),5,'defter_lists_only_closed_cards_of_month');
select test.eq((select array_agg(x->>'id' order by ord) from jsonb_array_elements(:'defter'::jsonb) with ordinality q(x,ord)),
 (select array_agg(id::text order by at desc,id desc) from f where tag in ('first','live1','fast','slow','live2')),'defter_order_newest_first');
select test.ok(exists(select 1 from jsonb_array_elements(:'defter'::jsonb) x where x->>'id'=(select id::text from f where tag='first') and x->>'word'='KALEM' and (x->>'eligible_count')::int=2),'month_boundary_uses_istanbul_time_and_opening_snapshot');
select test.eq(jsonb_array_length(public.get_defter(:'pa',:'cid','2026-11')),1,'before_istanbul_boundary_in_november');
select test.eq(jsonb_array_length(public.get_defter(:'pa',:'cid','2027-01')),1,'exact_next_month_boundary_in_january');
select test.eq(public.list_defter_months(:'pa',:'cid'),'["2027-01","2026-12","2026-11","2026-10"]'::jsonb,'months_distinct_and_newest_first');
select test.eq(public.get_defter(:'pa',:'cid','2026-09'),'[]'::jsonb,'empty_defter');
select test.raises(format('select public.get_defter(%L,%L,%L)',:'pa',:'cid','2026-13'),'INVALID_MONTH','invalid_month_rejected');
select test.raises(format('select public.get_album(%L,%L,%L)',:'pa',:'cid','0000-01'),'INVALID_MONTH','invalid_album_year_rejected');
select test.raises(format('select public.get_defter(%L,%L,null)',:'pa',:'cid'),'INVALID_MONTH','null_month_rejected');

-- Toplu kayıt okuma: 12 giriş sınırı, farklı yetkili çemberler, gizli/açık/yetkisiz yok.
select test.eq(public.get_card_recordings(:'pa',array(select id from f where tag in ('first','solo1','other','hidden','open','drawing'))),
 (select jsonb_object_agg(id::text,'{"v":1,"d":0,"s":[]}'::jsonb) from f where tag in ('first','solo1')),'recordings_only_member_circles_and_closed');
select test.eq(public.get_card_recordings(:'pa',array_fill((select id from f where tag='first'),array[12])),
 (select jsonb_build_object(id::text,'{"v":1,"d":0,"s":[]}'::jsonb) from f where tag='first'),'recordings_exactly_12_allowed');
select test.raises(format('select public.get_card_recordings(%L,%L::uuid[])',:'pa',array_fill((select id from f where tag='first'),array[13])),
 'TOO_MANY','recordings_max_12');
select test.eq(public.get_card_recordings(:'pa',array[gen_random_uuid(),null]),'{}'::jsonb,'recordings_unknown_and_null_omitted');
select test.eq(public.get_card_recordings(:'pa',null),'{}'::jsonb,'recordings_null_batch_empty');
select test.as_user(:X);
select test.raises(format('select public.get_defter(%L,%L,%L)',:'px',:'cid','2026-12'),'NOT_IN_CIRCLE','pending_member_cannot_read_defter');
select test.raises(format('select public.get_album(%L,%L,%L)',:'px',:'cid','2026-12'),'NOT_IN_CIRCLE','pending_member_cannot_read_album');
select test.raises(format('select public.list_defter_months(%L,%L)',:'px',:'cid'),'NOT_IN_CIRCLE','pending_member_cannot_list_months');
select test.eq(public.get_card_recordings(:'px',array(select id from f where tag='first')),'{}'::jsonb,'pending_member_cannot_fetch_recordings');
select test.raises(format('select public.get_card_recordings(%L,array[]::uuid[])',:'pa'),'NOT_YOUR_PROFILE','recordings_requires_own_profile');
select test.as_adult(:X,'adult@example.invalid');
select test.raises(format('select public.get_album(%L,%L,%L)',:'px',:'other','2026-12'),'CHILD_SESSION_REQUIRED','adult_cannot_use_child_album_rpc');
select test.as_user(:A);

-- Beş kişi, beş farklı başlık. Canlı ve gizli kart puanları sayılmaz.
select public.get_album(:'pa',:'cid','2026-12') as album \gset
select test.eq(jsonb_array_length(:'album'::jsonb->'titles'),5,'album_has_five_titles');
select test.eq((select count(distinct x->>'profile_id')::int from jsonb_array_elements(:'album'::jsonb->'titles') x),5,'album_titles_go_to_distinct_people_when_possible');
select test.eq(:'album'::jsonb->'titles'->0->>'key','puan_sampiyonu','points_first_priority');
select test.eq(:'album'::jsonb->'titles'->0->>'profile_id',:'pb','album_points_exclude_live_and_hidden_cards');
select test.eq((:'album'::jsonb->'titles'->0->>'value')::int,13,'album_async_total_points');
select test.eq(:'album'::jsonb->'titles'->1->>'profile_id',:'pd','drawer_count_includes_live');
select test.eq((:'album'::jsonb->'titles'->1->>'value')::int,2,'drawer_count_value');
select test.eq(:'album'::jsonb->'titles'->2->>'card_id',(select id::text from f where tag='first'),'fastest_solved_card');
select test.eq(:'album'::jsonb->'titles'->3->>'card_id',(select id::text from f where tag='slow'),'hardest_solved_card');
select test.eq(:'album'::jsonb->'titles'->4->>'card_id',(select id::text from f where tag='fast'),'word_title_prefers_unawarded_drawer');
select test.eq(:'album'::jsonb->'titles'->4->>'value','MASAL','word_title_value_is_word');
select test.eq(public.get_album(:'pa',:'cid','2026-10')->'titles'->0->>'profile_id',:'pb','equal_points_earliest_award_wins');
select test.eq(public.get_album(:'pa',:'cid','2026-09')->'titles','[]'::jsonb,'album_empty_month_returns_empty_titles');
select test.eq(public.get_album(:'pa',:'cid','2026-09')->>'ready','true','empty_past_album_ready');
select test.eq(jsonb_array_length(public.get_album(:'pa',:'cid','2026-11')->'titles'),2,'no_solves_no_points_or_attempt_titles');
select test.ok(not exists(select 1 from jsonb_array_elements(:'album'::jsonb->'titles') x where x ? 'rank'),'no_leaderboard_or_candidate_rank_exposed');
select public.get_album(:'pa',:'solo','2026-12') as single_album \gset
select test.eq(jsonb_array_length(:'single_album'::jsonb->'titles'),5,'single_member_all_applicable_titles');
select test.ok(not exists(select 1 from jsonb_array_elements(:'single_album'::jsonb->'titles') x where x->>'profile_id'<>:'pa'),'album_single_member_gets_all_titles');
select test.eq((:'single_album'::jsonb->'titles'->0->>'value')::int,6,'drawer_points_contribute_to_champion');
-- Ayrılan çizerin eski kartı kalır ama takma adı/rengi sızmaz.
select test.as_user(:E);
select public.leave_circle(:'pe',:'cid');
select test.raises(format('select public.get_album(%L,%L,%L)',:'pe',:'cid','2026-12'),'NOT_IN_CIRCLE','departed_member_cannot_read_album');
select test.eq(public.get_card_recordings(:'pe',array(select id from f where tag='first')),'{}'::jsonb,'departed_member_cannot_fetch_recordings');
select test.as_user(:A);
select test.ok(exists(select 1 from jsonb_array_elements(public.get_defter(:'pa',:'cid','2026-12')) x
 where x->>'id'=(select id::text from f where tag='slow') and x->>'nickname' is null and (x->>'former')::boolean),'former_drawer_in_defter_is_anonymized');
select test.ok(exists(select 1 from jsonb_array_elements(public.get_album(:'pa',:'cid','2026-12')->'titles') x
 where x->>'profile_id'=:'pe' and x->>'nickname' is null and x->>'color' is null and (x->>'former')::boolean),'former_award_recipient_anonymized');
-- İzleyici başına +1 puan, birden fazla kartta toplanır; beş kartta 5 puan
-- alan izleyici, en çok 4 çizen puanı veya 3 tahmin puanı alan diğerlerini geçer.
select public.create_circle(:'pa','İzleyici puanları',null)->>'circle_id' as scorecircle \gset
select public.create_profile('Fırat','#111111')->>'profile_id' as pf \gset
select public.create_profile('Gökçe','#222222')->>'profile_id' as pg \gset
select public.create_profile('Hale','#333333')->>'profile_id' as ph \gset
select public.create_profile('Işık','#444444')->>'profile_id' as pi \gset
insert into public.circle_members(circle_id,profile_id,joined_at)
select :'scorecircle',pid,'2026-11-01' from (values (:'pb'::uuid),(:'pc'::uuid),(:'pd'::uuid),(:'pe'::uuid),
(:'pf'::uuid),(:'pg'::uuid),(:'ph'::uuid),(:'pi'::uuid)) v(pid);
insert into f(tag,circle_id,drawer,watcher,source,status,at,word,solved_count,drawer_points) values
 ('score1',:'scorecircle',:'pa',:'pe','async','closed','2026-12-01 12:00+00','KALEM',1,2),
 ('score2',:'scorecircle',:'pa',:'pe','async','closed','2026-12-02 12:00+00','MASAL',1,2),
 ('score3',:'scorecircle',:'pc',:'pe','async','closed','2026-12-03 12:00+00','ELMAS',1,2),
 ('score4',:'scorecircle',:'pc',:'pe','async','closed','2026-12-04 12:00+00','ASLAN',1,2),
 ('score5',:'scorecircle',:'pd',:'pe','async','closed','2026-12-05 12:00+00','ARABA',1,2);
insert into public.cards(id,circle_id,drawer_profile_id,watcher_profile_id,source,status,word_length,created_at,opened_at,closes_at,closed_at,solved_count,drawer_points)
select id,circle_id,drawer,watcher,source,status,char_length(word),at-interval '1 hour',at-interval '1 hour',at+interval '48 hours',at,solved_count,drawer_points
from f where tag like 'score%';
insert into private.card_secrets(card_id,word) select id,word from f where tag like 'score%';
insert into public.card_guesses(card_id,profile_id,attempt,guess,pattern,solved,points,created_at)
select f.id,g.pid,6,f.word,repeat('G',char_length(f.word)),true,3,f.at-interval '5 minutes'
from f join (values ('score1',:'pb'::uuid),('score2',:'pf'::uuid),('score3',:'pg'::uuid),
 ('score4',:'ph'::uuid),('score5',:'pi'::uuid)) g(tag,pid) using(tag);
select test.eq(public.get_album(:'pa',:'scorecircle','2026-12')->'titles'->0->>'profile_id',:'pe','watcher_points_contribute_to_champion');
select test.eq((public.get_album(:'pa',:'scorecircle','2026-12')->'titles'->0->>'value')::int,5,'watcher_points_per_solver_total');
-- Yetki sadece RPC üzerinden; anonim veya doğrudan private albüm çağrısı yok.
select test.raises(format('set local role anon; select public.get_defter(%L,%L,%L)',:'pa',:'cid','2026-12'),'permission denied%','anon_cannot_read_defter');
reset role;
select test.raises(format('set local role authenticated; select private.album_titles(%L,%L,%L)',:'cid','2026-12-01','2027-01-01'),'permission denied%','authenticated_cannot_bypass_album_guard');
reset role;
rollback;
