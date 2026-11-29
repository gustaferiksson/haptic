#!/bin/zsh
zmodload zsh/net/socket
set -u

count=${1:-4}
sock="$HOME/Library/Application Support/Haptic/bridge.sock"
zsocket $sock || { print "HapticBridge isn't listening on $sock"; exit 1 }
fd=$REPLY

print "Hold the MX Master 4. Each line sends one waveform $count times at the given gap straight to HapticBridge (no limiter), then waits 2 s."
for name waveform in tap subtle_collision click sharp_state_change bump damp_collision notify happy_alert attention knock \
    success completed failure angry_alert warning mad ring ringing celebrate firework; do
  for gap in 250 150 100 50; do
    print -n "$name ($waveform), $count x $gap ms: "
    replies=()
    for i in {1..$count}; do
      print -u $fd -- $waveform
      read -r -u $fd reply
      replies+=$reply
      (( i < count )) && sleep $(( gap / 1000.0 ))
    done
    print ${(j:, :)${(u)replies}}
    sleep 2
  done
done
exec {fd}>&-
