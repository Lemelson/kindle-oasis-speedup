# Reducing background work on a Kindle Oasis 3

[Project overview](../README.md) · [Library speed measurements](RESULTS.md)

**26 December 2026 · One Oasis 3 · Firmware 5.18.2**

The clearest change was visible in the system log. Browsing the same two screens produced roughly
80% fewer application log lines. The local cover service stopped rejecting requests for personal
documents because the app stopped sending those requests.

The Kindle was charging. These observations tell us which operations disappeared. **The effect on
battery life is still unknown.** We left frontlight, warmth and wireless settings alone.

**Two of the seven changes are available here.** The public build produces the selection library
and the log filter. They are optional and absent from the starter payload. The complete seven-part
configuration ran on the author's device. The Home, cover and count patches, personal Fold sync and
Kindle Sync updater are separate.

## What the device showed

![Two control runs logged 2,338 and 2,297 application lines and 81 and 72 local cover rejections. Both later runs logged fewer than 520 lines and zero rejections.](img/background-work.svg)

Each run began with a warm-up through Home, Library and Home again. We then opened Library, waited
four seconds, returned to Home and waited another four seconds. We repeated that sequence four times
and counted only the messages added during those four round trips. We returned to Library for a
screenshot after the measurement.

| Run | Elapsed | App log lines | App log bytes | Local cover rejections |
|---|---:|---:|---:|---:|
| Before 1 | 34.36 s | 2,338 | 467,264 | 81 |
| Before 2 | 33.93 s | 2,297 | 462,178 | 72 |
| After restart | 33.04 s | 515 | 94,833 | 0 |
| After warm-up | 35.71 s | 469 | 86,592 | 0 |

The line and byte counts cover `KPPMainApp` messages in the system log. Bytes include line endings.
They do not measure flash writes. The cover count tracks `nonAmazonContent` responses from a local
service. Those requests never reached the network.

### CPU time and other changes during the test

| Run | Interface (`KPPMainApp`) | System logger (`syslog-ng`) | Java (`cvm`) |
|---|---:|---:|---:|
| Before 1 | 5.26 s | 1.26 s | 3.17 s |
| Before 2 | 4.91 s | 1.24 s | 2.83 s |
| After restart | 4.90 s | 0.93 s | 12.79 s |
| After warm-up | 5.24 s | 1.23 s | 1.45 s |

Each value is the change in user plus system CPU ticks for one process, divided by 100 ticks per
second. Process IDs stayed constant within each run. The logger used nearly as much CPU in the last
run as it did before installation. The Java spike shortly after reboot did not recur about ten minutes
into the same boot. The cause of the spike is unknown.

Both controls already had a speed-up installed. Its window handling changed between the controls.
The second control ended with an application error dialog over Library. Neither later screenshot
showed the dialog. The same covers were visible, with a different recent-book order in the last run.
The reading statistics service also changed between the two later runs. These differences and the
small sample prevent a reliable estimate of overall CPU savings.

## Why look at Home downloads?

An earlier log from 25 December contained **155 completed JPEG downloads (1.63 MB)** around a Home
refresh and a graphics failure. We matched the transfer process, request ID and byte count in each
successful response to its completion record. The log cannot identify every image as a recommendation
or establish a typical daily volume. We therefore targeted the recommendation loader specifically
and left other image downloads alone.

## What changed on the test device

The [build guide](REPRODUCE.md#5-enable-switches-one-at-a-time) covers the optional libraries. The [selection helper](../src/kppgrip/kppgrip.c) uses a monotonic deadline while protection is off. It can wake once at the old deadline after release, then sleeps until another gesture. The [log filter](../src/kpplog/kpplog.c) recognizes two message formats. Keeping one example per minute can lose the last task name before a crash. A verbose-log marker restores the full stream within 256 calls.

| Component | Change and trade-off |
|---|---|
| Home | Keep existing recommendation cards and stop requesting new cards and images. The feed stays static. Downloads already in progress can finish. |
| Personal documents | Skip only the cover requests this firmware rejects by document type. The app can still pick up local thumbnails and request eligible store covers. |
| Logging · included with `KPPENERGYLOG=1` | Limit routine module dispatch and task-start messages to the first of each kind per minute. Keep messages with error or reading-event markers and retain full diagnostics on demand. |
| Text selection · included with `KPPGRIP=1` | Let the edge-protection worker sleep between gestures. A timeout still restores protection if the release event goes missing. |
| Library statistics | Skip the redundant count for telemetry on leaving the screensaver. The speed-up already handled this on the test device, so the fallback stood down. The counts shown in Library are separate. |
| Personal Fold sync | Wait for connectivity or a wake event while offline or on the screensaver. Keep a periodic check for missed events. During continuous online reading, progress can lag by about five minutes. |
| Kindle Sync updater | Below 25% while running on battery, leave the queued update in place and allow sleep. Check eligibility before asking for a wake alarm or a sleep deferral. A rejected package no longer triggers repeated automatic attempts. |

After the reboot we checked the loaded modules, the Home patch status, both background watchers and
the rollback copy. The same app process was still running at the end of the last measurement.

## What the bench tests establish

- **Home downloads.** Exercising the firmware's refresh path 101 times produced 101 requests in the
  control and zero with the change. We saw no recommendation refresh in the four live runs,
  so they cannot establish how much data a typical day would save.
- **Selection.** In a five-second idle period after a gesture the old worker woke ten times and the
  new one never woke. This counts one thread's activity. It cannot tell us how often the entire
  processor left a low-power state.
- **Fold sync.** In a simulated offline hour, calls to the local messaging service fell from 120 to
  14. Both versions performed zero library scans. A simulated hour of connected reading produced
  12 scans, matching the previous optimized bridge. The older watcher had made 59.
- **Updates.** At 24% without charging, the old updater requested six alarms in six simulated
  sleep events before the deadline. Once due, it requested a 900-second sleep deferral on the
  first event. The revised updater made neither request. The test counts requests and cannot
  show how much extra awake time the power manager would have granted.
- **Reading history.** Replaying a busy log removed 38,612 of 110,344 lines and preserved all 195 reading events. A quieter log lost
  only 0.6% of its lines under the same filter. The browsing test above concentrates the operations
  most likely to produce duplicate messages.

### Installation checks on a copy

The separate updater passed 35 simulated scenarios. The lab also interrupted the combined package
at ten points during installation and eight during rollback. A paired screen check covered 13 screens
or regions. These tests cover that experimental setup. They do not qualify a public seven-part installer.

## Measuring battery life next

1. Disconnect charging power. Hold frontlight settings, radio state, book and reading pace constant.
   Let startup and indexing finish. Run two unchanged sessions to measure normal variation.
2. Compare the same accelerator build and reading statistics service with the energy changes off
   and on. Use 45–60 minute windows in the order A, B, B, A and repeat in reverse order.
   Keep restarts and warm-up outside the measurement windows.
3. Read the charge counter and voltage at both ends. For this device, multiply the charge drop in
   mAh by the mean endpoint voltage in volts to estimate mWh. Divide by elapsed hours for average
   mW. Record temperature, screen activity and traffic so mismatched windows can be excluded.
4. Test overnight sleep separately, with no open SSH connection or keep-awake process. Collect the
   existing power log after natural wake-up. Report the spread across repeated runs before drawing
   conclusions about reading time per charge.
