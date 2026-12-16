<!-- SPDX-License-Identifier: BSD-2-Clause -->
<!-- Copyright (c) 2026 Simon Peter -->

# Spikes: NSOutlineView and NSBrowser at 10,000 items (T-013)

Tools: `rewrite/Spikes/OutlineSpike.m`, `BrowserSpike.m`, `run.sh` (builds,
starts a private Xvfb on :80-:89, runs both, kills only its own Xvfb).  Each
interaction is run 5 times; the table shows the median.  Every timing
includes a forced `[window display]`, so drawing is counted.  Run on the
chroot's GNUstep (libs-gui 0.32 with the Gershwin theme and behaviors bundle)
on a software-rendered Xvfb 1280x800, window about 700x500, 22 rows visible.

Model: 10,000 items with names like real files, size and date; every tenth
is a folder; item 0 has 1,000 children.  Outline columns: name, size, date,
with sort descriptors.  The browser uses the item-based delegate (10.6 shape).

## Results

| Interaction | Outline (ms) | Browser (ms) | Pass mark |
|---|---|---|---|
| First display of 10k rows | 21 | 11 | 500 |
| reloadData / reloadColumn:0 | 12 | 13 | 100 |
| Sort by size, by name (re-sort, reload) | 16 / 16 | n/a | 100 |
| One page scroll, one display pass | 5 | 2 | 100 |
| Scroll to end and back (913 passes, total) | 4,710 | not run | n/a (5 ms per pass) |
| Select all | 5 | n/a | 100 |
| Expand a folder of 1k children | 7 | n/a | 100 |
| Select a folder, show next column (1k rows) | n/a | 5 | 100 |
| Select a file (no next column) | n/a | 2 | 100 |
| View memory after first display (RSS delta, includes the 10k model) | 7 MB | 9 MB | 50 MB |

Delegate calls: the item-based methods are called (`rootItemForBrowser:`,
`numberOfChildrenOfItem:`, `child:ofItem:`, `isLeafItem:`,
`objectValueForItem:`).  NSBrowser loads every row of a column eagerly: one
`child:ofItem:`, `isLeafItem:` and `objectValueForItem:` per row on every
load, 30k calls for a 10k column.  They must be cheap (no stat calls).  The
outline asks lazily, only for visible rows and, on sort or reload, for
counts.

Spread: the slowest of five runs is sometimes 2x the median (the first
sort run), still far under the marks.

## Verdicts

- **NSOutlineView: use the real class.**  Everything is under 25 ms at 10k
  rows, memory is small.  Disclosure, sort header handling and
  multi-selection work with a plain data source.  The Finder-like row look
  (icons, row height, alternating tint) is theming and not measured here;
  the P6 view work must still check it, and the hidden-column and
  header-menu behaviors listed in specs/Views.md.
- **NSBrowser: use it with named fixes** (below).  Speed is not a problem.
  The item-based delegate works, but only if the item is its own object
  value (fix 1), which is awkward for a column view that wants icons and
  name plates.  If fix 1 cannot be lived with, keep our own column layout.
  Fast column loading also depends on eager cells (fix 2).

## GNUstep problems found

1. **NSBrowser passes the display value as the item.**  In
   `NSBrowser.m`, `-_itemForColumn:` for columns above 0 returns
   `[cell objectValue]` of the selected cell (the non-binding branch).  The
   item-based protocol (10.6) says `numberOfChildrenOfItem:` and
   `child:ofItem:` receive the item returned earlier by `child:ofItem:`,
   not what `objectValueForItem:` returned.  With a delegate that returns
   the name string as value, selecting a folder sends the string back as the
   item (our test raised an unrecognized-selector exception on the string).
   Workaround used by the spike: `objectValueForItem:` returns the item
   itself and its `-description` is the name.  Upstream fix: keep the item
   in the cell (for example as represented object, or a parallel array per
   column like the bound branch already does with `_columnDictionary`) and
   use that in `_itemForColumn:`.
2. **NSBrowser loads all cells of a column at once** (the loop in the
   column loader of `NSBrowser.m` calling `child:ofItem:`, `isLeafItem:` and `objectValueForItem:` for
   every row).  Harmless for cheap in-memory models, but the delegate has no
   lazy way to fill rows; a 100k folder would stall.  Not an issue at 10k.
3. **Autorelease growth without an event loop.**  When 913 display passes
   run in one autorelease pool, RSS grew from 52 MB to 650 MB (the
   per-row strings of `objectValue` and drawing temporaries).  With a pool
   per pass it stays at 52 MB.  The real event loop drains per event, so this
   is a harness matter, but code that scrolls programmatically in a long
   loop (restoring a view, tests) must use a pool per pass.
4. Missing: `-[NSBrowser numberOfRowsInColumn:]` is not declared in the
   header of this version, so row counts are read from the column matrix.
5. Unchecked here and left to the P6 view work: column width saving, drag
   out of a column, editing items, preview column
   (`previewViewControllerForLeafItem:`), keyboard type-select in a 10k
   column, and the Eau look of both classes.

## Reproduce

`GERSHWIN_CWD=/Developer/Library/Sources/gershwin-workspace/rewrite/Spikes gershwin ./run.sh`

# Spike: NSMetadataQuery in GNUstep base (T-025)

Question (Search.md open question 1, S-SRCH-600): does the base class
gather, update and sort as the 10.4-10.6 reference describes, so the search
can use the real class?

Tool: `rewrite/Spikes/MetadataQuerySpike.m` (built by the same
`GNUmakefile`, run by `run.sh`; needs no display).  It makes a folder with
`alpha.txt`, `alphabet.txt` and `beta.txt`, runs a query for
`kMDItemFSName LIKE[c] "*alp*"` scoped to that folder with a name sort, waits
five seconds for the gathering notifications, then adds a matching file and
waits three seconds for an update.

Result on the chroot's gnustep-base 1.31.1:

| Check | Result |
|---|---|
| class allocates, metadata predicate parses | yes |
| `startQuery` | raises "should be overridden by subclass" |
| `resultCount`, `resultAtIndex:`, `stopQuery` | raise the same |
| any of the four gathering notifications | never posted |
| `isStarted`, `isGathering` | NO; `isStopped` YES |

`NSMetadataQuery` and `NSMetadataItem` are declared as abstract classes:
the constants (scopes, notification names, attribute keys) exist, nothing
gathers.

## Verdict

- **Own implementation of the shape, as a subclass of the base class.**
  `GWMetadataQuery` (rewrite/Core) subclasses `NSMetadataQuery` and
  overrides the documented methods (`startQuery`, `stopQuery`,
  `isStarted`, `isGathering`, `isStopped`, `resultCount`, `resultAtIndex:`,
  `results`, `disableUpdates`, `enableUpdates`, predicate, scopes, sort
  descriptors); results are `GWMetadataItem`, a subclass of
  `NSMetadataItem`.  It posts the base library's own notification
  constants, so client code reads exactly like code for the real class and
  needs no change when base gains a working one.  The back ends (the
  `searchtool` walker, later the GWMetadata index) are sources behind it.
- Live updates (`NSMetadataQueryDidUpdateNotification` for files that
  start or stop matching) are not provided by the walker: a search is a
  snapshot (S-SRCH-231).

## Reproduce

`GERSHWIN_CWD=/Developer/Library/Sources/gershwin-workspace/rewrite/Spikes gershwin "gmake messages=no && ./obj/MetadataQuerySpike"`
