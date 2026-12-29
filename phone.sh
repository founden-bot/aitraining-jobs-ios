#!/bin/bash
# The person's way through the app on a phone, and then the wait for what our server sends it.
# app.apk (kept at .attachments/stores/play/app.apk, never in the code) is our own signed build (the upload key, which the site vouches for in assetlinks.json): Google Play's copy of the
# same app opens the Play Store instead of itself when it was not installed from there (its copy protection).
set -uo pipefail
P=jobs.aitraining.twa
shot() { adb exec-out screencap -p > "out/$1.png"; echo "picture $1"; }
tap() { # taps the first thing on screen whose words match $1
  adb shell uiautomator dump /sdcard/ui.xml > /dev/null 2>&1; adb exec-out cat /sdcard/ui.xml > /tmp/ui.xml
  local at; at=$(python3 -c "
import re,sys
for n in re.findall(r'<node [^>]*>', open('/tmp/ui.xml').read()):
    t=re.search(r' text=\"([^\"]*)\"',n).group(1); d=re.search(r'content-desc=\"([^\"]*)\"',n).group(1)
    if re.search(sys.argv[1], t) or re.search(sys.argv[1], d):
        a=list(map(int,re.findall(r'\d+',re.search(r'bounds=\"([^\"]*)\"',n).group(1)))); print((a[0]+a[2])//2,(a[1]+a[3])//2); break" "$1")
  [ -n "$at" ] && adb shell input tap $at && echo "tapped $1 at $at"
}
adb root > /dev/null 2>&1; adb shell getprop ro.build.version.release; adb shell dumpsys package com.android.chrome | grep -m1 versionName
adb shell cmd alarm set-timezone "${ZONE:-Asia/Tokyo}"; adb shell date
adb shell settings put global window_animation_scale 0; adb shell settings put global transition_animation_scale 0
# The status bar of a store picture: the hour, a full battery and signal, nothing else.
adb shell settings put global sysui_demo_allowed 1
demo() { adb shell am broadcast -a com.android.systemui.demo -e command "$@" > /dev/null; }
adb install -r app.apk; adb shell pm list packages | grep "$P"
echo 'chrome --disable-fre --no-default-browser-check --no-first-run' > /tmp/flags; adb push /tmp/flags /data/local/tmp/chrome-command-line > /dev/null; adb shell am set-debug-app --persistent com.android.chrome
adb shell pm verify-app-links --re-verify $P; sleep 8; adb shell pm get-app-links $P | tail -4
demo enter; demo clock -e hhmm 0941; demo battery -e level 100 -e plugged false; demo network -e wifi show -e level 4 -e mobile show -e level 4 -e datatype none; demo notifications -e visible false
adb shell monkey -p $P -c android.intent.category.LAUNCHER 1 > /dev/null 2>&1; sleep 35; shot 0-opened; bash send.sh opened
adb forward tcp:9222 localabstract:chrome_devtools_remote
if [ "${GITHUB_REF_NAME:-}" = android-offer ]; then
  node drive.mjs offer "${SAID:-Registered nurse, 8 years in intensive care}" & D=$!
  sleep 25; shot offer; for i in $(seq 1 25); do sleep 2; tap '^Allow$' && break; done; wait $D; sleep 2; shot offer-on; bash send.sh "offer"; exit 0
fi
if [ "${GITHUB_REF_NAME:-}" = android-fields ]; then # the screens of each specialist listing (store-apps/listing/pages.py `say`)
  # Each field starts from a fresh app (Chrome can close between two pages), and a screen that is not ours is no picture of it.
  field() {
    adb shell am force-stop com.android.chrome; adb shell am force-stop $P; adb shell monkey -p $P -c android.intent.category.LAUNCHER 1 > /dev/null 2>&1; sleep 20
    node drive.mjs page "$page" && sleep 3 && node drive.mjs private && shot "$key-you" && node drive.mjs first && sleep 3 && node drive.mjs private && shot "$key-role" && node drive.mjs open search "$words" && sleep 3 && shot "$key-say" && node drive.mjs where
  }
  while IFS='|' read -r -u 3 key words; do
    page=$(curl -s -X POST -H "Content-Type: application/json" -d "{\"said\":\"$words\",\"country\":\"US\",\"limit\":1}" https://aitraining.jobs/api/v1/app/roles | python3 -c "import sys,json; print(json.load(sys.stdin)['page'])")
    for go in 1 2 3; do field && { echo "field $key ok"; break; }; echo "field $key stopped, try $go"; adb logcat -d -b crash | tail -12; done
    bash send.sh "$key"
  done 3< fields.txt
  bash send.sh done; exit 0
fi
node drive.mjs say "${SAID:-Registered nurse, 8 years in intensive care}" &
D=$!; for i in $(seq 1 20); do sleep 3; tap '^Allow$' && break; done; wait $D; echo "alerts asked, exit $?"
sleep 3; shot alerts-on; bash send.sh asked
for v in for-you role search jobs; do node drive.mjs open $v; sleep 6; shot $v; done
# A store picture of the notification: our server's own words for a role that is open today, given to the app's own worker.
adb logcat -d -b crash | tail -30 # what closed, when something did
adb shell am start -n "$(adb shell cmd package resolve-activity --brief $P | tail -1 | tr -d '\r')" > /dev/null; sleep 6
adb shell service call notification 1 > /dev/null # the emulator's own notifications go
node drive.mjs push '{"title":"New role for you: $60–$70/hr","body":"Registered Nurse at micro1","url":"/jobs/registered-nurse-f55d0a9959a3","tag":"phone-roles"}'
adb shell input keyevent KEYCODE_HOME; sleep 2; shot alerts-home; adb shell cmd statusbar expand-notifications; sleep 3; shot alerts; adb shell cmd statusbar collapse; sleep 2
adb shell am start -n "$(adb shell cmd package resolve-activity --brief $P | tail -1 | tr -d '\r')" > /dev/null; sleep 6
node drive.mjs clear; bash send.sh "pictures"
# An alert about several roles, with the address our server gives it for the roles added in the last five days: tapped on the
# phone, it must land on those roles on the live site.
SEVERAL=$(curl -s -X POST -H "Content-Type: application/json" -d '{"said":"Registered nurse, 8 years in intensive care","country":"US"}' https://aitraining.jobs/api/v1/app/roles | python3 -c "
import sys,json,datetime; p=json.load(sys.stdin)['page'].partition('#'); day=(datetime.datetime.now(datetime.timezone.utc)-datetime.timedelta(days=5)).strftime('%Y-%m-%d')
print(json.dumps({'title':'3 new roles fit what you do','body':'Registered Nurse at micro1 and 2 more','url':p[0]+'&added='+day+'#live-roles','tag':'phone-roles'}))")
echo "several: $SEVERAL"; node drive.mjs push "$SEVERAL"
adb shell input keyevent KEYCODE_HOME; sleep 2; adb shell cmd statusbar expand-notifications; sleep 3; shot several
tap 'new roles fit'; sleep 20; shot several-opened; node drive.mjs where; node drive.mjs list; bash send.sh "several"
[ -n "${PICTURES_ONLY:-}" ] && { node drive.mjs forget; bash send.sh "done"; exit 0; } # a test phone never stays on the live list
# Then any paid work, so that a role the board really gains reaches this phone within hours.
node drive.mjs change "${THEN:-Any paid AI training work}"; shot changed; bash send.sh "alerts on"
adb shell input keyevent KEYCODE_HOME; demo exit
# Our server looks every hour at :19 for a role that fits.
for i in $(seq 1 ${WAIT_MINUTES:-280}); do
  adb shell dumpsys notification --noredact > /tmp/n.txt
  if grep -q "NotificationRecord.*pkg=$P" /tmp/n.txt; then
    date -u +"notification at %F %T"; grep -A60 "NotificationRecord.*pkg=$P" /tmp/n.txt | grep -E "android.title=|android.text=" | head -4
    adb shell cmd statusbar expand-notifications; sleep 3; shot notification
    tap '(New role|roles? fit|new role)'; sleep 20; shot notification-opened; node drive.mjs where; bash send.sh "notified"; exit 0
  fi
  [ $((i % 20)) = 0 ] && { date -u +"%T waiting"; bash send.sh waiting; }
  sleep 60
done
bash send.sh "no notification"
