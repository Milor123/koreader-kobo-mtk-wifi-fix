#!/bin/sh
# Install the MTK WiFi firmware-daemon patch into a KOReader installation on a
# mounted Kobo.
#
# Usage: ./install.sh /path/to/KOBOeReader
#
# The target must be the root of the mounted Kobo volume, i.e. the directory
# that contains ".adds" and ".kobo".

set -eu

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
REPO_DIR=$(dirname "$SCRIPT_DIR")
PATCH="$REPO_DIR/patches/enable-wifi.sh"

usage() {
    echo "Usage: $0 /path/to/KOBOeReader" >&2
    echo "" >&2
    echo "  The path must be the mounted Kobo volume root (it contains .adds/)." >&2
    exit 2
}

[ $# -eq 1 ] || usage
[ "$1" = "-h" ] || [ "$1" = "--help" ] && usage

TARGET_ROOT=$1
KOREADER_DIR="$TARGET_ROOT/.adds/koreader"
TARGET="$KOREADER_DIR/enable-wifi.sh"

if [ ! -d "$KOREADER_DIR" ]; then
    echo "error: $KOREADER_DIR not found." >&2
    echo "       Is that the root of a mounted Kobo volume with KOReader installed?" >&2
    exit 1
fi

if [ ! -f "$TARGET" ]; then
    echo "error: $TARGET not found." >&2
    exit 1
fi

if [ ! -f "$PATCH" ]; then
    echo "error: patch file not found: $PATCH" >&2
    exit 1
fi

# Refuse to double-patch.
if grep -q "LOCAL PATCH: wifi-mtk-firmware-daemons" "$TARGET" 2>/dev/null; then
    echo "Already patched: $TARGET"
    echo "Nothing to do."
    exit 0
fi

# The bundled file is a full replacement, built against one exact upstream
# version. Refuse to apply it over anything else, or a future KOReader release
# would silently lose its upstream changes.
EXPECTED_MD5="94a52a7717a53d5b301917ff8a78902d"

if command -v md5sum >/dev/null 2>&1; then
    ACTUAL_MD5=$(md5sum "$TARGET" | cut -d' ' -f1)
elif command -v md5 >/dev/null 2>&1; then
    ACTUAL_MD5=$(md5 -q "$TARGET")
else
    ACTUAL_MD5=""
    echo "warning: no md5 tool found, cannot verify the target version." >&2
fi

if [ -n "$ACTUAL_MD5" ] && [ "$ACTUAL_MD5" != "$EXPECTED_MD5" ]; then
    echo "error: $TARGET does not match the version this patch was built against." >&2
    echo "" >&2
    echo "  expected md5: $EXPECTED_MD5" >&2
    echo "  actual md5:   $ACTUAL_MD5" >&2
    echo "" >&2
    echo "Your KOReader ships a newer (or different) enable-wifi.sh. Replacing it" >&2
    echo "with this one would silently drop the upstream changes." >&2
    echo "" >&2
    echo "Apply the portable diff instead, which only touches the wmt branch:" >&2
    echo "" >&2
    echo "  cd \"$TARGET_ROOT/.adds/koreader\"" >&2
    echo "  patch -p1 --dry-run < \"$REPO_DIR/patches/enable-wifi-mtk-fix.patch\"" >&2
    echo "" >&2
    echo "If that dry run succeeds, drop --dry-run. Nothing was changed." >&2
    exit 1
fi

BACKUP="$TARGET.orig-backup"
if [ -e "$BACKUP" ]; then
    echo "warning: backup already exists, not overwriting: $BACKUP" >&2
else
    cp "$TARGET" "$BACKUP"
    echo "backup:  $BACKUP"
fi

cp "$PATCH" "$TARGET"
chmod +x "$TARGET"
echo "patched: $TARGET"

# Sanity checks.
if ! sh -n "$TARGET" 2>/dev/null; then
    echo "" >&2
    echo "error: the installed script fails a syntax check." >&2
    echo "       Restoring backup..." >&2
    cp "$BACKUP" "$TARGET"
    echo "       restored. Nothing changed." >&2
    exit 1
fi

if grep -q "$(printf '\r')" "$TARGET" 2>/dev/null; then
    echo "" >&2
    echo "warning: the file contains CRLF line endings." >&2
    echo "         It will not run correctly on the device." >&2
fi

echo ""
echo "Done. Now:"
echo "  1. Unmount/eject the device safely."
echo "  2. Fully power-cycle the Kobo (not just sleep)."
echo "  3. Open KOReader and enable WiFi."
echo ""
echo "Roll back at any time with: $SCRIPT_DIR/uninstall.sh $TARGET_ROOT"