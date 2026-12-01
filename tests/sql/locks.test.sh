#!/usr/bin/env bash
# Kilit sırası testi: submit_guess önce odayı, sonra turu kilitlemeli (tick ile aynı sıra).
# Oturum 1 odayı kilitler; oturum 2 submit_guess çağırır ve oda kilidinde beklemelidir;
# oturum 3 o sırada turu kilitleyebilmelidir. Eski sırada (önce tur) oturum 3 zaman aşımına uğrar.
set -euo pipefail
Q() { "${PSQL[@]}" -tA -c "$1"; }
A=00000000-0000-0000-0000-0000000000a1
B=00000000-0000-0000-0000-0000000000b1
R=$(Q "select test.as_user('$A'); select public.create_room('LA','#111111') ->> 'room_id';" | tail -1)
CODE=$(Q "select code from public.rooms where id = '$R'")
Q "select test.as_user('$B'); select public.join_room('$CODE','LB','#222222');" >/dev/null
Q "select test.as_user('$A'); select public.start_game('$R');" >/dev/null
T=$(Q "select current_turn_id from public.rooms where id = '$R'")
Q "update private.turn_secrets set options = '[{\"word\":\"KALEM\",\"difficulty\":1,\"custom_owner\":null},{\"word\":\"KALEM\",\"difficulty\":2,\"custom_owner\":null},{\"word\":\"KALEM\",\"difficulty\":3,\"custom_owner\":null}]' where turn_id = '$T';" >/dev/null
Q "select test.as_user('$A'); select public.choose_word('$T', 0);" >/dev/null

"${PSQL[@]}" -tA -c "begin; select 1 from public.rooms where id = '$R' for update; select pg_sleep(2); commit;" >/dev/null &
S1=$!
sleep 0.4
"${PSQL[@]}" -tA -c "select test.as_user('$B'); select public.submit_guess('$T', 'kalem');" >/dev/null &
S2=$!
sleep 0.4
if "${PSQL[@]}" -tA -c "set lock_timeout = '300ms'; begin; select 1 from public.turns where id = '$T' for update; rollback;" >/dev/null 2>&1; then
  RESULT=0
else
  echo "TEST FAIL: submit_guess turu oda kilidinden önce kilitliyor (kilit sırası)"
  RESULT=1
fi
wait $S1 $S2 || true
Q "delete from public.rooms where id = '$R'" >/dev/null
exit $RESULT
