#!/bin/bash
# What the last build made, into $TMPDIR/aitraining-ios-results: STATE, steps.log, the .ipa and the pictures.
set -e
R="${TMPDIR:-/tmp}/aitraining-ios-results"
URL="$FOUNDEN_BACKEND_URL/enterprise/companies/$FOUNDEN_COMPANY_ID/github/git/founden-bot/aitraining-jobs-ios.git"
mkdir -p "$R"; [ -d "$R/.git" ] || git -C "$R" init -q
git -C "$R" -c http.extraHeader="Authorization: Bearer $FOUNDEN_API_TOKEN" fetch -qf --depth 1 "$URL" "${1:-results-macos-15}"
git -C "$R" reset -q --hard FETCH_HEAD
cat "$R/STATE"; cat "$R/steps.log" 2>/dev/null | tail -${2:-40}; ls "$R"
