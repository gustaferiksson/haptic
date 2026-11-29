#!/bin/sh
printf '%s\n' "${1:?usage: buzz.sh <waveform>}" | nc -U "$HOME/Library/Application Support/HapticSpike/haptics.sock"
