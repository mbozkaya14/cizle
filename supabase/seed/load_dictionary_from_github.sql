-- Doğrulama sözlüğünü Supabase sunucusunun kendisi GitHub'dan çeker.
-- (27.793 kelimeyi SQL ile tek tek yapıştırmak yerine; depo herkese açık olmalı.)
create extension if not exists http with schema extensions;
insert into private.dictionary(word)
select w
  from unnest(string_to_array(
         (select content from extensions.http_get('https://raw.githubusercontent.com/mbozkaya14/cizle/main/data/dictionary.txt')),
         E'\n')) w
 where w ~ '^[ABCÇDEFGĞHIİJKLMNOÖPRSŞTUÜVYZ]{4,7}$'
on conflict do nothing;
select count(*) as sozluk_kelime_sayisi from private.dictionary;
