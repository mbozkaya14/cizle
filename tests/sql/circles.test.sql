\set A '''00000000-0000-0000-0000-00000000000a'''
\set B '''00000000-0000-0000-0000-00000000000b'''
\set C '''00000000-0000-0000-0000-00000000000c'''
\set D '''00000000-0000-0000-0000-00000000000d'''
\set N '''00000000-0000-0000-0000-0000000000f1'''
begin;
select test.set_now('2030-01-01 12:00:00+00');

-- p_i numaralı cihazda yeni bir profil oluşturur ve o cihazın oturumunda kalır.
create function pg_temp.prof(p_i int, p_nick text) returns uuid language plpgsql as $$
begin
  perform test.as_user(('20000000-0000-0000-0000-' || lpad(p_i::text, 12, '0'))::uuid);
  return (public.create_profile(p_nick, '#112233') ->> 'profile_id')::uuid;
end $$;

select test.as_user(:A);
select public.create_profile('Ayşe', '#ff8800') ->> 'profile_id' as pa \gset
select test.as_user(:B);
select public.create_profile('Deniz', '#00aa00') ->> 'profile_id' as pb \gset
select test.as_user(:C);
select public.create_profile('Can', '#0000ff') ->> 'profile_id' as pc \gset

-- tablolara doğrudan erişim yok
select test.raises($$ set local role authenticated; select * from public.circles $$, 'permission denied%', 'authenticated_cannot_select_circles');
reset role;
select test.raises($$ set local role authenticated; select * from public.circle_members $$, 'permission denied%', 'authenticated_cannot_select_members');
reset role;
select test.raises($$ set local role authenticated; select * from public.circle_requests $$, 'permission denied%', 'authenticated_cannot_select_requests');
reset role;
select test.raises(format($$ set local role anon; select public.create_circle(%L, 'X', null) $$, :'pa'), 'permission denied%', 'anon_cannot_create_circle');
reset role;

-- create_circle_owner_is_member
select test.as_user(:A);
select public.create_circle(:'pa', '  Ailem ', '🐯') as cc \gset
select (:'cc'::jsonb ->> 'circle_id') as cid, (:'cc'::jsonb ->> 'invite_token') as tok \gset
select test.eq((:'cc'::jsonb ->> 'invite_expires_at')::timestamptz, '2030-01-02 12:00:00+00'::timestamptz, 'invite_lasts_24_hours');
select test.ok(length(:'tok') >= 32, 'invite_token_is_long');
select public.get_circle_state(:'pa', :'cid') as st \gset
select test.eq(:'st'::jsonb -> 'circle', jsonb_build_object('id', :'cid'::uuid, 'name', 'Ailem', 'emoji', '🐯', 'owner_profile_id', :'pa'::uuid,
  'invite_token', :'tok', 'invite_expires_at', '2030-01-02 12:00:00+00'::timestamptz), 'state_circle_for_owner');
select test.eq(:'st'::jsonb -> 'members', jsonb_build_array(jsonb_build_object('profile_id', :'pa'::uuid, 'nickname', 'Ayşe', 'color', '#ff8800', 'is_me', true, 'is_owner', true)), 'create_circle_owner_is_member');
select test.eq((:'st'::jsonb ->> 'can_approve')::boolean, true, 'owner_can_approve');
select test.raises(format($$ select public.create_circle(%L, '   ', null) $$, :'pa'), 'INVALID_NAME', 'circle_name_empty');
select test.raises(format($$ select public.create_circle(%L, %L, null) $$, :'pa', repeat('a', 25)), 'INVALID_NAME', 'circle_name_too_long');
select test.raises(format($$ select public.create_circle(%L, 'X', 'ara beni') $$, :'pa'), 'INVALID_EMOJI', 'emoji_cannot_carry_text');
select test.raises(format($$ select public.create_circle(%L, 'X', 'ş') $$, :'pa'), 'INVALID_EMOJI', 'emoji_cannot_be_turkish_letter');
select test.raises(format($$ select public.create_circle(%L, 'X', null) $$, :'pb'), 'NOT_YOUR_PROFILE', 'create_circle_foreign_profile');
select test.eq(private.clean_emoji('👩‍👩‍👧‍👦'), '👩‍👩‍👧‍👦', 'emoji_family_sequence_ok');
select test.eq(private.clean_emoji('  '), null, 'emoji_optional');

-- preview_shows_only_name_and_emoji: giriş yapmadan da çağrılır
set local role anon;
select public.get_circle_preview(:'tok') as pv \gset
reset role;
select test.eq(:'pv'::jsonb, '{"name":"Ailem","emoji":"🐯"}'::jsonb, 'preview_shows_only_name_and_emoji');

-- join_request_pending_until_approved
select test.as_user(:B);
select public.request_join(:'tok', :'pb') as rj \gset
select :'rj'::jsonb ->> 'request_id' as rb \gset
select test.eq(:'rj'::jsonb ->> 'status', 'pending', 'join_request_pending');
select test.eq(:'rj'::jsonb ->> 'circle_id', :'cid', 'join_request_returns_circle_id');
select test.eq(public.request_join(:'tok', :'pb') ->> 'request_id', :'rb', 'join_request_is_idempotent');
select test.raises(format($$ select public.get_circle_state(%L, %L) $$, :'pb', :'cid'), 'NOT_IN_CIRCLE', 'join_request_pending_until_approved');
select test.eq(public.list_my_circles(:'pb'), '[]'::jsonb, 'pending_circle_not_listed');
select test.eq(private.can_use_topic('circle:' || :'cid'), false, 'pending_requester_cannot_listen');

-- owner_approves_join
select test.as_user(:A);
select test.eq(public.list_requests(:'pa', :'cid'), jsonb_build_array(jsonb_build_object('id', :'rb'::uuid, 'kind', 'join', 'nickname', 'Deniz',
  'matched', false, 'created_at', '2030-01-01 12:00:00+00'::timestamptz)), 'owner_lists_requests');
select test.eq((public.get_circle_state(:'pa', :'cid') ->> 'pending_request_count')::int, 1, 'owner_sees_pending_count');
select test.eq((public.list_my_circles(:'pa') -> 0 ->> 'pending_requests')::int, 1, 'owner_list_shows_pending');
select public.decide_request(:'pa', :'rb', true);
select test.raises(format($$ select public.decide_request(%L, %L, false) $$, :'pa', :'rb'), 'REQUEST_NOT_FOUND', 'request_decided_once');
select test.raises(format($$ select public.decide_request(%L, gen_random_uuid(), true) $$, :'pa'), 'REQUEST_NOT_FOUND', 'unknown_request');
select test.as_user(:B);
select public.get_circle_state(:'pb', :'cid') as sb \gset
select test.eq(jsonb_array_length(:'sb'::jsonb -> 'members'), 2, 'owner_approves_join');
select test.eq(:'sb'::jsonb -> 'circle' -> 'invite_token', 'null'::jsonb, 'invite_token_hidden_from_members');
select test.eq((:'sb'::jsonb ->> 'can_approve')::boolean, false, 'member_cannot_approve');
select test.eq(public.request_join(:'tok', :'pb') ->> 'status', 'member', 'join_again_when_member');
select test.eq(public.list_my_circles(:'pb'), jsonb_build_array(jsonb_build_object('id', :'cid'::uuid, 'name', 'Ailem', 'emoji', '🐯',
  'is_owner', false, 'member_count', 2, 'pending_requests', 0, 'open_cards_to_play', 0)), 'list_my_circles_shape');

-- non_approver_cannot_list_requests, reddedilen istek üyelik açmaz
select test.as_user(:C);
select public.request_join(:'tok', :'pc') ->> 'request_id' as rc \gset
select test.raises(format($$ select public.list_requests(%L, %L) $$, :'pc', :'cid'), 'NOT_APPROVER', 'outsider_cannot_list_requests');
select test.raises(format($$ select public.decide_request(%L, %L, true) $$, :'pc', :'rc'), 'NOT_APPROVER', 'requester_cannot_approve_self');
select test.as_user(:B);
select test.raises(format($$ select public.list_requests(%L, %L) $$, :'pb', :'cid'), 'NOT_APPROVER', 'non_approver_cannot_list_requests');
select test.raises(format($$ select public.decide_request(%L, %L, true) $$, :'pb', :'rc'), 'NOT_APPROVER', 'non_approver_cannot_decide');
select test.eq((public.get_circle_state(:'pb', :'cid') ->> 'pending_request_count')::int, 0, 'member_does_not_see_pending_count');
select test.as_user(:A);
select public.decide_request(:'pa', :'rc', false);
select test.as_user(:C);
select test.raises(format($$ select public.get_circle_state(%L, %L) $$, :'pc', :'cid'), 'NOT_IN_CIRCLE', 'rejected_join_gives_no_access');

-- circle_topic_member_only: üye dinler, kimse bu kanala yayın yapamaz (serbest mesaj kapısı olmasın)
select test.eq(private.can_use_topic('circle:' || :'cid'), false, 'circle_topic_outsider');
select test.as_user(:B);
select test.eq(private.can_use_topic('circle:' || :'cid'), true, 'circle_topic_member_only');
insert into realtime.messages(id, topic, event) values (-1, 'circle:' || :'cid', 'state_changed');
select set_config('realtime.topic', 'circle:' || :'cid', true);
set local role authenticated;
select count(*)::int as seen from realtime.messages where id = -1 \gset
reset role;
select test.eq(:seen, 1, 'member_can_receive');
select test.raises(format($$ set local role authenticated; insert into realtime.messages(id, topic, event) values (-2, %L, 'merhaba') $$, 'circle:' || :'cid'),
  'new row violates row-level security%', 'member_cannot_broadcast_on_circle');
reset role;
select public.create_room('Deniz', '#00aa00') ->> 'room_id' as room \gset
select set_config('realtime.topic', 'room:' || :'room', true);
set local role authenticated;
insert into realtime.messages(id, topic, event) values (-3, 'room:' || :'room', 'stroke');
reset role;

-- circle_bump
select test.ok(exists(select 1 from realtime.sent_log where topic = 'circle:' || :'cid' and event = 'state_changed' and private), 'circle_bump_sends_state_changed');

-- recovery_typed_nickname_matches_case_insensitive, approved_recovery_links_new_device
select test.as_user(:N);
select public.request_recovery(:'tok', ' deniz ') as rr \gset
select :'rr'::jsonb ->> 'request_id' as rn \gset
select test.eq(:'rr'::jsonb, jsonb_build_object('request_id', :'rn'::uuid, 'circle_id', :'cid'::uuid), 'recovery_does_not_reveal_match');
select test.raises(format($$ select public.request_recovery(%L, '') $$, :'tok'), 'INVALID_NICKNAME', 'recovery_requires_nickname');
select test.eq(public.list_my_profiles(), '[]'::jsonb, 'recovery_pending_links_nothing');
select test.as_user(:A);
select test.eq((public.list_requests(:'pa', :'cid') -> 0) - 'created_at', jsonb_build_object('id', :'rn'::uuid, 'kind', 'recovery', 'nickname', 'deniz', 'matched', true), 'recovery_typed_nickname_matches_case_insensitive');
select public.decide_request(:'pa', :'rn', true);
select test.as_user(:N);
select test.eq(public.list_my_profiles() -> 0 ->> 'id', :'pb', 'approved_recovery_links_new_device');
select test.eq((public.get_circle_state(:'pb', :'cid') -> 'circle' ->> 'name'), 'Ailem', 'recovered_device_sees_circle');

-- recovery_without_match_flags_no_match; aynı cihaz yazımı düzeltince aynı istek güncellenir
select test.as_user(:D);
select public.request_recovery(:'tok', 'Yok Böyle') ->> 'request_id' as rd \gset
select test.as_user(:A);
select test.eq((public.list_requests(:'pa', :'cid') -> 0 ->> 'matched')::boolean, false, 'recovery_without_match_flags_no_match');
select test.raises(format($$ select public.decide_request(%L, %L, true) $$, :'pa', :'rd'), 'NO_MATCH', 'recovery_without_match_cannot_be_approved');
select test.as_user(:D);
select test.eq(public.request_recovery(:'tok', 'DENİZ') ->> 'request_id', :'rd', 'recovery_retry_updates_same_request');
select test.as_user(:A);
select test.eq((public.list_requests(:'pa', :'cid') -> 0 ->> 'matched')::boolean, true, 'recovery_retry_rematches');
-- cihaz bu arada kodla bağlandıysa onay hata vermez
select test.as_user(:B);
select public.create_link_code(:'pb') ->> 'code' as code \gset
select test.as_user(:D);
select public.redeem_link_code(:'code');
select test.as_user(:A);
select public.decide_request(:'pa', :'rd', true);
select test.eq((select count(*)::int from public.profile_devices where user_id = :D), 1, 'recovery_of_already_linked_device_ok');

-- expired_or_revoked_invite_invalid
select test.as_user(:B);
select test.raises(format($$ select public.renew_invite(%L, %L) $$, :'pb', :'cid'), 'NOT_OWNER', 'renew_by_owner_only');
select test.raises(format($$ select public.revoke_invite(%L, %L) $$, :'pb', :'cid'), 'NOT_OWNER', 'revoke_by_owner_only');
select test.set_now('2030-01-02 12:00:01+00');
select test.raises(format($$ select public.get_circle_preview(%L) $$, :'tok'), 'INVITE_INVALID', 'expired_invite_preview');
select test.as_user(:C);
select test.raises(format($$ select public.request_join(%L, %L) $$, :'tok', :'pc'), 'INVITE_INVALID', 'expired_invite_join');
select test.raises(format($$ select public.request_recovery(%L, 'Can') $$, :'tok'), 'INVITE_INVALID', 'expired_invite_recovery');
select test.raises($$ select public.get_circle_preview(null) $$, 'INVITE_INVALID', 'null_invite');
select test.as_user(:A);
select public.renew_invite(:'pa', :'cid') ->> 'invite_token' as tok2 \gset
select test.ok(:'tok2' <> :'tok', 'renew_changes_token');
select test.eq(public.get_circle_preview(:'tok2') ->> 'name', 'Ailem', 'renewed_invite_works');
select public.revoke_invite(:'pa', :'cid');
select test.raises(format($$ select public.get_circle_preview(%L) $$, :'tok2'), 'INVITE_INVALID', 'expired_or_revoked_invite_invalid');

-- owner_fallback_after_7_days
select public.renew_invite(:'pa', :'cid') ->> 'invite_token' as tok3 \gset
select test.as_user(:C);
select public.request_join(:'tok3', :'pc') ->> 'request_id' as rc2 \gset
select test.set_now('2030-01-09 12:00:00+00');
select test.as_user(:B);
select test.eq((public.get_circle_state(:'pb', :'cid') ->> 'can_approve')::boolean, false, 'no_fallback_before_7_days');
select test.set_now('2030-01-09 12:01:01+00');
select test.eq((public.get_circle_state(:'pb', :'cid') ->> 'can_approve')::boolean, true, 'fallback_after_7_days');
select public.decide_request(:'pb', :'rc2', true);
select test.raises(format($$ select public.renew_invite(%L, %L) $$, :'pb', :'cid'), 'NOT_OWNER', 'fallback_is_only_for_requests');
select test.as_user(:C);
select test.eq((public.get_circle_state(:'pc', :'cid') ->> 'can_approve')::boolean, false, 'fallback_only_oldest_member');
-- en eski üye de 7 gündür yoksa sıradaki görülen üye onaylar
select test.set_now('2030-01-20 12:00:00+00');
select test.eq((public.get_circle_state(:'pc', :'cid') ->> 'can_approve')::boolean, true, 'fallback_skips_absent_members');
select test.as_user(:A);
select test.eq((public.get_circle_state(:'pa', :'cid') ->> 'can_approve')::boolean, true, 'returning_owner_can_approve');
select test.as_user(:C);
select test.eq((public.get_circle_state(:'pc', :'cid') ->> 'can_approve')::boolean, false, 'owner_fallback_after_7_days');

-- transfer ve remove_member_by_owner_only
select test.raises(format($$ select public.transfer_circle_owner(%L, %L, %L) $$, :'pc', :'cid', :'pc'), 'NOT_OWNER', 'transfer_by_owner_only');
select test.raises(format($$ select public.remove_member(%L, %L, %L) $$, :'pc', :'cid', :'pb'), 'NOT_OWNER', 'remove_member_by_owner_only');
select test.as_user(:A);
select test.raises(format($$ select public.remove_member(%L, %L, %L) $$, :'pa', :'cid', :'pa'), 'MEMBER_NOT_FOUND', 'owner_cannot_remove_self');
select test.raises(format($$ select public.transfer_circle_owner(%L, %L, gen_random_uuid()) $$, :'pa', :'cid'), 'MEMBER_NOT_FOUND', 'transfer_to_member_only');
select public.remove_member(:'pa', :'cid', :'pc');
select test.raises(format($$ select public.remove_member(%L, %L, %L) $$, :'pa', :'cid', :'pc'), 'MEMBER_NOT_FOUND', 'remove_twice');
select test.as_user(:C);
select test.raises(format($$ select public.get_circle_state(%L, %L) $$, :'pc', :'cid'), 'NOT_IN_CIRCLE', 'removed_member_loses_access');
select test.eq(private.can_use_topic('circle:' || :'cid'), false, 'removed_member_cannot_listen');

-- çıkarılan üye yeniden istek gönderip onaylanabilir
select test.as_user(:A);
select public.renew_invite(:'pa', :'cid') ->> 'invite_token' as tok4 \gset
select test.as_user(:C);
select public.request_join(:'tok4', :'pc') ->> 'request_id' as rc3 \gset
select test.as_user(:A);
select public.decide_request(:'pa', :'rc3', true);
select test.eq(jsonb_array_length(public.get_circle_state(:'pa', :'cid') -> 'members'), 3, 'removed_member_can_rejoin');

-- eşleşen üye istekten sonra ayrılırsa kurtarma onaylanamaz
select test.as_user('00000000-0000-0000-0000-0000000000f2');
select public.request_recovery(:'tok4', 'can') ->> 'request_id' as rx \gset
select test.as_user(:C);
select public.leave_circle(:'pc', :'cid');
select test.raises(format($$ select public.leave_circle(%L, %L) $$, :'pc', :'cid'), 'NOT_IN_CIRCLE', 'leave_twice');
select test.as_user(:A);
select test.raises(format($$ select public.decide_request(%L, %L, true) $$, :'pa', :'rx'), 'NO_MATCH', 'recovery_of_departed_member_rejected');

-- leave_by_owner_transfers_ownership; son üye ayrılınca davet de kapanır
select public.leave_circle(:'pa', :'cid');
select test.eq((select owner_profile_id from public.circles where id = :'cid'), :'pb'::uuid, 'leave_by_owner_transfers_ownership');
select test.as_user(:B);
select public.leave_circle(:'pb', :'cid');
select test.eq((select owner_profile_id from public.circles where id = :'cid'), null::uuid, 'empty_circle_is_kept_without_owner');
select test.raises(format($$ select public.get_circle_preview(%L) $$, :'tok4'), 'INVITE_INVALID', 'empty_circle_closes_invite');

-- recovery_ambiguous_nickname_is_no_match: aynı adlı iki üye varsa yanlış profile bağlanmasın
do $$
declare o uuid; x uuid; cid uuid; tok text; r jsonb; rid uuid;
begin
  o := pg_temp.prof(1, 'Ali');
  r := public.create_circle(o, 'İki Ali', null);
  cid := (r ->> 'circle_id')::uuid; tok := r ->> 'invite_token';
  x := pg_temp.prof(2, 'ALİ');
  rid := (public.request_join(tok, x) ->> 'request_id')::uuid;
  perform test.as_user('20000000-0000-0000-0000-000000000001');
  perform public.decide_request(o, rid, true);
  perform test.as_user('20000000-0000-0000-0000-000000000003');
  perform public.request_recovery(tok, 'ali');
  perform test.as_user('20000000-0000-0000-0000-000000000001');
  perform test.eq((public.list_requests(o, cid) -> 0 ->> 'matched')::boolean, false, 'recovery_ambiguous_nickname_is_no_match');
end $$;

-- circle_full_at_12: istek anında ve onay anında
do $$
declare o uuid; x uuid; y uuid; cid uuid; tok text; r jsonb; rid uuid; rx uuid;
begin
  o := pg_temp.prof(100, 'K0');
  r := public.create_circle(o, 'Kalabalık', '⚽');
  cid := (r ->> 'circle_id')::uuid; tok := r ->> 'invite_token';
  y := pg_temp.prof(150, 'Geç');
  rx := (public.request_join(tok, y) ->> 'request_id')::uuid;
  for i in 1..11 loop
    x := pg_temp.prof(100 + i, 'K' || i);
    rid := (public.request_join(tok, x) ->> 'request_id')::uuid;
    perform test.as_user('20000000-0000-0000-0000-000000000100');
    perform public.decide_request(o, rid, true);
  end loop;
  perform test.eq(jsonb_array_length(public.get_circle_state(o, cid) -> 'members'), 12, 'circle_holds_12');
  perform test.raises(format('select public.decide_request(%L, %L, true)', o, rx), 'CIRCLE_FULL', 'approve_checks_circle_full');
  x := pg_temp.prof(160, 'K13');
  perform test.raises(format('select public.request_join(%L, %L)', tok, x), 'CIRCLE_FULL', 'circle_full_at_12');
end $$;

-- profile_circle_limit_10: kurarken, isterken ve onay anında
do $$
declare o uuid; x uuid; tok text; r jsonb; rid uuid;
begin
  o := pg_temp.prof(200, 'Kurucu');
  r := public.create_circle(o, 'Hedef', null);
  tok := r ->> 'invite_token';
  x := pg_temp.prof(201, 'Gezgin');
  for i in 1..9 loop perform public.create_circle(x, 'Ç' || i, null); end loop;
  rid := (public.request_join(tok, x) ->> 'request_id')::uuid;
  perform public.create_circle(x, 'Ç10', null);
  perform test.raises(format('select public.create_circle(%L, %L, null)', x, 'Ç11'), 'PROFILE_CIRCLE_LIMIT', 'profile_circle_limit_10');
  perform test.as_user('20000000-0000-0000-0000-000000000200');
  perform test.raises(format('select public.decide_request(%L, %L, true)', o, rid), 'PROFILE_CIRCLE_LIMIT', 'approve_checks_profile_limit');
  perform public.decide_request(o, rid, false);
  perform test.as_user('20000000-0000-0000-0000-000000000201');
  perform test.raises(format('select public.request_join(%L, %L)', tok, x), 'PROFILE_CIRCLE_LIMIT', 'request_checks_profile_limit');
end $$;

-- ebeveyn oturumu çember işlemi yapamaz
select test.as_adult(:A, 'a@example.com');
select test.raises(format($$ select public.create_circle(%L, 'X', null) $$, :'pa'), 'CHILD_SESSION_REQUIRED', 'guardian_cannot_create_circle');
rollback;
