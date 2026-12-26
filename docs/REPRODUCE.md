# Build, install and roll back kppfast

[Overview](../README.md) · [Installer behavior](../install/README.md) · [Test guide](TESTING.md) · [Switch reference](../src/README.md)

> **Disclaimer.** Educational and research documentation of the author's personal experiments on their own device.
> This page records how the author built, installed and measured the code, for transparency. It is not a
> recommendation to modify any device. Modifying a Kindle may violate Amazon's terms of use, may void the warranty and
> can make the device unusable ("brick" it). No support is provided. Anything you do with it is entirely at your own
> risk. The project does not circumvent DRM or access protected content and must not be used to do so. Respect
> Amazon's copyrights and trademarks. Not affiliated with or endorsed by Amazon.

### Responsible use

- Only on a device you own. Only Kindle Oasis 3 on firmware 5.18.2: everything else is refused by the checks or untested.
- Never redistribute Amazon files: not the device libraries you link against, not the generated `hot_bytes.h`,
  not a `libkpphot.so` you built (it embeds those firmware bytes), not symbol dumps, not screenshots of your books.
  `.gitignore` excludes them; keep it that way in forks. The other built libraries contain no firmware bytes, but
  sharing binaries is not needed: everyone builds from source.
- Do not use any of this to get at book content or to remove copy protection. Nothing here does that.
- Keep a way back before you start (kill switch, KUAL safe mode, `rollback.sh`), and test one switch at a time.

### 0. Prerequisites

- A Kindle Oasis 3, FW 5.18.2, that **you have already jailbroken yourself** with root shell access (SSH or USB
  network) and KUAL. This project does not provide or link jailbreak tools; how the author's device was prepared is recorded in
  [DEVICE-SETUP](DEVICE-SETUP.md).
- A computer with Docker (the build runs in a `linux/arm/v7` container under QEMU) and Python 3.
- SSH configured under a root shell alias. Examples use `kindle`. Use your own alias in both the host commands and the `KINDLE` variable.

### 1. Collect your own device files (private, never commit)

    mkdir -p ~/kindle-private/klibs ~/kindle-private/syms
    scp kindle:/lib/libc.so.6 kindle:/lib/libpthread.so.0 kindle:/lib/libdl.so.2 ~/kindle-private/klibs/

The libraries are linked against your device's glibc 2.20, so the result never needs a newer symbol version.
For `libkpphot` you also need the binaries it patches (names in `tools/genbytes.py`, e.g. `/app/bin/KPPMainAppV2`,
`libgdk-x11-2.0.so.0.2000.1`, `libcairo.so.2.11000.0`, `libX11.so.6.3.0`, `libImageUtils.so`, `libReactNative.so`,
`libpixman-1.so.0.18.4`; find them with `cat /proc/$(pidof KPPMainApp)/maps`). Copy them into `~/kindle-private/syms`.

### 2. Check that your firmware matches

    python3 -I tools/genbytes.py --hash ~/kindle-private/syms > ~/kindle-private/my-hashes.txt
    diff ~/kindle-private/my-hashes.txt docs/EXPECTED-HASHES.txt && echo "identical binaries"

This is the hash-only variant: it writes no firmware bytes. `EXPECTED-HASHES.txt` lists the stock 5.18.2 files. If
anything differs, stop: the offsets in this project do not apply to your binaries, and individual runtime checks cover only their own sites. (On the author's device `KPPMainAppV2` itself had a different sha256 because of an unrelated
modification outside all checked regions; its region hashes were identical.)

### 3. Build

    python3 -I tools/genbytes.py ~/kindle-private/syms ~/kindle-private/hot_bytes.h   # stays outside the repo
    KLIBS=~/kindle-private/klibs HOTBYTES=~/kindle-private/hot_bytes.h ./build.sh test

`./build.sh` builds the `kppbuild` image from `docker/Dockerfile` (Debian bookworm armhf + gcc) on first use, builds
the libraries, `kppwake`, `xrotfix` and `kinject` into `out/`, and `test` also runs the unit tests (experimental grip v2, cover cache and I/O) without a physical device. Without `HOTBYTES` everything except `libkpphot.so` builds. Manual toolchain notes: any armv7 hard-float
gcc works if you pass `-march=armv7-a -mfpu=neon -mfloat-abi=hard -nostdlib` and link against the device's
`libc.so.6`/`libpthread.so.0` (see `scripts/build-in-container.sh` for the exact flags per library);
check with `readelf -V` that no `GLIBC_` version above 2.20 is referenced.

**Apple Silicon.** With a legacy Docker builder and an arm64 base image in the cache, a build can
leave a local `kppbuild` image for the wrong architecture. A later ARMv7 run may report a pull error.
Check `docker image inspect kppbuild --format '{{.Os}}/{{.Architecture}}'`. Expect `linux/arm`.
If it says `linux/arm64`, use a builder with Buildx support to build the ARMv7 image under a fresh
tag, or set `KPP_IMAGE` to an existing ARMv7 compiler image. The build script reuses a local tag.

### 4. Install the starter configuration

For a **first install** only. Read the [upgrade notes](../install/README.md#existing-installations) if kppfast is already present. The installer changes one line in the startup job. It checks the firmware build and accepts only known stock or kppfast job hashes.

    LIBS="libkppfs.so libkppx11.so" sh scripts/make-payload.sh
    ssh kindle 'test ! -e /mnt/us/kppfast-payload' && scp -r out/payload kindle:/mnt/us/kppfast-payload

Stop if either command fails. Use a fresh transfer directory to avoid mixing payloads. Inspect [env.default](../install/env.default) before packaging. The two libraries are only part of the default configuration. The launcher also enables input wake, the rotation fix and read-ahead. To omit a helper's effect, set its switch to 0 **before** generating the payload. Editing files after packaging breaks checksums.

    ssh kindle 'sh /mnt/us/kppfast-payload/install.sh'

Check the installer output for success. Reboot the reader, wait until Home or Library responds and the app has run at least 60 seconds, then check the **running** process.

    ssh kindle 'sh /var/local/kppfast/check.sh'

Look for the expected mapped libraries, `kppwake` PID, `xrotfix` status and `RESULT: OK`. A deliberate stock launch can also be healthy. A check immediately after copying files cannot confirm activation.

### 5. Enable switches one at a time

Example for a starter install with the two default libraries, from a computer with the built files. On a customized setup, `all` will select **every** installed library. Review the directory first.

    KINDLE=kindle sh bench/device-addlib.sh out/libkppmalloc.so
    ssh kindle 'sh /var/local/kppfast/kppfast-ctl.sh all --no-restart'
    ssh kindle 'sh /var/local/kppfast/kppfast-ctl.sh set KPPMALLOC=1'

Check each command before continuing. The last command restarts the interface. Wait for it to settle and repeat the status check. Use the same pattern to add a chosen library and set its flags. Stage multiple flags with `--no-restart` before the final one. Close the reader before restarting.

| Goal | Library and settings |
|---|---|
| Persist both Library caches | `libkppcc.so` with `KPPCC=1`, `KPPCC_CAP_MB=16`, `KPPCC_BOOK_MB=16`, `KPPCC_BOOK=1`. Allow space for the mirrors on flash. |
| Restore finger lift at the page edge | `libkppgrip.so` with `KPPGRIP=1`. The build uses the event-driven watchdog. The optional 700 ms edge hold also needs `libkpphot.so` with `KPPHOT_RSEL_EDGE=700`. |
| Limit two repeated task messages | `libkpplog.so` with `KPPENERGYLOG=1`. This works independently of the broader `KPPLOG=1` rule. |

The [November measurements](RESULTS.md) used ten libraries in combination. The [source table](../src/README.md) gives their settings. The historical `bench/device-baseline.sh` overwrites the environment and preload list, omits the December settings and assumes private bench helpers. Do not use it to upgrade. One historical option, `KPPSIDE_WEBLAB=1`, suppresses experiment exposure records. Leave it off to keep the original reporting.

### 6. Measure

Run `sh bench/selftest.sh` on the host. The [test guide](TESTING.md) explains the current-installation runner, startup limits and validation. Its Library timing ends at app idle over SSH with Wi-Fi on. The [airplane-mode study](DEVICE-TESTS.md#reading-in-airplane-mode) used a separate device-side display probe. That probe is outside the public payload.

### 7. Verify screens

Take screenshots (`/dev/fb0` → PNG) of the same pages with and without the candidate after a restart, mask the
status bar (rows 0–90), compare pixel by pixel. Keep these screenshots private: they show your library.

### 8. Roll back

- In KUAL, choose **Safe mode → Turn the Library accelerator off and reboot**. This requires the [Safe mode extension](../safemode/extension/) to be installed separately.
- Or create an empty `DISABLE_KPPFAST` in the root of the Kindle USB drive (`/mnt/us/DISABLE_KPPFAST` on the device) and reboot.
- For removal, run `ssh kindle 'sh /var/local/kppfast/rollback.sh'`. Check that it reports the stock job restored or already stock. If the job is unknown, the script leaves it alone. Reboot to clear the running Xorg change and storage settings. This affects kppfast only. Separately installed extensions and backups remain.

### Java / Hermes

The shipped speed-up does not patch Java or Hermes bytecode, and this repository contains no tool for doing so.
