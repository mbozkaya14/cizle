\set A '''34000000-0000-0000-0000-000000000001'''
\set X '''34000000-0000-0000-0000-000000000002'''
begin;
select test.set_now('2026-01-01 12:00:00+00');
select test.as_user(:A);
select public.create_profile('Ayşe','#ff8800')->>'profile_id' as pa \gset
select public.create_circle(:'pa','Ailem',null) as circle \gset
select :'circle'::jsonb->>'circle_id' as cid, :'circle'::jsonb->>'invite_token' as tok \gset
select public.create_circle(:'pa','İkinci',null)->>'circle_id' as second \gset
-- Tek üye olduğu için gerçek gönderim hemen kapanır.
select public.start_card(:'pa',:'cid')->>'card_id' as card \gset
select public.choose_card_word(:'pa',:'card',0);
select public.submit_card_drawing(:'pa',:'card','{"v":1,"d":0,"s":[]}');
select public.start_card(:'pa',:'second')->>'card_id' as card2 \gset
select public.choose_card_word(:'pa',:'card2',0);
select public.submit_card_drawing(:'pa',:'card2','{"v":1,"d":0,"s":[]}');
select public.start_card(:'pa',:'second')->>'card_id' as hidden_card \gset
select public.choose_card_word(:'pa',:'hidden_card',0);
select public.submit_card_drawing(:'pa',:'hidden_card','{"v":1,"d":0,"s":[]}');
select public.hide_card(:'pa',:'hidden_card');
select test.as_user(:X);
select public.create_profile('Ece','#112233')->>'profile_id' as px \gset
select public.create_circle(:'px','Diğer',null)->>'circle_id' as other \gset
select public.start_card(:'px',:'other')->>'card_id' as other_card \gset
select public.choose_card_word(:'px',:'other_card',0);
select public.submit_card_drawing(:'px',:'other_card','{"v":1,"d":0,"s":[]}');
select public.request_join(:'tok',:'px');
select test.as_user(:A);
select version as v1 from public.circles where id=:'cid' \gset
select version as v2 from public.circles where id=:'second' \gset
select last_activity_at as other_at from public.circles where id=:'other' \gset
select last_activity_at as second_at from public.circles where id=:'second' \gset
-- Aradan 12 aya yakın süre geçti; defter sayfası doğrudan açıldı.
select test.set_now('2026-12-30 08:01:00+00');
select public.get_defter(:'pa',:'cid','2026-02');
select test.eq((select last_activity_at from public.circles where id=:'cid'),'2026-12-30 08:01:00+00'::timestamptz,'defter_visit_resets_circle_activity');
select test.set_now('2026-12-30 08:02:00+00');
select public.list_defter_months(:'pa',:'cid');
select test.eq((select last_activity_at from public.circles where id=:'cid'),'2026-12-30 08:02:00+00'::timestamptz,'month_list_visit_resets_activity');
select test.set_now('2026-12-30 08:03:00+00');
select test.eq(public.get_album(:'pa',:'cid','2026-12')->>'ready','false','unready_album_is_valid_visit');
select test.eq((select last_activity_at from public.circles where id=:'cid'),'2026-12-30 08:03:00+00'::timestamptz,'album_visit_resets_activity');
select test.set_now('2026-12-30 08:04:00+00');
select test.eq(public.get_card_recordings(:'pa',array[:'hidden_card'::uuid,:'other_card'::uuid,gen_random_uuid()]),'{}'::jsonb,'hidden_or_unauthorized_batch_empty');
select test.eq((select last_activity_at from public.circles where id=:'second'),:'second_at'::timestamptz,'hidden_batch_does_not_touch_second_circle');
select test.eq((select last_activity_at from public.circles where id=:'other'),:'other_at'::timestamptz,'unauthorized_batch_does_not_touch_other_circle');
select test.eq(public.get_card_recordings(:'pa',array[:'card'::uuid,:'card2'::uuid,:'other_card'::uuid]),
 jsonb_build_object(:'card','{"v":1,"d":0,"s":[]}'::jsonb,:'card2','{"v":1,"d":0,"s":[]}'::jsonb),'mixed_batch_only_returns_member_recordings');
select test.eq((select last_activity_at from public.circles where id=:'cid'),'2026-12-30 08:04:00+00'::timestamptz,'valid_batch_touches_first_circle');
select test.eq((select last_activity_at from public.circles where id=:'second'),'2026-12-30 08:04:00+00'::timestamptz,'valid_batch_touches_second_circle');
select test.eq((select last_activity_at from public.circles where id=:'other'),:'other_at'::timestamptz,'mixed_batch_never_touches_other_circle');
select test.set_now('2026-12-30 08:05:00+00');
select test.raises(format('select public.get_defter(%L,%L,%L)',:'pa',:'cid','2026-99'),'INVALID_MONTH','invalid_month_not_a_visit');
select test.eq((select last_activity_at from public.circles where id=:'cid'),'2026-12-30 08:04:00+00'::timestamptz,'invalid_month_does_not_touch_circle');
select test.as_user(:X);
select test.raises(format('select public.get_album(%L,%L,%L)',:'px',:'cid','2026-01'),'NOT_IN_CIRCLE','pending_member_not_a_visit');
select test.eq(public.get_card_recordings(:'px',array[:'card'::uuid]),'{}'::jsonb,'pending_member_batch_omitted');
select test.eq((select last_activity_at from public.circles where id=:'cid'),'2026-12-30 08:04:00+00'::timestamptz,'pending_member_does_not_touch_circle');
select test.eq((select version from public.circles where id=:'cid'),:'v1'::bigint,'read_activity_does_not_bump_first_version');
select test.eq((select version from public.circles where id=:'second'),:'v2'::bigint,'read_activity_does_not_bump_second_version');
rollback;
