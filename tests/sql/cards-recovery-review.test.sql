\set A '''31000000-0000-0000-0000-000000000001'''
\set B '''31000000-0000-0000-0000-000000000002'''
\set C '''31000000-0000-0000-0000-000000000003'''
begin;
select test.set_now('2030-01-01 12:00:00+00');
select test.as_user(:A);
select public.create_profile('Ayşe','#ff8800')->>'profile_id' as pa \gset
select public.create_circle(:'pa','Ailem',null) as circle \gset
select :'circle'::jsonb->>'circle_id' as cid, :'circle'::jsonb->>'invite_token' as tok \gset
select test.as_user(:B);
select public.create_profile('Deniz','#00aa00')->>'profile_id' as pb \gset
select public.request_join(:'tok',:'pb')->>'request_id' as rb \gset
select test.as_user(:C);
select public.create_profile('Can','#0000ff')->>'profile_id' as pc \gset
select public.request_join(:'tok',:'pc')->>'request_id' as rc \gset
select test.as_user(:A);
select public.decide_request(:'pa',:'rb',true);
select public.decide_request(:'pa',:'rc',true);

select public.start_card(:'pa',:'cid') as start \gset
select :'start'::jsonb->>'card_id' as card \gset
select test.eq(public.get_card(:'pa',:'card')->'options',:'start'::jsonb->'options','choosing_options_recover_after_reload');
select test.as_user(:B);
select test.raises(format('select public.get_card(%L,%L)',:'pb',:'card'),'NOT_DRAWER','choosing_options_private');
select test.as_user(:A);
update private.card_secrets set options=jsonb_build_array(jsonb_build_object('word','KALEM','difficulty',1,'custom_owner',null)) where card_id=:'card';
select public.choose_card_word(:'pa',:'card',0) as chosen \gset
select public.get_card(:'pa',:'card') as drawing_view \gset
select test.eq(:'drawing_view'::jsonb->>'word',:'chosen'::jsonb->>'word','drawing_word_recover_after_reload');
select test.eq((:'drawing_view'::jsonb->>'draw_deadline')::timestamptz,(:'chosen'::jsonb->>'draw_deadline')::timestamptz,'drawing_deadline_recover_after_reload');
select test.eq((:'drawing_view'::jsonb->>'upload_deadline')::timestamptz,'2030-01-01 12:01:45+00'::timestamptz,'upload_grace_deadline_recover_after_reload');
-- Sunucu kaydetti fakat istemci yanıtı alamadı; aynı payload ve yeni deneme.
select public.submit_card_drawing(:'pa',:'card','{"v":1,"d":10,"s":[{"c":"#FF8800","w":1,"t":"pen","p":[100,200,0,-100,100,10]}]}') as opened \gset
select version as v0 from public.circles where id=:'cid' \gset
select test.set_now('2030-01-01 12:02:00+00');
select test.eq(public.submit_card_drawing(:'pa',:'card','{"v":1,"d":10,"s":[{"c":"#FF8800","w":1,"t":"pen","p":[100,200,0,-100,100,10]}]}'),:'opened'::jsonb,'same_upload_retry_after_grace_is_idempotent');
select test.eq((select version from public.circles where id=:'cid'),:'v0'::bigint,'retry_does_not_bump');
select test.eq((select count(*)::int from private.card_strokes where card_id=:'card'),1,'retry_does_not_insert_again');
select test.eq((select count(*)::int from public.card_eligible where card_id=:'card'),2,'retry_does_not_change_eligibility');
select test.raises(format('select public.submit_card_drawing(%L,%L,%L::jsonb)',:'pa',:'card','{"v":1,"d":0,"s":[]}'),'WRONG_STATUS','different_upload_cannot_overwrite');
select test.as_user(:B);
select test.ok(public.get_card(:'pb',:'card')->>'draw_deadline' is null and public.get_card(:'pb',:'card')->>'options' is null,'non_drawer_never_gets_options_or_draw_deadline');
select test.raises(format('select public.submit_card_drawing(%L,%L,%L::jsonb)',:'pb',:'card','{"v":1,"d":10,"s":[{"c":"#FF8800","w":1,"t":"pen","p":[100,200,0,-100,100,10]}]}'),'NOT_DRAWER','non_drawer_cannot_retry_upload');
select public.submit_card_guess(:'pb',:'card','KALEM');
select test.as_user(:C);
select public.submit_card_guess(:'pc',:'card','KALEM');
select test.as_user(:A);
select version as vc from public.circles where id=:'cid' \gset
select test.eq(public.submit_card_drawing(:'pa',:'card','{"v":1,"d":10,"s":[{"c":"#FF8800","w":1,"t":"pen","p":[100,200,0,-100,100,10]}]}')->>'status','closed','same_upload_retry_after_card_closes');
select test.eq((select version from public.circles where id=:'cid'),:'vc'::bigint,'closed_retry_does_not_bump');
-- Gizlenmiş kayıt da tekrar yüklenmez ve geri açılmaz.
select public.hide_card(:'pa',:'card');
select version as vh from public.circles where id=:'cid' \gset
select test.eq(public.submit_card_drawing(:'pa',:'card','{"v":1,"d":10,"s":[{"c":"#FF8800","w":1,"t":"pen","p":[100,200,0,-100,100,10]}]}')->>'status','hidden','same_upload_retry_after_hidden');
select test.eq((select version from public.circles where id=:'cid'),:'vh'::bigint,'hidden_retry_does_not_bump_or_restore');
rollback;
