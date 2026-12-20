#!/bin/bash
set -euo pipefail
# Reuse the signed executable even after swift package clean or a toolchain update.
old="$1/Contents"
new="$2/Contents"
name=JuiceClaude
inputs=(Helper/main.swift Sources/Juice/Keychain.swift)
revision=$(shasum -a 256 "${inputs[@]}" Helper/build.sh | shasum -a 256 | cut -d' ' -f1)
mkdir -p "$new/Helpers"
if [[ -f "$old/Resources/$name.revision" && "$(cat "$old/Resources/$name.revision")" == "$revision" ]]; then
  codesign --verify --strict --deep "$1"
  test -f "$old/Helpers/$name" && test ! -L "$old/Helpers/$name" || exit 1
  cp "$old/Helpers/$name" "$new/Helpers/$name"
  cmp "$old/Helpers/$name" "$new/Helpers/$name"
  echo "==> Reused signed $name"
else
  swiftc -O -module-name JuiceClaude "${inputs[@]}" -o "$new/Helpers/$name"
  codesign --force --options runtime --identifier com.kanwar.juice.claude --sign - "$new/Helpers/$name"
  echo "==> Built new $name"
fi
codesign --verify --strict -R='identifier "com.kanwar.juice.claude"' "$new/Helpers/$name"
echo "$revision" > "$new/Resources/$name.revision"
