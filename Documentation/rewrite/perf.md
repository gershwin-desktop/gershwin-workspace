<!-- SPDX-License-Identifier: BSD-2-Clause -->
<!-- Copyright (c) 2026 Simon Peter -->

# Performance: WorkspaceNext against the shipping Workspace

The A/B harness (PLAN.md section 6.3, `Tools/ab/run perf --app both --runs 5`)
measures both applications in identical isolated sessions.  The rewrite
must be no worse than the old application by more than 5% in any scenario.
`wall` and `cpu` are milliseconds, `rss` is the peak resident size in MB
(cumulative, so later rows include earlier ones).  Medians of 5 runs.

## Results

Before: rewrite at f023eb40.  After: the fixes below, measured
2026-12-16 in one `--app both` run (the old application's numbers move by
about 10% between runs on this machine; the "before" row of the old
application is from the run that measured the "before" rewrite).

| scenario | old wall | old cpu | old rss | new wall before | new cpu before | new rss before | new wall after | new cpu after | new rss after |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| cold_start | 236 | 160 | 76 | 301 | 200 | 74 | 241 | 150 | 74 |
| open_10k | 1792 | 1540 | 219 | 2245 | 1990 | 344 | 505 | 330 | 101 |
| live_resize | 1128 | 190 | 219 | 1529 | 130 | 344 | 1130 | 20 | 102 |
| close_10k | 527 | 230 | 219 | 364 | 30 | 344 | 373 | 20 | 102 |

The old application in the "after" run: cold_start 254/160/75,
open_10k 1953/1630/220, live_resize 1231/230/220, close_10k 538/240/220.
Every scenario of the rewrite is now at or below the old application.
live_resize wall is the pacing of the 111 resize steps (drag time 1130 ms):
the rewrite is idle as soon as the last step is sent.

## How it was found

`perf record --call-graph dwarf` on the application process inside the
chroot, attached for open_10k and live_resize and wrapping the binary for
cold_start, plus a system-wide `sched:sched_switch` recording to see where
the main thread waited.  Shares below are of the samples of the profiled
span before the fix.

## Fixes

1. **The icon view measured every name again on every layout and redraw**
   (`Workspace/GWIconLayout.m`).  `-rectOfPart:forItem:` asked for a new
   system font on every call (16% of open_10k), measured each line of the
   name plate again (20%) and built a formatted string as the cache key of
   the plate lines (11%).  It runs for every item in every layout pass and
   three times per item in every redraw.  The text attributes are now kept
   per text size, and a plate is measured once per shown name, lines and
   width together, in a cache cleared when the text size or the plate width
   changes.  The fonts created per call were also what drove the peak RSS:
   344 MB to about 100 MB.
2. **The icon view was laid out twice per tile**
   (`Workspace/GWViewerWindowController.m`).  `-tile` called
   `-tileForVisibleSize:`, which lays the icon view out, and then
   `-reloadItems` on the same view (half of the 32% spent in
   `-reloadItems`).  The second pass is now made only for the other views.
   This and fix 1 are also the live_resize fix: each resize step tiles.
3. **Sorting compared names one message per character**
   (`Core/GWSort.m`).  16% of open_10k: every comparison asked each item for
   its display name (one defaults read each) and walked the folded names
   with `-characterAtIndex:`.  The sort now reads each item's folded name
   into a character buffer once and sorts prepared entries with the same
   order rules on plain characters (stable through the original index).
   `GWCompareFoldedNames` uses the same character comparison.
4. **A new folder model listed its folder twice** (`Core/GWFolderModel.m`).
   The model lists at creation, and the first observer made it list again
   to catch up (11%).  A model listed in the current turn of the run loop
   has missed nothing, so its first observer in that turn takes the listing
   as it is; the flag is cleared at the end of the turn by the class, so it
   does not keep models alive.
5. **Menu validation walked every item for the selection**
   (`Workspace/GWItemCollectionController.m`, `Core/GWSelection`).  Each
   validated menu item asked for the selected items, a walk of all 10,000
   items (9%).  With nothing selected the answer is now immediate
   (`GWSelection.count`).
6. **The desktop picture was converted pixel by pixel**
   (`Workspace/GWDesktopLayout.m`).  The default picture decodes to 8-bit
   RGB without alpha, which the drawing backend converts per pixel before
   resampling: about 50 ms of the start.  The picture is now copied once
   into 8-bit RGBA, which the backend takes as it is (5 ms).  The rendering
   is pixel-identical (checked against the unconverted path).
   cold_start cpu 210 to 170 ms.
7. **The desktop was not the first thing on the screen**
   (`Workspace/GWAppDelegate.m`).  The menu was built and its bar mapped
   before the desktop, against S-DESK-008.  The desktop is now made in
   `-applicationWillFinishLaunching:`, before the menu (extensions still
   load first, S-EXT-001); the Dock follows in
   `-applicationDidFinishLaunching:`.  The request service that makes this
   process the workspace application now starts first as well: the Dock
   asked NSWorkspace for the running applications before it, and
   NSWorkspace then started a second copy of the application and waited
   about 0.5 s for it.  cold_start wall 294 to 241 ms; the Dock appears at
   about 350 ms instead of 800 ms.

## Checks

- Unit tests (`gnustep-tests CoreServices Core Platform Workspace Extensions`
  in `rewrite/Tests`): 1376 passed, 1 set skipped (file permissions do not
  bind root).
- Contract suites on the new application (account contractci4): Smoke 21,
  Viewers 133, Items 138, Misc 93, Shell 129 passed, none failed.

## 2026-12-21 - rewrite at 4e672494, four new scenarios

`Tools/ab/run perf --app both --runs 5` (median of 5, fresh session per run,
scale 1.0, default theme, 800x600 display).  Old is the installed Workspace;
new is `rewrite/Workspace/WorkspaceNext.app` built from this tree.  Four
scenarios were added to the harness: `scroll_10k`, `select_all_10k`,
`get_info_10k`, `copy_1k` (see `Tools/ab/README.md`).  rss is the cumulative
peak (VmHWM), so later rows include earlier ones.

| scenario | old wall ms | old cpu ms | old rss MB | new wall ms | new cpu ms | new rss MB | wall ratio |
|---|---:|---:|---:|---:|---:|---:|---:|
| cold_start | 237 | 160 | 90 | 235 | 160 | 77 | 0.99 |
| open_10k | 1618 | 1430 | 215 | 641 | 490 | 106 | 0.40 |
| live_resize | 1126 | 230 | 215 | 1125 | 20 | 106 | 1.00 |
| scroll_10k | 1579 | 1500 | 215 | 1674 | 1340 | 106 | 1.06 |
| select_all_10k | 333 | 90 | 215 | 936 | 750 | 116 | 2.81 |
| get_info_10k | 388 | 230 | 215 | 2018 | 1820 | 156 | 5.20 |
| copy_1k | 839 | 940 | 223 | 333 | 200 | 156 | 0.40 |
| close_10k | 535 | 230 | 225 | 366 | 20 | 156 | 0.68 |

Notes:

- `scroll_10k` wall is mostly the 1.6 s of wheel pacing.  The old app's wall
  varies between 1.6 and 3.4 s from run to run (cpu 1.2 to 3.3 s), so the 6%
  wall difference is noise; new cpu is lower in every run.
- `get_info_10k` shows the panel at 190 ms in the old app and 1.1 s in the
  new one (to_window_ms), then both finish.  copy_1k has all 1,000 files
  after 336 ms (old) and 233 ms (new).
- Helper processes (ddbd, fswatcher, any copy or inspector helper) are not
  counted for either app.

### Scenarios where new is worse than old by more than 5%

Confirmed by two more runs of each scenario alone (`--scenarios`):

| scenario | old wall / cpu ms | new wall / cpu ms | confirmation (2 runs) |
|---|---|---|---|
| select_all_10k | 333 / 90 | 936 / 750 | old 384 / 140, new 1087 / 900 |
| get_info_10k | 388 / 230 | 2018 / 1820 | old 391 / 270, new 2155 / 2055 |

Select All on 10,000 items costs the new app about 0.75 s of cpu against
0.09 s, and Get Info on the 10,000-item selection about 1.8 s against 0.23 s
(1.1 s before the panel is even mapped).  No fix is attempted here.

### Harness notes

- The host disk is nearly full (1.7% free), so both apps open a modal "Low
  Disk Space" panel at launch that swallows every key.  The harness now
  clicks its OK button after start (`Context.dismiss_alert`), and key
  scenarios click a gap between icons first (`Context.focus_view`).  Earlier
  numbers in this file were taken without key scenarios and are unaffected.
- `close_10k` now focuses its viewer first; it follows scenarios that open
  other windows.
