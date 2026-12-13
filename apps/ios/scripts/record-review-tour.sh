#!/usr/bin/env bash
# Film the App Review walkthrough (PintoPetsUITests/ReviewTour) on a Simulator
# against prod (https://pintopets.app):
#
#   ./scripts/record-review-tour.sh            # film → $OUT/<time>-review-tour.mov (+ .mp4)
#
# It signs up a new account with a throwaway mail.tm inbox (for the emailed
# code), posts as it, and deletes it at the end. The demo account comes from
# ~/.appstoreconnect/pintopets-appreview.txt (email=…, password=…).
#
# It films on a Simulator of its own, made on first use and erased before
# every run, so nobody's everyday Simulator is touched.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEVICE="${PP_RECORDING_DEVICE:-PintoPets Review Tour}"
MODEL="${PP_RECORDING_MODEL:-iPhone 17 Pro}"
API_URL="${PP_API_URL:-https://pintopets.app}"
DERIVED="${PP_DERIVED_DATA:-/tmp/pintopets-review-dd}"
OUT="${PP_RECORDINGS:-$ROOT/build/recordings}"
CREDS="${PP_DEMO_CREDS:-$HOME/.appstoreconnect/pintopets-appreview.txt}"

demo_email=$(sed -n 's/^email=//p' "$CREDS")
demo_password=$(sed -n 's/^password=//p' "$CREDS")
[ -n "$demo_email" ] && [ -n "$demo_password" ] || { echo "No demo account in $CREDS" >&2; exit 1; }

echo "==> throwaway inbox (mail.tm)"
domain=$(curl -sf https://api.mail.tm/domains | python3 -c "import json,sys;print(json.load(sys.stdin)['hydra:member'][0]['domain'])")
new_email="robinreview$(date +%s)@$domain"
new_password="Pp-$(openssl rand -hex 10)"
# mail.tm may normalise the address, so use the one it made.
new_email=$(curl -sf -X POST https://api.mail.tm/accounts -H 'Content-Type: application/json' \
  -d "{\"address\":\"$new_email\",\"password\":\"$new_password\"}" | python3 -c "import json,sys;print(json.load(sys.stdin)['address'])")
sleep 2
mail_token=$(curl -sf -X POST https://api.mail.tm/token -H 'Content-Type: application/json' \
  -d "{\"address\":\"$new_email\",\"password\":\"$new_password\"}" | python3 -c "import json,sys;print(json.load(sys.stdin)['token'])")
echo "    $new_email"
[ -n "${PP_MAILTM_TOKEN_FILE:-}" ] && printf '%s\n' "$mail_token" > "$PP_MAILTM_TOKEN_FILE"

udid=$(xcrun simctl list devices available -j | python3 -c "
import json, sys
name = sys.argv[1]
for runtime, devices in sorted(json.load(sys.stdin)['devices'].items(), reverse=True):
    for d in devices:
        if d['name'] == name: print(d['udid']); raise SystemExit
" "$DEVICE")
if [ -z "$udid" ]; then
  runtime=$(xcrun simctl list runtimes -j | python3 -c "
import json, sys
ios = [r for r in json.load(sys.stdin)['runtimes'] if r['platform'] == 'iOS' and r['isAvailable']]
print(sorted(ios, key=lambda r: [int(x) for x in r['version'].split('.')])[-1]['identifier'])
")
  echo "==> making a Simulator for filming: $DEVICE ($MODEL)"
  udid=$(xcrun simctl create "$DEVICE" "$MODEL" "$runtime")
fi

echo "==> resetting $DEVICE ($udid)"
xcrun simctl shutdown "$udid" >/dev/null 2>&1 || true
xcrun simctl erase "$udid"
xcrun simctl boot "$udid"
xcrun simctl bootstatus "$udid" -b >/dev/null
open -a Simulator --args -CurrentDeviceUDID "$udid" 2>/dev/null || echo "    (no Simulator window; filming headless)"
xcrun simctl status_bar "$udid" override --time "9:41" --dataNetwork wifi --wifiMode active \
  --wifiBars 3 --cellularMode active --cellularBars 4 --batteryState charged --batteryLevel 100
# Hardware keyboard off, so typing shows the on-screen keyboard like a phone.
defaults write com.apple.iphonesimulator ConnectHardwareKeyboard -bool false

echo "==> building (Release, $API_URL)"
(cd "$ROOT" && xcodegen generate >/dev/null)
xcodebuild build-for-testing \
  -project "$ROOT/PintoPets.xcodeproj" -scheme PintoPetsReviewTour -configuration Release \
  -destination "id=$udid" -derivedDataPath "$DERIVED" -quiet \
  PINTOPETS_API_URL="$API_URL"

mkdir -p "$OUT"
film="$OUT/$(date +%Y%m%d-%H%M)-review-tour.mov"
results="$DERIVED/review-tour-$(date +%s).xcresult"
echo "==> filming → $film"
xcrun simctl io "$udid" recordVideo --codec=h264 --force "$film" 2>/dev/null &
recorder=$!
sleep 3

set +e
TEST_RUNNER_PP_NEW_EMAIL="$new_email" \
TEST_RUNNER_PP_NEW_PASSWORD="$new_password" \
TEST_RUNNER_PP_MAILTM_TOKEN="$mail_token" \
TEST_RUNNER_PP_DEMO_EMAIL="$demo_email" \
TEST_RUNNER_PP_DEMO_PASSWORD="$demo_password" \
xcodebuild test-without-building \
  -project "$ROOT/PintoPets.xcodeproj" -scheme PintoPetsReviewTour -configuration Release \
  -destination "id=$udid" -derivedDataPath "$DERIVED" -resultBundlePath "$results" \
  -only-testing:PintoPetsUITests/ReviewTour/testAppReviewWalkthrough 2>&1 \
  | grep -E "Test Case|error:|XCTAssert|failed|Skipped|Executed"
status=${PIPESTATUS[0]}
set -e

sleep 2
# SIGINT finishes the file; anything harder leaves a .mov nothing will play.
kill -INT "$recorder" 2>/dev/null || true
wait "$recorder" 2>/dev/null || true
xcrun simctl status_bar "$udid" clear

mp4="${film%.mov}.mp4"
ffmpeg -loglevel error -y -i "$film" -c:v libx264 -pix_fmt yuv420p -crf 23 -movflags +faststart -an "$mp4" 2>/dev/null || true
echo "   $(du -h "$film" | cut -f1)  $film"
[ -f "$mp4" ] && echo "   $(du -h "$mp4" | cut -f1)  $mp4"
echo "   results: $results"
exit "$status"
