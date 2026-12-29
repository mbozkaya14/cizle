-- Test yardımcıları. Yalnızca yerel testte yüklenir.
create schema if not exists test;

create or replace function test.as_user(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated', 'is_anonymous', true)::text, true)
$$;

-- E-postayla giriş yapmış yetişkin (ebeveyn) oturumu.
create or replace function test.as_adult(p_uid uuid, p_email text) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated', 'is_anonymous', false, 'email', p_email)::text, true)
$$;

create or replace function test.set_now(p_ts timestamptz) returns void language sql as $$
  select set_config('cizle.fake_now', p_ts::text, true)
$$;

create or replace function test.eq(actual anyelement, expected anyelement, label text) returns void
language plpgsql as $$
begin
  if actual is distinct from expected then
    raise exception 'TEST FAIL: %: % <> %', label, actual, expected;
  end if;
end $$;

create or replace function test.ok(cond boolean, label text) returns void language plpgsql as $$
begin
  if cond is not true then raise exception 'TEST FAIL: %', label; end if;
end $$;

-- p_sql çalıştırıldığında p_code mesajlı bir hata bekler.
create or replace function test.raises(p_sql text, p_code text, label text) returns void
language plpgsql as $$
declare msg text;
begin
  begin
    execute p_sql;
  exception when others then
    msg := sqlerrm;
    if msg = p_code or msg like p_code || '%' then return; end if;
    raise exception 'TEST FAIL: %: beklenen %, gelen %', label, p_code, msg;
  end;
  raise exception 'TEST FAIL: %: hata bekleniyordu (%)', label, p_code;
end $$;
