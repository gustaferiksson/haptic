#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"

started_system=false
if ! container system status >/dev/null 2>&1; then
  container system start --disable-kernel-install
  started_system=true
fi
trap '$started_system && container system stop' EXIT

mkdir -p ../.build/nuget
container run --rm \
  --volume "$PWD:/work" \
  --volume "$PWD/../.build/nuget:/root/.nuget/packages" \
  --workdir /work/src \
  mcr.microsoft.com/dotnet/sdk:10.0 \
  sh -c 'dotnet build -c Release \
    && dotnet tool install --tool-path /tmp/t LogiPluginTool --version 6.4.2.3599 \
    && /tmp/t/logiplugintool pack ../bin/Release /tmp/HapticBridge.lplug4 \
    && /tmp/t/logiplugintool verify /tmp/HapticBridge.lplug4'

rsync -a --delete bin/Release/ dist/
