#!/usr/bin/env bash
# Baut und testet im Simulator. SIM="iPhone 17 Pro" ./scripts/test.sh [unit|ui|all]
set -uo pipefail
cd "$(dirname "$0")/.."
WHAT="${1:-all}"; SIM="${SIM:-iPhone 17 Pro}"; OUT=build; STAMP="$(date +%H%M%S)"; mkdir -p "$OUT"
[ -f "$OUT/demo/demo.mov" ] || ./scripts/make-demo.sh "$PWD/$OUT/demo"
export TEST_RUNNER_SHORTME_DEMO="$PWD/$OUT/demo/demo.mov"
[ -f "$OUT/demo/words.json" ] && export TEST_RUNNER_SHORTME_WORDS="$PWD/$OUT/demo/words.json"
export TEST_RUNNER_SHORTME_LANG="${APP_LANG:-de}"
# Frisch gestartete Macs kennen die Simulatoren manchmal erst nach einigen Sekunden
for _ in 1 2 3 4 5 6; do xcrun simctl bootstatus "$SIM" -b > /dev/null 2>&1 && break; sleep 10; done
# Alte Testprojekte im Simulator würden den Bedien-Test verfälschen
xcrun simctl uninstall "$SIM" dev.shortme.ios > /dev/null 2>&1
ONLY=(); [ "$WHAT" = unit ] && ONLY=(-only-testing:ShortmeTests); [ "$WHAT" = ui ] && ONLY=(-only-testing:ShortmeUITests)
xcodebuild test -project Shortme.xcodeproj -scheme Shortme -destination "platform=iOS Simulator,name=$SIM" -derivedDataPath "$OUT/dd" -resultBundlePath "$OUT/$WHAT-$STAMP.xcresult" -parallel-testing-enabled NO -test-timeouts-enabled YES -default-test-execution-time-allowance 120 -maximum-test-execution-time-allowance 600 ${ONLY[@]+"${ONLY[@]}"} CODE_SIGNING_ALLOWED=NO > "$OUT/$WHAT.log" 2>&1
CODE=$?
grep -E "^EXPORT|exceeded|error:|Test Case.*(failed|skipped)|\*\* |Executed" "$OUT/$WHAT.log" | sort -u | head -60
exit $CODE
