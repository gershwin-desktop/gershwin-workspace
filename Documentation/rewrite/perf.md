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
