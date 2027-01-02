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
select public.start_card(:'pa',:'cid')->>'card_id' as card \gset
update private.card_secrets set options=jsonb_build_array(jsonb_build_object('word','KALEM','difficulty',1,'custom_owner',null)) where card_id=:'card';
select public.choose_card_word(:'pa',:'card',0);

-- Kayıt yalnızca sürümlü ve doğrulanmış çizgi verisi olabilir.
select version as v0 from public.circles where id=:'cid' \gset
select test.raises(format('select public.submit_card_drawing(%L,%L,%L::jsonb)',:'pa',:'card',x),'INVALID_RECORDING',label)
from (values
 ('{"v":1}','recording_requires_duration_and_strokes'),
 ('{"v":1,"d":0,"s":[],"message":"serbest metin"}','recording_rejects_extra_fields'),
 ('{"v":1,"d":90001,"s":[]}','recording_rejects_excess_duration'),
 ('{"v":1,"d":-1,"s":[]}','recording_rejects_negative_duration'),
 ('{"v":1,"d":0.5,"s":[]}','recording_rejects_fractional_duration'),
 ('{"v":1,"d":0,"s":null}','recording_requires_stroke_array'),
 ('{"v":1,"d":10,"s":["metin"]}','recording_rejects_nonobject_stroke'),
 ('{"v":1,"d":10,"s":[{"c":"red","w":0,"t":"pen","p":[0,0,0]}]}','recording_rejects_invalid_color'),
 ('{"v":1,"d":10,"s":[{"c":"#ffffff","w":3,"t":"pen","p":[0,0,0]}]}','recording_rejects_invalid_width'),
 ('{"v":1,"d":10,"s":[{"c":"#ffffff","w":0,"t":"other","p":[0,0,0]}]}','recording_rejects_invalid_tool'),
 ('{"v":1,"d":10,"s":[{"c":"#ffffff","w":0,"t":"pen","p":[0,0,0],"message":"metin"}]}','recording_rejects_extra_stroke_fields'),
 ('{"v":1,"d":10,"s":[{"c":"#ffffff","w":0,"t":"pen","p":[0,0]}]}','recording_requires_triplets'),
 ('{"v":1,"d":10,"s":[{"c":"#ffffff","w":0,"t":"pen","p":[0,0,"0"]}]}','recording_rejects_string_coordinate'),
 ('{"v":1,"d":10,"s":[{"c":"#ffffff","w":0,"t":"pen","p":[10001,0,0]}]}','recording_rejects_out_of_range_origin'),
 ('{"v":1,"d":10,"s":[{"c":"#ffffff","w":0,"t":"pen","p":[9999,0,0,2,0,1]}]}','recording_rejects_out_of_range_delta'),
 ('{"v":1,"d":10,"s":[{"c":"#ffffff","w":0,"t":"pen","p":[0,0,2,0,0,-1]}]}','recording_rejects_negative_time_delta'),
 ('{"v":1,"d":10,"s":[{"c":"#ffffff","w":0,"t":"pen","p":[0,0,10,0,0,1]}]}','recording_rejects_time_after_duration')
) as bad(x,label);
select test.eq((select version from public.circles where id=:'cid'),:'v0'::bigint,'invalid_recording_does_not_bump');
select test.eq((select status from public.cards where id=:'card'),'drawing','invalid_recording_leaves_drawing');
select test.ok(not exists(select 1 from private.card_strokes where card_id=:'card'),'invalid_recording_does_not_store');
select test.ok(not exists(select 1 from public.card_eligible where card_id=:'card'),'invalid_recording_does_not_create_eligible');
-- Aynı JSON.stringify biçiminde tam 204.800 ve 204.801 bayt.
-- 102.369 sayı, ilk x=10000; sonraki x/y/t farklarının tümü 0.
create temp table review_recordings(kind text primary key, data jsonb);
insert into review_recordings
select kind,jsonb_build_object('v',1,'d',10,'s',jsonb_build_array(
 jsonb_build_object('c','#FF8800','w',1,'t','pen','p',to_jsonb(array[10000,origin_y,0] || array_fill(0,array[102366])))))
from (values ('within',0),('over',10)) as sizes(kind,origin_y);
select test.ok((select octet_length(data::text)>204800 from review_recordings where kind='within'),'fixture_jsonb_text_above_limit');
select test.eq((select octet_length(replace(data::text,' ','')) from review_recordings where kind='within'),204800,'fixture_exact_size_matches_compact_js');
select test.eq((select octet_length(replace(data::text,' ','')) from review_recordings where kind='over'),204801,'fixture_one_byte_over_limit');
select test.raises(format('select public.submit_card_drawing(%L,%L,%L::jsonb)',:'pa',:'card',(select data from review_recordings where kind='over')),'DRAWING_TOO_LARGE','compact_record_over_limit_rejected');
select test.eq(public.submit_card_drawing(:'pa',:'card',(select data from review_recordings where kind='within'))->>'status','open','compact_record_within_limit_accepted');
select test.eq((select bytes from private.card_strokes where card_id=:'card'),204800,'stored_bytes_match_compact_json');
select test.as_user(:B);
select test.eq(public.get_card(:'pb',:'card')->'recording',(select data from review_recordings where kind='within'),'valid_recording_roundtrips');
rollback;
