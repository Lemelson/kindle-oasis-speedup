# kppfast launcher

[Build and install](../docs/REPRODUCE.md) · [Measurements](../docs/DEVICE-TESTS.md) · [Rollback](../docs/REPRODUCE.md#8-roll-back)

`install.sh` (on the Kindle, as root) adds ONE line to `/etc/upstart/kppmainapp.conf` before `exec /app/bin/KPPMainApp`:

    [ -e /mnt/us/DISABLE_KPPFAST ] || [ ! -f /var/local/kppfast/launch.sh ] || exec /bin/sh /var/local/kppfast/launch.sh # kppfast

It refuses unless the firmware is 5.18.2 and the job hash matches stock or the known kppfast version. Everything else lives in
`/var/local/kppfast/`: `launch.sh`, `kppfast-lib.sh`, `kppfast-ctl.sh`, `check.sh`, `rollback.sh`, `lib/*.so` +
`lib/SHA256SUMS`, `bin/` with verified helpers, `preload.list`, `env`, fail-safe state, `launch.log`, a copy of the stock job.

## Existing installations

The installer replaces the library set with the contents of the payload, selects every library in that set, resets startup protection counters and adds missing keys from [env.default](env.default). Existing values are preserved. A starter payload can therefore remove optional libraries and enable new helper defaults. Back up the current installation and prepare a complete matching payload before upgrading. Do not apply a starter payload over other custom bundles.

## Starter defaults

- `libkppfs.so` and `libkppx11.so` handle repeated file lookups and image transfers.
- `KPPWAKE=1` enables input-driven memory wake. This is independent of the experimental Wi-Fi resume work.
- `KPPROTFIX=1` applies the verified rotation change in the running X server.
- `KPPRA=128` raises smaller block-device read-ahead settings to 128 KB.

The helpers run alongside app startup and are verified against `bin/SHA256SUMS`. A missing or damaged helper is skipped. The app may still start. Check the live status after a reboot. The larger caches, selection fix and log sampling need [additional libraries](../docs/REPRODUCE.md#5-enable-switches-one-at-a-time).

## launch.sh (always ends in `exec /app/bin/KPPMainApp`, same pid for upstart)
- Stock start if: `/mnt/us/DISABLE_KPPFAST` | `/var/local/kppfast/disabled` | 2 failed starts | ≥ 4 preloaded starts
  within 30 min | a preload entry outside `lib/`, missing, or mismatched against `lib/SHA256SUMS` | empty list.
- `env` is parsed, never sourced: only `KPP*=[A-Za-z0-9_./:-]*` lines are exported.
- A start counts as good when the same pid lives ≥ 60 s and answers LIPC; no answer within 180 s → killed, counted
  as a failure. Two failures → the third start is stock and `disabled` is written.

## Commands (on the Kindle, root)

    sh install.sh [payload]                      # payload from scripts/make-payload.sh
    sh /var/local/kppfast/check.sh               # status, exit 0 = OK
    sh /var/local/kppfast/rollback.sh --restart  # stock job back, /var/local/kppfast removed
    touch /mnt/us/DISABLE_KPPFAST                # every following start is stock
    sh /var/local/kppfast/kppfast-ctl.sh stock|all|set KEY=VAL|unset KEY|enable|restart

After disabling or removing kppfast, reboot to clear any in-memory touch-driver changes and read-ahead settings. The USB kill switch can bypass the launcher entirely. A successful status check can mean a deliberate stock start.

Logs and job-file backups: `/mnt/us/kppfast-logs/`.
