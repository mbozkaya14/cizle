\set A '''00000000-0000-0000-0000-00000000000a'''
\set B '''00000000-0000-0000-0000-00000000000b'''
\set C '''00000000-0000-0000-0000-00000000000c'''
\set D '''00000000-0000-0000-0000-00000000000d'''
\set E '''00000000-0000-0000-0000-00000000000e'''
\set F '''00000000-0000-0000-0000-00000000000f'''
begin;
select test.set_now('2030-01-01 12:00:00+00');

-- as_adult_claims (sonraki görevlerin kullandığı test yardımcısı)
select test.as_adult(:A, 'a@example.com');
select test.eq(auth.jwt() ->> 'email', 'a@example.com', 'as_adult_email');
select test.eq((auth.jwt() ->> 'is_anonymous')::boolean, false, 'as_adult_not_anonymous');
select test.as_user(:A);
select test.eq((auth.jwt() ->> 'is_anonymous')::boolean, true, 'as_user_anonymous');

-- cfg_keeps_old_and_adds_new_keys
select test.eq((private.cfg() ->> 'max_players')::int, 8, 'cfg_keeps_old_keys');
select test.eq((private.cfg() ->> 'device_max_profiles')::int, 6, 'cfg_device_max_profiles');
select test.eq(private.cfg() -> 'card_hint_after_wrong', '[3,5]'::jsonb, 'cfg_card_hint_after_wrong');
select test.eq(private.cfg() ->> 'quiet_tz', 'Europe/Istanbul', 'cfg_quiet_tz');

-- anon ve doğrudan tablo erişimi kapalı
select test.raises($$ set local role anon; select public.create_profile('X', '#112233') $$, 'permission denied%', 'anon_cannot_create_profile');
reset role;
select test.raises($$ set local role anon; select public.redeem_link_code('123456') $$, 'permission denied%', 'anon_cannot_redeem');
reset role;
select test.raises($$ set local role authenticated; select * from public.profiles $$, 'permission denied%', 'authenticated_cannot_select_profiles');
reset role;
select test.raises($$ set local role authenticated; select * from public.profile_devices $$, 'permission denied%', 'authenticated_cannot_select_profile_devices');
reset role;
select test.raises($$ set local role authenticated; select * from private.link_codes $$, 'permission denied%', 'authenticated_cannot_select_link_codes');
reset role;

-- create_profile_links_device
select public.create_profile('  Deniz ', '#FF8800') ->> 'profile_id' as pa \gset
select test.eq((select nickname || color from public.profiles where id = :'pa'), 'Deniz#ff8800', 'create_profile_cleans_input');
select test.eq((select user_id from public.profile_devices where profile_id = :'pa'), :A::uuid, 'create_profile_links_device');
select test.raises($$ select public.create_profile('  ', '#ff8800') $$, 'INVALID_NICKNAME', 'create_profile_empty_nickname');
select test.raises($$ select public.create_profile('Ali', 'red') $$, 'INVALID_COLOR', 'create_profile_bad_color');

-- list_my_profiles_only_this_device
select test.as_user(:B);
select public.create_profile('Ece', '#00aa00') ->> 'profile_id' as pb \gset
select test.eq(public.list_my_profiles(), jsonb_build_array(jsonb_build_object('id', :'pb'::uuid, 'nickname', 'Ece', 'color', '#00aa00')), 'list_my_profiles_only_this_device');
select test.as_user(:E);
select test.eq(public.list_my_profiles(), '[]'::jsonb, 'list_my_profiles_empty');

-- acting_profile_rejects_foreign_profile
select test.as_user(:B);
select test.raises(format($$ select private.acting_profile(%L) $$, :'pa'), 'NOT_YOUR_PROFILE', 'acting_profile_rejects_foreign_profile');
select test.raises($$ select private.acting_profile(null) $$, 'NOT_YOUR_PROFILE', 'acting_profile_rejects_null');
select test.raises(format($$ select public.create_link_code(%L) $$, :'pa'), 'NOT_YOUR_PROFILE', 'create_link_code_rejects_foreign_profile');
select test.raises(format($$ select public.forget_profile_on_device(%L) $$, :'pa'), 'NOT_YOUR_PROFILE', 'forget_rejects_foreign_profile');

-- acting_profile_updates_last_seen
select test.set_now('2030-01-01 12:01:00+00');
select test.as_user(:A);
select test.eq((private.acting_profile(:'pa')).nickname, 'Deniz', 'acting_profile_returns_profile');
select test.eq((select last_seen_at from public.profiles where id = :'pa'), '2030-01-01 12:01:00+00'::timestamptz, 'acting_profile_updates_last_seen');

-- link_code_six_digits_and_10_minutes
select public.create_link_code(:'pa') as lc \gset
select :'lc'::jsonb ->> 'code' as code1 \gset
select test.ok(:'code1' ~ '^[0-9]{6}$', 'link_code_six_digits');
select test.eq((:'lc'::jsonb ->> 'expires_at')::timestamptz, '2030-01-01 12:11:00+00'::timestamptz, 'link_code_10_minutes');

-- redeem_on_same_device_returns_profile: kodu harcamaz
select test.eq(public.redeem_link_code(:'code1') ->> 'profile_id', :'pa', 'redeem_on_same_device_returns_profile');

-- redeem_links_second_device_to_same_profile (boşluklu yazım da kabul edilir)
select test.as_user(:B);
select test.eq(public.redeem_link_code(' ' || left(:'code1', 3) || ' ' || right(:'code1', 3)),
               jsonb_build_object('status', 'ok', 'profile_id', :'pa'::uuid), 'redeem_links_second_device_to_same_profile');
select test.eq((private.acting_profile(:'pa')).id, :'pa'::uuid, 'second_device_can_act');
select test.eq(jsonb_array_length(public.list_my_profiles()), 2, 'second_device_lists_both');
-- yanıt kaybolup istek yinelenirse aynı sonuç döner
select test.eq(public.redeem_link_code(:'code1') ->> 'profile_id', :'pa', 'redeem_retry_is_idempotent');

-- link_code_single_use
select test.as_user(:C);
select test.eq(public.redeem_link_code(:'code1'), '{"status":"invalid","reason":"LINK_CODE_INVALID"}'::jsonb, 'link_code_single_use');
select test.eq((select count(*)::int from public.profile_devices where user_id = :C), 0, 'failed_redeem_links_nothing');

-- new_code_invalidates_previous
select test.as_user(:A);
select public.create_link_code(:'pa') ->> 'code' as code2 \gset
select public.create_link_code(:'pa') ->> 'code' as code3 \gset
select test.eq((select array_agg(code) from private.link_codes where profile_id = :'pa'), array[:'code3'], 'new_code_invalidates_previous');

-- link_code_expires: 10 dk + 1 sn
select test.set_now('2030-01-01 12:11:01+00');
select test.as_user(:E);
select test.eq(public.redeem_link_code(:'code3') ->> 'reason', 'LINK_CODE_INVALID', 'link_code_expires');

-- five_failures_then_too_many_attempts
select test.set_now('2030-01-01 13:00:00+00');
select test.as_user(:A);
select public.create_link_code(:'pa') ->> 'code' as code4 \gset
select test.as_user(:D);
select test.eq((select count(*)::int from generate_series(1, 5) i where public.redeem_link_code('yanlış' || i) ->> 'reason' = 'LINK_CODE_INVALID'), 5, 'five_failures_are_invalid');
select test.raises(format($$ select public.redeem_link_code(%L) $$, :'code4'), 'TOO_MANY_ATTEMPTS', 'sixth_attempt_blocked_even_if_correct');
select test.set_now('2030-01-01 13:09:59+00');
select test.raises(format($$ select public.redeem_link_code(%L) $$, :'code4'), 'TOO_MANY_ATTEMPTS', 'still_blocked_before_window_ends');
select test.as_user(:A);
select public.create_link_code(:'pa') ->> 'code' as code5 \gset
select test.set_now('2030-01-01 13:10:01+00');
select test.as_user(:D);
select test.eq(public.redeem_link_code(:'code5') ->> 'profile_id', :'pa', 'works_again_after_window');

-- device_profile_limit_6: hem yeni profil hem kod girme
select test.as_user(:C);
select count(public.create_profile('K' || i, '#123456')) from generate_series(1, 6) i;
select test.raises($$ select public.create_profile('K7', '#123456') $$, 'DEVICE_PROFILE_LIMIT', 'device_profile_limit_6');
select test.as_user(:A);
select public.create_link_code(:'pa') ->> 'code' as code6 \gset
select test.as_user(:C);
select test.raises(format($$ select public.redeem_link_code(%L) $$, :'code6'), 'DEVICE_PROFILE_LIMIT', 'redeem_respects_device_limit');
select test.as_user(:E);
select test.eq(public.redeem_link_code(:'code6') ->> 'profile_id', :'pa', 'limit_error_does_not_consume_code');

-- forget_profile_keeps_profile_for_other_devices
select test.as_user(:B);
select public.forget_profile_on_device(:'pa');
select test.eq(jsonb_array_length(public.list_my_profiles()), 1, 'forget_removes_from_this_device');
select test.raises(format($$ select private.acting_profile(%L) $$, :'pa'), 'NOT_YOUR_PROFILE', 'forgotten_device_cannot_act');
select test.as_user(:A);
select test.eq((private.acting_profile(:'pa')).id, :'pa'::uuid, 'forget_profile_keeps_profile_for_other_devices');

-- guardian_session_is_not_a_child_device: e-postalı oturum çocuk işlemi yapamaz, kod da harcanmaz
select test.as_user(:A);
select public.create_link_code(:'pa') ->> 'code' as code7 \gset
select test.as_adult(:F, 'f@example.com');
select test.raises($$ select public.create_profile('Anne', '#112233') $$, 'CHILD_SESSION_REQUIRED', 'guardian_cannot_create_profile');
select test.raises(format($$ select public.redeem_link_code(%L) $$, :'code7'), 'CHILD_SESSION_REQUIRED', 'guardian_cannot_redeem');
select test.raises($$ select public.list_my_profiles() $$, 'CHILD_SESSION_REQUIRED', 'guardian_cannot_list_profiles');
select test.as_adult(:A, 'a@example.com');
select test.raises(format($$ select private.acting_profile(%L) $$, :'pa'), 'CHILD_SESSION_REQUIRED', 'guardian_cannot_act_even_if_linked');
select set_config('request.jwt.claims', json_build_object('sub', :A, 'role', 'authenticated')::text, true);
select test.raises($$ select public.list_my_profiles() $$, 'CHILD_SESSION_REQUIRED', 'missing_anonymous_claim_rejected');
select test.as_user(:F);
select test.eq(public.redeem_link_code(:'code7') ->> 'profile_id', :'pa', 'guardian_rejection_does_not_consume_code');

-- forget_revokes_codes_created_on_this_device
select public.create_link_code(:'pa') ->> 'code' as code8 \gset
select public.forget_profile_on_device(:'pa');
select test.eq(public.redeem_link_code(:'code8') ->> 'reason', 'LINK_CODE_INVALID', 'forget_revokes_codes_created_on_this_device');

-- forget_keeps_codes_created_on_other_devices
select test.as_user(:A);
select public.create_link_code(:'pa') ->> 'code' as code9 \gset
select test.as_user(:E);
select public.forget_profile_on_device(:'pa');
select test.as_user(:F);
select test.eq(public.redeem_link_code(:'code9') ->> 'profile_id', :'pa', 'forget_keeps_codes_created_on_other_devices');
rollback;
