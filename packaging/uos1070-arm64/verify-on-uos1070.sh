#!/usr/bin/env bash
# Run this ON A REAL UOS 1070 arm64 MACHINE after installing the deb.
# Usage: verify-on-uos1070.sh <path-to-deb>
set -euo pipefail

DEB="${1:?usage: verify-on-uos1070.sh <deb>}"
ROOT="$(cd "$(dirname "$0")" && pwd)"

[ "$(uname -m)" = "aarch64" ] || { echo "FAIL: not an aarch64 host ($(uname -m))" >&2; exit 1; }
command -v dpkg-deb >/dev/null || { echo "FAIL: dpkg-deb missing" >&2; exit 2; }

echo "==> Host glibc"
ldd --version | head -1

echo "==> Package metadata"
dpkg-deb -f "$DEB" Package Version Architecture Depends | sed 's/^/  /'
[ "$(dpkg-deb -f "$DEB" Architecture)" = "arm64" ] || { echo "FAIL: not arm64" >&2; exit 1; }

echo "==> Pre-install dependency check (apt-get -s)"
if command -v apt-get >/dev/null 2>&1; then
  apt-get install -s "./$DEB" 2>&1 | tail -20 || true
fi

echo "==> Install"
if command -v apt-get >/dev/null 2>&1; then
  sudo apt-get install -y "./$DEB"
else
  sudo dpkg -i "$DEB"
fi

echo "==> Binary checks"
BIN="/opt/Obsidian/obsidian"
[ -x "$BIN" ] || { echo "FAIL: $BIN missing" >&2; exit 1; }
readelf -h "$BIN" | grep -q 'Machine:.*AArch64' || { echo "FAIL: not AArch64" >&2; exit 1; }
"$ROOT/check-uos1070.sh" "$BIN" 2.28

echo "==> Runtime ldd resolution"
ldd "$BIN" | grep -i 'not found' && { echo "FAIL: unresolved shared libraries" >&2; exit 1; } || true
ldd "$BIN" | head -20

echo "==> Desktop entry"
DESKTOP="$(dpkg-deb -c "$DEB" | awk '{print $6}' | grep 'applications/.*\.desktop$' | head -1)"
if [ -z "$DESKTOP" ]; then
  echo "FAIL: no desktop entry in package" >&2
  exit 1
fi
INSTALLED_DESKTOP="/${DESKTOP#./}"
grep '^Exec=' "$INSTALLED_DESKTOP" | sed 's/^/  /'
grep -q '^Exec=.*--ozone-platform=x11' "$INSTALLED_DESKTOP" || {
  echo "FAIL: desktop Exec lacks --ozone-platform=x11; Chinese input will not work" >&2
  exit 1
}
desktop-file-validate "$INSTALLED_DESKTOP" 2>/dev/null || echo "  (desktop-file-validate unavailable or skipped)"

echo
echo "PASS: deb installs and binary is UOS1070-compatible."
echo "NEXT: launch Obsidian from the UOS app menu, open a vault, check community plugins load."
