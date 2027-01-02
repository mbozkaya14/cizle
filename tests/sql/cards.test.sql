\set A '''30000000-0000-0000-0000-000000000001'''
\set B '''30000000-0000-0000-0000-000000000002'''
\set C '''30000000-0000-0000-0000-000000000003'''
\set D '''30000000-0000-0000-0000-000000000004'''
begin;
select test.set_now('2030-01-01 12:00:00+00');

select test.as_user(:A);
select public.create_profile('Ayşe', '#ff8800') ->> 'profile_id' as pa \gset
select public.create_circle(:'pa', 'Ailem', null) as circle \gset
select :'circle'::jsonb ->> 'circle_id' as cid, :'circle'::jsonb ->> 'invite_token' as tok \gset
select test.as_user(:B);
select public.create_profile('Deniz', '#00aa00') ->> 'profile_id' as pb \gset
select public.request_join(:'tok', :'pb') ->> 'request_id' as rb \gset
select test.as_user(:C);
select public.create_profile('Can', '#0000ff') ->> 'profile_id' as pc \gset
select public.request_join(:'tok', :'pc') ->> 'request_id' as rc \gset
select test.as_user(:D);
select public.create_profile('Ece', '#112233') ->> 'profile_id' as pd \gset
select test.as_user(:A);
select public.decide_request(:'pa', :'rb', true);
select public.decide_request(:'pa', :'rc', true);

-- Tabloların istemciye açılmadığını doğrula.
select test.raises($$set local role authenticated; select * from public.cards$$,'permission denied%','authenticated_cannot_select_cards');
reset role;
select test.raises($$set local role authenticated; select * from public.card_guesses$$,'permission denied%','authenticated_cannot_select_guesses');
reset role;
select test.raises($$set local role authenticated; select * from private.card_secrets$$,'permission denied%','authenticated_cannot_select_secrets');
reset role;
select test.raises(format($$set local role anon; select public.start_card(%L,%L)$$,:'pa',:'cid'),'permission denied%','anon_cannot_start_card');
reset role;

-- Kart seçimi, süre, boyut ve kayıt sürümü.
select public.start_card(:'pa', :'cid') as start \gset
select :'start'::jsonb ->> 'card_id' as card \gset
select test.eq(jsonb_array_length(:'start'::jsonb -> 'options'), 3, 'start_card_gives_three_options');
select test.ok(not exists(select 1 from jsonb_array_elements(:'start'::jsonb -> 'options') x
                          where x ->> 'word' is null), 'card_options_have_words');
select test.raises(format('select public.start_card(%L,%L)', :'pa', :'cid'), 'OPEN_CARD_EXISTS', 'one_open_card_per_profile');
-- Mustafa'nın kararı: sınır profil başına değil, profil VE çember başına.
select public.create_circle(:'pa', 'Arkadaşlarım', null)->>'circle_id' as other_circle \gset
select public.start_card(:'pa', :'other_circle')->>'card_id' as other_card \gset
select test.ok(:'other_card' <> :'card','same_profile_can_open_card_in_another_circle');
select test.raises(format('select public.start_card(%L,%L)', :'pa', :'other_circle'), 'OPEN_CARD_EXISTS', 'second_circle_also_has_one_open_card_limit');
select public.delete_card(:'pa', :'other_card');
-- Seçeneklerin rastgele olması dışında kalan davranışlar deterministik olsun.
update private.card_secrets set options=jsonb_build_array(jsonb_build_object('word','KALEM','difficulty',1,'custom_owner',null)) where card_id=:'card';
select public.choose_card_word(:'pa', :'card', 0) as chosen \gset
select test.eq(:'chosen'::jsonb ->> 'word', 'KALEM', 'chosen_word');
select test.eq((:'chosen'::jsonb ->> 'draw_deadline')::timestamptz, '2030-01-01 12:01:30+00'::timestamptz, 'draw_deadline_90s');
select test.raises(format('select public.submit_card_drawing(%L,%L,%L::jsonb)', :'pa', :'card','{}'), 'INVALID_RECORDING','recording_requires_v1');
select test.raises(format('select public.submit_card_drawing(%L,%L,%L::jsonb)', :'pa', :'card',jsonb_build_object('v',1,'s',repeat('a',204801))::text), 'DRAWING_TOO_LARGE','drawing_too_large_rejected');
select test.set_now('2030-01-01 12:01:46+00');
select test.raises(format('select public.submit_card_drawing(%L,%L,%L::jsonb)', :'pa', :'card','{"v":1,"d":0,"s":[]}'), 'DRAW_TIME_OVER','submit_drawing_after_grace_rejected');
select test.set_now('2030-01-01 12:01:40+00');
select public.submit_card_drawing(:'pa', :'card', '{"v":1,"d":0,"s":[]}') as opened \gset
select test.eq(:'opened'::jsonb ->> 'status','open','drawing_upload_in_grace');
select test.eq((:'opened'::jsonb ->> 'closes_at')::timestamptz,'2030-01-03 12:01:40+00'::timestamptz,'card_open_48_hours');
select test.eq((select count(*)::int from public.card_eligible where card_id=:'card'),2,'eligible_excludes_drawer');
select test.ok(not exists(select 1 from public.card_eligible where card_id=:'card' and profile_id=:'pa'),'drawer_not_eligible');
select test.raises(format('select public.submit_card_guess(%L,%L,%L)', :'pa', :'card','KALEM'), 'NOT_GUESSER','drawer_cannot_guess');

-- Erişim: geçerli cihaz/profil, ancak çember üyesi değil.
select test.as_user(:D);
select version as v0 from public.circles where id=:'cid' \gset
select test.raises(format('select public.submit_card_guess(%L,%L,%L)', :'pd', :'card','KALEM'), 'NOT_IN_CIRCLE','nonmember_cannot_submit_card_guess');
select test.raises(format('select public.get_card(%L,%L)', :'pd', :'card'),'NOT_IN_CIRCLE','nonmember_cannot_read_card');
select test.eq((select version from public.circles where id=:'cid'),:'v0'::bigint,'outsider_guess_does_not_bump');
select public.request_join(:'tok', :'pd') ->> 'request_id' as rd \gset
select version as v1 from public.circles where id=:'cid' \gset
select test.raises(format('select public.submit_card_guess(%L,%L,%L)', :'pd', :'card','KALEM'), 'NOT_IN_CIRCLE','pending_member_cannot_guess');
select test.eq((select version from public.circles where id=:'cid'),:'v1'::bigint,'pending_guess_does_not_bump');
select test.eq((select count(*)::int from public.card_guesses where card_id=:'card'),0,'unauthorized_guesses_not_stored');
select test.eq((select solved_count from public.cards where id=:'card'),0,'unauthorized_guesses_do_not_score');
select test.eq((select status from public.cards where id=:'card'),'open','unauthorized_guesses_do_not_close');
select test.as_user(:A);
select public.decide_request(:'pa', :'rd', true);
select test.as_user(:D);
select test.eq(public.submit_card_guess(:'pd', :'card','MELEK')->>'status','ok','late_joiner_can_guess');
select test.ok(not exists(select 1 from public.card_eligible where card_id=:'card' and profile_id=:'pd'),'late_joiner_not_in_snapshot');

-- Gizlilik, tekrar, ipucu ve puanlar.
select test.as_user(:B);
select test.ok(position('KALEM' in public.get_card(:'pb', :'card')::text)=0,'word_hidden_until_closed_get_card');
select test.ok(position('KALEM' in public.get_circle_state(:'pb', :'cid')::text)=0,'word_hidden_until_closed_circle_state');
select test.eq((public.list_my_circles(:'pb')->0->>'open_cards_to_play')::int,1,'open_cards_to_play');
select test.eq(public.submit_card_guess(:'pb', :'card','MELEK')->>'status','ok','first_wrong_guess');
select test.eq(public.submit_card_guess(:'pb', :'card','MELEK')->>'reason','REPEAT','repeat_does_not_consume_attempt');
select test.eq(public.submit_card_guess(:'pb', :'card','MASAL')->>'status','ok','second_wrong_guess');
select public.submit_card_guess(:'pb', :'card','ELMAS') as third \gset
select test.eq(jsonb_array_length(:'third'::jsonb->'hints'),1,'hint_after_third_wrong');
select test.as_user(:C);
select public.get_card(:'pc', :'card') as viewc \gset
select test.ok(position('MELEK' in :'viewc')=0 and position('MASAL' in :'viewc')=0,'others_see_patterns_not_text');
select test.eq(jsonb_array_length(:'viewc'::jsonb->'me'->'hints'),0,'hints_are_per_viewer');
select test.eq((public.submit_card_guess(:'pc', :'card','KALEM')->>'points')::int,10,'no_speed_bonus');
select test.eq((select status from public.cards where id=:'card'),'open','waits_for_remaining_eligible');
select test.as_user(:B);
select test.eq((public.submit_card_guess(:'pb', :'card','KALEM')->>'points')::int,5,'fourth_attempt_points');
select test.eq((select status from public.cards where id=:'card'),'closed','late_joiner_can_play_but_does_not_block_close');
select test.eq((public.get_card(:'pb', :'card')->>'word'),'KALEM','closed_reveals_word');
select test.eq((select drawer_points from public.cards where id=:'card'),4,'drawer_points_two_per_solver');
select test.as_user(:D);
select public.leave_circle(:'pd', :'cid');
select version as after_leave from public.circles where id=:'cid' \gset
select test.raises(format('select public.submit_card_guess(%L,%L,%L)', :'pd', :'card','KALEM'), 'NOT_IN_CIRCLE','departed_member_cannot_guess');
select test.eq((select version from public.circles where id=:'cid'),:'after_leave'::bigint,'departed_guess_does_not_bump');

-- Ayrılan kişinin bitmemiş tahmini kalanı bekletmez.
select test.as_user(:A);
select public.start_card(:'pa', :'cid')->>'card_id' as card2 \gset
update private.card_secrets set options=jsonb_build_array(jsonb_build_object('word','KAPLAN','difficulty',2,'custom_owner',null)) where card_id=:'card2';
select public.choose_card_word(:'pa', :'card2',0);
select public.submit_card_drawing(:'pa', :'card2','{"v":1,"d":0,"s":[]}');
-- Yeniden katılan üye kart hâlâ açıkken ayrılır; yetkisiz tahmin yine no-op.
select test.as_user(:D);
select public.request_join(:'tok', :'pd')->>'request_id' as rd2 \gset
select test.as_user(:A);
select public.decide_request(:'pa', :'rd2', true);
select test.as_user(:D);
select public.leave_circle(:'pd', :'cid');
select version as v_departed from public.circles where id=:'cid' \gset
select test.raises(format('select public.submit_card_guess(%L,%L,%L)', :'pd', :'card2','KAPLAN'),'NOT_IN_CIRCLE','departed_member_cannot_guess_open_card');
select test.eq((select version from public.circles where id=:'cid'),:'v_departed'::bigint,'open_card_departed_guess_has_no_effect');

-- İkinci ipucu sadece uzun kelimede, yalnızca tahmini yapan kişiye.
insert into private.dictionary(word) values ('KARTAL'),('KARPUZ'),('MANDAL'),('YASTIK') on conflict do nothing;
select test.as_user(:B);
select public.submit_card_guess(:'pb', :'card2','KARTAL');
select public.submit_card_guess(:'pb', :'card2','KARPUZ');
select public.submit_card_guess(:'pb', :'card2','MANDAL');
select public.submit_card_guess(:'pb', :'card2','YASTIK');
select public.submit_card_guess(:'pb', :'card2','MAYMUN') as fifth \gset
select test.eq(jsonb_array_length(:'fifth'::jsonb->'hints'),2,'second_hint_after_fifth_wrong_only_long_words');
select public.submit_card_guess(:'pb', :'card2','KAPLAN');
select test.as_user(:C);
select public.leave_circle(:'pc', :'cid');
select test.eq((select status from public.cards where id=:'card2'),'closed','card_closes_when_remaining_eligible_done_after_member_leaves');
select test.as_user(:A);
select test.ok(public.get_card(:'pa', :'card')::text like '%"former": true%','departed_member_shown_as_former');

-- Gizle/geri getir/sil; kapatılmış kart tekrar oynatılmamalı.
select test.as_user(:B);
select public.hide_card(:'pb', :'card');
select test.raises(format('select public.get_card(%L,%L)', :'pb', :'card'),'NOT_OWNER','hide_card_hides_for_members');
select test.raises(format('select public.restore_card(%L,%L)', :'pb', :'card'),'NOT_OWNER','restore_by_owner_only');
select test.as_user(:A);
select public.restore_card(:'pa', :'card');
select test.eq((select status from public.cards where id=:'card'),'closed','restore_closed_card_stays_closed');
select test.as_user(:B);
select test.raises(format('select public.delete_card(%L,%L)', :'pb', :'card'),'NOT_OWNER','delete_by_drawer_or_owner');
select test.as_user(:A);
select public.delete_card(:'pa', :'card');
select test.ok(not exists(select 1 from public.cards where id=:'card'),'owner_deletes_card');
select test.ok(not exists(select 1 from private.card_strokes where card_id=:'card'),'delete_cascades_strokes');
select test.ok(not exists(select 1 from public.card_guesses where card_id=:'card'),'delete_cascades_guesses');

-- Açılıştaki üye ayrılıp yeniden katılırsa da kapanmayı yeniden bekletmez.
select test.as_user(:C);
select public.request_join(:'tok', :'pc')->>'request_id' as rc3 \gset
select test.as_user(:A);
select public.decide_request(:'pa', :'rc3', true);
select public.start_card(:'pa', :'cid')->>'card_id' as rejoin_card \gset
update private.card_secrets set options=jsonb_build_array(jsonb_build_object('word','KALEM','difficulty',1,'custom_owner',null)) where card_id=:'rejoin_card';
select public.choose_card_word(:'pa', :'rejoin_card',0);
select public.submit_card_drawing(:'pa', :'rejoin_card','{"v":1,"d":0,"s":[]}');
select test.as_user(:C);
select public.leave_circle(:'pc', :'cid');
select public.request_join(:'tok', :'pc')->>'request_id' as rc4 \gset
select test.as_user(:A);
select public.decide_request(:'pa', :'rc4', true);
select test.as_user(:C);
select test.eq((public.get_card(:'pc', :'rejoin_card')->'me'->>'is_eligible')::boolean,false,'rejoining_member_no_longer_eligible');
select test.eq(public.submit_card_guess(:'pc', :'rejoin_card','MELEK')->>'status','ok','rejoining_member_can_play');
select test.as_user(:B);
select public.submit_card_guess(:'pb', :'rejoin_card','KALEM');
select test.eq((select status from public.cards where id=:'rejoin_card'),'closed','rejoining_member_does_not_block_close');

-- 48 saat sınırı: son anda tahmin reddedilir, okuma kartı kapatır.
select test.as_user(:A);
select public.start_card(:'pa', :'cid')->>'card_id' as expiry_card \gset
update private.card_secrets set options=jsonb_build_array(jsonb_build_object('word','KALEM','difficulty',1,'custom_owner',null)) where card_id=:'expiry_card';
select public.choose_card_word(:'pa', :'expiry_card',0);
select public.submit_card_drawing(:'pa', :'expiry_card','{"v":1,"d":0,"s":[]}');
select test.set_now('2030-01-03 12:01:40+00');
select test.as_user(:B);
select test.raises(format('select public.submit_card_guess(%L,%L,%L)', :'pb', :'expiry_card','KALEM'),'WRONG_STATUS','guess_at_deadline_rejected');
select test.eq(public.get_card(:'pb', :'expiry_card')->>'status','closed','card_closes_at_48_hours');
select test.set_now('2030-01-01 12:01:40+00');
select test.as_user(:A);

-- Özel kelimenin sahibi izleyicidir; tahmin kapanışında beklenmez.
select test.as_user(:B);
select public.add_circle_word(:'pb', :'cid','MASAL');
select test.as_user(:A);
select public.start_card(:'pa', :'cid')->>'card_id' as card3 \gset
update private.card_secrets set options=jsonb_build_array(jsonb_build_object('word','MASAL','difficulty',2,'custom_owner',:'pb'::uuid)) where card_id=:'card3';
select public.choose_card_word(:'pa', :'card3',0);
select test.eq((select watcher_profile_id from public.cards where id=:'card3'),:'pb'::uuid,'custom_word_owner_becomes_watcher');
select public.submit_card_drawing(:'pa', :'card3','{"v":1,"d":0,"s":[]}');
select test.eq((select count(*)::int from public.card_eligible where card_id=:'card3'),1,'eligible_excludes_drawer_and_watcher');
select test.as_user(:B);
select test.raises(format('select public.submit_card_guess(%L,%L,%L)', :'pb', :'card3','MASAL'),'NOT_GUESSER','watcher_cannot_guess');
select test.as_user(:C);
select public.submit_card_guess(:'pc', :'card3','KALEM');
select public.submit_card_guess(:'pc', :'card3','MELEK');
select public.submit_card_guess(:'pc', :'card3','ELMAS');
select public.submit_card_guess(:'pc', :'card3','ASLAN');
select public.submit_card_guess(:'pc', :'card3','ARABA') as fifth_short \gset
select test.eq(jsonb_array_length(:'fifth_short'::jsonb->'hints'),1,'no_second_hint_for_short_word');
select public.submit_card_guess(:'pc', :'card3','MASAL');
select test.eq((select status from public.cards where id=:'card3'),'closed','card_closes_when_all_eligible_done');
select test.eq((public.get_card(:'pc', :'card3')->>'watcher_points')::int,1,'watcher_gets_point_per_solver');

-- Çizen ayrıldıktan sonra da kendi kartını silebilir.
select test.as_user(:A);
select public.leave_circle(:'pa', :'cid');
select public.delete_card(:'pa', :'card3');
select test.ok(not exists(select 1 from public.cards where id=:'card3'),'departed_drawer_can_delete_own_card');
select test.as_user(:B);
select test.eq((select owner_profile_id from public.circles where id=:'cid'), :'pb'::uuid,'ownership_passed_after_drawer_leaves');

-- Profil silme, çizim/cihaz/tahminleri siler ve sahipliği devreder.
select public.start_card(:'pb', :'cid')->>'card_id' as card4 \gset
update private.card_secrets set options=jsonb_build_array(jsonb_build_object('word','KALEM','difficulty',1,'custom_owner',null)) where card_id=:'card4';
select public.choose_card_word(:'pb', :'card4',0);
select public.submit_card_drawing(:'pb', :'card4','{"v":1,"d":0,"s":[]}');
select test.as_user(:C);
select public.submit_card_guess(:'pc', :'card4','MELEK');
select public.start_card(:'pc', :'cid')->>'card_id' as card5 \gset
update private.card_secrets set options=jsonb_build_array(jsonb_build_object('word','KALEM','difficulty',1,'custom_owner',null)) where card_id=:'card5';
select public.choose_card_word(:'pc', :'card5',0);
select public.submit_card_drawing(:'pc', :'card5','{"v":1,"d":0,"s":[]}');
select test.as_user(:B);
select public.submit_card_guess(:'pb', :'card5','MASAL');
select public.delete_my_profile(:'pb');
select test.ok(not exists(select 1 from public.cards where id=:'card4'),'delete_profile_cascades_cards');
select test.ok(not exists(select 1 from public.card_guesses where profile_id=:'pb'),'delete_profile_cascades_guesses');
select test.ok(not exists(select 1 from public.profile_devices where profile_id=:'pb'),'delete_profile_cascades_devices');
select test.eq((select owner_profile_id from public.circles where id=:'cid'),:'pc'::uuid,'delete_profile_of_owner_moves_ownership');

rollback;
