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
(1.1 s before the panel is even mapped).

### Fixes for select_all_10k and get_info_10k

Found with `perf record --call-graph dwarf` attached to the WorkspaceNext
process in the chroot (Select All: 733 samples before, 137 after the first
fixes).  Shares are of the samples of the profiled span before the fix.

1. **Every validated menu item walked all the items for the selection**
   (`Workspace/GWViewerWindowController.m`, `GWItemCollectionController.m`,
   `GWAppDelegate.m`, `GWNetworkCommands.m`, `GWLookInsidePanel.m`).
   `-validateAction:` asked for `selectedItems` (10,000 identity lookups
   with 10,000 selected) before looking at which action it was, the Move to
   Trash, Show Original, Open With, Look Inside and Write Image items did
   the same through `selectedPaths`, and the menu is validated several
   times per event (52% of Select All, 33% of Get Info).  Each answer now
   asks for what it needs: `-selectedItemsUpTo:` stops the walk at the
   first items (`-hasSelectedItems`, "exactly one" with a limit of 2), the
   writable check runs only for the commands that use it, and Move to
   Trash lists the selection only inside the Trash.
2. **Open With asked the registry once per selected path, and narrowed the
   list with a predicate each time** (`Workspace/GWOpenWith.m`,
   `GWInteractionRules.m`).  Every selection change refreshes the Open With
   menu (25% of Select All).  The applications of a document depend on its
   extension, so they are looked up once per extension, the list is
   narrowed once per extension with a set (`GWOpenWithCommonNames`) and the
   walk ends when nothing is common any more.
3. **Get Info removed duplicates with a linear search**
   (`Workspace/GWInspector.m`).  `containsObject:` on the list built so far
   made it quadratic: 23% of Get Info.  `GWUniqueStandardPaths` uses a set.
4. **The Summary Info panel read every item on the main thread**
   (`Workspace/GWInspectorSummary.m`, `Core/GWItemInfo.m`).  A full
   `GWItemInfo` per item (stat, attributes, ownership, kind, comment, tags)
   took 0.4 s of the 1.1 s before the panel was mapped.  The panel is now
   shown at once; the items are read on a plain `NSThread` and the Kinds,
   Label and Locked rows read "Calculating..." like the totals until the
   reader delivers on the main thread (a stale reader is ignored by a
   generation count).  The finished panel shows the same values.  Reading
   an item got cheaper too: the owner and group names (a user database
   lookup each, 40% of the reader) and the comment and tags are read when
   asked for, which only the Info window of a single item does, the
   lookups are the reentrant ones because the reader is a thread, and an
   alias is no longer detected by reading the item's Finder information a
   second time.

After (median of 5 runs, `--app both` in one run; the new application was
started with the tree's `libGWCore` first in `LD_LIBRARY_PATH`, as the
installed one predates the Core change):

| scenario | old wall ms | old cpu ms | new wall before | new cpu before | new wall after | new cpu after | wall ratio after |
|---|---:|---:|---:|---:|---:|---:|---:|
| select_all_10k | 432 | 120 | 936 | 750 | 233 | 70 | 0.54 |
| get_info_10k | 389 | 240 | 2018 | 1820 | 281 | 240 | 0.72 |

The old application moves between runs (select_all_10k 333 to 432 ms);
the panel is mapped at 188 ms (old 174 ms to 190 ms, before 1100 ms).  The
reader thread's cpu counts for the new application, the old one does this
in its own process too (no helper is counted for either).

Checks: `gnustep-tests Core` 2106 passed, `gnustep-tests Workspace` 1299
passed, contract suite Items 138 passed.  New tests: `selectedItemsUpTo:` in
`t_ItemCollection`, `GWOpenWithCommonNames` and `GWUniqueStandardPaths` in
`t_InteractionRules`, owner and group names in `t_InspectorModel`.

### Harness notes

- The host disk is nearly full (1.7% free), so both apps open a modal "Low
  Disk Space" panel at launch that swallows every key.  The harness now
  clicks its OK button after start (`Context.dismiss_alert`), and key
  scenarios click a gap between icons first (`Context.focus_view`).  Earlier
  numbers in this file were taken without key scenarios and are unaffected.
- `close_10k` now focuses its viewer first; it follows scenarios that open
  other windows.

## 2026-12-21 - rewrite at 1e64a55a, copy_large and search_10k

`Tools/ab/run perf --app both --runs 5 --scenarios copy_large,search_10k`
(median of 5, fresh session per run, scale 1.0, default theme, 800x600
display).  `WorkspaceNext.app` was rebuilt at HEAD first.  The last two
scenarios of PLAN.md 6.3 were added to the harness:

- `copy_large`: 4 files of 64 MB (256 MB), not 1 GB as PLAN says, because the
  host disk (4.3 GB free) cannot hold 1 GB twice and stay above 2 GB free.
  Alt+A, Alt+C in the source viewer, Alt+V in an empty one, until all bytes
  are allocated in the copy (contents are compared with `cmp` afterwards)
  and the app is idle.  The data is created per run and removed at the end
  of the scenario.
- `search_10k`: click the toolbar Search field, type `file09999`, Return, in
  the 10k viewer.  The trigger is identical in both apps but the old one
  opens a recursive "Searching" window while the new one filters the open
  folder in place, so this compares the apps' search as users get it, not the
  same algorithm.  Wall includes 200 ms of typing for both.

| scenario | old wall ms | old cpu ms | old rss MB | new wall ms | new cpu ms | new rss MB | wall ratio | cpu ratio |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| copy_large | 236 | 140 | 107 | 434 | 160 | 85 | 1.84 | 1.14 |
| search_10k | 722 | 650 | 218 | 321 | 260 | 107 | 0.44 | 0.40 |

copy_large is worse than the old application by more than 5%.  Two more runs
of the scenario alone (old 335/235 ms wall, 140 ms cpu; new 385/384 ms wall,
170/150 ms cpu) confirm it: about +100 to +200 ms wall, +10 to +20 ms cpu.
Both apps are fast here (the copy is page-cache bound), so the absolute
difference is small and the median moves with the 100 ms idle granularity.
The old application's wall moved between 233 and 334 ms across runs.

Profile (`perf record -F 4000 --call-graph dwarf` attached to WorkspaceNext
during the paste, 1095 samples, 273 ms).  63% of the samples are the copy
thread (`GWOperation threadMain` > `runTransfer` > `copyTree:to:complete:` >
`GWCopyFileDataThrough`), the main thread is 31% (mostly the run loop and
the Dock pointer-poll timer):

1. `Core/GWFileCopier.m:GWCopyFileDataThrough` > `CopyInKernel` >
   `copy_file_range`: 41% of the samples, 26% of them the kernel `memcpy`
   in `ext4_buffered_write_iter`.  copy_file_range falls back to a splice
   copy on this file system (no reflink), so the data is still copied once.
   This is the necessary work.
2. `Core/GWFileCopier.m:GWCopyFileDataThrough`, the final
   `posix_fadvise(out, 0, 0, POSIX_FADV_DONTNEED)` (and the one on `in`):
   20% of the samples.  DONTNEED on the whole destination forces
   synchronous writeback of the 256 MB just written
   (`ext4_writepages`, `mpage_process_page_bufs`, `bio_add_page`).  This is
   the candidate for the extra wall time: the file only counts as done after
   it (not verified against the old application).
3. Smaller: `objc_msgSend` and retain/release on the main thread 8%,
   `Dock readPointer` / `XQueryPointer` (`GWDockWindowController.m`) about
   1.5%, inotify events raised by each `copy_file_range` chunk 0.8%.

Fix: the copy's pages are dropped only once write-through has put them on
the device; the source's clean pages are still dropped.  Dropping dirty
pages starts their writeback and frees nothing until it ends.  After (5
runs, `--scenarios copy_large`): old 234 ms wall / 130 ms cpu, new 284 /
130 (before 434 / 160).  The remaining 50 ms of wall is still above the 5%
rule and is being profiled; the bytes are on disk 50 ms later as well
(bytes_ms 284 against 234), so it lies before or in the copy, not after.

### copy_large, the last 50 ms (2026-12-21)

`strace -f --seccomp-bpf -ttt -T` on the paste, no other tracing: Alt+V to
the worker's first `openat` 135 ms (xdotool, the key event, the confirm-free
paste, the progress panel; the same for both apps), then four files of
about 26 ms of `copy_file_range` each.  Between the files, and after the
last one, `posix_fadvise(in, 0, 0, POSIX_FADV_DONTNEED)` on the source took
17 to 30 ms per 64 MB file (about 90 ms in all, 70 ms of it before the last
byte).  The scenario writes the source moments before copying it, so its
pages are still dirty, and DONTNEED on dirty pages starts their writeback
and waits for the submission (clean cached pages cost 1 to 3 ms).  No
sleeps, timers or delayed performs were found on the main thread or before
the worker starts.

Fix: `GWFileCopier.m` drops the source's pages only when its mtime is more
than `GWSourceCleanAfterSeconds` (60) old (`GWSourceCacheMayBeDropped`,
unit-tested in `t_Destination.m`).  After (5 runs): old 236 ms wall / 140
cpu, new 233 / 110 (bytes_ms 233 against 236), wall ratio 0.99.

## 2026-12-21 - rewrite at c294f762, all scenarios

**The live_resize row is superseded** by the section "rewrite at 8856985c, live_resize driven through the window manager" below (measured with the harness bug, see there).

`Tools/ab/run perf --app both --runs 5`, median of 5 runs, scale 1.0.

| scenario | old wall ms | old cpu ms | old rss MB | new wall ms | new cpu ms | new rss MB | wall ratio |
|---|---:|---:|---:|---:|---:|---:|---:|
| cold_start | 237 | 170 | 88 | 238 | 150 | 74 | 1.00 |
| open_10k | 1454 | 1300 | 215 | 665 | 490 | 106 | 0.46 |
| live_resize | 1321 | 210 | 215 | 1127 | 30 | 106 | 0.85 |
| scroll_10k | 1576 | 1280 | 215 | 1675 | 1320 | 106 | 1.06 |
| select_all_10k | 333 | 80 | 215 | 232 | 60 | 106 | 0.70 |
| get_info_10k | 388 | 250 | 215 | 285 | 260 | 123 | 0.73 |
| copy_1k | 919 | 980 | 223 | 337 | 220 | 123 | 0.37 |
| copy_large | 283 | 160 | 223 | 234 | 100 | 124 | 0.83 |
| close_10k | 546 | 230 | 225 | 389 | 20 | 123 | 0.71 |
| search_10k | 1120 | 1060 | 268 | 1019 | 340 | 138 | 0.91 |

Notes:

- `scroll_10k` is the only scenario above 1.0, as in the 4e672494 run: the
  wall is mostly the 1.6 s of wheel pacing (send_ms 1571 old, 1575 new) and
  the cpu is within 3%.  Both apps spend about 1.3 s of cpu on the wheel
  events, which is worth profiling on its own.
- One `live_resize` run of the new app took 5.1 s (cpu 4.9 s); the other
  four took 1.1 to 1.4 s.  Not reproduced yet.
- The new app uses about half the memory in every scenario after the open.

## 2026-12-21 - icon view of a big folder: one layout per step, cached rectangles

Profile (perf, dwarf call graphs, 10 000 items, icon view): a live resize cost
about 4.5 s of cpu for 111 steps (old app 240 ms) because each step laid the
view out twice in full; `GWItem displayName` read the defaults on every call
(20 to 35 % of layout and drawing); `drawRect:` and `itemAtPoint:` computed the
rectangle of all 10 000 items to find the 40 that matter.

Changes (S-VIEW-370, S-VIEW-371, S-CORE-106):

1. `tileForVisibleSize:` does nothing when the size and every input of the
   layout are unchanged, so the second call of a step (and the holder's
   notice) cost nothing; a new size alone keeps the decoration requests, the
   stored places and the measured plates.
2. `GWSettings extensionDisplayMode` is read once and kept until the defaults
   announce a change or a setting is written.
3. The icon view keeps the icon, plate and whole rectangle of every item and an
   index by the top of the rectangle; `drawRect:`, `itemAtPoint:` and
   `itemsInRect:` binary search it.  The lookup of a place by identity is made
   only when a single item asks.
4. The width-only path of (1).

In-process, 10 000 items, cpu time of the main thread (a throwaway test tool
that called `tileForVisibleSize:` twice per step for 111 steps, 300
`itemsInRect:` and 1000 `itemAtPoint:` calls, with the code of HEAD and with
this change):

| | before | after |
|---|---:|---:|
| first layout (open) | 122 to 147 ms | 74 to 87 ms |
| 111 resize steps | 20 500 to 21 350 ms | 353 ms |
| 300 rect queries (what a redraw asks) | 2 624 to 3 431 ms | 1 to 2 ms |
| 1000 hit tests | 8 906 to 9 513 ms | 0 to 1 ms |

`Tools/ab/run perf --app new --runs 5`, median of 5, scale 1.0:

| scenario | before wall ms | before cpu ms | after wall ms | after cpu ms |
|---|---:|---:|---:|---:|
| open_10k | 699 | 520 | 489 | 350 |
| live_resize | 1124 | 20 | 1125 | 20 |
| scroll_10k | 1683 | 1380 | 1580 | 740 |
| select_all_10k | 535 | 240 | 535 | 240 |
| close_10k | 372 | 20 | 363 | 20 |

Notes:

- `live_resize` in the harness shows 20 ms of cpu both before and after, so
  its xdotool steps do not make the viewer lay the 10k folder out again (the
  old app's 240 ms in the table above was measured the same way).  The
  in-process figures are the evidence for the resize fix; making the harness
  drive a real window resize is still open (done in the 8856985c section below).
- `scroll_10k` cpu fell by about 46 %; the remaining 740 ms is mostly drawing
  the icons and plates of the visible items and the decoration queue.
- Remaining cost of a width change (about 3 ms per step in-process) is the
  grid placing 10 000 `NSValue`s (`GWIconGrid placesForStoredPlaces:`).

## 2026-12-21 - rewrite at 8856985c, live_resize driven through the window manager

Why the old `live_resize` numbers were invalid: the scenario sent
`xdotool windowsize` to the window found by name and pid.  That is either the
window manager's frame or the client (the manager copies name and pid to its
frame and sets WM_STATE on both, so the earlier "pick the window with
WM_STATE" fix still returned either one).  A resize of the frame alone reaches
the application as nothing (about 20 to 40 ms cpu in both apps), and the old
app's 240 ms was the same non-event.  Fixes in `Tools/ab`:

- `Session.client_windows` now picks the window with WM_CLASS (only the
  client has it); `Session.frame_window` finds the frame through the parent
  of the client.
- `live_resize` presses the mouse on the bottom right corner of the frame,
  drags 110 px inward and back in 2 px steps (111 steps, 10 ms apart) and
  releases, so the manager resizes the client as for a user.  It fails if the
  frame did not get narrower by about 110 px or does not end at its start
  width.
- `AB_NEW_APP` selects another build for the `new` slot and
  `AB_LARGE_MIN_FREE_MB` lowers the free-space guard of `copy_large` (the host
  had 1.5 GB free; the scenario writes 512 MB and removes it).

Build: clean worktree of 8856985c, built and installed to SYSTEM only; the
harness ran that binary.  `Tools/ab/run perf`, 5 runs per app, median, scale
1.0, default theme, 800x600.  The old app is the in-tree build of
`Workspace/Workspace.app` (unchanged since 2026-12-20).

| scenario | old wall ms | old cpu ms | old rss MB | new wall ms | new cpu ms | new rss MB | wall ratio |
|---|---:|---:|---:|---:|---:|---:|---:|
| cold_start | 238 | 170 | 80 | 236 | 150 | 76 | 0.99 |
| open_10k | 1830 | 1500 | 215 | 515 | 350 | 110 | 0.28 |
| live_resize | 1391 | 1180 | 215 | 1199 | 890 | 110 | 0.86 |
| scroll_10k | 2485 | 2240 | 216 | 1589 | 730 | 110 | 0.64 |
| select_all_10k | 432 | 160 | 216 | 534 | 210 | 110 | 1.24 |
| get_info_10k | 382 | 250 | 216 | 708 | 450 | 127 | 1.85 |
| copy_1k | 1144 | 1270 | 223 | 334 | 190 | 127 | 0.29 |
| copy_large | 285 | 170 | 223 | 233 | 110 | 128 | 0.82 |
| close_10k | 546 | 210 | 225 | 399 | 50 | 127 | 0.73 |
| search_10k | 1336 | 1310 | 268 | 362 | 180 | 143 | 0.27 |

Notes:

- live_resize wall is mostly the 1.2 s of pacing; compare cpu: new 890 ms
  against old 1180 ms (run to run 840 to 950 and 1140 to 1470).  The
  in-process layout cost after the icon view change is 353 ms of the 890 ms;
  the rest is drawing at each step (the window shows icons while dragged).
- Worse than old: `select_all_10k` (wall 534 against 432, all five new runs
  533 to 536, so about 300 ms of fixed delay, cpu 210 against 160) and
  `get_info_10k` (708 / 450 against 382 / 250, window at 207 ms as in old).
  Both were 232 / 60 and 285 / 260 at c294f762, so something after that
  commit costs a flat 300 ms after Alt+A (first guess: the selection change
  now triggers a deferred inspector or menu validation timer of about 0.3 s,
  and Get Info pays for it too).  Not investigated.
- `scroll_10k`, `open_10k`, `copy_1k` and `search_10k` are well ahead of old
  (cpu 3x, 4x, 7x, 7x lower).  Old's scroll and search varied widely (cpu 1.7
  to 3.3 s and 0.9 to 1.4 s).


## 2026-12-21 - select_all_10k and get_info_10k regressions fixed

Cause: the menus parity change made the Print item's validation list the whole
selection (`selectedPlainFiles`: every selected path, one `stat` each) just to
test `count > 0`.  The menu bar library revalidates the menus after every
selection change, so Select All on 10 000 items paid for 10 000 stats and
10 000 path strings about 300 ms later (the library's menu-update delay),
which is the flat delay and the extra cpu seen in both scenarios (Get Info
selects all first and revalidates once more when the panel appears).

Fix: `GWItemCollectionController firstSelectedItemPassing:` walks the shown
items and ends at the first selected one that passes; Print's validation uses
it (`hasSelectedPlainFile`), so the check costs one `stat` for any selection
size.  Pinned by `Tests/Workspace/t_ItemCollection.m` (the test is asked for
exactly one item with everything selected).

`Tools/ab/run perf --app new --runs 5`, median wall/cpu ms, same build apart
from this fix:

| scenario | before | after | old app |
|---|---:|---:|---:|
| select_all_10k | 534/200 | 234/50 | 432/160 |
| get_info_10k | 716/490 | 290/250 | 382/250 |

## 2026-12-22 - rewrite at 4855dfaf, icon view at 2,000 and 10,000 files

The three icon view items were already in place at 4855dfaf (section "icon
view of a big folder" above): one layout per resize step (S-VIEW-370),
cached item rectangles for drawing and hit tests, rebuilt only when the
layout changes (S-VIEW-371), and the extension display mode read once
(S-CORE-106).  This section checks them in the real application and removes
what was left.

**One layout per step, checked in the application.**  uprobes on the
WorkspaceNext binary during `live_resize` (10,000 files): 107 resize events
from the window manager gave 107 `-reloadKeepingRequests:` (the one layout)
and 214 `-tileForVisibleSize:`.  Each step arrives once through the clip
view's frame notice and once from the viewer's `-tile`, and the second call
does nothing.  Scrolling lays out nothing (0 of each).

**What a step still cost.**  `perf record --call-graph dwarf` on
`live_resize`: the one layout per step was 66% of the cpu, and half of that
was `GWIconGrid placesForStoredPlaces:` making an `NSValue` for each of the
10,000 places, and then freeing the previous step's array.  On `scroll_10k`,
10% of the cpu was `NSHomeDirectory()`, a user database lookup that reads
/etc/passwd, made by `GWIconCacheToken` for every drawn icon (3,336 calls in
one scroll), even for plain files, which never use it.

Changes:

1. `GWIconGrid -getPlaces:forStoredPoints:count:` (`Core/GWCollectionRules`)
   gives the places as plain points.  The stored places are NULL when the
   folder has none, which is the usual case.  `placesForStoredPlaces:` is
   built on it and gives the same places as before (pinned in
   `Tests/Core/t_IconPlacement.m`, plain, snapped and arranged).
   `GWIconLayout` keeps an `NSPoint` per item and boxes a place only when a
   single item's place is asked for.
2. `GWIconCacheToken` (`Workspace/GWLayoutHost.h`) returns at once for a
   file and looks the home folder up once.

In-process (main thread cpu ms, `GWIconLayout` with the test stubs, 111
resize steps with two `tileForVisibleSize:` calls each and 300 redraws of an
800x600 rect.  Three rounds, with unmodified 4855dfaf and the change
alternating, on a host with a load average of 7 to 9 on 4 cores):

| items | | first layout | 111 resize steps | 300 redraws |
|---|---|---:|---:|---:|
| 2,000 | before | 30 to 52 | 143 to 199 | 1128 to 1637 |
| 2,000 | after | 42 to 47 | 47 to 51 | 932 to 958 |
| 10,000 | before | 148 to 232 | 620 to 1057 | 1657 to 2575 |
| 10,000 | after | 158 to 256 | 158 to 260 | 1933 to 2101 |

`Tools/ab/run perf --app new --runs 5`, median wall/cpu ms.  Unmodified
4855dfaf ("before") and the change ("after") ran one after the other, each
against its own tree's frameworks (`AB_NEW_APP` pointing at a wrapper that
preloads them).  `AB_BIG_COUNT=2000` (new in the harness) runs the same
scenarios on a folder of 2,000 files.  The old application's column comes
from an earlier `--app both` run in the same hour.  The host was loaded by
other contract runs, so the old application's numbers are 1.5 to 4 times
those of 2026-12-21 and only the ratios within a run count.

| scenario | files | old app | before | after |
|---|---:|---:|---:|---:|
| open (to window) | 10,000 | 7109/3320 (3390) | 920/500 (920) | 914/500 (727) |
| live_resize | 10,000 | 2871/2040 | 1561/1040 | 1391/920 |
| scroll | 10,000 | 1736/1360 | 1698/960 | 1632/930 |
| select_all | 10,000 | 444/170 | 245/100 | 243/80 |
| close | 10,000 | 750/440 | 385/40 | 374/30 |
| open (to window) | 2,000 | 1207/770 (1106) | 489/210 (489) | 668/230 (668) |
| live_resize | 2,000 | 1651/900 | 1560/840 | 1437/820 |
| scroll | 2,000 | 1632/790 | 1657/870 | 1654/830 |
| select_all | 2,000 | 254/50 | 147/30 | 138/30 |
| close | 2,000 | 426/80 | 379/30 | 359/40 |

Notes:

- The live_resize cpu barely falls (1040 to 920 ms at 10,000 files) because
  the time saved now goes into frames.  Counted with uprobes in two drags
  each: before, the icon view was drawn 6 and 7 times during the 111 steps
  (the layout took so long that the redraws were merged, so the icons hardly
  followed the window); after, 57 and 77 times, with less cpu.  The
  remaining cpu of a step is mostly drawing: the toolbar (`GSToolbarView`,
  the segmented controls) and the sidebar together take more than the icon
  view, and the layout is now 10% of the samples (was 66%).
- open at 2,000 files after (668 ms) against before (489 ms): repeated as
  open alone, alternating, five harness runs per build (each a median of
  5).  Wall was 489 to 1218 ms before and 602 to 1185 ms after, cpu 200 to
  270 ms (median of the five 220) before and 230 to 270 ms (250) after.  The
  ranges overlap and the in-process first layout is the same, so no
  difference can be shown on this host; a 30 ms cpu cost on opening is not
  ruled out either.  Scroll and select_all are within the run to run spread.
- Still per drawn icon, outside the icon view's files: `[GWThumbnails
  enabled]` reads the defaults (4% of scroll), and
  `GWPreviewKindOfExtension` (`Core/GWLookInsideModel.m`) builds two sets
  from strings on every call (6% of scroll).  Both can be kept the way the
  extension display mode is.
- At 2,000 files the new app's scroll cpu (830 ms) is above the old app's
  (790 ms).  Scroll cpu hardly depends on the folder size (930 ms at 10,000
  files): it is the cost of drawing a screen of icons and the window around
  them, not the items.

Checks: `gnustep-tests Core Workspace` in `rewrite/Tests`: 4006 passed,
2 sets skipped.  Contract suites on the new application under gdb (account
contractci11): Viewers 267 passed and 1 failed, Items 173 passed, Keys 138
passed.  The failure (`t_WindowPlacement.m:60`, the first window filled
the screen down to the Dock area) did not repeat: the file passed alone
(12 of 12) on both this change and unmodified 4855dfaf.  New test: `S-VIEW-370 the places of a big folder come as
plain points` in `t_IconPlacement` (red on 4855dfaf).
