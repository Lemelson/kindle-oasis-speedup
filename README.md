# kppfast · Kindle Oasis 3

**Speed up the stock Kindle reader and Library.** In airplane mode, turning a page after a pause took **534 ms instead of 818 ms**, including the E Ink refresh. kppfast also fixes a freeze when you rotate the screen during a touch and helps you select text across pages.

**Tested on one Kindle Oasis 3** (10th generation, firmware **5.18.2**). You need an already jailbroken Oasis, your own device files and Docker with ARMv7 support. This project includes no jailbreak, firmware or ready-made installer image.

**[Download kppfast v1.1 source (ZIP)](https://github.com/Lemelson/kindle-oasis-speedup/archive/refs/tags/v1.1.zip)** · [Release notes](https://github.com/Lemelson/kindle-oasis-speedup/releases/tag/v1.1) · [Upgrading from v1.0](install/README.md#existing-installations)

[Build and roll back](docs/REPRODUCE.md) · [December changes](CHANGELOG.md) · [Device tests](docs/DEVICE-TESTS.md) · [Battery study](docs/ENERGY.md) · [Testing tools](docs/TESTING.md)

![Airplane mode, from input to the end of the screen update. A book page turn went from 818 to 534 ms, the toolbar from 901 to 601 ms, a word highlight from 1,180 to 755 ms and a Library turn from 919 to 730 ms.](docs/img/airplane-mode.svg)

With Wi-Fi off, a few seconds of reading were enough for the memory clock to drop from 521 to 24 MHz. The next page was almost ready by the time the display controller asked for full speed. **`kppwake` brings the clock back up on the first touch or button press.** The kernel still lowers it when the device goes idle. [How we measured this](docs/DEVICE-TESTS.md#reading-in-airplane-mode)

## What you can build

| If you want to… | What's included | How to get it |
|---|---|---|
| Turn pages faster after a pause | Wake the memory bus on input. The default build also raises storage read-ahead to 128 KB. | [Starter configuration](install/README.md) |
| Switch hands without freezing the screen | Avoid reinitializing the touchscreen during rotation. The original driver crashed on the first turn in our test. The fix survived 200 turns under touch. | [Included by default](src/xrotfix/) |
| Browse a large Library | Keep more covers and finished tiles in Amazon’s caches, including across restarts. | [Optional libraries and switches](src/README.md) |
| Highlight across a page break | Catch the finger lift at the edge and restore touch protection after the gesture. The December build removes the continuous half-second timer. | [Optional selection fix](docs/RESULTS.md#cross-page-text-selection-reader) |
| Cut repetitive log output | Keep one message per minute for each of two repetitive task types. | [Optional log filter](docs/ENERGY.md#what-changed-on-the-test-device) |
| Check a change yourself | Run quick or full Library checks, validate each direction separately and compare screen contents. | [Benchmark guide](docs/TESTING.md) |

### How much faster is the Library?

With Wi-Fi on and the [**full November configuration of ten libraries**](src/README.md), the app finished its work about **2.6× faster** on a page it had seen before. A first visit still needs to decode the covers. We have no comparable result for the starter set with just the cache library added.

![Library time to idle with Wi-Fi on. About 0.71 seconds without kppfast, about 0.42 seconds on a first visit with the full configuration and 0.26 to 0.28 seconds on a repeat visit.](docs/img/library-speed.svg)

This test stops when the app goes idle. The airplane-mode chart includes the display refresh. [Full results, cache trade-offs and screen comparisons](docs/RESULTS.md)

## What else worked on the test Oasis?

These experiments ran on the author's device with additional components **outside the public installer**. Each row compares one change against its own control.

| Experiment | Result | Limit |
|---|---|---|
| [Wake from sleep](docs/DEVICE-TESTS.md#waking-with-wi-fi-on) | First screen update started in **1.02 s** instead of **1.45 s** | Wi-Fi reconnected later. Deep sleep still took about 4.4 s in one trial. |
| [Open a new book](docs/DEVICE-TESTS.md#first-open-of-a-book) | **1.17–1.30 s** instead of **2.45–3.01 s** on three copies | Requires a prepared KFX cover page. Text-first books and repeat opens get no such benefit. |
| [Reader menus](docs/DEVICE-TESTS.md#reader-controls) | The **Aa** panel opened in **716 ms** instead of **892 ms** | Shorter delays made some other windows slower. |
| [Library search and menus](docs/DEVICE-TESTS.md#library-search) | Search opened in **966 ms** instead of **1,197 ms**. Sort opened in one large refresh. | Very fast typing can delay a letter. Filters saw no further gain from the last drawing change. |
| [Background work](docs/ENERGY.md) | About **80% fewer log lines** and zero rejected personal-cover requests during the browsing test | The device was charging. **Battery life per charge is still unknown.** |

The separate [firmware test lab](docs/TESTING.md#lab-results) speeds up development on a Mac. We have no evidence of a faster full Kindle reboot. See the [change log](CHANGELOG.md) for the experiments we kept, rejected or could only test offline.

## Before installing

> **Research software.** Modifying a Kindle can make it unusable and may affect your warranty or violate Amazon’s terms. Use only on your own device at your own risk. Read the [device history](docs/DEVICE-SETUP.md) and [recovery steps](docs/REPRODUCE.md#8-roll-back) first. No support is provided.

1. **Check compatibility.** Compare your own [firmware hashes](docs/EXPECTED-HASHES.txt) before building. Other models and firmware versions are untested.
2. **Choose the configuration.** The [launcher](install/README.md) adds one line to the app’s startup job. It verifies libraries before loading them. The rotation fix changes the running X server in memory. The public installer leaves the reader JARs and book database alone.
3. **Keep a way back.** The [KUAL Safe mode extension](safemode/) can disable kppfast. Alternatively, create `/mnt/us/DISABLE_KPPFAST` and reboot. Rebooting clears changes to the running touch driver and storage queues. [Full removal](docs/REPRODUCE.md#8-roll-back)

[Source and settings](src/README.md) · [How tests work](docs/METHODOLOGY.md) · [Known limitations](docs/DEVICE-TESTS.md#limits-and-rejected-changes)

### Related project

[Kindle Oasis Native Reader AI](https://github.com/Lemelson/kindle-oasis-native-reader-ai) adds contextual explanations to selected text in the stock reader. It has its own installation and rollback process.

### License and scope

[PolyForm Noncommercial 1.0.0](LICENSE.md) applies to original project code and documentation. Keep the license and required notice when sharing. See [NOTICE](NOTICE.md) for the distribution boundary. Never publish generated firmware headers or libraries containing those bytes. This project does not circumvent DRM and must not be used to do so. It is independent of Amazon. Kindle and Kindle Oasis are Amazon trademarks.

Required Notice: Copyright 2026 Artyom Lemelson (https://github.com/Lemelson)
