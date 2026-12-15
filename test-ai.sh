#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
dir="$(mktemp -d "$PWD/build/AI-XXXXXX")"
export PAPER_TEST="$dir"
CHECK=1 ./build.sh "$dir/ReaderTests.app"
node Tools/Mock.mjs > "$dir/port" &
server=$!
trap 'kill "$server" 2>/dev/null || true' EXIT
for n in {1..40}; do [[ -s "$dir/port" ]] && break; sleep 0.1; done
export FIXTURE_PORT="$(cat "$dir/port")"
[[ -n "$FIXTURE_PORT" ]]
/usr/bin/open -n -W --env "PAPER_TEST=$dir" --env "PAPER_MODE=ai" --env "FIXTURE_PORT=$FIXTURE_PORT" --stdout "$dir/test.log" --stderr "$dir/error.log" "$dir/ReaderTests.app"
cat "$dir/test.log"
[ "$(cat "$dir/failures")" = 0 ]
echo "AI 交互检查已通过。测试文库与日志位于 $dir"
