-- Kural: public şemasında p_profile_id alan her fonksiyon, profilin çağıran cihaza bağlı
-- olduğunu private.acting_profile(p_profile_id) ile denetler. Sonraki göçleri de kapsar.
begin;

create function pg_temp.unguarded() returns text language sql as $$
  select coalesce(string_agg(p.oid::regprocedure::text, ', ' order by p.proname), '')
    from pg_proc p
   where p.pronamespace = 'public'::regnamespace
     and 'p_profile_id' = any(p.proargnames)
     and regexp_replace(p.prosrc, '--[^\n]*', '', 'g') !~ 'private\.acting_profile\(p_profile_id\)'
$$;

-- every_child_rpc_checks_profile
select test.eq(pg_temp.unguarded(), '', 'every_child_rpc_checks_profile');

-- rule_catches_unguarded_function: denetimin yalnızca yorumda geçmesi yetmez
create function public.guard_probe(p_profile_id uuid) returns void language plpgsql as $$
begin
  -- private.acting_profile(p_profile_id)
  return;
end $$;
select test.eq(pg_temp.unguarded(), 'guard_probe(uuid)', 'rule_catches_unguarded_function');
rollback;
