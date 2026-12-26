# Testing a change

[Overview](../README.md) · [Build](REPRODUCE.md) · [Measurement rules](METHODOLOGY.md) · [Device results](DEVICE-TESTS.md)

## Available in this repository

Run these from the repository root. The first three checks need no connection to a Kindle.

| Command | What it checks | Prerequisites |
|---|---|---|
| `sh bench/selftest.sh` | Run validation, interrupted sessions, host and device scripts with simulated commands | POSIX shell, Python 3 and common Unix tools |
| `sh bench/selftest.sh --firmware` | Also runs the device script cases under the firmware shell | Docker and a private ARM root filesystem image set via `KPP_FIRMWARE_IMAGE` |
| `sh tests/startup/selftest.sh test` | Compares current launcher and cache behavior with the reference copies in [before](../tests/startup/before/) | Local ARM compiler and firmware images. Set `KPP_IMAGE` and `KPP_ROOTFS`. The script never pulls them. |
| `python3 -B bench/validate.py runs/kpp-bench-*` | Examines locally captured runs, with a reason for each rejection | Existing results. Private run archives are excluded from Git. |

The host suite simulates interrupted connections. In the first version, a simulated SSH process could inherit an ignored termination signal and continue scanning the host process list. The wrapper now removes a stop marker and waits for its monitor to exit before returning. The interruption tests check for leftover processes.

The optional historical replay in the first two checks requires the original archive. A fresh checkout runs the synthetic cases. The [ARM build](REPRODUCE.md#3-build) has separate library tests. Its gesture suite exercises the experimental v2 implementation. It does not qualify the shipping gesture handler.

### December verification notes

A separate test on the 5.18.2 userland with GDK and an X server exercised the shipping handler. It delivered 100 button events, restored edge protection on release and timeout, and counted zero worker wake-ups during five idle seconds (ten with the original). With a full set of preload libraries the simulation passed 62 checks. In isolated timeout stress runs, the scheduler sometimes recorded 14–15 voluntary context switches for six timeouts against a limit of 13. The direct counter still recorded seven timed waits and no idle polling. Two repeats pinned to one CPU passed the switch limit. This is a scheduling-sensitive check.

The optional I/O profiler uses a bounded lock. In a six-thread stress test on a six-core emulation host it sometimes skipped diagnostic accounting under contention. The content digests matched. The full ARM build with the test container pinned to two CPUs (Docker `--cpuset-cpus 0,1` on this host) passed all three suites with no dropped counts. Treat runs with dropped counters as incomplete. The profiler is absent from the starter and measured configurations.

We also tested the starter payload in a disposable firmware container. Corrupting one helper stopped installation before the job file changed. A clean install registered both libraries and both helpers. Reinstalling preserved a manually disabled input helper. Rollback restored the original job byte for byte. The container used a writable filesystem with a stand-in for the remount command. This checks the installer logic without testing a real root remount or reboot.

### Measure the current installation

Use a dedicated, awake test unit on Home or Library with Wi-Fi, enough books for the whole run and no other operator. This **restarts the interface**, keeps it awake while measuring and sends taps and page keys. Close any book first. A full run needs at least 21 Library pages.

```sh
KINDLE=kindle sh bench/library-check.sh fast
# On a separate run with enough remaining startup budget
KINDLE=kindle sh bench/library-check.sh full
```

| Mode | App starts | Turns per direction | Purpose |
|---|---:|---:|---|
| fast | 1 | 14 forward, 14 back, 14 forward again | Screen candidates, roughly 60 ms resolution in the archive |
| full | 2 | 20 forward, 20 back, 20 forward again per start | Confirm a result, roughly 30 ms resolution in the archive |

The [runner](../bench/library-check.sh) measures the current configuration. Switch configurations separately and interleave A B A B over enough time. It leaves the crash counters and startup limits in force. Two full runs back to back may be refused. The lock coordinates processes sharing its directory, with a queue and a 45-minute expiry since the last refresh.

If the screen changes unexpectedly or someone picks up the reader, discard that run. Exit 5 means invalid data. Exit 6 means refused. Exit 7 means the runner lost contact and left the lock in place because device work could still be running. Reconnect and check that the run has ended before releasing it. Exit 8 means the post-run health check failed.

**Legacy scripts.** [ab-run.sh](../bench/ab-run.sh) is a historical batch driver for a dedicated lab setup. It resets protection counters, changes the preload list, moves crash reports and writes the November configuration at the end. It cannot restore arbitrary previous settings. Use the current-installation runner above for normal checks.

### What the validator catches

- Missing or impossible timing records, an incomplete phase, a wrong starting page, unexpected page hashes and high background CPU load.
- An isolated late or missed turn excludes that turn and the next one. Two bad turns invalidate the phase. The runner can stop early instead of collecting more unusable data.
- Turns 1–4 after a direction change often come from memory. The report separates them from turns 5–14 and the remainder. The original November tables use the whole phase.
- Page hashes check the sequence of sampled cover rows. They cannot establish pixel parity or the identity of every book. Older runs without hashes are flagged.

Of 97 saved November runs, **26 failed** these checks. The old rules had accepted 24 of those 26. Replaying six traces stopped five invalid runs early and completed the valid one. One bad run stopped at action 28 of 122. The [recalculated Library comparison](RESULTS.md#december-recheck) uses accepted runs. A December on-device fast run was also rejected after two late turns. A crash report was generated while the old app was stopping. The new process passed its health check.

## Lab results

**Separate development setup, 26 December 2026.** The Mac simulator, Java runner, private firmware images, system-service prototypes and personal archives are outside this repository. These are measurements of testing work. They do not describe how fast a Kindle boots or turns pages.

| Workload | Earlier measurement | Revised measurement | Scope |
|---|---:|---:|---|
| ARM build plus Java tests | 39.43 s | 8.13 s | Two runs per setting in A B B A order. Reused compilation results and parallel tests versus a full build and sequential tests. |
| Repeat check with unchanged sources | 8.485 s | 1.071 s | Two normal runs and five quick runs. A rebuild took 13.7 s. |
| Java after editing a method body | 16.43 s | 1.01 s | Three alternating rounds. Warm JVM, incremental compilation and simulated waits. |
| Detect a stalled simulation | 120 s timeout | 3.16–3.19 s | Three repeats. A slow scenario still finished normally in about 4.55 s. |
| Three system status requests | 423.84 ms | 10.27 ms | 60 ARM emulator rounds with a persistent helper. No hardware result for this prototype. |
| Process 150 boot log lines | 6,086 ms CPU | 536 ms CPU | Emulated batch delivery. All lines accounted for. No change to boot services on the Oasis. |
| Resolve paths for 410 covers | 3,295 cold / 1,245 warm | 30 cold / 16 warm | Operation counts on a firmware copy. No gain established for cold restore time. |

### How the tests changed

- **Picking the test.** A local planner checks which files changed and whether an app restart, a temporary settings change or a full device run is necessary. A queue hands the device to the next test sooner. In two simulated handoffs, the wait after release was 1.75 and 1.46 s.
- **Screen checks.** The emulator clears both tile caches when switching builds. A paired smoke run matched 23 steps across 17 distinct screens. A separate control compared 36 pairs of full-size images without masking. These used identical builds to check that the two sides agreed. A faster screen reader was prototyped on synthetic images. No equivalent speed-up on hardware was established.
- **Safe experiments.** On the Oasis, three Aa timer settings ran in one app process. The original 100/50 ms values and Wi-Fi were restored. That proves live switching worked. One observation per setting cannot pick the fastest. The lab now checks for changed panels, stale processes, incomplete restoration and timing overruns.
- **Compatibility.** The ARM lab checks the experimental library’s imports against the device's actual glibc 2.20 exports. It rejects missing, private or too-new symbols, including unversioned imports unavailable on the device. Changed source or link inputs invalidate cached builds.
- **Simulated time.** The Mac runner tracks process ownership across exits and PID reuse. Background processes no longer reset the stall detector indefinitely. The final simulator run passed 609 checks. Java checks covered inherited waits, thread failures and clean versus incremental compilation. Real clocks and firmware tests remain necessary for release decisions.

### What still takes time

Across eight archived full boots, shutdown to the app-start event took 110–180 s (median 123 s). An app restart to the command opening Library took a median of 20 s in 122 pairs. Neither endpoint means that the screen is ready for touch. **A faster physical reboot has not been demonstrated.**
