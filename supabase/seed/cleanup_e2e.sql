-- Uçtan uca testin açtığı odaları siler (takma adı E2E- ile başlayan oyuncusu olan odalar).
delete from public.rooms r
 where exists (select 1 from public.players p where p.room_id = r.id and p.nickname like 'E2E-%');
