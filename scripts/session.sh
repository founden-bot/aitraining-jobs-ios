#!/bin/bash
# Runs on a Mac of GitHub's: does scripts/steps.sh for every new commit of main and pushes what came out to the branch
# $RESULTS (also after each part). Ends ten minutes after the last commit.
idle=0; last=""
export PATH="/tmp/x/xcodegen/bin:$PATH"
while [ $idle -lt 60 ]; do
  git fetch -q --depth 1 origin main
  head=$(git rev-parse FETCH_HEAD)
  if [ "$head" = "$last" ]; then idle=$((idle + 1)); sleep 10; continue; fi
  last=$head; idle=0
  git reset -q --hard "$head"
  rm -rf /tmp/out; mkdir -p /tmp/out
  cp scripts/steps.sh scripts/send.sh /tmp/
  export HEAD_SHA="$head"
  SECONDS=0
  bash /tmp/steps.sh > /tmp/out/steps.log 2>&1
  echo "exit $? after $SECONDS s" >> /tmp/out/steps.log
  tail -5 /tmp/out/steps.log
  bash /tmp/send.sh done
done
