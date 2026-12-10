#!/bin/sh
# Collect read-only WiFi diagnostics from a Kobo with KOReader installed.
#
# Usage: ./diagnose.sh /path/to/KOBOeReader
#
# Run this BEFORE applying the patch, to confirm the failure condition:
# the firmware daemons should not be running on a freshly booted device where
# WiFi was never enabled from Nickel.
#
# The output is written to the root of the device as "mtk-wifi-diag.txt" so it
# can be retrieved over USB. Nothing is modified.

set -eu

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
REPO_DIR=$(dirname "$SCRIPT_DIR")

usage() {
    echo "Usage: $0 /path/to/KOBOeReader" >&2
    echo "" >&2
    echo "Installs $REPO_DIR/scripts/mtk-wifi-diag.sh on the device and adds a" >&2
    echo "NickelMenu entry to run it." >&2
    exit 2
}

[ $# -eq 1 ] || usage
[ "$1" = "-h" ] || [ "$1" = "--help" ] && usage

TARGET_ROOT=$1
NM_DIR="$TARGET_ROOT/.adds/nm"
DIAG_SRC="$REPO_DIR/scripts/mtk-wifi-diag.sh"
DIAG_DST="$TARGET_ROOT/mtk-wifi-diag.sh"

if [ ! -d "$TARGET_ROOT/.adds/koreader" ]; then
    echo "error: $TARGET_ROOT/.adds/koreader not found." >&2
    echo "       Is that the root of a mounted Kobo volume with KOReader installed?" >&2
    exit 1
fi

cp "$DIAG_SRC" "$DIAG_DST"
chmod +x "$DIAG_DST"
echo "installed: $DIAG_DST"

if [ -d "$NM_DIR" ]; then
    CONFIG="$NM_DIR/config"
    LINE="menu_item :main :MTK WiFi diag :cmd_output :5000:/bin/sh /mnt/onboard/mtk-wifi-diag.sh"
    if [ -f "$CONFIG" ] && grep -qF "mtk-wifi-diag.sh" "$CONFIG"; then
        echo "NickelMenu entry already present, skipping."
    else
        printf '%s\n' "$LINE" >> "$CONFIG"
        echo "added NickelMenu entry to $CONFIG"
    fi
else
    echo "note: $NM_DIR not found, so no menu entry was added." >&2
    echo "      Run it manually from a shell: sh /mnt/onboard/mtk-wifi-diag.sh" >&2
fi

echo ""
echo "On the device: open the main menu and tap \"MTK WiFi diag\"."
echo "Result is written to mtk-wifi-diag.txt on the device root."