# What changed on the Oasis

[Overview](../README.md) · [November Library study](RESULTS.md) · [Background work](ENERGY.md) · [Test lab](TESTING.md)

**25–26 December 2026 · Kindle Oasis 3 · Firmware 5.18.2**

The first three sections cover code in this repository. The second half records separate experiments on the same device. The tests switch **one feature or group** against the configuration already in place. Different rows can have different controls. Adding the gains would double-count work.

**Which clock?** A framebuffer change means the app has drawn pixels in memory. A display update starts later and can finish hundreds of milliseconds after that. We use the last display-controller interrupt as the end of a refresh. It is a proxy for panel completion, with no camera or optical measurement. CPU time measures work and can span several threads.

## Reading in airplane mode

![Median display completion times for four actions before and after enabling kppwake](img/airplane-mode.svg)

With Wi-Fi off the kernel lowered LPDDR3 from 521 to 24 MHz roughly 2–3 seconds after activity stopped. A button press then left the processor working against slow memory until the next E Ink update. [kppwake](../src/kppwake/kppwake.c) listens for touch, key and cover input and re-arms the existing bus-frequency driver. It leaves the driver's idle timer in charge. For a long job it checks CPU load after 2.5 seconds and can extend the boost for up to 30 seconds after input.

We alternated the helper off and on in balanced order (A B B A), with 7 or 12 seconds between actions. The table reports **medians from input to the last display interrupt**. Attempts with no recorded display interrupt are listed separately and excluded from the medians.

| Action | Helper off | Helper on | Attempts per setting |
|---|---:|---:|---|
| Turn a page in a book | 818 ms | 534 ms | 10 |
| Open the reader toolbar | 901 ms | 601 ms | 6, one missing interrupt with helper off |
| Highlight a word | 1,180 ms | 755 ms | 5 |
| Turn a Library page | 919 ms | 730 ms | 8, one missing interrupt with helper off |

The memory clock was already high in some control trials. The test captures the experience of pausing to read. Continuous tapping or a Wi-Fi connection can keep memory fast on its own. One clock check saw a return to 24 MHz after four seconds with the helper and two without it. The effect on battery life is unknown.

## Turning the Kindle over during a touch

On this unit the screen could freeze while the rest of the system was still running. The touch driver tried to recreate an active input device as the screen rotated. The X server crashed on the **first** rotation under touch in the control. With [xrotfix](../src/xrotfix/xrotfix.c), it survived **200** changes of orientation under touch.

The helper checks the driver region by hash and compares it to the live process before skipping the redundant initialization calls. It changes Xorg in memory and leaves the driver file alone. A reboot clears that change. The result covers this specific crash. It says nothing about freezes caused by another application, a failed suspend or hardware.

## Storage and app startup

- **Read-ahead.** The launcher raises smaller block-device read-ahead settings to 128 KB. With cold caches the first page appeared at 939 vs 908 ms (19 trials per setting, p = 0.69). A later redraw of the same page ended at 2,428 vs 2,023 ms (p = 0.06). The latter result was noisy. We claim no improvement in time to first page from this switch.
- **Startup.** The launcher verifies the preload list in a batch. The cache restores files relative to open directories and falls back when file descriptors are scarce. One timed device start spent 170 ms before app execution and 63 ms in the cache constructor. There is no paired device control for those times. See the [lab results](TESTING.md#lab-results) for the emulator measurements.
- **Selection and logging.** The build includes a quieter selection watchdog and a separate log filter. Both require optional libraries. See [what shipped](ENERGY.md#what-changed-on-the-test-device) and the [November gesture tests](RESULTS.md#cross-page-text-selection-reader).

## Separate device experiments

The following changes ran in a larger experimental installation. **The public installer does not include them.** That setup also had a custom Library search index, alternate column layouts, a modified interface bundle and personal sync tools. The results below describe those specific configurations.

### Reader controls

Wi-Fi off, KFX book. Times run to the end of the last screen update.

| Action | Control | Changed | Why it helped |
|---|---:|---:|---|
| Open Aa | 892 ms | 716 ms | Shorter delay before showing the panel |
| Close Aa | 633 ms | 484 ms | Shorter hide delay, one update |
| Close Quick Settings | 679 ms | 600 ms | A 140 ms wait avoided extra refreshes |
| Open the reader’s ⋮ menu | 1,317 ms | 838 ms | Shorten the pressed-button state from 1,000 to 350 ms, five trials per setting |

The toolbar needed a slightly **longer** delay to avoid a late update. Late redraws fell from 11 of 16 to 0 of 8. The two control series had medians of 820 and 937 ms. The combined control was about 821 ms against 836 ms with the change. The improvement was consistency. This is a different experiment from waking memory on input.

Shortening the pressed state also shortens a delay in the Family Sharing panel. We did not establish that every dialog behaves identically.

### First open of a book

A separate task asks the existing renderer to prepare opening images during screensaver entry, up to three books on battery or twenty on power. It only keeps eligible full-page KFX covers. A text page could differ in size or lose its footer, so the task rejects it. A missing or incompatible image leaves the normal open path in place.

| First open | No prepared cover | Cover prepared |
|---|---:|---:|
| Test title, median of three per setting | 2,358 ms | 1,018 ms |
| Book copy A | 2,446 ms | 1,266 ms |
| Book copy B | 3,012 ms | 1,300 ms |
| Book copy C | 2,480 ms | 1,165 ms |

The three copies needed one screen update instead of three to five. These are individual comparisons. A previously opened book already benefits from the reader’s own cache. Generating a first page in advance shifts work to screensaver entry and has an unknown energy cost.

**Data integrity.** An early prototype wrote reading-position metadata for two books. Both files were restored byte for byte. The replacement generates through a temporary link, keeping metadata away from the original. A before/after comparison of 1,254 files and directories found no change to the originals. One cover comparison differed in dithering. This prototype is outside the installer.

### Library search

Three different stages mattered.

1. **Lookup.** On the custom index, query work per character fell from 70.5 to 12.9 ms with matching results across 10,515 output lines. This is a computation time.
2. **Drawing.** Reapplying the same display resolution discarded the font cache for every text run. Saving one cover could also revisit 633 files. Reusing the font map and avoiding redundant directory scans brought search opening from 1,197 to 966 ms and closing from 1,001 to 800 ms. The last screen update after a letter moved from 1,389–1,424 to 1,196–1,252 ms. An external cover deletion can take up to a minute to notice.
3. **Waiting for input.** Reducing the delay from 300 to 100 ms made the result rows ready earlier. The keyboard has a separate suggestion timer. It still caused the last refresh at about 1.17 s.

| Input | Results drawn, 300 ms delay | Results drawn, 100 ms delay |
|---|---:|---:|
| First letter | 894 ms | 702 ms |
| Second letter | 976 ms | 739 ms |
| Third letter | 893 ms | 680 ms |
| Delete a letter | 906 ms | 696 ms |

At five characters per second, the second character could appear 60–80 ms later. At 350 ms between letters that penalty disappeared. The checks included English and Russian keyboards.

### Library menus

The window manager could send a blank panel to the display before its contents arrived. Waiting for the first useful drawing removed that intermediate frame. A separate change avoids repainting the covers behind the panel when they have not changed.

| Independent Sort tests | Open | Close | Trials per setting |
|---|---:|---:|---:|
| Reuse fonts and avoid repeated cover scans | 1,376 → 1,312 ms | — | 6 |
| Send the populated panel in one large update | 1,312 → 1,122 ms | 783 → 565 ms | 6 |
| Skip the unchanged background | 1,180 → 1,037 ms | 562 → 533 ms | 14 |

The last row used four alternating series with a fresh app each time. Filters showed no further gain from skipping the background (open 892 → 885 ms, close 590 → 599 ms). The earlier one-update prototype shortened Filter closing from 834 to 587 ms. The Library ⋮ menu content appeared sooner (832 → 584 ms) while its last refresh finished slightly later (841 → 888 ms). Those two prototype results predate the last panel fix.

We discarded an earlier Sort comparison because a tap hit a menu option instead of closing the panel. For the final drawing change, 22 device screens and 12 returns to Home matched the control. We repeated a 30-tap sequence after a restart interrupted it. Of 43 emulator comparisons, 40 were exact and three dark-mode screens differed by a grey step in about 30 pixels. Landscape coverage remains incomplete. A separate four-column mod can shrink Home labels to 87% of their normal size after a list change.

### Waking with Wi-Fi on

**`kppresume` is separate from the public `kppwake` helper.** The former moves Wi-Fi driver initialization out of the path to the first screen update after suspend. The latter speeds up input on an awake device.

On battery, six alternating pairs used a real suspend, an RTC alarm and a simulated key event after thaw. Medians start at the alarm.

| Milestone | Control | With the experiment |
|---|---:|---:|
| Kernel ready | 773 ms | 383 ms |
| Out of screensaver event | 969 ms | 539 ms |
| First E Ink update starts | 1,448 ms | 1,024 ms |
| Exiting screensaver event | 1,525 ms | 1,101 ms |

The first update began **424 ms earlier**. Reconnecting took about 6.2 s after thaw instead of 4.4 s. Airplane mode saved only about 57 ms from thaw to the first screensaver event. In one true hibernation trial the first refresh still took about 4.4 s. There was no matching hibernation control. The deep-sleep setting stayed unchanged.

The revised helper passed 12 further sleep/wake cycles, six with the installed version after reboot. Wi-Fi returned every time. Eleven first refreshes started in 966–1,132 ms, one took 1,514 ms for an unknown reason. An 8 MB transfer after wake matched its checksum. A separate stress test reloaded the driver 40 times while awake and required an airplane-mode toggle to reconnect. A physical cover and human button press remain untested in this series.

Another experiment skipped redundant Library counts for telemetry. Over eight seconds after leaving the screensaver, the app used 2.065 and 2.000 CPU seconds in the two control series and 0.380 in the changed configuration (four trials per series). The candidate combined changes. These numbers measure background CPU work and cannot be added to the 424 ms.

### Companion services

The personal sync bridge moved its normal pass from Python to Rust, with a Python fallback. A connected pass used about 0.72 CPU seconds versus 6.9. The catalog could acknowledge a reordered list while retaining the old order, causing the same 17 updates to repeat. The bridge now remembers the acknowledged order until the requested order changes, ignores access-only changes and retries interrupted updates. It cannot force the catalog to display that order.

The reading-history collector now recognizes the current reader’s events, including offline turns. Replaying a saved trace preserved all 48 turns (25 forward, 23 back). A log rotation race that could hide events for up to 15 minutes was fixed. Gaps without saved events cannot be reconstructed. These tools and their private data are outside kppfast.

## Limits and rejected changes

| Trial | Why it stopped |
|---|---|
| Force maximum CPU, change priorities, power the panel early or switch refresh modes | No repeatable gain worth the power or image risk. A fast page turn already spent about 370 ms of 450 ms refreshing the panel. |
| Cut the long press to 400 ms | In five of eight trials the first display interrupt came later than the slowest 500 ms control (1,173 ms). |
| Return to Library after 100 or 50 ms instead of 200 | Two updates instead of one. Completion moved from 914 to 1,107 or 1,074 ms. Closing Quick Settings at 40 ms also caused four or five updates. |
| Draw 12 covers instead of 16 | About 20 ms saved but paging back could skip a row. |
| Cache rounded button shapes | About 80 ms in one path. A window error could terminate the app. |
| Warm book files, change listener order or replace the Java reader patch | Small or inconsistent gains. An early-open variant produced a white screen on four of four emulator opens. Other variants risked event ordering or existing reader features. |
| Remove a wake refresh | The page was already visible. Skipping a pass risks stale pixels or ghosting and required changes to the window manager. |

The November [negative results](RESULTS.md#did-not-pay-off) cover additional cache, logging and reader experiments. None of the device results establishes a change in battery runtime.
