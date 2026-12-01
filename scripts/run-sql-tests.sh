#!/usr/bin/env bash
# Geçici bir Postgres kümesinde göçleri uygular ve tests/sql/*.test.sql dosyalarını çalıştırır.
# Kullanım: bash scripts/run-sql-tests.sh [test-dosyası ...]
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PG_BIN="${PG_BIN:-/usr/lib/postgresql/16/bin}"
PORT="${CIZLE_PG_PORT:-54329}"
DIR="$(mktemp -d /tmp/cizle-pg.XXXXXX)"
chmod 755 "$DIR"

RUN=()
if [ "$(id -u)" = "0" ]; then
  chown postgres "$DIR"
  RUN=(runuser -u postgres --)
fi

cleanup() {
  "${RUN[@]}" "$PG_BIN/pg_ctl" -D "$DIR/data" -m immediate stop >/dev/null 2>&1 || true
  rm -rf "$DIR"
}
trap cleanup EXIT

"${RUN[@]}" "$PG_BIN/initdb" -D "$DIR/data" -U postgres -E UTF8 --locale=C.UTF-8 >/dev/null 2>&1
"${RUN[@]}" "$PG_BIN/pg_ctl" -D "$DIR/data" -o "-p $PORT -k $DIR -c listen_addresses=''" -l "$DIR/log" -w start >/dev/null

PSQL=(psql -h "$DIR" -p "$PORT" -U postgres -d postgres -v ON_ERROR_STOP=1 -q -X)

apply() { "${PSQL[@]}" -f "$1" >/dev/null || { echo "UYGULANAMADI: $1"; exit 1; }; }
apply "$ROOT/tests/sql/stubs.sql"
shopt -s nullglob
for f in "$ROOT"/supabase/migrations/*.sql; do apply "$f"; done
apply "$ROOT/tests/sql/fixture_words.sql"
apply "$ROOT/tests/sql/helpers.sql"

if [ "$#" -gt 0 ]; then FILES=("$@"); else FILES=("$ROOT"/tests/sql/*.test.sql "$ROOT"/tests/sql/*.test.sh); fi
FAILED=0
for t in "${FILES[@]}"; do
  if [[ "$t" == *.sh ]]; then run_one=(env PSQL_DIR="$DIR" PSQL_PORT="$PORT" bash -c 'PSQL=(psql -h "$PSQL_DIR" -p "$PSQL_PORT" -U postgres -d postgres -v ON_ERROR_STOP=1 -q -X); source "$0"' "$t"); else run_one=("${PSQL[@]}" -f "$t"); fi
  if out="$("${run_one[@]}" 2>&1)"; then
    echo "ok   $(basename "$t")"
  else
    echo "FAIL $(basename "$t")"
    echo "$out" | grep -E "ERROR|TEST FAIL" | head -5 | sed 's/^/     /'
    FAILED=1
  fi
done
if [ "$FAILED" = "0" ]; then echo "ALL SQL TESTS PASSED"; else echo "SQL TESTS FAILED"; exit 1; fi
