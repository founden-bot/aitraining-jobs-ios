#!/bin/bash
# Sends the app to its build repository (founden-bot/aitraining-jobs-ios, public: no key, partner term or payout goes in
# it), whose Mac builds it. $1: the commit's words; $2: the branch (main), or push-address (scripts/push-address.sh: which
# of GitHub's Macs gives a simulator a push address, results-push-<image>). What came out: scripts/results.sh.
set -e
cd "$(dirname "$0")/.."
REPO="${TMPDIR:-/tmp}/aitraining-jobs-ios"
URL="$FOUNDEN_BACKEND_URL/enterprise/companies/$FOUNDEN_COMPANY_ID/github/git/founden-bot/aitraining-jobs-ios.git"
mkdir -p "$REPO"
[ -d "$REPO/.git" ] || git -C "$REPO" init -q -b main
rsync -a --delete --exclude .git --exclude build --exclude "*.xcodeproj" --exclude build.sh --exclude .DS_Store ./ "$REPO/"
printf '*.xcodeproj\n.DS_Store\n' > "$REPO/.gitignore"
cd "$REPO"
git add -A
git -c user.name="founden-bot" -c user.email="founden-bot@users.noreply.github.com" commit -qm "${1:-Update the app}

Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>" || true
git -c http.postBuffer=157286400 -c http.extraHeader="Authorization: Bearer $FOUNDEN_API_TOKEN" push -qf "$URL" "main:${2:-main}"
git log --oneline | head -1
