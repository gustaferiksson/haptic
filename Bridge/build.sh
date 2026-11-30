#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"

build='dotnet build -c Release \
  && dotnet tool install --tool-path "$TOOLS" LogiPluginTool --version 6.4.2.3599 \
  && "$TOOLS/logiplugintool" pack ../bin/Release "$TOOLS/HapticBridge.lplug4" \
  && "$TOOLS/logiplugintool" verify "$TOOLS/HapticBridge.lplug4"'

if ! command -v container >/dev/null && command -v dotnet >/dev/null; then
  # The tool's apphost finds the runtime only through DOTNET_ROOT when dotnet isn't in /usr/local/share/dotnet (Homebrew).
  export DOTNET_ROOT="${DOTNET_ROOT:-$(dirname "$(readlink -f "$(command -v dotnet)")")}"
  (cd src && TOOLS="$(mktemp -d)" sh -c "$build")
else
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
    --env TOOLS=/tmp/t \
    mcr.microsoft.com/dotnet/sdk:10.0 \
    sh -c "$build"
fi

rsync -a --delete bin/Release/ dist/
