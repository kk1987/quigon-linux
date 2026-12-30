#!/bin/bash
# pm-test.sh <log> <level...>: hibernate pm_test levels with the fragile drivers off; stops at the first failure
log=$1; shift; exec >> "$log" 2>&1
say() { echo "$(date +%T.%N | cut -c1-12) $*"; sync "$log"; }
sleep 4; say "== begin: $*"; /usr/local/libexec/quigon/hibernate-detach unload; sync
echo shutdown > /sys/power/disk
for l in "$@"; do
  echo "$l" > /sys/power/pm_test; say "level $l: start"; sync
  if echo disk > /sys/power/state; then say "level $l: ok"; else say "level $l: FAILED"; break; fi
  sleep 1
done
echo none > /sys/power/pm_test; /usr/local/libexec/quigon/hibernate-detach load; say "== end"
