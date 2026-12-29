#!/usr/bin/env bash
# Deneme sınırı yarışı: aynı cihaz kodları paralel deneyerek 5 yanlış sınırını aşamamalı.
# 4 yanlış denemesi olan cihazda oturum 1 beşinci yanlışı yapıp işlemi açık tutar;
# oturum 2 onu beklemeli ve TOO_MANY_ATTEMPTS almalıdır.
set -euo pipefail
U=00000000-0000-0000-0000-0000000000c1
"${PSQL[@]}" -tA -c "insert into private.link_failures(user_id, at) select '$U', now() from generate_series(1, 4)" >/dev/null
"${PSQL[@]}" -tA -c "begin; select test.as_user('$U'); select public.redeem_link_code('x'); select pg_sleep(1.5); commit;" >/dev/null &
S1=$!
sleep 0.5
OUT=$("${PSQL[@]}" -tA -c "begin; select test.as_user('$U'); select public.redeem_link_code('y'); commit;" 2>&1 || true)
wait $S1
"${PSQL[@]}" -tA -c "delete from private.link_failures where user_id = '$U'" >/dev/null
if [[ "$OUT" != *TOO_MANY_ATTEMPTS* ]]; then
  echo "TEST FAIL: paralel denemeler yanlış kod sınırını aşıyor: $OUT"
  exit 1
fi
