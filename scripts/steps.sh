#!/bin/bash
# What each commit is put through: the release archive (packaged for the App Store door), then the app on a simulator
# against the live site, with a notification delivered to it.
set -uo pipefail
BUILD=$(date -u +%Y%m%d%H%M)
xcodegen generate --spec project.yml || exit 1
P="-project AITrainingJobs.xcodeproj -scheme AITrainingJobs"

echo "== archive"
xcodebuild $P -configuration Release -destination 'generic/platform=iOS' -archivePath /tmp/a.xcarchive CODE_SIGNING_ALLOWED=NO CURRENT_PROJECT_VERSION=$BUILD archive > /tmp/out/archive.log 2>&1
A=$?; grep -E "error:|warning: .*swift" /tmp/out/archive.log | sort -u | head -30; echo "archive exit $A"
[ $A = 0 ] || { tail -30 /tmp/out/archive.log; exit 1; }
rm -rf /tmp/stage && mkdir -p /tmp/stage/Payload && ditto /tmp/a.xcarchive/Products/Applications/AITrainingJobs.app /tmp/stage/Payload/AITrainingJobs.app
# Unsigned, with what it asks of Apple written in (push), so the platform signs it with a profile that allows it.
codesign --force --sign - --entitlements AITrainingJobs/Release.entitlements /tmp/stage/Payload/AITrainingJobs.app
codesign -d --entitlements - /tmp/stage/Payload/AITrainingJobs.app 2>/dev/null | grep -A3 aps
(cd /tmp/stage && zip -qry /tmp/out/AITrainingJobs.ipa Payload); echo "$BUILD" > /tmp/out/BUILD; ls -l /tmp/out/AITrainingJobs.ipa
bash /tmp/send.sh archive

echo "== simulator"
DEV=$(xcrun simctl list devices available -j | python3 -c "
import json,sys
d=json.load(sys.stdin)['devices']
for r in sorted(d, reverse=True):
    for x in d[r]:
        if 'iOS' in r and x['name'].endswith('Pro Max'): print(x['udid']); sys.exit()")
xcrun simctl boot "$DEV"; xcrun simctl bootstatus "$DEV" -b > /dev/null
xcrun simctl status_bar "$DEV" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3
xcodebuild $P -configuration Debug -destination "id=$DEV" -derivedDataPath /tmp/dd CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO build-for-testing > /tmp/out/build.log 2>&1 || { grep -E "error:" /tmp/out/build.log | sort -u | head -30; exit 1; }
said() { perl -e 'alarm 20; exec @ARGV' xcrun simctl spawn "$DEV" log show --last 3m --style compact --predicate 'subsystem == "jobs.aitraining.app" AND category == "network"' 2>/dev/null | grep "asked again" | cut -c1-200 | tail -5; }
run() { xcodebuild $P -destination "id=$DEV" -derivedDataPath /tmp/dd -only-testing:"AITrainingJobsUITests/ScreensTests/$1" -resultBundlePath "/tmp/$1.xcresult" test-without-building > "/tmp/out/$1.log" 2>&1; echo "$1 exit $?"; grep -E "error:|failed" "/tmp/out/$1.log" | sort -u | head -8; xcrun xcresulttool export attachments --path "/tmp/$1.xcresult" --output-path "/tmp/att-$1" > /dev/null 2>&1; python3 scripts/pictures.py "/tmp/att-$1" /tmp/out; said; bash /tmp/send.sh "$1" > /dev/null 2>&1; }
rm -rf /tmp/*.xcresult /tmp/att-*
xcrun simctl uninstall "$DEV" jobs.aitraining.app # each pass is a new phone: no words, no alerts, permission not asked yet
xcrun simctl terminate "$DEV" com.apple.mobilesafari 2>/dev/null; xcrun simctl shutdown "$DEV"; xcrun simctl boot "$DEV"; xcrun simctl bootstatus "$DEV" -b > /dev/null # and no app before it to go back to
xcrun simctl status_bar "$DEV" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3
run test1RolesThatFitThenAlertsThenApply
DATA=$(xcrun simctl get_app_container "$DEV" jobs.aitraining.app data)
plutil -extract "push\.token" raw "$DATA/Library/Preferences/jobs.aitraining.app.plist" > /tmp/token 2>/dev/null && echo "push address: $(wc -c < /tmp/token) characters" || { echo "no push address on this simulator"; plutil -p "$DATA/Library/Preferences/jobs.aitraining.app.plist" | cut -c1-120 | head; xcrun simctl spawn "$DEV" log show --last 4m --style compact --predicate '(subsystem == "jobs.aitraining.app") OR (process == "AITrainingJobs" AND eventMessage CONTAINS[c] "push") OR (process == "apsd" AND eventMessage CONTAINS "jobs.aitraining.app")' 2>/dev/null | cut -c1-300 | tail -12; }
bash /tmp/send.sh screens
( for i in 1 2 3 4 5 6 7 8; do sleep 12; xcrun simctl push "$DEV" jobs.aitraining.app scripts/notification.json; sleep 2; xcrun simctl io "$DEV" screenshot "/tmp/out/push-$i.png" > /dev/null 2>&1; done ) &
run test2ANotificationOpensItsRole; kill %1 2>/dev/null
sed -E 's/"roles":1/"roles":4,"since":"'"$(date -u -v-5d +%Y-%m-%dT%H:%M:%SZ)"'"/; s/New role for you: [^"]*/4 new roles fit what you do/; s/(Registered Nurse at micro1)/\1 and 3 more/' scripts/notification.json > /tmp/several.json; cat /tmp/several.json; echo
( for i in 1 2 3 4 5 6 7 8; do sleep 12; xcrun simctl push "$DEV" jobs.aitraining.app /tmp/several.json; done ) &
run test2bANotificationAboutSeveralOpensThem; kill %1 2>/dev/null
run test3ApplyOpensTheRolePage
# After the alerts: those are about the nurse of the first walk, and these change what the phone looks for.
run test6NewRolesLinkAndOwnWordsKept
run test4SpecialistLinksOne
run test5SpecialistLinksTwo
bash /tmp/send.sh specialists
plutil -extract "push\.token" raw "$(xcrun simctl get_app_container "$DEV" jobs.aitraining.app data)/Library/Preferences/jobs.aitraining.app.plist" > /tmp/token 2>/dev/null && echo "push address at the end: $(wc -c < /tmp/token) characters" || echo "still no push address"
# The link as the App Store opens it: on a phone that has never opened the app.
xcrun simctl uninstall "$DEV" jobs.aitraining.app; xcrun simctl install "$DEV" /tmp/dd/Build/Products/Debug-iphonesimulator/AITrainingJobs.app
xcrun simctl openurl "$DEV" "aitrainingjobs://for-you?say=Physician%20or%20nurse"; sleep 25; xcrun simctl io "$DEV" screenshot /tmp/out/40-first-open.png > /dev/null 2>&1
bash /tmp/send.sh iphone

echo "== iPad"
xcrun simctl shutdown "$DEV"
DEV=$(xcrun simctl list devices available -j | python3 -c "
import json,sys
d=json.load(sys.stdin)['devices']
for r in sorted(d, reverse=True):
    for x in d[r]:
        if 'iOS' in r and x['name'].startswith('iPad Pro 13'): print(x['udid']); sys.exit()")
xcrun simctl boot "$DEV"; xcrun simctl bootstatus "$DEV" -b > /dev/null
xcrun simctl status_bar "$DEV" override --time 9:41 --batteryState charged --batteryLevel 100 --wifiBars 3
xcrun simctl uninstall "$DEV" jobs.aitraining.app # a new person here too
mkdir -p /tmp/out/ipad
for t in test1RolesThatFitThenAlertsThenApply test4SpecialistLinksOne test5SpecialistLinksTwo test6NewRolesLinkAndOwnWordsKept test3ApplyOpensTheRolePage; do
  rm -rf "/tmp/ipad-$t.xcresult" "/tmp/ipad-att-$t"
  xcodebuild $P -destination "id=$DEV" -derivedDataPath /tmp/dd -only-testing:"AITrainingJobsUITests/ScreensTests/$t" -resultBundlePath "/tmp/ipad-$t.xcresult" test-without-building > "/tmp/out/ipad-$t.log" 2>&1; echo "ipad $t exit $?"
  grep -E "error:|failed" "/tmp/out/ipad-$t.log" | sort -u | head -8
  xcrun xcresulttool export attachments --path "/tmp/ipad-$t.xcresult" --output-path "/tmp/ipad-att-$t" > /dev/null 2>&1; python3 scripts/pictures.py "/tmp/ipad-att-$t" /tmp/out/ipad; said
  bash /tmp/send.sh "ipad-$t"
done
