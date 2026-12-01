-- Küçük ve deterministik kelime fikstürü (yerel testler için).
insert into private.dictionary(word) values
 ('KALEM'),('MELEK'),('MASAL'),('ELMAS'),('ASLAN'),('KEDİ'),('MASA'),('ELMA'),('KİTAP'),('ARABA'),
 ('OKUL'),('BALIK'),('KUZU'),('ŞEKER'),('TAVUK'),('ÇİÇEK'),('KAŞIK'),('ÇATAL'),('TABAK'),('KİLİT'),
 ('ŞEMSİYE'),('KAPLAN'),('KELEBEK'),('MAYMUN'),('PENGUEN'),('SİNCAP'),('ÖRDEK'),('KÖPEK'),('LİMON'),('KAVUN')
on conflict do nothing;
insert into private.word_pool(word, category, difficulty) values
 ('KEDİ','hayvan',1),('KALEM','esya',1),('BALIK','hayvan',1),('ELMA','yiyecek',1),
 ('ŞEMSİYE','esya',2),('KAPLAN','hayvan',2),('KELEBEK','hayvan',2),('TAVUK','hayvan',2),
 ('PENGUEN','hayvan',3),('SİNCAP','hayvan',3),('MAYMUN','hayvan',3),('ÇİÇEK','doga',3)
on conflict (word) do nothing;
