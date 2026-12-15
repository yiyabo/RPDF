#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
dir="$(mktemp -d "$PWD/build/QA-XXXXXX")"
export PAPER_TEST="$dir"
CHECK=1 ./build.sh "$dir/ReaderTests.app"
for mode in test restore marks language languageRestore; do
    language="zh-Hans"
    if [[ "$mode" == language ]]; then language=en; fi
    /usr/bin/open -n -W --env "PAPER_TEST=$dir" --env "PAPER_MODE=$mode" --env "PAPER_LANGUAGE=$language" --stdout "$dir/$mode.log" --stderr "$dir/$mode-error.log" "$dir/ReaderTests.app"
    cat "$dir/$mode.log"
    [ "$(cat "$dir/failures")" = 0 ]
done
echo "所有检查通过。测试文库与日志位于 $dir"
