\set A '''33000000-0000-0000-0000-000000000001'''
\set B '''33000000-0000-0000-0000-000000000002'''
begin;
select test.set_now('2026-12-29 20:59:00+00');
select test.as_user(:A);
select public.create_profile('Ayşe','#ff8800')->>'profile_id' as pa \gset
select public.create_circle(:'pa','Ailem',null) as circle \gset
select :'circle'::jsonb->>'circle_id' as cid, :'circle'::jsonb->>'invite_token' as tok \gset
select test.as_user(:B);
select public.create_profile('Deniz','#00aa00')->>'profile_id' as pb \gset
select public.request_join(:'tok',:'pb')->>'request_id' as rb \gset
select test.as_user(:A);
select public.decide_request(:'pa',:'rb',true);
select public.start_card(:'pa',:'cid')->>'card_id' as dec_card \gset
update private.card_secrets set options=jsonb_build_array(jsonb_build_object('word','KALEM','difficulty',1,'custom_owner',null)) where card_id=:'dec_card';
select public.choose_card_word(:'pa',:'dec_card',0);
select public.submit_card_drawing(:'pa',:'dec_card','{"v":1,"d":0,"s":[]}');
-- İkinci kart tam yeni ay başladığı anda biter.
select test.set_now('2026-12-29 21:00:00+00');
select test.as_user(:B);
select public.start_card(:'pb',:'cid')->>'card_id' as jan_card \gset
update private.card_secrets set options=jsonb_build_array(jsonb_build_object('word','MASAL','difficulty',1,'custom_owner',null)) where card_id=:'jan_card';
select public.choose_card_word(:'pb',:'jan_card',0);
select public.submit_card_drawing(:'pb',:'jan_card','{"v":1,"d":0,"s":[]}');
select test.as_user(:A);
select test.set_now('2026-12-31 20:58:59+00');
select test.eq(public.get_defter(:'pa',:'cid','2026-12'),'[]'::jsonb,'unexpired_card_not_in_defter');
select test.eq(public.list_defter_months(:'pa',:'cid'),'[]'::jsonb,'unexpired_card_not_in_months');
select test.eq(public.get_card_recordings(:'pa',array[:'dec_card'::uuid]),'{}'::jsonb,'unexpired_recording_not_in_batch');
select test.eq(public.get_album(:'pa',:'cid','2026-12')->>'ready','false','album_before_istanbul_month_end');
select test.eq((select status from public.cards where id=:'dec_card'),'open','read_does_not_close_unexpired_card');
-- Cron çalışmadan veya çember sayfası okunmadan doğrudan albüm.
select test.set_now('2026-12-31 21:01:00+00');
select public.get_album(:'pa',:'cid','2026-12') as dec_album \gset
select test.eq(jsonb_array_length(:'dec_album'::jsonb->'titles'),2,'expired_card_is_in_album_even_before_cron');
select test.eq((select closed_at from public.cards where id=:'dec_card'),'2026-12-31 20:59:00+00'::timestamptz,'expired_closed_at_is_deadline_not_read');
select test.eq((select closed_at from public.cards where id=:'jan_card'),'2026-12-31 21:00:00+00'::timestamptz,'exact_month_boundary_closed_at');
select test.eq(public.get_defter(:'pa',:'cid','2026-12')->0->>'id',:'dec_card','deadline_in_december_defter');
select test.eq(public.get_defter(:'pa',:'cid','2027-01')->0->>'id',:'jan_card','deadline_in_january_defter');
select test.eq(public.list_defter_months(:'pa',:'cid'),'["2027-01","2026-12"]'::jsonb,'months_match_logical_closure');
select version as v from public.circles where id=:'cid' \gset
select test.eq(public.get_album(:'pa',:'cid','2026-12'),:'dec_album'::jsonb,'repeat_album_same_results');
select test.eq((select version from public.circles where id=:'cid'),:'v'::bigint,'repeat_reads_do_not_bump_closed_cards');
-- Defter doğrudan okunduğunda, kayıt ve ay listesi okunduğunda da aynı davranış.
select test.set_now('2027-01-01 09:00:00+00');
select public.start_card(:'pa',:'cid')->>'card_id' as defter_card \gset
update private.card_secrets set options=jsonb_build_array(jsonb_build_object('word','KALEM','difficulty',1,'custom_owner',null)) where card_id=:'defter_card';
select public.choose_card_word(:'pa',:'defter_card',0);
select public.submit_card_drawing(:'pa',:'defter_card','{"v":1,"d":0,"s":[]}');
select test.set_now('2027-01-03 09:02:00+00');
select test.ok(exists(select 1 from jsonb_array_elements(public.get_defter(:'pa',:'cid','2027-01')) x where x->>'id'=:'defter_card'),'direct_defter_read_reconciles_expiry');
select test.eq((select closed_at from public.cards where id=:'defter_card'),'2027-01-03 09:00:00+00'::timestamptz,'defter_closes_at_deadline');
select public.start_card(:'pa',:'cid')->>'card_id' as recording_card \gset
update private.card_secrets set options=jsonb_build_array(jsonb_build_object('word','KALEM','difficulty',1,'custom_owner',null)) where card_id=:'recording_card';
select public.choose_card_word(:'pa',:'recording_card',0);
select public.submit_card_drawing(:'pa',:'recording_card','{"v":1,"d":0,"s":[]}');
select test.set_now('2027-01-05 09:03:00+00');
select test.eq(public.get_card_recordings(:'pa',array[:'recording_card'::uuid])->:'recording_card','{"v":1,"d":0,"s":[]}'::jsonb,'direct_batch_reconciles_expiry');
select test.eq((select closed_at from public.cards where id=:'recording_card'),'2027-01-05 09:02:00+00'::timestamptz,'batch_closes_at_deadline');
select public.start_card(:'pa',:'cid')->>'card_id' as month_card \gset
update private.card_secrets set options=jsonb_build_array(jsonb_build_object('word','KALEM','difficulty',1,'custom_owner',null)) where card_id=:'month_card';
select public.choose_card_word(:'pa',:'month_card',0);
select public.submit_card_drawing(:'pa',:'month_card','{"v":1,"d":0,"s":[]}');
select test.set_now('2027-01-07 09:04:00+00');
select public.list_defter_months(:'pa',:'cid');
select test.eq((select closed_at from public.cards where id=:'month_card'),'2027-01-07 09:03:00+00'::timestamptz,'month_list_closes_at_deadline');
-- Tüm uygun tahminciler süreden önce bitirirse gerçek bitirme anını koru.
select public.start_card(:'pa',:'cid')->>'card_id' as early \gset
update private.card_secrets set options=jsonb_build_array(jsonb_build_object('word','KALEM','difficulty',1,'custom_owner',null)) where card_id=:'early';
select public.choose_card_word(:'pa',:'early',0);
select public.submit_card_drawing(:'pa',:'early','{"v":1,"d":0,"s":[]}');
select test.as_user(:B);
select test.set_now('2027-01-07 09:05:00+00');
select public.submit_card_guess(:'pb',:'early','KALEM');
select test.eq((select closed_at from public.cards where id=:'early'),'2027-01-07 09:05:00+00'::timestamptz,'early_close_uses_actual_completion');
-- Gizli kart süre dolsa bile gizli kalır; sahibi geri açınca geçmiş ay korunur.
select test.as_user(:A);
select test.set_now('2027-01-29 20:59:00+00');
select public.start_card(:'pa',:'cid')->>'card_id' as hidden_card \gset
update private.card_secrets set options=jsonb_build_array(jsonb_build_object('word','MASAL','difficulty',1,'custom_owner',null)) where card_id=:'hidden_card';
select public.choose_card_word(:'pa',:'hidden_card',0);
select public.submit_card_drawing(:'pa',:'hidden_card','{"v":1,"d":0,"s":[]}');
select public.hide_card(:'pa',:'hidden_card');
select test.set_now('2027-01-31 21:05:00+00');
select test.ok(not exists(select 1 from jsonb_array_elements(public.get_defter(:'pa',:'cid','2027-01')) x where x->>'id'=:'hidden_card'),'expired_hidden_card_remains_hidden');
select test.eq(public.get_card_recordings(:'pa',array[:'hidden_card'::uuid]),'{}'::jsonb,'hidden_expiry_never_leaks_recording');
select public.restore_card(:'pa',:'hidden_card');
select test.eq((select closed_at from public.cards where id=:'hidden_card'),'2027-01-31 20:59:00+00'::timestamptz,'restore_expired_hidden_uses_deadline');
select test.ok(exists(select 1 from jsonb_array_elements(public.get_defter(:'pa',:'cid','2027-01')) x where x->>'id'=:'hidden_card'),'restored_card_in_original_month');
rollback;
