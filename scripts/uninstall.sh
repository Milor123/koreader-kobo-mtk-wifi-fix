#!/bin/sh
# Restore the original (unpatched) enable-wifi.sh on a mounted Kobo.
#
# Usage: ./uninstall.sh /path/to/KOBOeReader

set -eu

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
REPO_DIR=$(dirname "$SCRIPT_DIR")

usage() {
    echo "Usage: $0 /path/to/KOBOeReader" >&2
    exit 2
}

[ $# -eq 1 ] || usage
[ "$1" = "-h" ] || [ "$1" = "--help" ] && usage

TARGET_ROOT=$1
KOREADER_DIR="$TARGET_ROOT/.adds/koreader"
TARGET="$KOREADER_DIR/enable-wifi.sh"
BACKUP="$TARGET.orig-backup"
PRistine="$REPO_DIR/patches/enable-wifi.sh.orig"

if [ ! -d "$KOREADER_DIR" ]; then
    echo "error: $KOREADER_DIR not found." >&2
    echo "       Is that the root of a mounted Kobo volume with KOReader installed?" >&2
    exit 1
fi

if [ -f "$BACKUP" ]; then
    cp "$BACKUP" "$TARGET"
    echo "restored from backup: $BACKUP"
elif [ -f "$PRistine" ]; then
    cp "$PRistine" "$TARGET"
    echo "restored from bundled original: $PRistine"
else
    echo "error: no backup found at $BACKUP" >&2
    echo "       and no bundled original at $PRistine" >&2
    exit 1
fi

chmod +x "$TARGET"
echo "done: $TARGET"
echo ""
echo "Power-cycle the Kobo for the change to take effect."