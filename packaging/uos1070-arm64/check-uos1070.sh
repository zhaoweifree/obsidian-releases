#!/usr/bin/env bash
# UOS 1070 (glibc 2.28) compatibility gate for an arm64 ELF.
# Usage: check-uos1070.sh <path-to-elf> [max-glibc]
set -euo pipefail

ELF="${1:?usage: check-uos1070.sh <elf> [max-glibc] [bundle-dir]}"
MAX="${2:-2.28}"
BUNDLE="${3:-$(dirname "$ELF")}"
ROOT="$(cd "$(dirname "$0")" && pwd)"
ALLOW="$ROOT/allowed-needed.txt"

command -v readelf >/dev/null || { echo "readelf not found" >&2; exit 2; }
[ -f "$ELF" ] || { echo "not a file: $ELF" >&2; exit 2; }

# --- 1. architecture -------------------------------------------------------
readelf -h "$ELF" | grep -q 'Machine:.*AArch64' || {
  echo "FAIL: not an AArch64 ELF: $ELF" >&2
  readelf -h "$ELF" | grep 'Machine:' >&2 || true
  exit 1
}

# --- 2. GLIBC version ceiling ---------------------------------------------
# readelf -V lists version requirements like GLIBC_2.34 / GLIBC_2.28.
versions="$(readelf -V "$ELF" | grep -oE 'GLIBC_[0-9]+\.[0-9]+' | sort -u -V || true)"
highest="$(printf '%s\n' "$versions" | grep -oE '[0-9]+\.[0-9]+$' | sort -V | tail -1 || true)"
if [ -z "$highest" ]; then
  echo "FAIL: no GLIBC version requirement found; cannot prove UOS1070 compatibility" >&2
  exit 1
fi
if [ "$(printf '%s\n%s\n' "$MAX" "$highest" | sort -V | tail -1)" = "$highest" ] && [ "$highest" != "$MAX" ]; then
  echo "FAIL: ELF requires GLIBC_$highest, UOS1070 provides $MAX" >&2
  echo "  required versions: $(echo "$versions" | tr '\n' ' ')" >&2
  exit 1
fi

# --- 3. dynamic dependencies ----------------------------------------------
# Electron ships private libs (e.g. libffmpeg.so) next to the binary. Those are
# resolved via RPATH/$ORIGIN and are not system dependencies — accept any
# NEEDED soname that is physically present in the bundle directory.
needed="$(readelf -d "$ELF" | sed -n 's/.*NEEDED.*\[\(.*\)\].*/\1/p' | sort -u)"
unknown=0
bundled=0
while IFS= read -r lib; do
  [ -z "$lib" ] && continue
  if [ -e "$BUNDLE/$lib" ]; then
    bundled=$((bundled + 1))
  elif ! grep -qxF "$lib" "$ALLOW"; then
    echo "UNKNOWN NEEDED: $lib" >&2
    unknown=1
  fi
done <<< "$needed"
if [ "$unknown" -ne 0 ]; then
  echo "FAIL: dependency not on UOS1070 allowlist and not bundled. Add it only after verifying on a real UOS1070 arm64 host." >&2
  exit 1
fi

echo "PASS: AArch64 ELF, GLIBC<=$highest (limit $MAX), $(echo "$needed" | grep -c .) NEEDED ($bundled bundled, rest allowlisted)"
