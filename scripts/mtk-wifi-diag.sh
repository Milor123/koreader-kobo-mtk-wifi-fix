#!/bin/sh
# Read-only WiFi diagnostics for MediaTek Kobo devices running KOReader.
# Writes results to /mnt/onboard/mtk-wifi-diag.txt
#
# Nothing here modifies the device. No credentials are read or printed.

OUT=/mnt/onboard/mtk-wifi-diag.txt

{
echo "=============================================="
echo " MTK WiFi DIAG - $(date)"
echo "=============================================="
echo
echo "--- VERSION / ENV ---"
echo "version:  $(cut -d, -f1,3 /mnt/onboard/.kobo/version 2>/dev/null)"
echo "PLATFORM=${PLATFORM}"
echo "PRODUCT=${PRODUCT}"
echo "WIFI_MODULE=${WIFI_MODULE}"
echo "INTERFACE=${INTERFACE}"
echo
echo "--- FIRMWARE DAEMONS ---"
for b in /usr/bin/wmt_launcher /usr/bin/wmt_loader; do
    if [ -x "$b" ]; then
        echo "$b : executable"
    else
        echo "$b : MISSING or not executable"
    fi
done
echo -n "wmt_launcher pid: "
pidof wmt_launcher 2>/dev/null || echo "NONE  <-- this is the bug condition"
echo -n "wmt_loader pid:   "
pidof wmt_loader 2>/dev/null || echo "NONE"
echo
echo "--- DRIVER NODES ---"
[ -e /proc/driver/wmt_dbg ] && echo "/proc/driver/wmt_dbg : exists" || echo "/proc/driver/wmt_dbg : MISSING"
[ -e /dev/wmtWifi ]         && echo "/dev/wmtWifi         : exists" || echo "/dev/wmtWifi         : MISSING"
echo
echo "/proc/driver contents: $(ls /proc/driver/ 2>/dev/null | tr '\n' ' ')"
echo
echo "--- MODULES ---"
lsmod 2>/dev/null | grep -iE "wmt|wlan" || echo "(no wmt/wlan modules loaded)"
echo
echo "--- INTERFACES ---"
ifconfig 2>/dev/null | grep -E "^[a-z]" | cut -d: -f1 | tr '\n' ' '
echo
echo
echo "--- MTK FIRMWARE FILES ---"
ls /lib/firmware/ 2>/dev/null | grep -iE "^mt|wmt|rom_patch" | head -15 || echo "(not listable)"
echo
echo "--- USBMS SANITY ---"
_wl=$(pidof wmt_launcher 2>/dev/null)
if [ -n "$_wl" ]; then
    echo "PID: $_wl"
    echo "cwd: $(readlink /proc/$_wl/cwd 2>/dev/null || echo '?')   <-- must be /"
    fds=$(ls -l /proc/$_wl/fd 2>/dev/null | grep -c "/mnt/onboard")
    echo "fds pointing into /mnt/onboard: $fds   <-- must be 0"
else
    echo "(wmt_launcher not running)"
fi
echo -n "fuser -m /mnt/onboard: "
fuser -m /mnt/onboard 2>&1 || echo "(none)"
echo
echo "--- NICKEL CONFIG ---"
echo -n "AIRPLANE_MODE:  "
grep -m1 "^AIRPLANE_MODE=" /mnt/onboard/.kobo/Kobo/"Kobo eReader.conf" 2>/dev/null | cut -d= -f2
echo -n "SideloadedMode: "
grep -m1 "^SideloadedMode=" /mnt/onboard/.kobo/Kobo/"Kobo eReader.conf" 2>/dev/null | cut -d= -f2
echo
echo "--- NICKEL EXPECTED DAEMON COMMANDS (strings from libnickel) ---"
if [ -r /usr/local/Kobo/libnickel.so.1.0.0 ]; then
    strings /usr/local/Kobo/libnickel.so.1.0.0 2>/dev/null | grep -E "wmt_loader|wmt_launcher|mt66xx" | head -5
else
    echo "(libnickel not readable)"
fi
echo
echo "=============================================="
echo " END"
echo "=============================================="
} > "$OUT" 2>&1

sync
cat "$OUT"