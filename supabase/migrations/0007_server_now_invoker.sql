-- server_now giriş yapmadan da çağrılır (saat eşitleme ve keepalive). Ayrıcalık
-- gerektirmediği için SECURITY INVOKER olur ve private şemaya dokunmaz.
create or replace function public.server_now() returns timestamptz
language sql stable security invoker set search_path = '' as $$
  select coalesce(nullif(current_setting('cizle.fake_now', true), '')::timestamptz, clock_timestamp())
$$;
revoke all on function public.server_now() from public;
grant execute on function public.server_now() to anon, authenticated;
