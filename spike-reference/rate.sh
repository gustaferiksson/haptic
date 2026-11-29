#!/bin/zsh
zmodload zsh/datetime zsh/net/socket

count=${1:?usage: rate.sh <count> <interval_ms> <waveform>}
interval_ms=${2:?usage: rate.sh <count> <interval_ms> <waveform>}
waveform=${3:?usage: rate.sh <count> <interval_ms> <waveform>}
sock="$HOME/Library/Application Support/HapticSpike/haptics.sock"

for i in {1..$count}; do
  t0=$EPOCHREALTIME
  zsocket $sock || exit 1
  fd=$REPLY
  print -u $fd -- $waveform
  read -r -u $fd reply
  exec {fd}>&-
  t1=$EPOCHREALTIME
  printf '%d\t%.2f ms\t%s\n' $i $(( (t1 - t0) * 1000 )) "$reply"
  if (( i < count )); then sleep $(( interval_ms / 1000.0 )); fi
done
