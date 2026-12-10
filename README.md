<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/banner.png">
    <img src="docs/banner.png" alt="WiFi Fix Patch for Kobo Libra Colour — KOReader, MediaTek MT8113T, no root, AGPL-3.0" width="100%">
  </picture>
</p>

# KOReader Kobo MTK WiFi Fix

Fixes the **device reboot / kernel panic when enabling WiFi inside KOReader** on
MediaTek-based Kobo e-readers, when WiFi has never been enabled from Nickel
since the last boot.

No root. No firmware patching. No flashing. One shell script change.

---

## The problem

On MediaTek Kobo devices (Libra Colour, Clara BW, Clara Colour, and related
hardware), enabling WiFi from KOReader **instantly reboots the device**. There is
no error message, no "Don't Panic" screen, and no `crash.log` entry — the kernel
dies before it can flush anything to disk.

The symptoms:

- The screen goes dark and the device restarts
- It comes back to the Nickel home screen with WiFi still off
- Nothing is logged, because the kernel panics mid-operation
- **It works fine if you enabled WiFi from Nickel at least once since boot**

That last point is the key. It is why the bug looks intermittent and why it is
so hard to report: for most users WiFi was configured during initial setup, so
the failure condition never occurs.

---

## Root cause

MediaTek WiFi chips do not self-initialize. The chip firmware must be loaded by
two daemons:

```
/usr/bin/wmt_loader
/usr/bin/wmt_launcher -p /lib/firmware
```

**Nickel only starts them when WiFi is turned on from Nickel.** They are *not*
started at boot. This was confirmed independently by multiple reporters
(see [References](#references)) and by inspecting the running device.

KOReader's `platform/kobo/enable-wifi.sh`, in its `wmt` branch, loads the kernel
modules and then writes a sequence of commands to `/proc/driver/wmt_dbg` to
power the chip on:

```sh
echo "0xDB9DB9" >/proc/driver/wmt_dbg
echo "7 9 0"    >/proc/driver/wmt_dbg
sleep 1
echo "0xDB9DB9" >/proc/driver/wmt_dbg
echo "7 9 1"    >/proc/driver/wmt_dbg
echo 1 >/dev/wmtWifi
```

However, `/proc/driver/wmt_dbg` and the chip firmware are only initialized once
`wmt_loader` and `wmt_launcher` have run. When `enable-wifi.sh` loads the kernel
modules without those daemons running, the writes to `/proc/driver/wmt_dbg` fail
silently (stderr is discarded), while `/dev/wmtWifi` — exposed by the
`wmt_chrdev_wifi` module — still accepts `echo 1 >/dev/wmtWifi` and attempts to
power up an uninitialized chip. The result is an immediate kernel panic.

In short: **KOReader assumes Nickel already initialized the chip.** That
assumption is false whenever WiFi was never enabled in Nickel after a reboot —
which is exactly the situation of anyone who only ever uses KOReader.

---

## The fix

Start the firmware daemons from `enable-wifi.sh`, wait for the driver nodes to
appear, and only then run the power-on sequence. If the nodes never appear, skip
the sequence instead of writing to nothing.

Three details matter, and getting any of them wrong causes a different bug:

**1. Do not `exit` on failure.** `enable-wifi.sh` is invoked from KOReader's
network manager. Aborting the script leaves the network state desynchronized and
KOReader will not retry until the device is restarted. Guard the commands
instead.

**2. Launch the daemons from `/`, not from the current directory.** `enable-wifi.sh`
runs with its working directory inside `/mnt/onboard`. A background process that
inherits that directory keeps the user partition busy, and KOReader's USB mass
storage helper does a *strict* `umount` that aborts with:

```
filesystem is busy, offending process: wmt_launcher
```

Wrapping the call in `( cd / && exec ... )` and closing stdin prevents this.

**3. Do not launch `wmt_launcher` twice.** Duplicate instances wedge the chip and
produce a repeating `WMT_open -EIO` loop, an interrupt storm, and a CPU-spinning
`btservice` — see [koreader#16046](https://github.com/koreader/koreader/issues/16046).
Check `pidof` first.

The resulting block:

```sh
if ! pidof wmt_launcher >/dev/null 2>&1; then
    [ -x /usr/bin/wmt_loader ] && ( cd / && exec /usr/bin/wmt_loader ) </dev/null >/dev/null 2>&1 &
    sleep 1
    if [ -x /usr/bin/wmt_launcher ]; then
        ( cd / && exec /usr/bin/wmt_launcher -p /lib/firmware ) </dev/null >/dev/null 2>&1 &
    fi
    _wmt_i=0
    while [ ! -e /proc/driver/wmt_dbg ] && [ "$_wmt_i" -lt 5 ]; do
        sleep 1
        _wmt_i=$((_wmt_i + 1))
    done
    unset _wmt_i
fi
```

...followed by wrapping the existing power-on sequence:

```sh
if [ -e /proc/driver/wmt_dbg ]; then
    echo "0xDB9DB9" >/proc/driver/wmt_dbg
    echo "7 9 0"    >/proc/driver/wmt_dbg
    sleep 1
    echo "0xDB9DB9" >/proc/driver/wmt_dbg
    echo "7 9 1"    >/proc/driver/wmt_dbg
    if [ -e /dev/wmtWifi ]; then
        echo 1 >/dev/wmtWifi
    fi
fi
```

See [`patches/enable-wifi.sh`](patches/enable-wifi.sh) for the complete patched
file.

---

## Does this match what Nickel does?

Yes. Strings extracted from `libnickel.so` on stock firmware contain exactly:

```
/usr/bin/wmt_loader > /dev/null &
/usr/bin/wmt_launcher -p /lib/firmware > /dev/null &
```

Both are backgrounded, matching the patch. On firmware 5.x the same two lines
appear (redirected to `/dev/ttyS0` instead):

```
/usr/bin/wmt_loader > /dev/ttyS0 &
/usr/bin/wmt_launcher -p /lib/firmware > /dev/ttyS0 &
```

---

## Tested on

| Item | Value |
|---|---|
| Device | Kobo Libra Colour (N428) |
| Hardware | MediaTek MT8113T, `PLATFORM=mt8113t-ntx`, `PRODUCT=monza` |
| Firmware | 4.45.23655 |
| KOReader | v2026.07.1 (standard build, not `kobov5`) |
| WiFi module | `wlan_drv_gen4m`, interface `wlan0` |

Confirmed working:

- Enabling WiFi from KOReader after a cold boot: **no reboot**, connects normally
- Connecting via USB from inside KOReader (USBMS): **no "filesystem busy" error**
- Initial connection takes a few seconds longer the first time (the wait loop)

The same root cause and the same daemon names are reported on Kobo Clara BW and
Tolino Vision Color (MT8113T). Note that public reports disagree on the exact
Clara BW part number, so treat it as "MediaTek-based Kobo" rather than a specific
silicon revision — the mechanism is identical on all of them. This patch likely
applies there as well, but it is **untested** on those models and has only been
verified end-to-end on the Libra Colour above.

---

## Install

```sh
# 1. Verify your current file matches the version this patch was built against
md5sum /path/to/kobo/.adds/koreader/enable-wifi.sh
# Expected: 94a52a7717a53d5b301917ff8a78902d
# If it differs, use the portable .patch below instead.

# 2. Copy the patched script over the original
cp patches/enable-wifi.sh /path/to/kobo/.adds/koreader/enable-wifi.sh

# 3. Eject safely, then fully power-cycle the device
```

`chmod +x` is unnecessary: the Kobo's onboard partition is FAT32, which has no
Unix permission bits and ignores the mode. KOReader invokes the script through
`sh`, not as an executable.

Or use the helper, which also makes a backup and refuses to double-patch:

```sh
./scripts/install.sh /media/$USER/KOBOeReader
```

If a future KOReader release changes `enable-wifi.sh` so that the full file no
longer applies cleanly, use the portable diff instead, from the root of the
KOReader source tree or a copy of `platform/kobo/`:

```sh
patch -p1 < patches/enable-wifi-mtk-fix.patch
```

Then reboot the device completely and turn WiFi on from inside KOReader.

**The file must keep Unix (LF) line endings.** Editing it on Windows with an
editor that writes CRLF will break the shell script. If in doubt, verify with:

```sh
file .adds/koreader/enable-wifi.sh     # should not say "CRLF"
```

### Notes

- The patch lives in `enable-wifi.sh`, which is part of the KOReader
  installation. **A KOReader update will overwrite it.** Keep a copy of
  `patches/enable-wifi.sh` and reapply after upgrading.
- No system partition is touched. Nothing is mounted read-write. Nothing
  persists outside the KOReader directory.

## Uninstall / rollback

Restore the original file and reboot:

```sh
./scripts/uninstall.sh /media/$USER/KOBOeReader
```

If you do not have a backup, restore from KOReader's own release archive for your
version: `platform/kobo/enable-wifi.sh`. As of this writing, that file is
byte-identical across releases, so the unpatched copy in
[`patches/enable-wifi.sh.orig`](patches/enable-wifi.sh.orig) is also valid for
current KOReader builds.

## Verify it worked

After rebooting and enabling WiFi from KOReader, open a shell on the device
(KOReader's terminal plugin, or SSH) and check:

```sh
pidof wmt_launcher                       # should print a PID
readlink /proc/$(pidof wmt_launcher)/cwd # should print /
fuser -m /mnt/onboard                    # should NOT list that PID
```

The `cwd` check is what tells you the USBMS fix is in place.

---

## Upstream status

As of this writing, KOReader's `master` branch `platform/kobo/enable-wifi.sh` is
byte-identical to the unpatched file shipped with KOReader v2026.07.1 (MD5
`94a52a7717a53d5b301917ff8a78902d`, 8824 bytes) and does not invoke
`wmt_launcher`. The problem is tracked upstream in the issues listed under
[References](#references).

This repository provides a documented, tested workaround in the meantime.
Maintainers and contributors are welcome to adapt any part of it for an upstream
fix.

### Why not just enable WiFi in Nickel once per boot?

That is the commonly suggested workaround, and it does work. But it brings Nickel
online, which means:

- Nickel performs its own firmware update check
- Nickel indexes the on-board library, generating thumbnails for every book
- On devices configured for sideloaded-only use, this is exactly what you were
  trying to avoid

The point of this patch is to keep Nickel offline permanently while still being
able to use WiFi inside KOReader.

### Why not block the update check with DNS or a firewall?

Because the same host serves both. On current firmware,
`ereaderfiles.kobo.com` is used for **firmware downloads and dictionary
downloads**, so blocking it also breaks dictionary sync.

### Why not use `ExcludeSyncFolders` to hide the library from Nickel?

**Do not do this casually.** If a folder has already been indexed by Nickel and
you later add it to `ExcludeSyncFolders`, Nickel treats the files as removed and
**deletes them** during its next purge. This has destroyed users' libraries
([koreader#5430](https://github.com/koreader/koreader/issues/5430)). The setting
is only safe if it is in place *before* the first indexing pass, and a malformed
regex can blacklist the whole partition. Leaving `Books/` visible to Nickel is
harmless: it only creates thumbnails, it does not modify your books.

---

## Caveats

- **A KOReader update reverts it.** Reapply afterwards.
- The first WiFi enable after boot takes ~2–5 seconds longer.
- Once the daemons are running they stay running. That is intentional and matches
  Nickel's behavior on MTK, but it means a wedged chip cannot be recovered
  without a reboot (see [koreader#16046](https://github.com/koreader/koreader/issues/16046)).
- This patch does not change how wpa_supplicant chooses a network. If the device
  prefers a nearby open network over your saved one, that is signal strength, not
  this bug. Set your network as preferred in KOReader's network settings.

## License

**AGPL-3.0**, with an attribution requirement. See [LICENSE](LICENSE) and
[NOTICE](NOTICE).

- `patches/enable-wifi.sh.orig` is an unmodified KOReader file, AGPL-3.0,
  copyright the KOReader contributors.
- The patch, scripts and documentation are AGPL-3.0 with additional terms under
  Section 7(b) of that license, requiring the following attribution to be
  retained when the material is redistributed:

  ```
  MediaTek WiFi daemon fix for KOReader on Kobo
  Original author: Mateo Bohorquez G. (@Milor123)
  https://github.com/Milor123/koreader-kobo-mtk-wifi-fix
  ```

Using it on your own device carries no obligation. Copying it into another
project means keeping that attribution somewhere visible.

MIT would have been simpler, but this patch modifies an AGPL-3.0 file and
distributing that modification under MIT would be a license violation.

## References

The first five were **open** at the time of writing. The last one is **closed**
and is referenced only as documentation of a specific hazard.

- [koreader#12816](https://github.com/koreader/koreader/issues/12816) — *Kobo Libra Colour Crashes When Enabling Wi-Fi* (opened 2024-11-28)
- [koreader#13197](https://github.com/koreader/koreader/issues/13197) — *Clara BW: Device reboots when turning on wifi 1st time from KOReader since boot* (opened 2025-02-02)
- [koreader#13990](https://github.com/koreader/koreader/issues/13990) — *Elipsa 2E: Device reboots if Wi-Fi is enabled in KOReader, but never in Nickel since boot* (opened 2025-06-25)
- [koreader#16222](https://github.com/koreader/koreader/issues/16222) — *Kobo FW 5.x (MTK): Wi-Fi can't come up when KOReader starts without Nickel* (opened 2026-10-12)
- [koreader#16046](https://github.com/koreader/koreader/issues/16046) — *Clara BW: ... intermittent reboot-on-restart when WiFi wedged* (opened 2026-09-10) — documents the duplicate-`wmt_launcher` failure mode
- [koreader#5430](https://github.com/koreader/koreader/issues/5430) — *Nickel indexing KOReader icons after FW 4.17 update* (closed) — referenced only because its thread documents how `ExcludeSyncFolders` deletes already-indexed files

## Contributing

If you reproduce this on another MTK Kobo model or firmware version, please open
an issue with:

- Device model and `PRODUCT=` from `/proc/$(pidof udevd)/environ`
- Firmware version from `.kobo/version`
- KOReader version and whether it is a `kobov5` build
- Output of `pidof wmt_launcher`, `ls /proc/driver/`, `lsmod | grep -E "wmt|wlan"`
- Whether WiFi had ever been enabled from Nickel since the last boot