#!/bin/zsh
# Silent tests: builds the app's sources with Tests/main.swift for the iPad simulator and runs them there.
# No sound is made: CUETEST makes the sound engine render offline. Needs one booted simulator.
set -e
cd "$(dirname "$0")"
OUT=${TMPDIR:-/tmp}/cuetiles-tests; rm -rf "$OUT"; mkdir -p "$OUT"
SDK=$(xcrun --sdk iphonesimulator --show-sdk-path)
SRC=(CueTiles/*.swift); SRC=(${SRC:#CueTiles/CueTilesApp.swift})
echo "building tests"
xcrun --sdk iphonesimulator swiftc -target arm64-apple-ios17.0-simulator -sdk "$SDK" -Onone -suppress-warnings \
  $SRC Tests/main.swift -o "$OUT/cuetest" 2>&1 | grep -E "error|warning: unre" || true
[ -x "$OUT/cuetest" ] || { echo "BUILD FAILED"; exit 1; }
cp "$OUT/cuetest" "$OUT/cuetest-server"; cp "$OUT/cuetest" "$OUT/cuetest-client"
DEV=$(xcrun simctl list devices booted | grep -Eo '[0-9A-F-]{36}' | head -1)
[ -n "$DEV" ] || { echo "no booted simulator"; exit 1; }
run() { SIMCTL_CHILD_CUETEST=1 xcrun simctl spawn "$DEV" "$@"; }
fail=0
run "$OUT/cuetest" engine || fail=1
INFO="$OUT/server.txt"
run "$OUT/cuetest-server" server "$INFO" > "$OUT/server1.log" 2>&1 &
for i in {1..80}; do [ -f "$INFO" ] && break; sleep 0.1; done
[ -f "$INFO" ] || { echo "server did not start"; cat "$OUT/server1.log"; exit 1; }
( while [ ! -f "$INFO.again" ]; do sleep 0.2; done; sleep 2; SIMCTL_CHILD_CUETEST=1 xcrun simctl spawn "$DEV" "$OUT/cuetest-server" server "$INFO" > "$OUT/server2.log" 2>&1 ) &
run "$OUT/cuetest-client" client "$INFO" || fail=1
touch "$INFO.die"; sleep 0.5
[ $fail = 0 ] && echo "ALL TESTS PASSED" || { echo "TESTS FAILED"; exit 1; }
