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

select test.as_user(:B);
select public.add_circle_word(:'pb',:'cid','MASAL');
select test.as_user(:A);
select public.start_card(:'pa',:'cid')->>'card_id' as card \gset
update private.card_secrets set options=jsonb_build_array(jsonb_build_object('word','MASAL','difficulty',2,'custom_owner',:'pb'::uuid)) where card_id=:'card';
select test.as_user(:B);
select public.leave_circle(:'pb',:'cid');
select test.as_user(:A);
select public.choose_card_word(:'pa',:'card',0);
select test.eq((select watcher_profile_id from public.cards where id=:'card'),:'pb'::uuid,'watcher_role_survives_departure_before_word_choice');
select public.submit_card_drawing(:'pa',:'card','{"v":1,"d":0,"s":[]}');
select test.as_user(:B);
select public.request_join(:'tok',:'pb')->>'request_id' as rb2 \gset
select test.as_user(:A);
select public.decide_request(:'pa',:'rb2',true);
select test.as_user(:B);
select test.raises(format('select public.submit_card_guess(%L,%L,%L)',:'pb',:'card','MASAL'),'NOT_GUESSER','returning_custom_owner_cannot_guess');
select test.eq((select count(*)::int from public.card_guesses where card_id=:'card'),0,'returning_watcher_cannot_score');
select test.as_user(:C);
select public.submit_card_guess(:'pc',:'card','MASAL');
select test.eq((select status from public.cards where id=:'card'),'closed','returning_watcher_does_not_block_close');
-- Yeniden katılma yükleme öncesindeyse de açılış uygunluğuna girmez.
select test.as_user(:A);
select public.start_card(:'pa',:'cid')->>'card_id' as card_before_open \gset
update private.card_secrets set options=jsonb_build_array(jsonb_build_object('word','MASAL','difficulty',2,'custom_owner',:'pb'::uuid)) where card_id=:'card_before_open';
select test.as_user(:B);
select public.leave_circle(:'pb',:'cid');
select test.as_user(:A);
select public.choose_card_word(:'pa',:'card_before_open',0);
select test.as_user(:B);
select public.request_join(:'tok',:'pb')->>'request_id' as rb3 \gset
select test.as_user(:A);
select public.decide_request(:'pa',:'rb3',true);
select public.submit_card_drawing(:'pa',:'card_before_open','{"v":1,"d":0,"s":[]}');
select test.ok(not exists(select 1 from public.card_eligible where card_id=:'card_before_open' and profile_id=:'pb'),'watcher_rejoined_before_open_not_eligible');
select test.as_user(:B);
select test.raises(format('select public.submit_card_guess(%L,%L,%L)',:'pb',:'card_before_open','MASAL'),'NOT_GUESSER','watcher_rejoined_before_open_cannot_guess');
select test.as_user(:C);
select public.submit_card_guess(:'pc',:'card_before_open','MASAL');
select test.eq((select status from public.cards where id=:'card_before_open'),'closed','watcher_rejoined_before_open_does_not_block');
-- Üyelik bitmesi ve profilin tamamen silinmesi farklıdır.
select test.as_user(:A);
select public.start_card(:'pa',:'cid')->>'card_id' as deleted_owner_card \gset
update private.card_secrets set options=jsonb_build_array(jsonb_build_object('word','MASAL','difficulty',2,'custom_owner',:'pb'::uuid)) where card_id=:'deleted_owner_card';
select test.as_user(:B);
select public.delete_my_profile(:'pb');
select test.as_user(:A);
select test.eq(public.choose_card_word(:'pa',:'deleted_owner_card',0)->>'word','MASAL','deleted_custom_owner_does_not_break_choice');
select test.ok((select watcher_profile_id is null from public.cards where id=:'deleted_owner_card'),'deleted_custom_owner_is_not_referenced');
rollback;
