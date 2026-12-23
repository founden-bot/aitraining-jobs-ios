#!/bin/bash
# What the phone showed so far, on the branch results-<the branch it runs from>.
date -u +"%F %T ${1:-}" > out/STATE
rm -rf /tmp/r && cp -r out /tmp/r && cd /tmp/r && git init -q -b "results-$GITHUB_REF_NAME" && git add -A
git -c user.name=founden-bot -c user.email=founden-bot@users.noreply.github.com commit -qm "${1:-results}"
git push -qf "https://x-access-token:$GITHUB_TOKEN@github.com/$GITHUB_REPOSITORY.git" "results-$GITHUB_REF_NAME"
