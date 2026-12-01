#!/usr/bin/env bash
# Force the X11 ozone backend for Obsidian desktop entries.
# UOS 1070's Chinese input method is not reachable when Electron picks Wayland.
set -euo pipefail

[ "$#" -gt 0 ] || { echo "usage: patch-desktop-x11.sh <desktop-file>..." >&2; exit 2; }
FLAG='--ozone-platform=x11'

for f in "$@"; do
  [ -f "$f" ] || { echo "desktop file not found: $f" >&2; exit 1; }

  tmp="$(mktemp "${f}.XXXXXX")"
  awk -v flag="$FLAG" '
    /^Exec=/ {
      line = $0
      sub(/^Exec=/, "", line)
      gsub(/--ozone-platform=[^[:space:]]+/, "", line)
      gsub(/[[:space:]]+/, " ", line)
      sub(/^ +/, "", line)
      sub(/ +$/, "", line)

      if (line == "") {
        print "Exec=" flag
      } else if (match(line, /%[UuFfDdNnIi]/)) {
        pre = substr(line, 1, RSTART - 1)
        post = substr(line, RSTART)
        sub(/ +$/, "", pre)
        print "Exec=" pre " " flag " " post
      } else {
        print "Exec=" line " " flag
      }
      next
    }
    { print }
  ' "$f" > "$tmp"

  cat "$tmp" > "$f"
  rm -f "$tmp"

  grep -q "^Exec=.*${FLAG}" "$f" || { echo "failed to patch Exec in $f" >&2; exit 1; }
  echo "patched: $f"
done
