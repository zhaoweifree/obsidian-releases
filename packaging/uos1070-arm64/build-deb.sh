#!/usr/bin/env bash
# Build an arm64 .deb for UOS 1070 from the official Obsidian arm64 tarball.
#
# This repo does NOT contain Obsidian source code. The script repackages the
# official, signed upstream arm64 release into a Debian arm64 package; it does
# not compile anything. Run it on Linux (CI: ubuntu-latest).
#
# Usage: build-deb.sh <version>     e.g. build-deb.sh 1.15.1
# Env:   WORKDIR (optional build root), GITHUB_TOKEN (optional, higher API rate)
set -euo pipefail

VERSION="${1:?usage: build-deb.sh <version>}"
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+(\.[0-9]+)?$ ]] || { echo "bad version: $VERSION" >&2; exit 2; }

ROOT="$(cd "$(dirname "$0")" && pwd)"
WORK="${WORKDIR:-$ROOT/.build}"
OUT="$WORK/out"
mkdir -p "$OUT"

UPSTREAM="obsidianmd/obsidian-releases"
TAG="v${VERSION}"
BASE="https://github.com/${UPSTREAM}/releases/download/${TAG}"
API="https://api.github.com/repos/${UPSTREAM}/releases/tags/${TAG}"
ARM_ASSET="obsidian-${VERSION}-arm64.tar.gz"
DEB_ASSET="obsidian_${VERSION}_amd64.deb"

for cmd in curl jq tar readelf dpkg-deb sha256sum ar; do
  command -v "$cmd" >/dev/null || { echo "missing command: $cmd" >&2; exit 2; }
done

CURL_AUTH=()
if [ -n "${GITHUB_TOKEN:-}" ]; then
  CURL_AUTH=(-H "Authorization: Bearer ${GITHUB_TOKEN}")
fi

echo "==> Fetch release metadata"
curl -fsSL --retry 3 --retry-delay 2 "${CURL_AUTH[@]}" -H "Accept: application/vnd.github+json" \
  -o "$WORK/release.json" "$API"

asset_sha() {
  jq -r --arg n "$1" '.assets[]? | select(.name == $n) | .digest // empty' "$WORK/release.json" | sed 's/^sha256://'
}

ARM_SHA="$(asset_sha "$ARM_ASSET")"
DEB_SHA="$(asset_sha "$DEB_ASSET")"
[ -n "$ARM_SHA" ] || { echo "no sha256 digest for $ARM_ASSET" >&2; exit 1; }
[ -n "$DEB_SHA" ] || { echo "no sha256 digest for $DEB_ASSET" >&2; exit 1; }

download_verified() {
  local name="$1" sha="$2"
  echo "==> Download $name"
  curl -fL --retry 3 --retry-delay 2 -o "$WORK/$name" "$BASE/$name"
  printf '%s  %s\n' "$sha" "$WORK/$name" | sha256sum -c -
}

download_verified "$ARM_ASSET" "$ARM_SHA"
download_verified "$DEB_ASSET" "$DEB_SHA"

# --- unpack upstream arm64 tree -------------------------------------------
echo "==> Unpack arm64 tree"
SRC="$WORK/src"
rm -rf "$SRC"
mkdir -p "$SRC"
tar -xzf "$WORK/$ARM_ASSET" -C "$SRC"
mapfile -t TOPS < <(find "$SRC" -mindepth 1 -maxdepth 1 -type d)
[ "${#TOPS[@]}" -eq 1 ] || { echo "expected one top-level dir in tarball, got ${#TOPS[@]}" >&2; exit 1; }
TOP="${TOPS[0]}"

ELF=""
while IFS= read -r f; do
  if readelf -h "$f" 2>/dev/null | grep -q 'Machine:.*AArch64'; then
    ELF="$f"
    break
  fi
done < <(find "$TOP" -type f -name obsidian -perm -u+x)
[ -n "$ELF" ] || { echo "no AArch64 'obsidian' ELF found in tarball" >&2; exit 1; }

echo "==> Compatibility gate on $(basename "$ELF")"
"$ROOT/check-uos1070.sh" "$ELF" 2.28

# --- stage package ---------------------------------------------------------
PKG="$WORK/pkg"
rm -rf "$PKG"
mkdir -p "$PKG/DEBIAN" "$PKG/opt/Obsidian" "$PKG/usr/share/applications" \
         "$PKG/usr/share/icons" "$PKG/usr/share/doc/obsidian"
cp -a "$TOP"/. "$PKG/opt/Obsidian/"

BIN_REL="${ELF#"$TOP"/}"
if [ "$BIN_REL" != "obsidian" ]; then
  ln -sfn "$BIN_REL" "$PKG/opt/Obsidian/obsidian"
fi

# Maintainer scripts, desktop entry and icons: architecture-independent, taken
# from the official upstream amd64 deb so behavior matches the official package.
echo "==> Import maintainers scripts / desktop / icons from official deb"
dpkg-deb --ctrl-tarfile "$WORK/$DEB_ASSET" > "$WORK/control.tar"
mkdir -p "$WORK/ctrl"
tar -xf "$WORK/control.tar" -C "$WORK/ctrl"
cp "$WORK/ctrl/postinst" "$PKG/DEBIAN/postinst"
cp "$WORK/ctrl/postrm"  "$PKG/DEBIAN/postrm"
chmod 0755 "$PKG/DEBIAN/postinst" "$PKG/DEBIAN/postrm"

OFFICIAL="$WORK/official"
rm -rf "$OFFICIAL"
mkdir -p "$OFFICIAL"
dpkg-deb -x "$WORK/$DEB_ASSET" "$OFFICIAL"
cp -a "$OFFICIAL/usr/share/applications/." "$PKG/usr/share/applications/"
cp -a "$OFFICIAL/usr/share/icons/." "$PKG/usr/share/icons/"
if [ -f "$OFFICIAL/usr/share/doc/obsidian/changelog.gz" ]; then
  cp -a "$OFFICIAL/usr/share/doc/obsidian/changelog.gz" "$PKG/usr/share/doc/obsidian/"
fi

# UOS 1070's Chinese input method does not work when Electron auto-selects
# Wayland. Force the X11 ozone backend via the desktop entry's Exec line.
echo "==> Patch desktop entries for UOS 1070 input methods"
mapfile -t DESKTOPS < <(find "$PKG/usr/share/applications" -maxdepth 1 -type f -name '*.desktop')
[ "${#DESKTOPS[@]}" -gt 0 ] || { echo "no desktop entry to patch" >&2; exit 1; }
bash "$ROOT/patch-desktop-x11.sh" "${DESKTOPS[@]}"
grep -q '^Exec=.*--ozone-platform=x11' "$PKG/usr/share/applications/md.obsidian.Obsidian.desktop" || {
  echo "X11 ozone flag missing from desktop entry" >&2
  exit 1
}

INSTALLED_KB="$(du -sk "$PKG" | cut -f1)"
cat > "$PKG/DEBIAN/control" <<EOF
Package: obsidian
Version: ${VERSION}
License: UNLICENSED
Vendor: Dynalist Inc.
Architecture: arm64
Maintainer: Dynalist Inc.
Installed-Size: ${INSTALLED_KB}
Depends: libc6 (>= 2.28), libgtk-3-0, libnotify4, libnss3, libxss1, libxtst6, xdg-utils, libatspi2.0-0, libuuid1, libsecret-1-0, libgbm1, libasound2, libdrm2, libxkbcommon0, libcups2, libexpat1, libxshmfence1
Recommends: libappindicator3-1
Section: default
Priority: optional
Homepage: https://obsidian.md
Description: Obsidian (UOS 1070 arm64 repack)
 Official Obsidian arm64 release repackaged as a Debian arm64 package for
 UOS 1070 (glibc 2.28). Obsidian is proprietary; this package contains no
 source code and is not affiliated with Dynalist Inc.
EOF

echo "==> Build .deb"
DEB="$OUT/obsidian_${VERSION}_arm64.deb"
rm -f "$DEB"
# UOS 1070's dpkg predates zstd support. Force xz for both control and data
# members (the official upstream deb uses xz too), then assert it.
dpkg-deb --root-owner-group -Zxz --build "$PKG" "$DEB"

# --- package checks --------------------------------------------------------
echo "==> Verify package"
MEMBERS="$(ar t "$DEB")"
grep -qx 'control.tar.xz' <<<"$MEMBERS" || { echo "control.tar is not xz-compressed" >&2; exit 1; }
grep -qx 'data.tar.xz' <<<"$MEMBERS" || { echo "data.tar is not xz-compressed" >&2; exit 1; }
[ "$(dpkg-deb -f "$DEB" Architecture)" = "arm64" ] || { echo "wrong architecture" >&2; exit 1; }
[ "$(dpkg-deb -f "$DEB" Version)" = "$VERSION" ] || { echo "wrong version" >&2; exit 1; }
dpkg-deb -c "$DEB" > "$WORK/package-contents.txt"
grep -q '/opt/Obsidian/obsidian' "$WORK/package-contents.txt" || { echo "binary missing from package" >&2; exit 1; }
sha256sum "$DEB" > "$DEB.sha256"

{
  echo "# Obsidian ${VERSION} for UOS 1070 / arm64"
  echo
  echo "Repackaged from the official upstream arm64 artifact:"
  echo "https://github.com/${UPSTREAM}/releases/tag/${TAG}"
  echo
  echo "- Architecture: arm64"
  echo "- Target: UOS 1070 (glibc 2.28)"
  echo "- Compatibility gate: AArch64 ELF, GLIBC <= 2.28, DT_NEEDED allowlist"
  echo "- Deb compression: xz (compatible with UOS 1070 dpkg; no zstd)"
  echo "- Desktop entry forces \`--ozone-platform=x11\` so Chinese input works on UOS 1070"
  echo "- Install: \`sudo dpkg -i obsidian_${VERSION}_arm64.deb\`"
  echo "- Obsidian is proprietary software; this is an unofficial repack."
  echo
  echo "## SHA256"
  echo
  echo '```'
  printf '%s  %s\n' "$(cut -d' ' -f1 "$DEB.sha256")" "obsidian_${VERSION}_arm64.deb"
  echo '```'
} > "$OUT/RELEASE_NOTES.md"

echo "DEB=$DEB"
echo "SHA256=$(cut -d' ' -f1 "$DEB.sha256")"
echo "NOTES=$OUT/RELEASE_NOTES.md"
