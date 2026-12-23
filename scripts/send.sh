#!/bin/bash
# Pushes /tmp/out to the results branch as its only commit. $1: which part is done.
rm -rf /tmp/send && mkdir -p /tmp/send && cp -R /tmp/out/. /tmp/send/ && cd /tmp/send || exit 0
echo "$HEAD_SHA $1 $(date -u +%H:%M:%S)" > STATE
git init -q -b main && git add -A
git -c user.name=founden-bot -c user.email=founden-bot@users.noreply.github.com commit -qm "$1"
git push -qf "https://x-access-token:$GH_TOKEN@github.com/$GITHUB_REPOSITORY.git" "main:$RESULTS"
