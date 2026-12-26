# Libraries and helpers

[Starter configuration](../install/README.md) · [Device results](../docs/DEVICE-TESTS.md) · [Background work](../docs/ENERGY.md)

Each library is preloaded into Amazon's `KPPMainApp` by `install/launch.sh` and does nothing unless its switches are
set in `/var/local/kppfast/env`. Inside any other process the interposers stay inert. Build: `../build.sh`.
"Baseline" = the November switch values (`../bench/device-baseline.sh`).

| library | what it does | baseline switches | other switches |
|---|---|---|---|
| `kppfs` | memoises `stat` under /mnt/us (TTL) and ENOENT for fixed missing config paths | `KPPFS_STAT=1 KPPFS_TTL_MS=1000 KPPFS_NEG=1 KPPFS_CLOCK=0` | `_NEG_TTL_MS _PREFIX _CLOCK_RT _CLOCK_WIN_MS _LOG _STATS` |
| `kppx11` | `XPutImage`/`XGetImage` through MIT-SHM; cover read-back from the GdkWindow | `KPPX11_SHMPUT=1 KPPX11_SHMGET=1 KPPX11_PIXBUFWIN=1` | `_DRAWPB _PIXBUF _VERIFY _MIN _SHMMODE _LOG _STATS` |
| `kppmalloc` | per-thread LIFO free lists for 16–1024 byte chunks on top of glibc 2.20 (no tcache there) | `KPPMALLOC=1` | `_LIMITS _ANYEXE _STATS` |
| `kppimg` | NEON `grayscale2RGB` replacement (exported function, PLT-interposed) | `KPPIMG=1` | |
| `kpphot` | in-memory patches after exact size + byte check: NEON gray8 conversion in GDK, cairo XImage read fast path, libgcc division in pixman, memoised `sin` in the Lanczos kernel, KUX selection edge hold | `KPPHOT_GDKGRAY=1 KPPHOT_CAIROGET=1 KPPHOT_PIXDIV=1 KPPHOT_PIXLDIV=1 KPPHOT_SINMEMO=1 KPPHOT_RSEL_EDGE=700` | `_RSEL_THROTTLE _RSEL_REPEAT _RSEL_PANFIX _LZ4ACCEL _LOG` |
| `kppside` | A/B-experiment ("weblab") exposure records answered locally with an empty success instead of being passed on (lookups untouched); `isColorEnabled` asked once | `KPPSIDE_WEBLAB=1 KPPSIDE_DEVCAP=1` | `_LOGDROP _TRACE _STATS` |
| `kppdb` | reuse of prepared SQLite statements of the Library queries | `KPPDB_STMTCACHE=1` | `_STMTCACHE_MAX _WINDOW _QUIETLOG _STATS` |
| `kpplog` | filter routine KPPMainApp logs. The separate December switch samples two repeating task messages once per minute. `touch /var/local/kppfast/verbose-logs` restores every line without restart | `KPPLOG=1` | `KPPENERGYLOG=1`, `KPPLOG=2` (no gain), `_STATS` |
| `kppcc` | Amazon's cover cache 2 → 16 MB and whole-item cache 1 → 16 MB (hash-checked immediate rewrite), finished cache files mirrored to flash and restored at start | `KPPCC=1 KPPCC_CAP_MB=16 KPPCC_BOOK_MB=16 KPPCC_BOOK=1` | `_LZ4 (no gain) _MAX_MB _STORE _FSYNC _LOG` |
| `kppgrip` | turns the touch driver's grip suppression off between a long-press and the release, so a lift at the edge is delivered. The main build defines `KPPGRIP_EVENT_WAIT` for event-driven timeouts. Compiling without it reproduces the November control. `kppgrip-v2-experimental.c` is a hardened rewrite that failed its first device test (its unit test `griptest.sh` covers v2) | `KPPGRIP=1` | `_MAX_MS _LOG` |
| `kppio` | times blocking file I/O per burst (diagnostic) and optional bigger stdio buffer / read-ahead for book files (built and unit-tested, not measured on the device) | (off) | `KPPIO _STAT _TRACE _GAP_MS _BUF_KB _RA_KB _RA_TAIL_KB _LOG _LOG_MAX_KB` |
| `kppprof` | SIGPROF sampling profiler for measurements only | (off) | `KPPPROF _DIR _US` |

Two small programs (not libraries) that `launch.sh` starts from `bin/` after checking `bin/SHA256SUMS`:

| program | what it does | switch |
|---|---|---|
| `kppwake` | with Wi-Fi off the kernel drops LPDDR3 from 521 to 24 MHz about 3 s after the last screen update, and only the e-ink update at the end of the next page turn raises it again. `kppwake` sleeps in `poll()` on the input devices and re-arms the driver's own `enable` switch at the first touch or key, and again while a long job keeps the CPU busy | `KPPWAKE=1` |
| `xrotfix` | the touch driver re-creates its pointer device on every orientation change; if a touch is in flight Xorg dies and the screen stays frozen. The five calls are skipped in the running Xorg only, after the handler matched the driver file and its FNV-1a-64 hash | `KPPROTFIX=1` |

`KPPRA=128` makes `launch.sh` raise the storage read-ahead from the firmware's 4 KB to 128 KB for this boot on queues with smaller settings. A cold-cache study showed no clear improvement in time to first page.

`kpphot` needs `hot_bytes.h`, generated from your own device with `../tools/genbytes.py`; the repository ships no
firmware bytes. `kppcc` checks its three patch sites by FNV-1a-64 hash plus file size.
Unit tests that need no device: `kppgrip/griptest.sh`, `kppcc/cctest6.sh`, `kppio/iotest.sh` (`../build.sh test`).
`kppfs/selftest.c`, `kppmalloc/malloctest.c`, `kppimg/imgtest.c`, `kppdb/*test.c`, `kpplog/logtest.*`, `kpphot/hottest.c`,
`kppcc/lz4test.c` need the firmware's own libraries (a rootfs image of your device) and are provided as reference;
`build.sh` does not build or run them.
