#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
swift build --target JuiceCore
bin="$(swift build --show-bin-path)"
sources=()
for source in Sources/Juice/*.swift; do
  if [[ "$source" != Sources/Juice/main.swift ]]; then
    sources+=("$source")
  fi
done
if [[ -f "$bin/JuiceCore.o" ]]; then
  core=(-I "$bin" "$bin/JuiceCore.o")
else
  core=(-I "$bin/Modules" "$bin"/JuiceCore.build/*.swift.o)
fi
swiftc "${core[@]}" \
  "${sources[@]}" Tests/Refresh/main.swift -o "$bin/JuiceRefreshChecks"
"$bin/JuiceRefreshChecks"
