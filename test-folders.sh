#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
dir="$(mktemp -d "$PWD/build/Folders-XXXXXX")"
CHECK=1 ./build.sh "$dir/RPDFTest.app"
for mode in folders foldersRestore; do
    language=zh-Hans
    if [[ "$mode" == foldersRestore ]]; then language=en; fi
    /usr/bin/open -n -W --env "PAPER_TEST=$dir" --env "PAPER_MODE=$mode" \
        --env "PAPER_SNAP=${PAPER_SNAP:-0}" --env "PAPER_LANGUAGE=$language" \
        --stdout "$dir/$mode.log" --stderr "$dir/$mode-error.log" "$dir/RPDFTest.app"
    cat "$dir/$mode.log"
    test "$(cat "$dir/failures")" = 0
done
