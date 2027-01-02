-- Kural: public şemasında p_profile_id alan her fonksiyon, profilin çağıran cihaza bağlı
-- olduğunu private.acting_profile(p_profile_id) ile denetler. Sonraki göçleri de kapsar.
-- Bu bir kaynak kod kuralıdır; çağrının doğru sırada ve her yürütme yolunda
-- yapıldığını davranış testleri doğrular.
begin;

-- SQL/PLpgSQL kaynak metnini küçük bir sözcüksel taramayla kontrol et.
-- Yorum ve metin sabitleri çağrı sayılmaz; boşluk, büyük/küçük harf ve
-- geçerli tırnaklı tanımlayıcılar çağrıyı yanlışlıkla reddettirmemeli.
create function pg_temp.has_profile_guard(body text) returns boolean language plpgsql as $guard$
declare
  rest text := body;
  fragment text;
  token text;
  tag text;
  closing_pos integer;
  depth integer;
  tokens text[] := array[]::text[];
  n integer;
begin
  while length(rest) > 0 loop
    fragment := substring(rest from '^[[:space:]]+');
    if fragment is not null then
      rest := substr(rest, length(fragment) + 1);
      continue;
    end if;

    if left(rest, 2) = '--' then
      fragment := substring(rest from $rx$^--[^\r\n]*$rx$);
      rest := substr(rest, length(fragment) + 1);
      continue;
    elsif left(rest, 2) = '/*' then
      -- PostgreSQL iç içe blok yorumlarına da izin verir.
      depth := 1;
      rest := substr(rest, 3);
      while depth > 0 and length(rest) > 0 loop
        if left(rest, 2) = '/*' then
          depth := depth + 1;
          rest := substr(rest, 3);
        elsif left(rest, 2) = '*/' then
          depth := depth - 1;
          rest := substr(rest, 3);
        else
          rest := substr(rest, 2);
        end if;
      end loop;
      if depth <> 0 then return false; end if;
      continue;
    end if;

    -- Metin sabitlerini birer sözcük olarak işaretle; içeriğini asla tara.
    tag := substring(rest from $rx$^\$(?:[[:alpha:]_][[:alnum:]_]*)?\$$rx$);
    if tag is not null then
      rest := substr(rest, length(tag) + 1);
      closing_pos := strpos(rest, tag);
      if closing_pos = 0 then return false; end if;
      rest := substr(rest, closing_pos + length(tag));
      token := '<literal>';
    elsif left(rest, 2) in ('E''', 'e''') or left(rest, 1) = '''' then
      if left(rest, 2) in ('E''', 'e''') then
        fragment := substring(rest from $rx$^[eE]'(?:''|\\.|[^'\\])*'$rx$);
      else
        fragment := substring(rest from $rx$^'(?:''|[^'])*'$rx$);
      end if;
      if fragment is null then return false; end if;
      rest := substr(rest, length(fragment) + 1);
      token := '<literal>';
    elsif left(rest, 1) = '"' then
      fragment := substring(rest from $rx$^"(?:""|[^"])*"$rx$);
      if fragment is null then return false; end if;
      token := replace(substr(fragment, 2, length(fragment) - 2), '""', '"');
      if token not in ('private', 'acting_profile', 'p_profile_id') then
        token := '<identifier>';
      end if;
      rest := substr(rest, length(fragment) + 1);
    else
      fragment := substring(rest from '^[[:alpha:]_][[:alnum:]_$]*');
      if fragment is not null then
        token := lower(fragment);
        rest := substr(rest, length(fragment) + 1);
      else
        token := left(rest, 1);
        rest := substr(rest, 2);
      end if;
    end if;

    tokens := array_append(tokens, token);
    n := cardinality(tokens);
    if n >= 6 and tokens[n - 5:n] = array['private', '.', 'acting_profile', '(', 'p_profile_id', ')'] then
      return true;
    end if;
  end loop;
  return false;
end;
$guard$;

create function pg_temp.unguarded() returns text language sql as $$
  select coalesce(string_agg(p.oid::regprocedure::text, ', ' order by p.proname), '')
    from pg_proc p
   where p.pronamespace = 'public'::regnamespace
     and 'p_profile_id' = any(p.proargnames)
     and not pg_temp.has_profile_guard(p.prosrc)
$$;

-- every_child_rpc_checks_profile
select test.eq(pg_temp.unguarded(), '', 'every_child_rpc_checks_profile');

-- Taramanın sınırlarını doğrudan ve pg_proc üzerinden doğrula.
select test.eq(pg_temp.has_profile_guard($probe$perform PRIVATE . acting_profile ( p_profile_id );$probe$), true, 'formatted_guard_is_accepted');
select test.eq(pg_temp.has_profile_guard($probe$perform "private"."acting_profile"("p_profile_id");$probe$), true, 'quoted_guard_is_accepted');
select test.eq(pg_temp.has_profile_guard($probe$perform private /* açıklama */ . acting_profile(p_profile_id);$probe$), true, 'comment_between_tokens_is_accepted');
select test.eq(pg_temp.has_profile_guard($probe$/* dış /* iç */ private.acting_profile(p_profile_id) */ return;$probe$), false, 'nested_block_comment_is_ignored');
select test.eq(pg_temp.has_profile_guard($probe$raise notice 'private.acting_profile(p_profile_id)';$probe$), false, 'string_literal_is_ignored');
select test.eq(pg_temp.has_profile_guard($probe$raise notice E'it\'s private.acting_profile(p_profile_id)';$probe$), false, 'escaped_string_literal_is_ignored');
select test.eq(pg_temp.has_profile_guard($probe$raise notice $msg$private.acting_profile(p_profile_id)$msg$;$probe$), false, 'dollar_quoted_literal_is_ignored');
select test.eq(pg_temp.has_profile_guard($probe$raise notice '--'; perform private.acting_profile(p_profile_id);$probe$), true, 'comment_marker_inside_string_is_ignored');
select test.eq(pg_temp.has_profile_guard($probe$perform other_private.acting_profile(p_profile_id);$probe$), false, 'different_schema_is_rejected');

create function public.guard_probe(p_profile_id uuid) returns void language plpgsql as $$
begin
  -- private.acting_profile(p_profile_id)
  return;
end $$;

create function public.guard_probe_block(p_profile_id uuid) returns void language plpgsql as $$
begin
  /* private.acting_profile(p_profile_id) */
  return;
end $$;

create function public.guard_probe_literal(p_profile_id uuid) returns void language plpgsql as $$
begin
  raise notice 'private.acting_profile(p_profile_id)';
  return;
end $$;

create function public.guard_probe_valid(p_profile_id uuid) returns void language plpgsql as $$
begin
  perform private.acting_profile (
    p_profile_id
  );
  return;
end $$;

select test.eq(pg_temp.unguarded(), 'guard_probe(uuid), guard_probe_block(uuid), guard_probe_literal(uuid)', 'rule_catches_unguarded_function');
rollback;
