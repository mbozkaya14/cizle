# Uçtan uca testler

- `test_canvas.py`: Yerel. `python3 -m http.server -d web 8080` açıkken
  `python3 -m pytest tests/e2e/test_canvas.py`.
- `test_multiplayer.py`: Canlı Supabase projesine karşı üç oyunculu raunt.
  Anonim giriş açık olmalı. GitHub Actions'taki "Uçtan uca test" iş akışı bunu
  Pages adresine karşı çalıştırır; elle:
  `CIZLE_LIVE=1 CIZLE_BASE_URL=https://<kullanıcı>.github.io/cizle python3 -m pytest tests/e2e/test_multiplayer.py -v`.
  Testin açtığı odalardaki bütün takma adlar `E2E-` ile başlar; temizlemek için
  `supabase/seed/cleanup_e2e.sql`.
