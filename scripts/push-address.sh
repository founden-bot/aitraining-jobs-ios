#!/bin/bash
# Does Apple give the simulator of this Mac a push address? When it does, the app has told our live site (scripts/steps.sh's
# first walk turns alerts on), its phone is set to hear of any paid work, and this waits for what our hourly run sends it.
# The address itself is never printed: this repository is public.
# On a Mac of our own (a real one gives simulators addresses; GitHub's are virtual): HERE=1 bash scripts/push-address.sh
# asks for no password, changes no setting, uses a simulator of its own that it deletes at the end, and shows no window.
set -uo pipefail
HERE="${HERE:-}"; cd "$(dirname "$0")/.."
mkdir -p /tmp/out; exec > >(tee /tmp/out/steps.log) 2>&1; sent() { [ -n "$HERE" ] || bash scripts/send.sh "$1"; }
export HEAD_SHA=$(git rev-parse HEAD)
[ -n "$HERE" ] || sudo systemsetup -settimezone Asia/Tokyo > /dev/null 2>&1; date # the hour alerts may sound, wherever this Mac stands
echo "$(sw_vers -productVersion) $(uname -m) virtual=$(sysctl -n kern.hv_vmm_present) $(sysctl -n machdep.cpu.brand_string) $(sysctl -n hw.model)"
curl -sL https://github.com/yonaskolb/XcodeGen/releases/download/$XCODEGEN/xcodegen.zip -o /tmp/x.zip && unzip -q /tmp/x.zip -d /tmp/x; export PATH="/tmp/x/xcodegen/bin:$PATH"
export DEVELOPER_DIR="$(ls -d /Applications/Xcode*.app | grep -viE 'beta|rc' | sort -V | tail -1)/Contents/Developer"; xcodebuild -version | head -1
xcodegen generate --spec project.yml > /dev/null || exit 1
DEV=$(xcrun simctl list devices available -j | python3 -c "
import json,sys
d=json.load(sys.stdin)['devices']
for r in sorted(d, reverse=True):
    for x in d[r]:
        if 'iOS' in r and 'Pro' in x['name'] and 'iPhone' in x['name']: print(x['udid']); sys.exit()")
if [ -n "$HERE" ]; then
  RT=$(xcrun simctl list runtimes -j | python3 -c "import json,sys; r=[x for x in json.load(sys.stdin)['runtimes'] if x['platform']=='iOS' and x['isAvailable']]; r.sort(key=lambda x:[int(n) for n in x['version'].split('.')]); print(r[-1]['identifier'], next(d['identifier'] for d in reversed(r[-1]['supportedDeviceTypes']) if 'Pro' in d['name'] and 'iPhone' in d['name']))")
  DEV=$(xcrun simctl create aitraining-push ${RT#* } ${RT% *}); trap 'xcrun simctl shutdown "$DEV"; xcrun simctl delete "$DEV"' EXIT
fi
P="-project AITrainingJobs.xcodeproj -scheme AITrainingJobs"
xcrun simctl boot "$DEV"; xcrun simctl bootstatus "$DEV" -b > /dev/null
B="$P -configuration Debug -destination id=$DEV -derivedDataPath /tmp/dd CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO"
xcodebuild $B build > /tmp/out/build.log 2>&1 || { grep -E "error:" /tmp/out/build.log | sort -u | head -30; sent "no build"; exit 1; }
date -u +"built %T"; xcrun simctl install "$DEV" /tmp/dd/Build/Products/Debug-iphonesimulator/AITrainingJobs.app
codesign -d --entitlements - /tmp/dd/Build/Products/Debug-iphonesimulator/AITrainingJobs.app 2>/dev/null | grep -A3 aps
xcrun simctl spawn "$DEV" defaults write jobs.aitraining.app alert.on -bool true # with alerts on, the app asks Apple for its address at every launch
address() { plutil -extract "push\.token" raw "$(xcrun simctl get_app_container "$DEV" jobs.aitraining.app data)/Library/Preferences/jobs.aitraining.app.plist" 2>/dev/null | grep -E '^[0-9a-f]{64,200}$'; }
for i in $(seq 1 12); do [ -n "$(address)" ] && break; xcrun simctl terminate "$DEV" jobs.aitraining.app > /dev/null 2>&1; xcrun simctl launch "$DEV" jobs.aitraining.app > /dev/null; sleep 12; done
if [ -z "$(address)" ]; then
  echo "NO ADDRESS on this Mac"
  xcrun simctl spawn "$DEV" log show --last 6m --style compact --predicate 'process == "apsd" AND (messageType == error OR eventMessage CONTAINS[c] "identity" OR eventMessage CONTAINS[c] "activation" OR eventMessage CONTAINS "connect")' 2>/dev/null | cut -c1-260 | awk '!s[substr($0,60)]++' | tail -14
  sent "no address"; exit 0
fi
T="$(address)"; echo "ADDRESS of ${#T} characters"; sent address
# The first walk of the tests says yes to iOS's question, so the alert is shown.
xcodebuild $B build-for-testing > /tmp/out/build2.log 2>&1
for i in 1 2; do xcodebuild $P -destination "id=$DEV" -derivedDataPath /tmp/dd -only-testing:"AITrainingJobsUITests/ScreensTests/test1RolesThatFitThenAlertsThenApply" test-without-building > /tmp/out/test1.log 2>&1 && break; done; echo "walk exit $?"
T="$(address)"; echo "address after the walk: ${#T} characters"
xcrun simctl terminate "$DEV" jobs.aitraining.app > /dev/null 2>&1
# Any paid work, so that a role the boards really gain reaches this phone within the hour.
W=$(curl -s -X POST -H "Content-Type: application/json" -d '{"said":"Any paid AI training work","country":"US"}' https://aitraining.jobs/api/v1/app/roles | python3 -c "import json,sys; print(json.dumps(json.load(sys.stdin)['watch']))")
T="$T" W="$W" python3 -c "
import json,os; print(json.dumps({'token':os.environ['T'],'environment':'sandbox','watch':json.loads(os.environ['W']),'country':'US','timezone':'Asia/Tokyo'}))" > /tmp/ask.json
curl -s -X POST -H "Content-Type: application/json" -A "AITrainingJobs/1.1 CFNetwork Darwin" -d @/tmp/ask.json https://aitraining.jobs/api/v1/app/alerts; echo " <- set to hear of: $(echo "$W" | cut -c1-160)"
sent "waiting for our hourly run"
xcrun simctl spawn "$DEV" log stream --style compact --predicate '(process == "SpringBoard" OR process == "apsd") AND eventMessage CONTAINS "jobs.aitraining.app"' > /tmp/log.txt 2>/dev/null &
sleep 5; touch /tmp/seen; xcrun simctl io "$DEV" screenshot /tmp/out/0-waiting.png > /dev/null 2>&1
hits=0
for i in $(seq 1 2400); do
  if grep -qiE "receiv|deliver|notification request" /tmp/log.txt; then
    hits=$((hits + 1)); date -u +"NOTIFICATION LOG at %F %T UTC"
    for n in 1 2 3; do xcrun simctl io "$DEV" screenshot "/tmp/out/hit$hits-$n.png" > /dev/null 2>&1; sleep 1; done
    grep -iE "receiv|deliver|notification request" /tmp/log.txt | sed "s/$T/(address)/g" | cut -c1-240 | head -6; : > /tmp/log.txt; sent "heard $hits"
    [ $hits = 4 ] && exit 0
  fi
  [ $((i % 300)) = 0 ] && { date -u +"%T still waiting"; sent waiting; }
  sleep 1.5
done
sent "ended"
