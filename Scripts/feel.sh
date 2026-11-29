#!/bin/zsh
set -u
cd "${0:A:h}/.."

mkdir -p .build
swiftc -O Scripts/actuate.swift -o .build/actuate || exit 1
haptic=dist/Haptic.app/Contents/Helpers/haptic

print "Open the lid and rest a finger on the trackpad. Each step plays once, then waits 2 s."
print "\n== Raw actuation IDs (Scripts/actuate.swift, this process)"
for id in {1..16}; do
  print -n "ID $id: "
  .build/actuate $id && print "ok" || print "failed (exit $?)"
  sleep 2
done

print "\n== Planned sequences (PLAN §3, through the agent: $haptic play <name> --device trackpad)"
$haptic status
started=$(date '+%Y-%m-%d %H:%M:%S')
$haptic list | while read -r name meaning; do
  print -n "$name, $meaning: "
  $haptic play $name --device trackpad && print "accepted" || print "failed (exit $?)"
  sleep 2
done

print "\n== Agent trackpad errors during the sequences (none means every MTActuator call returned 0)"
/usr/bin/log show --style compact --start "$started" --predicate 'subsystem == "dev.gustaf.Haptic" AND category == "trackpad"' | tail -n +2
