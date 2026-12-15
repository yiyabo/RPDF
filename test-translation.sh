#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
dir="$(mktemp -d "$PWD/build/Translation-XXXXXX")"
CHECK=1 ./build.sh "$dir/RPDFTest.app"
node Tools/Mock.mjs > "$dir/port" &
server=$!
trap 'kill "$server" 2>/dev/null || true' EXIT
for n in {1..50}; do [[ -s "$dir/port" ]] && break; sleep .1; done
for mode in translation translationRestore; do
  echo pending > "$dir/failures"
  /usr/bin/open -n -W --env "PAPER_TEST=$dir" --env "PAPER_MODE=$mode" --env "RPDF_TEST_CLEAN_TEX=${RPDF_TEST_CLEAN_TEX:-0}" --env "FIXTURE_PORT=$(cat "$dir/port")" --env "PAPER_SNAP=${PAPER_SNAP:-0}" --stdout "$dir/$mode.log" --stderr "$dir/$mode-error.log" "$dir/RPDFTest.app"
  cat "$dir/$mode.log"
  test "$(cat "$dir/failures")" = 0
done
