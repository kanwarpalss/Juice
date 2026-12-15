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
swiftc -I "$bin/Modules" "$bin"/JuiceCore.build/*.swift.o \
  "${sources[@]}" Tests/Refresh/main.swift -o "$bin/JuiceRefreshChecks"
"$bin/JuiceRefreshChecks"
