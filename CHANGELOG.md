# kppfast change log

[Overview](README.md) · [Build and recovery](docs/REPRODUCE.md) · [How we test](docs/METHODOLOGY.md)

## [v1.1](https://github.com/Lemelson/kindle-oasis-speedup/releases/tag/v1.1) · 26 December 2026

### Included in the public source

| Area | Change | What to expect |
|---|---|---|
| Reading offline | [Wake the memory bus on input](docs/DEVICE-TESTS.md#reading-in-airplane-mode) | Faster page turns, toolbar, word highlights and Library browsing after a pause. |
| Rotation | [Avoid resetting a live touch device](docs/DEVICE-TESTS.md#turning-the-kindle-over-during-a-touch) | Fix for a specific screen freeze when switching hands. |
| Storage | [Raise read-ahead on small queues](docs/DEVICE-TESTS.md#storage-and-app-startup) | No clear benefit to the first visible page. |
| Background work | [Event-driven selection timeout and optional log sampling](docs/ENERGY.md) | No ongoing twice-per-second selection polling. Two repetitive message types can be sampled independently of the original log switch. |
| App startup | [Launcher and recovery](install/README.md) | Batch library checks, stricter path validation, protection against damaged startup counters, diagnostics for clock jumps, independent helper startup and status checks. |
| Cover caches | [Restore and test](tests/startup/) | Less path lookup, recovery under descriptor pressure, size checks on ARM32 and tests for read, write and directory failures. |
| Benchmarks | [Fast and full Library checks](docs/TESTING.md) | A shared device queue, per-phase validation, checks for missed turns and early exit on bad measurements. The old A/B runner now clears switches declared by other modes. |

**Upgrading from the November source?** The [starter payload](install/env.default) now includes two helpers and a read-ahead setting. Reinstalling replaces the selected library set and resets the preload list. Check the [upgrade notes](install/README.md#existing-installations) before changing a working setup.

### Measured separately on the test device

- [Reader and first opens](docs/DEVICE-TESTS.md#reader-controls) — Aa, toolbar, Quick Settings, pressed-button timing and precomputed opening covers for eligible KFX books.
- [Library](docs/DEVICE-TESTS.md#library-search) — faster custom search, font reuse, fewer cover-directory scans, shorter input debounce, single-pass menus and fewer background redraws.
- [Sleep](docs/DEVICE-TESTS.md#waking-with-wi-fi-on) — defer Wi-Fi startup and skip a redundant statistical count. Deep sleep stays enabled.
- [Background work](docs/ENERGY.md) — seven changes studied together. The complete package is outside this installer. Runtime on battery remains unmeasured.
- [Personal integrations](docs/DEVICE-TESTS.md#companion-services) — Rust sync bridge, fewer repeated collection updates and repaired offline reading statistics.

### Testing and corrections

- [Development lab](docs/TESTING.md#lab-results) — faster repeat builds, paired emulator screens, isolated ARM and Java checks, virtual time, safer on-device trials and faster stall diagnosis.
- [Mac test cleanup](bench/tests/mac-cases.sh) — interrupted mock SSH sessions now stop and reap their process monitors. A regression check catches monitors that outlive their test. This change affects the simulator only.
- [November recheck](docs/RESULTS.md#december-recheck) — applied the stricter validator to archived Library runs. Kept the original study with its measurement definition.
- [Rejected experiments](docs/DEVICE-TESTS.md#limits-and-rejected-changes) — removed an invalid Sort comparison, dropped a shape cache that could crash the app and kept refreshes that prevent stale pixels. No confirmed acceleration of a complete reboot.

## [v1.0](https://github.com/Lemelson/kindle-oasis-speedup/releases/tag/v1.0) · 19 November 2026

- Added the [original acceleration libraries](src/README.md), guarded launcher, KUAL Safe mode, rollback and on-device benchmarks.
- Enlarged and persisted the stock cover and finished-item caches. Measured the effect of each stage on [Library page turns](docs/RESULTS.md#library-page-turn-step-by-step).
- Recovered the finger lift when [selecting across pages](docs/RESULTS.md#cross-page-text-selection-reader). The experimental v2 rewrite failed its first device test and remains excluded from the runtime build.
- Documented [device preparation](docs/DEVICE-SETUP.md), [distribution limits](NOTICE.md) and the separate [native reader AI project](https://github.com/Lemelson/kindle-oasis-native-reader-ai).
