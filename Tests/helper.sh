#!/bin/bash
# Run after ./build.sh. Only exercise disposable copies, never the login Keychain.
set -euo pipefail
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
old="$scratch/Old.app"
new="$scratch/New.app"
ditto dist/Juice.app "$old"
mkdir -p "$new/Contents/Resources"
path=Contents/Helpers/JuiceClaude
bash Helper/build.sh "$old" "$new"
cmp "$old/$path" "$new/$path"
if "$new/$path" unknown > "$scratch/result"; then
  exit 1
else
  test "$?" = 64 && test ! -s "$scratch/result" || exit 1
fi
printf 'damage' >> "$old/$path"
if bash Helper/build.sh "$old" "$new"; then
  echo "Accepted a damaged helper" >&2
  exit 1
fi
echo "Helper reuse and rejection checks passed."
