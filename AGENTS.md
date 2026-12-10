# AGENTS.md

Instructions for AI coding agents helping a user apply or evaluate this patch.

This repository contains a **workaround for a KOReader bug** on MediaTek-based
Kobo e-readers: enabling WiFi from KOReader causes a kernel panic and reboot when
WiFi has never been enabled from Nickel since the last boot. The fix starts the
MediaTek firmware daemons (`wmt_loader`, `wmt_launcher`) before KOReader powers
the chip on.

Your job is to help the user **safely verify preconditions, apply the patch, and
confirm it worked** — or to conclude that their device does not need it.

---

## Hard rules — do not violate these

- **Never modify anything outside `.adds/koreader/`.** No system partition, no
  firmware, no `.kobo/Kobo/Kobo eReader.conf`.
- **Never edit `ExcludeSyncFolders`.** If a folder was already indexed by Nickel
  and you add it to `ExcludeSyncFolders`, Nickel **deletes those files** on its
  next purge. Users have lost entire libraries this way (koreader#5430). This is
  unrelated to this patch; if the user asks, tell them not to.
- **Never overwrite `enable-wifi.sh` without checking its MD5 first.** A full
  file replacement built for one version silently drops upstream changes in
  another. Use `scripts/install.sh`, which enforces this, or check manually.
- **Never advise enabling WiFi from Nickel "just once"** as a permanent solution.
  It works, but it brings Nickel online, which triggers its firmware update check
  and library indexing — the exact things many users are avoiding.
- **Never apply the patch while the device is in USBMS mode** as seen by the host.
  Copy files, then eject safely, then power-cycle.

---

## Step 0 — Identify the device and confirm the bug applies

Ask the user for these, or read them if the device is mounted:

```sh
cat <MOUNT>/.kobo/version                     # serial,kernel,firmware,...
cat <MOUNT>/.adds/koreader/git-rev            # KOReader version
cat <MOUNT>/.kobo/Kobo/"Kobo eReader.conf" | grep -E "AIRPLANE_MODE|SideloadedMode"
```

The patch only applies when **all** of these hold:

| Check | Expected |
|---|---|
| SoC | MediaTek. `PLATFORM=mt8113t-ntx` or similar `*-ntx` |
| WiFi module | `wlan_drv_gen4m` (not `moal`, not `dhd`) |
| Symptom | Enabling WiFi **inside KOReader** reboots the device |
| Symptom detail | It works if WiFi was enabled from Nickel at least once since boot |
| No crash log | `crash.log` has no entry for the incident (kernel panic, not app crash) |

If the SoC is not MediaTek, or the symptom differs, **stop**. This patch does not
apply.

To read `PLATFORM` and `WIFI_MODULE`, run `scripts/diagnose.sh <MOUNT>` and have
the user tap the NickelMenu entry it installs (or run
`sh /mnt/onboard/mtk-wifi-diag.sh` on the device). The output file
`mtk-wifi-diag.txt` lands on the device root.

### The decisive signal

```sh
pidof wmt_launcher     # empty output == the bug condition
```

Empty means the firmware daemons are not running, which is exactly when
`enable-wifi.sh` writes to a driver that was never initialized. If
`wmt_launcher` **is** running, the user's reboot has a different cause — do not
apply this patch, investigate separately.

---

## Step 1 — Check the target file version

```sh
md5sum <MOUNT>/.adds/koreader/enable-wifi.sh
```

| MD5 | Meaning | Action |
|---|---|---|
| `94a52a7717a53d5b301917ff8a78902d` | Stock KOReader v2026.07.1 | Use `scripts/install.sh` |
| anything else | Different KOReader release | Use the portable diff, not the full file |

The bundled full file is a **complete replacement** built against that exact
version. Applying it over a different release would roll back unrelated upstream
changes without warning.

For a different release, from inside `.adds/koreader/`:

```sh
patch -p1 --dry-run < <REPO>/patches/enable-wifi-mtk-fix.patch
```

Only drop `--dry-run` if it applies cleanly. The diff touches only the `"wmt")`
branch.

---

## Step 2 — Install

```sh
<REPO>/scripts/install.sh <MOUNT>
```

What it does, and what you should verify in its output:

1. Refuses if the file is already patched (idempotent).
2. Verifies the MD5 and **aborts** on a mismatch, telling the user to use the
   `.patch` instead.
3. Backs up the original to `enable-wifi.sh.orig-backup`.
4. Copies the patched file.
5. Runs `sh -n` on the result and **restores the backup if the syntax check
   fails**.

Then: eject safely, and **power-cycle the device** (not sleep, not reboot from
NickelMenu alone — a full off/on).

---

## Step 3 — Verify it worked

Ask the user to open KOReader and enable WiFi. Success looks like:

- No reboot, no dark screen
- First connection takes ~2–5 seconds longer than usual (the wait loop)
- WiFi connects normally

Then verify on the device (KOReader terminal plugin or SSH):

```sh
pidof wmt_launcher                        # must print a PID
readlink /proc/$(pidof wmt_launcher)/cwd  # must print "/"
fuser -m /mnt/onboard                     # must NOT list that PID
```

The `cwd` check matters: if it is not `/`, the daemon is holding the user
partition busy and USB mass storage will fail with
`filesystem is busy, offending process: wmt_launcher`. Fix it by making sure the
launch is wrapped as `( cd / && exec ... ) </dev/null`, which the shipped patch
already does.

---

## Step 4 — Roll back if needed

```sh
<REPO>/scripts/uninstall.sh <MOUNT>
```

Restores from `enable-wifi.sh.orig-backup`, or from
`patches/enable-wifi.sh.orig` if the backup is missing. Verify with:

```sh
md5sum <MOUNT>/.adds/koreader/enable-wifi.sh   # expect 94a52a7717a53d5b301917ff8a78902d
```

---

## Common mistakes and what to do instead

- **Launching the daemons with the working directory still on `/mnt/onboard`** —
  breaks USBMS. Always `( cd / && exec ... )` with stdin closed.
- **`exit 1` on a guard failure** — `enable-wifi.sh` is called from KOReader's
  network manager; aborting desynchronizes its network state and KOReader will
  not retry until restart. Guard the commands, never abort the script.
- **Launching `wmt_launcher` unconditionally** — duplicate instances wedge the
  chip (`WMT_open -EIO` loop, interrupt storm, CPU-spinning `btservice`). Always
  check `pidof` first.
- **Assuming a `crash.log` will exist** — there is none. The kernel panics before
  it can flush to disk. Absence of a log is the expected symptom, not evidence
  that nothing happened.

---

## What this patch does not fix

- Network selection. If the device joins a nearby **open** network instead of the
  saved one, that is wpa_supplicant preferring signal strength. Fix it in
  KOReader's network settings, not here.
- Library indexing by Nickel. Harmless; it only creates thumbnails.
- Anything about firmware updates or the Kobo store.

## Reference

Full explanation, root-cause analysis, and upstream issue links: `README.md`.
