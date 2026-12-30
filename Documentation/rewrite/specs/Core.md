<!-- SPDX-License-Identifier: BSD-2-Clause
     Copyright (c) 2026 Simon Peter -->

# Core behaviour spec: FolderModel, selection and item collection, settings

Status: draft for review (task T-010).  Written in prose only, from observed
behaviour, the quirk cards (`quirks/`), the triage tables and the contract
tests in `Tests/Contract/`.  Nothing here names or reproduces an inherited
class, method, comment or structure.  Rules describe what a user or a black-box
test can observe; they are the acceptance criteria for PLAN section 7 items 1,
2 and 10.

Conventions:

- "Item" means one entry of a folder shown in any presentation (icon, list row,
  column cell, desktop icon).
- Orders and units are stated where they matter.  Times are seconds.
- Every rule ends with its source cards and its test.  "Test: missing" means
  no contract test pins it yet; the writer of the test should start from the
  rule.  Contract tests are cited by file under `Tests/Contract/`.
- Where the old application is known to be wrong, the rule states the correct
  behaviour and the note says so.  Contract tests for such rules use the
  expected-failure wrapper `WTP_PASS_FIXED` (green on the old app as an
  expected failure, hard failure on the new one).  The new code must not
  reproduce those defects (see README in `Tests/Contract/`).
- "Finder" means the reference behaviour of Finder 10.6.

---

## 1. FolderModel

Purpose: one live model per folder path, shared by every window, view and the
desktop that shows the folder.  It owns the directory snapshot, the sort, the
filter and hidden-file policy, and the metadata decoration of items (label,
badge, cut state).  It watches the folder once and tells all observers what
changed as a batch of inserted, removed and changed items.  Presentations draw
and lay out; they never read the folder themselves.

### 1.1 Snapshot and sharing

**S-CORE-001** There is at most one model per folder path at a time.  Two
windows (or a window and the desktop) showing the same folder always list the
same items in the same order and receive the same changes.
Cards: Q-A-0288, Q-B-0018.  Test: unit `rewrite/Tests/Core/t_FolderModel.m`.

**S-CORE-002** The order of a folder is a property of the folder, stored in the
folder's own view record, not of a window.  Changing it in one window changes it
in every window and in the folder's Info window.
Cards: Q-A-0288.  Test: unit `rewrite/Tests/Core/t_ItemOrderQuirks.m`.

**S-CORE-003** A snapshot is built from one pass over the directory.  Each entry
carries its name, its coarse kind (folder, plain file, symbolic link, other),
and its device and inode numbers, all taken from that pass.  Building the
snapshot must not examine each entry separately.
Cards: Q-A-0187, Q-A-0236.  Test: unit `rewrite/Tests/Core/t_CoreRules.m`.

**S-CORE-004** Size, modification and creation dates, owner and the like are
read once per item, and only when a sort order or visible column needs them.
They are never read twice per comparison during a sort.
Cards: Q-A-0236, Q-A-0272.  Test: unit `rewrite/Tests/Core/t_FolderModel.m`.

**S-CORE-005** The entries "." and ".." are never listed.  An entry whose name
cannot be decoded in the file system's encoding (for example an old
single-byte name) is left out, because no string leads back to the file.
Cards: Q-A-0187 (snapshot rules).  Test: unit `rewrite/Tests/Core/t_FolderModel.m`.

### 1.2 Hidden files and filtering

**S-CORE-006** The following names are never shown, whatever the settings:
the Finder store `.DS_Store` and the temporary names it is saved under, the
legacy sort-order file of the old application, companion files whose names
start with "._", the folder that archive tools add to hold such companions, and
the file named "Icon" followed by a carriage return that holds a folder's custom
icon.
Cards: Q-A-0181, Q-A-0283.  Test: unit `rewrite/Tests/Core/t_Hidden.m`.

**S-CORE-007** A change batch made up only of names from S-CORE-006 produces no
diff and no redraw.  Saving a folder's store must not make windows flicker.
Cards: Q-A-0181.  Test: unit `rewrite/Tests/Core/t_FolderModel.m`.

**S-CORE-008** When the setting `GSFileBrowserHideDotFiles` is on, every name
starting with a dot is hidden, and so is every item the Finder metadata marks
invisible.  When it is off (the default) both kinds are shown.
Cards: Q-A-0283 (the custom icon file stays hidden even when off).  Test: unit `rewrite/Tests/Core/t_Hidden.m`.

**S-CORE-009** Names listed one per line in a file called `.hidden` in the
folder are hidden in that folder, whatever the dot-file setting.
Cards: none (behaviour read from the old code and kept).  Test: unit `rewrite/Tests/Core/t_Hidden.m`.

**S-CORE-010** Paths in the user's hidden-path list (`hiddendirs`) are hidden
wherever they appear, whatever the dot-file setting.
Cards: none.  Test: unit `rewrite/Tests/Core/t_Hidden.m`.

**S-CORE-011** Turning the dot-file setting on or off, or editing the hidden-path
list, re-filters every open model.  The affected items appear or disappear as an
ordinary insert or remove batch; open windows keep their position and selection
where the selected items remain.  The change is driven by the setting, so the
View menu command and the distributed notice (section 3) behave the same.
The command is View > Show Hidden Files, key Command-Shift-period.  It is one
setting for the application, not a window's: every folder window in every view,
the desktop and the next search (S-SRCH-221) follow it at once.  The item is
titled "Show Hidden Files" while dot files are hidden and "Hide Hidden Files"
while they are shown.  Choosing it stores the new value in
`GSFileBrowserHideDotFiles` (so it persists) and posts the distributed notice
with the new value.  The key is the period key itself, whatever character Shift
makes of it on the keyboard layout (">" on a US keyboard); Command-period
without Shift is not the item's.
Cards: Q-C-0237 (typed settings notices).  Test: unit `rewrite/Tests/Core/t_FolderModel.m`,
`rewrite/Tests/Core/t_Settings.m`, `rewrite/Tests/Workspace/t_OptionKeyEquivalents.m`,
`t_MainMenu.m`; contract `Keys/t_HiddenFiles.m`.
Note: the old application only reads the key at launch, has no menu item, and
its key shows a modal "not implemented" alert.  The new behaviour is the rule
above.

**S-CORE-012** A selected item that becomes hidden is dropped from the selection
at the same time it leaves the model.  Hidden items cannot be reached by
type-ahead or the arrow keys.
Cards: Q-A-0186.  Test: unit `rewrite/Tests/Core/t_Selection.m`.

### 1.3 Sorting and arranging

**S-CORE-013** The orders offered are: name, kind, date modified, date created,
size, label, and (as list columns) owner and the other Finder list columns.
The default order for a folder without a stored order is the setting
`default_sortorder` (0 name, 1 kind, 2 date modified, 3 size, 4 owner; default 0).
Cards: Q-A-0139, Q-A-0260.  Test: Items/t_FolderModel.m (name, kind, date, size,
label).

**S-CORE-014** Name order ignores case, compares each run of decimal digits by
its numeric value (leading zeros do not count, a longer run is the larger
number), puts a digit before any non-digit, and gives folders no precedence over
files.  "file2" sorts before "file10".  Non-ASCII letters sort among their
base letters ("e" with an accent sorts before "Z").
Cards: Q-A-0139, Q-A-0140.  Test: Items/t_FolderModel.m (name order a.png, b.txt,
c.zip, d.txt, dir, e.dat); Misc/t_Navigation.m for the numeric and accent cases
(Q-B-0189 in a Dock stack).

**S-CORE-015** Name order uses the name as displayed: an application bundle is
sorted without its ".app" suffix.  The displayed name depends on the extension
display setting (section 3).
Cards: Q-A-0275.  Test: unit `rewrite/Tests/Core/t_ItemOrderQuirks.m`.

**S-CORE-016** Date orders put the newest item first.
Cards: Q-A-0139.  Test: Items/t_FolderModel.m.

**S-CORE-017** Size order puts folders first, then files from largest to
smallest.  The size of a folder is never used.  This is a deliberate difference
from Finder, which lists the smallest file first.
Cards: Q-A-0139 (decided by the project).  Test: Items/t_FolderModel.m.

**S-CORE-018** Kind order keeps items of one kind together and orders each group
by name.  Groups follow the alphabetical order of the kind description in the
user's language, folders taking no precedence.
Cards: Q-A-0139.  Test: Items/t_FolderModel.m (groups only).
Note: the old application orders folders, then executables, then the rest by
extension.  Not kept (section 4).

**S-CORE-019** Label order puts unlabelled items first, then items by the
localized name of their label (not by label number).  With the English names
the labelled order is Blue, Gray, Green, Orange, Purple, Red, Yellow.
Cards: Q-A-0139, Q-A-0251 (dup).  Test: Items/t_FolderModel.m (Blue, Green, Red
after unlabelled).

**S-CORE-020** Items with equal sort values are ordered by name, whichever
direction the order runs.  Reversing a list column reverses the primary key
only.
Cards: Q-A-0252.  Test: unit `rewrite/Tests/Core/t_ItemOrderQuirks.m`.

**S-CORE-021** A list remembers a sort direction per column: leaving a column and
coming back restores the direction it last had.  A click on a column header
sorts; a drag that reorders columns does not.
Cards: Q-A-0249, Q-A-0257.  Test: unit `rewrite/Tests/Workspace/t_ListColumnLayout.m` (the per-column direction; a header click against a drag needs mouse events in WTP).

**S-CORE-022** "Arrange By" an order lays icons out in reading order of that
order and ignores any saved free positions; arrangement "None" keeps items where
the user placed them and leaves new items to automatic placement.  The saved
positions themselves are not discarded by arranging.
Cards: Q-A-0168, Q-A-0165.  Test: Items/t_FolderModel.m (icons laid out in the
sorted order); positions in Items/t_StoreLayout.m.

**S-CORE-023** On the desktop the mounted volumes and the root come before the
ordinary items of the Desktop folder, whatever the order.
Cards: Q-B-0098.  Test: Shell/t_Desktop.m (skips until WTP lists the desktop).

**S-CORE-024** A list view does not reorder its rows while values are still
arriving (sizes and dates read later), and during a drag it applies arrivals
only when the drag settles, so rows never move under the pointer.
Calculated folder sizes are the values that arrive late in this
implementation: each shows in its cell at once, the rows are sorted again
when the walk ends, and not while a mouse button is held.
Cards: Q-A-0246.  Test: Viewers/t_ListView.m (the order after the walk).

### 1.4 Metadata decoration

**S-CORE-025** Each item may carry: a Finder label (none, or one of seven), a
name-locked flag, a hidden-extension flag, an invisible flag, a saved icon
position, a badge supplied by an observer (for example a repository status
count) and a cut flag.  The metadata layer (store records, extended attributes,
file flags) is part of the core and always answers; there is no "no provider"
mode.
Cards: Q-A-0266, Q-A-0289, Q-A-0229.  Test: Items/t_StoreCarry.m, t_StoreLayout.m
for the store half.

**S-CORE-026** A label is stored in the FinderInfo extended attribute, in the
three bits of the label field (value 6 in the label field is Red).  An item
whose FinderInfo is absent has no label.  Where the system or the file
system keeps no extended attributes (OpenBSD, FAT disks) the same 32 bytes
are read from and written to entry 9 of the item's `._` AppleDouble sidecar,
as for aliases (S-ALIAS-002); a sidecar's resource fork entry is kept on
write, and a `._` file that is not AppleDouble is never replaced.  Labels,
the alias flag and the other Finder flags are read the same way.
Cards: Q-A-0228, Q-A-0309.  Test: Items/t_FolderModel.m (writes the attribute
from outside the application).

**S-CORE-027** Decoration is read lazily and in priority order: items in view
first, then the rest.  Work is queued per requesting view, an item is queued at
most once per view, stale requests (from before a reload) are dropped, and
closing a view cancels only its own requests.  A window of thousands of icons
must remain usable while decoration continues.
Built as GWDecorationQueue: a view asks for the items it shows or is about
to show (`requestItems:forClient:`), takes back the ones that scrolled away
(`cancelItems:forClient:`), and may still queue a whole folder in bulk.
Urgent items are read newest first, the rest in the order asked.  The reading
is done on a worker thread, 32 items per batch and one batch at a time, never
on the main thread; the main thread then tells each view once per batch
(`decorationDidLoad`), and item by item where the view wants to redraw only
those (`decorationDidLoadForItem:`).  Of items that were not urgent a view
hears at most ten times a second and when the last is read, so a view that
draws all it shows on every word does not draw a large folder hundreds of
times.  A cancelled request is marked and
skipped, which costs the same however long the queue is; a batch that is
being read when its view cancels is read to the end and not delivered.
The items of a volume that can stop answering (a network share) are read in
a lane of their own, one thread and one batch at a time per volume, so a
share that hangs holds up its own items and those of no other volume.
Cards: Q-A-0162, Q-A-0235.  Test: unit `rewrite/Tests/Core/t_DecorationQueue.m`, `rewrite/Tests/Workspace/t_IconLayout.m`.

**S-CORE-028** The label menu lists "None" first, then the seven colours in the
order of the label numbers, each with a coloured dot.  The string table key for
the gray label is "Grey".  Choosing a label writes it to the item and the model
reports the item as changed.
Cards: Q-A-0228.  Test: Items/t_FolderModel.m (labels set through the menu).

**S-CORE-029** The label dot is part of the icon picture, not a second drawing
pass.  A presentation that draws the icon draws the dot with it.
Cards: Q-A-0234.  Test: Workspace/t_LabelDot.m (pixel test).

**S-CORE-030** A name-locked item cannot be renamed in place.  The flag is the
Finder's name-locked bit; it is independent of the lock used by file operations.
Cards: Q-A-0271.  Test: unit `rewrite/Tests/Core/t_ItemOrderQuirks.m`.

**S-CORE-031** Cut state belongs to the model.  After Cut, the cut items are
reported as changed in every model that lists them, and every presentation
draws them dimmed.  Cutting again replaces the set; Copy clears it; Escape
clears it (S-CORE-066); starting the paste clears it.  Presentations do not
listen for the cut set per icon.
Cards: Q-A-0154 (design-away), Q-A-0290 context.  Test: Smoke/t_WTPSmoke.m
(dimmed after Cut, undimmed after Escape).

**S-CORE-032** Text shown for decoration follows Finder: a size is written in
units of 1000 with no fraction below one megabyte and one decimal from there on
up to 10 (no ".0"); a date drops the time first when space is short, then falls
back to the numeric short date.
Cards: Q-A-0226, Q-A-0233.  Test: Core/t_CollectionRules.m (dates; sizes S-VIEW-121).

**S-CORE-033** A disk is named by its file system label, the root file system is
"System Disk", and a rename of a disk changes the label and reports the new name
to every observer.
Cards: Q-A-0273, Q-A-0286.  Test: unit `rewrite/Tests/Platform/t_Volumes.m`.

### 1.5 Change watching and the diffs it publishes

**S-CORE-034** The model asks the watcher service for one watch per folder,
however many views show it, and releases the watch when the last observer
leaves.

Cards: Q-A-0317 context.  Test: unit `rewrite/Tests/Core/t_FolderModel.m`.

**S-CORE-035** A change is published as one batch: the inserted items, the
removed items, the changed items, and for renames the pairing of old and new
identity.  A batch reaches every observer before any observer acts on selection,
and observers redraw once per batch.  A burst of file operations in the folder
results in few batches, not one per file.  The last batch of a burst follows
its last change as soon as the folder has been quiet for 0.05 seconds, and a
folder that never rests still shows progress at least every 0.2 seconds.  All
reports that arrive within that gap are answered by one look at the folder.  200
or 2000 files made or removed at once by another program are drawn within half
a second of the last change, in every view and on the Desktop, and the
application keeps answering meanwhile.
Cards: Q-B-0017, Q-B-0211, Q-A-0200.  Test: unit `rewrite/Tests/Core/t_FolderModel.m`,
`rewrite/Tests/Core/t_EventsSource.m`, `rewrite/Tests/Workspace/t_BulkRows.m`;
contract `Shell/t_LiveChanges.m`.

**S-CORE-036** Changes to extended attributes (labels, tags, comments) count as
changes of the item even when neither content nor modification time changes.
The new label appears in the display within a few seconds of another tool
writing it.
Cards: Q-A-0309, Q-A-0317.  Test: Items/t_FolderModel.m (`WTP_PASS_FIXED`, Linux).
Note: the old application misses an attribute-only change.  The new model must
not.

**S-CORE-037** When the platform reports that events were lost (event queue
overflow), the model lists the folder again and compares with its snapshot to
find what changed.  Watched files are reported as changed.
Cards: Q-A-0310.  Test: Tools-level test for the watcher service
(`Tools/t_FSWatcherInotifyLostEvents.m`); no contract test.

**S-CORE-038** Events about the watched object itself (it was deleted or moved)
carry no name.  They are accepted for a watched file and mean "the folder itself"
for a watched folder.  Dropping them leaves a stale watch.
Cards: Q-A-0311.  Test: Tools-level test (`t_FSWatcherInotifyWatchLifecycle.m`).

**S-CORE-039** A watch whose path no longer denotes the watched object is
released.  A backend that cannot report a vanished path (polling) treats a
listing that can no longer be read as "the path is gone".
Cards: Q-A-0312, Q-A-0316.  Test: Tools-level test for the first; contract test
for the visible effect in S-CORE-043.

**S-CORE-040** A backend that only says "something in this folder changed"
(without names) is handled by comparing listings, so the published batch has the
same shape as from the other backends.  Behaviour at the model does not depend on
the operating system.
Cards: Q-A-0317, Q-A-0314.  Test: unit `rewrite/Tests/Core/t_FolderModel.m`.

**S-CORE-041** A selected item survives a reload or a rename.  It is identified
by device and inode (a symbolic link is not followed); where inodes are not
available the name decides.  The identities of the old path are recorded before
the rename is applied, since afterwards nothing can examine the old path.
Cards: Q-A-0186, Q-A-0201.  Test: unit `rewrite/Tests/Core/t_FolderModel.m`.

**S-CORE-042** When a drop or paste brings new items into a folder, the model
learns about them from the watcher, not from the drop.  The positions the user
wanted are remembered at drop time and applied when the items appear, so icons
land where they were dropped.
Cards: Q-A-0178.  Test: unit `rewrite/Tests/Core/t_FolderModel.m`.

### 1.6 When the folder or an ancestor vanishes

**S-CORE-043** When the folder shown by a window is removed or its volume is
unmounted, the window closes.  No window is left showing a folder that no longer
exists, and the application keeps running.  When the folder is renamed or moved,
the window follows it and shows it under its new path, and so do the windows of
folders below it, which get no event of their own.  A shown folder never
keeps its volume busy: a descriptor is held only on the system disk and the
home folder's disk, which cannot be unmounted; on any other volume a renamed
folder is found again beside its old name, and one moved elsewhere counts as
gone.
Cards: Q-A-0316, Q-A-0153, Q-C-0146 (volumes, dup of Q-B-0219).  Test:
Items/t_FolderModel.m (window of a removed folder closes); Misc/t_Navigation.m
(no window left showing the removed folder, none keeping a path that a rename
above it took away); Shell/t_SystemVolumes.m and unit
`rewrite/Tests/Core/t_FolderModel.m` (the volume is not kept busy, below a
renamed folder).

**S-CORE-044** The model announces "folder gone" once.  Every observer decides
for itself: a window whose own folder is gone closes; a presentation showing a
folder below its window's folder (a column or an expanded row) moves to the
nearest folder that still exists.  There is no per-view search for a surviving
ancestor.
Cards: Q-A-0153 (design-away).  Test: Misc/t_Navigation.m for the window half;
the in-window half needs `-openFolder:inWindow:` (see Misc/WTP-NEEDS.md).

**S-CORE-045** If an ancestor of the shown folder vanishes, the folder vanishes
with it.  The same announcement and the same results apply.  The model learns of
it from the loss of the folder's own watch or from the ancestor's removal event,
whichever comes first.
Cards: Q-A-0153, Q-A-0312.  Test: unit `rewrite/Tests/Core/t_CoreRules.m`.

**S-CORE-046** A selected item that no longer exists is dropped from the
selection with its row.  A pending rename of it is cancelled.
Cards: Q-A-0202, Q-C-0093.  Test: unit `rewrite/Tests/Workspace/t_RenameSession.m`.

### 1.7 Very large folders

**S-CORE-047** A folder of tens of thousands of entries opens by reading the
directory once.  The window is usable (scrolling, typing) while decoration and
thumbnails are still being read.  An asynchronous load carries a generation
number, and a result from an older generation (for example after a quick
re-open or a reload) is discarded.  A window never waits for a slow or hung
folder: after 50 ms it is shown without items, its status bar says
"Loading...", and the items come as one batch when the folder answers (a
big folder's first screen comes ahead of it, S-CORE-141).  The
menus' and drags' questions to the file system (Rewind, Recent Folders, Put
Back, spring loading) are likewise asked off the main thread and waited for
at most 50 ms.
Cards: Q-C-0062, Q-A-0187, Q-A-0236.  Test: unit `rewrite/Tests/Core/t_FolderModel.m`,
`rewrite/Tests/Core/t_AskWithin.m`.

**S-CORE-111** When a file operation ends, the models of the folders it
touched list them again at once instead of waiting for the change service,
which can report late under load.  Cards: Q-B-0094.  Test: unit
`rewrite/Tests/Core/t_FolderModel.m`.

**S-CORE-048** Finding an item's position (for selection, diffs and drawing)
does not search the folder: the item is found by its identity in a table and
its row by the sort order, in a number of steps that grows with the logarithm
of the folder's size.  (No table of rows is kept, as every insertion would
have to renumber it.)  Selecting thousands of items, or sorting them, does not
turn quadratic.
Cards: Q-A-0188, Q-A-0239.  Test: unit `rewrite/Tests/Core/t_FolderModel.m`,
`rewrite/Tests/Core/t_FolderModelIncremental.m`.

**S-CORE-150** A selection costs what is selected and what changes, not what
is shown.  The selection keeps the identities that are selected and asks the
presentation that owns the order for the place of an identity and the identity
at a place (`GWSelectionOrder`); it keeps no copy of the order and no table of
places.  Setting ten thousand shown items makes no identity and no path of
any of them.  When items leave a folder, only those are looked up in the
selection; the items that stay are not visited.  The selected items in display
order are worked out once per selection and kept until the selection or the
items change; asking how many are selected never gathers them.
Cards: none (performance).  Test: unit `rewrite/Tests/Core/t_Selection.m`,
`rewrite/Tests/Workspace/t_SelectionCost.m`.

**S-CORE-151** Looking for a name in a folder does not walk the folder.  The
item a typed name selects (S-CORE-072, S-CORE-073) is found by halving the
items in name order, with the names as the listing folded them; the order is
the folder's own when the folder is listed by name and is otherwise made once
and kept until the items change.  A key sorts nothing and reloads nothing.
Because name order reads a run of digits as a number, names that write the
typed number with other leading zeros ("a007" for "a7") lie apart from those
that go on after it ("a70"); each of these stretches is found by halving too.
The result is the item the plain walk of S-CORE-072 names, for every typed
text.  The place of an item in a sorted array and the place a new item takes
are found the same way.  Items that are no folder's listing may show another
name than they keep (a disk on the Desktop): where that puts the names shown
in another order than the names kept, Tab and typing go by the names shown
(S-CORE-068, S-CORE-072), walked as before, since there are few of them.
Cards: none (performance).  Test: unit `rewrite/Tests/Core/t_SortedSearch.m`
(4,800 typed texts against the walk; no more than a fixed number of items
looked at among 20,000), `rewrite/Tests/Workspace/t_SelectionCost.m`.

**S-CORE-140** A change costs what changed, not what the folder holds.
- Where the system names the entry that changed (Linux, through the events
  interface with its file events flag), the report carries the names, and the
  model looks at those entries alone: one `lstat` each on a worker thread, no
  listing.  The item is put in its place by a binary search of the sorted
  order.  One file changed in a folder of ten thousand costs a few dozen
  comparisons.  The whole folder is read instead when a report names nothing,
  names more than 1024 entries, names `.hidden`, when an entry cannot be told
  from one the model has under another name (a rename of which only one side
  was reported), or when the folder is on another device than the entry.
- Where the system only says that the folder changed, the folder is read and
  compared on a worker thread by name and identity; the main thread only
  applies the difference.  A comparison that the model overtook (its sort
  order, hidden policy or items changed meanwhile) is made again.
- An item that did not change stays the same object, so what it has read and
  what views keep for it stay valid.  The sort order of the unchanged items is
  not computed again; few changes are merged into it, many are sorted once.
- A batch also tells the rows: the items before it (`previousItems`), the
  rows that left them (`removedIndexes`) and the rows of the new items in the
  new order (`insertedIndexes`), with `insertedItems` and `removedItems` in
  the order of those rows.  A view applies a batch to its rows without looking
  at the rest.  A batch that changes only how items look (cut, busy) has no
  previous items.
- A listing no longer reads the decoration of every item; views ask for what
  they show (S-CORE-027).  The first listing of a folder reads no attributes
  either: the views ask them of the rows near their viewport.  They are read
  with the listing, on its worker thread, only where every item is known to
  be asked: the items that came or changed in a folder already shown, a
  folder that some view orders by a date, the size or the owner (its stored
  view state says so when it is opened, and a sort by such a key notes the
  folder for the listings that follow), and a volume that may stall, which
  the main thread must never ask.
Cards: none (performance findings PERF-04, PERF-16).  Test: unit
`rewrite/Tests/Core/t_FolderModelIncremental.m`,
`rewrite/Tests/Core/t_EventsSource.m`, `rewrite/Tests/Core/t_FirstScreen.m`.

**S-CORE-141** A big folder shows its first screen before it is listed whole.
- The model of a folder a window shows (`modelShownForPath:`) waits 50 ms
  for the listing, as every model does.  A listing of 4096 entries or more
  that is not done by then hands over its first 1024 items or so, in the
  order by name, and the window goes on with them; the rest follows as one
  batch that only inserts.  The model is `partial` in between and still
  `listing`.  A folder listed within the wait comes in one batch, as before.
- The first items are exact: they are the start of the order the whole
  folder sorts into, so no row moves and no hidden item shows when the rest
  arrives.  They are found without testing or sorting the folder: an item is
  shown under its name or under its name without the extension, which never
  sorts after the name itself, so the items whose shorter form sorts no
  later than the 1024th smallest whole name are the only ones that can be
  among the first; those alone are tested for being hidden and sorted, and
  the ones up to that bound are kept.
- Only the order by name, A to Z, has a first screen.  A folder kept in
  another order, and an icon view whose stores hold free positions, show
  nothing until the folder is whole: their first screen depends on every
  item.  The status bar shows that the folder is still being read.
- The items array of a model says which order it is in and whether it is
  only a start (`+items:areOrderedByKey:ascending:`, `+itemsArePartial:`).
  A view that wants that order takes the array as its rows, with no item
  compared; a view that wants another order holds its rows back while the
  array is a start.
- The hidden test of a folder of 8192 entries or more runs on two threads,
  and it asks an item for its path only when a hidden path bears its name.
  Once a folder's file system said that it keeps no extended attributes,
  the other entries of the folder are not asked for theirs.
Cards: none (performance; first screen).  Test: unit
`rewrite/Tests/Core/t_FirstScreen.m`, `rewrite/Tests/Workspace/t_ListVirtual.m`.

**S-CORE-049** Option-click expansion of a list tree expands at most 1000 rows,
so a huge tree cannot freeze the list (detail in S-VIEW-124).
Cards: Q-A-0253.  Test: Viewers/t_ListView.m, unit
`rewrite/Tests/Core/t_ListSupport.m`.

**S-CORE-050** Showing, sorting or selecting in a large folder does not draw the
name of an item twice or compute a display name more than once per sort.
Cards: Q-A-0272, Q-A-0222.  Test: unit `rewrite/Tests/Core/t_CoreRules.m`.

**S-CORE-130** A listed entry that nobody looked at costs its name and a few
words: no path string, no identity object, no attributes, and no system call of
its own where the file system names the type of an entry.  Everything else is
read at first use, once, in three tiers: the flags (label, invisible, name
locked, extension hidden, alias, custom icon, bundle: one read of the
information attribute into the stack, and the "._" sidecar only where the
listing saw one beside the entry), the attributes (one lstat) and the full
decoration (both, the launcher's name and picture, the executable and classic
roles and the kind).  The hidden test reads the flags tier at most, and nothing
when dot files are shown or the name decides.  A file whose name explains
nothing is examined for a classic role only when an information record exists for
it (attribute, sidecar or the folder's helper folder).  `decorationLoaded` is
true only after the full tier; views draw the plain picture until then.  Every
tier may be loaded on any thread while another thread reads the item, and is
read once.  An item never reads again: the model replaces an item that went
stale, and stale is judged by what the old item had read (flags against flags,
attributes against attributes, a sidecar or helper folder that came or went).
Cards: Q-A-0187, Q-A-0236.  Test: unit `rewrite/Tests/Core/t_LazyItems.m`
(counts the reads).

**S-CORE-131** The kind of a name with a known extension is told from a table
looked up once per period in the name's tail, without reading the file and
without making a string; the kind is kept per item.  A sort reads one number
per item for its key (the kind's rank among all kinds in name order, the time,
the size, the rank of the owner's or the label's name) and the folded name
once, then compares without touching an object; names in ASCII are folded and
compared in place.  The fast sort gives exactly the order the pairwise rule
(S-CORE-014 to S-CORE-020) gives, equal items keeping their order.
Cards: Q-A-0220, Q-A-0272.  Test: unit `rewrite/Tests/Core/t_LazyItems.m`,
`rewrite/Tests/Core/t_Sort.m`.

**S-CORE-132** An order by kind opens no file.  A listed file whose name gives
no kind and that nothing read yet is ordered by what the listing knows of it:
a library, an object file or a core dump where its name says so by convention
("libz.so.1.2", "a.o", "core"), else "Executable" or "Document" by its
permissions (one lstat).  The kind an item is ordered by never changes, so an
order made with it stays searchable.  The kind shown is what the file says
(S-SHELL-116) as soon as the item was read with its decoration; a row drawn
before that shows what the listing knows and reads nothing
(`listedKindDescription`).  An item whose file says another kind than its order
went by is replaced in its folder's model by an item for the same entry that
carries all that was read, as a changed item, so every view places it where
its kind belongs; a later listing keeps the replacement.  An item made for one
path alone is read at once, as before.  Decision: the folder is in the order
of its kinds for everything that was shown; an entry never shown that the
listing took for another kind than its header says moves when it is first
read.  Test: unit `rewrite/Tests/Core/t_KindOrder.m`,
`rewrite/Tests/Core/t_LazyItems.m`.

- **S-CORE-133** A folder that is only listed holds no identities.  An
  item's identity object (device and file number) is made when it is asked
  for, and the model's table of its items by identity is made when an item
  is first looked up by identity: when something is selected, or when a
  report names an entry the folder did not show.  From then on the table is
  kept up with every change like the table by name.  A model that takes
  the tables of a whole new listing drops the identity table again, since
  the items are new objects.  Before, every listing made an identity
  object and a table entry for each of its items, about 85 bytes per item
  that a window which is only looked at never used.  What an unseen item
  costs is then its object (75 bytes), its name (about 45 bytes for a
  short name) and its entries in the two tables by name (about 40 bytes
  each).  Cards: none (performance).  Test: unit
  `rewrite/Tests/Core/t_IdentityTable.m` (no identity and no table after a
  listing or a change of order; the table holds every item once asked;
  items that come and go are found or not as the folder has them).

- **S-CORE-134** What arrives is shown while the mouse is held.  While the
  knob of a scroller is dragged, a menu is open or a drag is under way,
  the toolkit turns the run loop in its tracking mode, and under a panel
  in the modal mode; a performer or timer left to the default mode waits
  until the button is let go.  Everything that brings what was read to
  the screen runs in all three modes, through one helper
  (`GWUserModes`, `GWPerformInUserModes`, `GWTimerInUserModes` of
  `rewrite/Core/GWAskWithin.h`): the decoration queue's start of a read
  (its results already came in every mode), the model's gathering of
  reported changes and the change source's timer, the thumbnails'
  refresh, the notice of changed badges, a list's deferred layout and
  Item Flow's reload.  So rows, icons and columns scrolled to with the
  knob fill in while it is still held, as they do for the wheel.  What
  waits for the end of a gesture on purpose stays in the default mode: a
  drop's question, a rename after a click, the sort of a list while a
  button is down.  Cards: none (user report).  Test: unit
  `rewrite/Tests/Workspace/t_ListVirtual.m` and
  `rewrite/Tests/Workspace/t_IconLayoutVirtual.m` (after a scroll the loop
  turns in the tracking mode alone: the rows and icons asked for are read
  and the rows painted again).

### 1.8 Source cards and design notes (FolderModel)

Cards covered: Q-A-0139, 0140, 0153, 0154, 0162, 0165, 0168, 0178, 0181, 0186,
0187, 0188, 0200, 0201, 0202, 0222, 0226, 0228, 0229, 0233, 0234, 0235, 0236,
0239, 0246, 0249, 0251 (dup), 0252, 0253, 0257, 0260, 0266, 0271, 0272, 0273,
0275, 0283, 0286, 0288, 0289, 0290, 0309, 0310, 0311, 0312, 0314, 0316, 0317;
Q-B-0017, 0018, 0098, 0189, 0211, 0219 (dup); Q-C-0062, 0093, 0146, 0237.

Decided design-away and the root cause the new design removes:

| Card | Root cause of the old workaround | How the new design avoids it |
|---|---|---|
| Q-A-0153 | Each presentation re-derived "nearest surviving folder" itself and could leave an empty view. | The model announces "folder gone" once; windows close or move on that one signal (S-CORE-044). |
| Q-A-0154 | The cut set was a process-wide structure that every icon consulted from drawing code, with a thread rule to keep it safe. | Cut is a model decoration changed through the model on the main thread; presentations only read the decoration (S-CORE-031). |
| Q-A-0187 | Inodes were fetched by an extra call per entry. | The snapshot takes device and inode from the single directory pass (S-CORE-003). |
| Q-A-0188 | Positions were found by scanning. | Identity-keyed index in the model (S-CORE-048). |
| Q-A-0200 / 0201 | Views applied a rename in their own order, and the old path could no longer be examined. | One diff carries old and new identity, reaches all observers first, then selection moves (S-CORE-035, 041). |
| Q-A-0229 | The icon drew first and read the label later, with a flag meaning "not read yet". | Decoration is part of the model with priorities; a presentation asks for it through the queue (S-CORE-027). |
| Q-A-0236 | The browser built rows with a call per entry. | Snapshot rows without per-entry calls (S-CORE-003, 004). |
| Q-A-0266 | The framework worked with an optional provider for Finder facts, so each fact had an "absent" answer. | The metadata layer is a core dependency (S-CORE-025). |
| Q-A-0289 | A delegate computed the badge count and was told per icon. | Badges are decoration that observers publish through the model. |
| Q-B-0017 / 0018 | Icon, list and column views each refreshed after icon loads on their own and differently. | One model notification feeds all presentations (S-CORE-035). |
| Q-B-0211 | The desktop refreshed on its own schedule and only when visible. | The model publishes batches; a hidden presentation ignores them and redraws on becoming visible. |
| Q-C-0062 | Each view tagged asynchronous listings with its own generation. | The model owns asynchronous loads and drops stale results (S-CORE-047). |
| Q-C-0093 | Item counts came from selection events. | Counts come from the model's batches. |
| Q-C-0237 | Panels and views re-read all defaults on every defaults change. | Typed settings with specific change notices (section 3). |

---

## 2. Selection and item collection

Purpose: one selection model and one collection controller, written once, serve
the icon view, list view, column view and desktop.  They own selection rules,
type-ahead, keyboard navigation, the rename session, drag source and drop target
negotiation, spring-loading, cut dimming and Escape.  Presentations supply
geometry only: item rectangles, hit testing and scrolling.

### 2.1 Selection model

**S-CORE-051** The selection is a set of items from the model, ordered as the
model orders them.  It also has an anchor (where a Shift range starts) and a
cursor (where the next arrow key starts).  Items are known by identity, so two
items with equal names stay two items.
Cards: Q-A-0188, Q-A-0185 (design-away).  Test: Smoke/t_WTPSmoke.m (basic
select).

**S-CORE-052** A selection change is reported to listeners once per gesture, not
once per item passed over (a band or a Shift range reports once at the end).  A
selection change ends any rename in progress, and a pending rename of the old
selection is cancelled.
Cards: Q-A-0184.  Test: unit `rewrite/Tests/Core/t_Selection.m`.

**S-CORE-053** The selection's order is the order of the rows on screen: a list
sorted by a column of its own, or showing the rows of expanded folders, hands
its rows, so a Shift range covers the rows between the clicked ones and never
items that lie between them only in the folder's order.  When the items are
handed again in the same order (views do this before every event), the
selection and the Shift range stay as they are.  When the order changes (a file
added or removed, another sort, a folder expanded or folded), the selected
items, the anchor, the cursor and the items of the last Shift range are carried
over by identity, never by row index: the next Shift-click still ranges from
the item the user anchored on and replaces the items the last range added.  An
anchor whose item is gone takes its range with it; the next range then starts
at the cursor, else at the first selected item.  A selection set from outside
the model (for example by the Look Inside panel, a Select command or a band)
forgets the Shift range.  The old application forgets the anchor when a file
is added and ranges from the first selected row, which adds rows.
Cards: Q-A-0189, Q-A-0190.  Test: unit `rewrite/Tests/Core/t_Selection.m`,
`rewrite/Tests/Workspace/t_ItemCollection.m`; contract `Viewers/t_ListSelection.m`.

**S-CORE-054** The window with the focus draws its selection in the theme's
colour of a selected row (black where a theme has none) with light text; an
icon view draws one rounded pill behind each line of the name.  An inactive
window keeps its selection in light grey with the normal text colour.  The
plate behind a selected icon has rounded corners.
Cards: Q-A-0290.  Test: unit `rewrite/Tests/Workspace/t_InactiveSelection.m`
(list, column and icon view); contract `Shell/t_DesktopLook.m` (pixels after
real clicks on the Desktop and in a folder window) and
`Viewers/t_SelectionPointer.m` (the plate).

**S-CORE-055** Select All selects every item the model shows; there are no
reserved names beyond those of S-CORE-006, which are never shown.
Cards: none.  Test: unit `rewrite/Tests/Core/t_Selection.m`.

### 2.2 Mouse selection

**S-CORE-056** A plain click selects only the clicked item and makes it anchor and
cursor; in a list or column view that holds for a click on the one selected item
too, wherever a Command-click had left the anchor.  A press on empty space deselects everything, unless Shift or Command is
held, in which case the selection is left alone.  A click into a folder window
that is not key selects at once, and a drag starting there starts, in icon, list
and column view (the old column view only activates; the classic convention
selects).
Cards: Q-A-0194.  Test: unit `rewrite/Tests/Workspace/t_ItemCollection.m`; contract `Viewers/t_SelectionPointer.m`, `Viewers/t_ListSelection.m`.

**S-CORE-057** Command-click toggles the clicked item.  Even a click that
deselects it moves the anchor there, so the next Shift range starts from it.
Cards: Q-A-0191.  Test: unit `rewrite/Tests/Workspace/t_ItemCollection.m`.

**S-CORE-058** Shift-click in a list or column view extends the range from the
anchor to the clicked item; a second Shift-click replaces the range added by the
first and leaves every other selected item alone.  Shift-click in an icon view
toggles the clicked item.
Cards: Q-A-0191, Q-A-0189.  Test: unit `rewrite/Tests/Core/t_Selection.m`, `Workspace/t_ItemCollection.m`; contract `Viewers/t_SelectionPointer.m`.

**S-CORE-059** Control does not change the selection: a Control-click (or
right-click) on an item acts through the menu only.  Option-click is a plain click.
Cards: Q-A-0191, Q-A-0195.  Test: unit `rewrite/Tests/Workspace/t_ItemCollection.m`.

**S-CORE-060** A press on an item that is already part of a multiple selection
keeps the whole selection so it can be dragged.  In a list or column view, if the
button comes up without a drag, the selection then shrinks to that item; in an
icon view it does not.
Cards: Q-A-0191.  Test: unit `rewrite/Tests/Workspace/t_ItemCollection.m`.

**S-CORE-061** A click-drag on empty space draws a band.  Without modifiers the
band replaces the selection; with Shift or Command held in an icon view it toggles
the items it covers relative to the selection at the start; in a list it adds.
The band follows the newest pointer position only (the display server delivers
motion faster than it can be drawn) but always applies the final position, even
if the button came up first.  After the band, the next arrow key starts from the
last selected item.  While the pointer rests outside the view, the view keeps
scrolling and the band grows with it.  The band is a thin grey outline over a
faint grey wash.
Cards: Q-A-0194.  Test: unit `rewrite/Tests/Workspace/t_ItemCollection.m`, `t_BandLook.m`; contract `Viewers/t_SelectionPointer.m`.

**S-CORE-062** A right-click or Control-click on an unselected item makes it the
selection and opens a menu about it; on a selected item it keeps the selection and
the menu covers the whole selection.  A right-click on empty space opens the folder
menu.  A one-button mouse uses Control-click.  A right-click on a row of an
unselected row in a list selects that row before the menu is built.
Cards: Q-A-0195, Q-C-0109.  Test: unit `rewrite/Tests/Workspace/t_ItemCollection.m`.

**S-CORE-063** A second press following a click within the double-click interval
is the second click of a double click: it may start a drag as usual, and the item
opens when the button comes up where it went down.  A single click on a name
starts a rename (S-CORE-075) only after the interval has passed without another
press.
Cards: Q-A-0197.  Test: unit `rewrite/Tests/Workspace/t_RenameSession.m` (red: the click's pending rename is not cancelled by the second press).

**S-CORE-064** Hit testing for a rename click uses the pointer position in the
item's own coordinates.  A click on the name label of any item, wherever it sits
in the window, starts a rename of that item only.
Cards: Q-A-0196.  Test: Desktop contract not yet written.

### 2.3 Keyboard navigation

**S-CORE-065** An arrow key moves to the nearest item in that direction.  Items in
line with the current one (overlapping in the other axis) count first; icons
placed by hand that are not lined up still count if they lie within 45 degrees of
the arrow, after every lined-up one, and the more off course the farther.  Moving
never wraps from the end of a row to the next row.
Cards: Q-A-0193.  Test: unit `rewrite/Tests/Core/t_CollectionRules.m`.

**S-CORE-066** With nothing selected the first arrow key selects the top-left item
in an icon view, whichever arrow it is; in a list or column the Down arrow selects
the first row and the Up arrow the last.  At the edge a plain arrow key collapses a
multiple selection onto the cursor item and otherwise does nothing.  A column view
with nothing selected starts the same way, but Right also selects the first item and
Left does nothing.  In a list or column view Option with Up selects the first row
and Option with Down the last (Shift too); in an icon view Option changes nothing.
Measured on the old application.
Cards: Q-A-0191, Q-A-0193.  Test: unit `rewrite/Tests/Workspace/t_ItemCollection.m`, `t_ListColumnLayout.m`; contract `Keys/t_KeyRules.m`.

**S-CORE-067** Shift plus an arrow extends the selection.  In an icon view it adds
the item moved to (onto an item already selected only the cursor moves there); in a list it moves the end of a range anchored at the anchor
item, so moving back gives rows up again.  In a list Left and Right open and close
folders whatever the modifiers: Right on a closed folder opens it and keeps the
selection on it, Left on an open one closes it.  A plain Right on an open folder
selects its first row and a plain Left on a row selects its folder; with Shift or
Option the selection stays.  Left and Right on a file do nothing.
Cards: Q-A-0191.  Test: unit `rewrite/Tests/Workspace/t_ItemCollection.m`, `t_ListColumnLayout.m`; contract `Keys/t_KeyRules.m`, `Viewers/t_SelectionPointer.m`.

**S-CORE-068** Tab selects the next item and Shift-Tab the previous one in name
order (the order views sort by name in), stopping at the ends.  Tab never leaves the
item view for a sidebar or toolbar.  Command or Control with Tab stay with the
window.
Cards: Q-A-0191.  Test: unit `rewrite/Tests/Workspace/t_ItemCollection.m`.

**S-CORE-069** Page Up, Page Down, Home and End scroll the view and do not change
the selection.  They also end a name edit in progress first.
Cards: Q-A-0225.  Test: Misc/t_Navigation.m (selection stays, view scrolls).

**S-CORE-070** Return (and Enter) on exactly one selected item with no modifiers
starts renaming it (Shift-Return does nothing).  Command-Down opens
the selection like a double click, so a folder opens in place in a browsing window.
Command-O (File > Open), Command-Shift-Down, Option-Return and Control-Return
put each selected folder in a window of its own, in front, and leave the window
they were typed in as it was; files open the same way in all of them.
Cards: Q-A-0198.  Test: unit `rewrite/Tests/Workspace/t_ItemCollection.m`; contract
`Keys/t_ReturnOpens.m`.

**S-CORE-071** Select All is Command-A and works from the keyboard even when the
item view has not been clicked.
Cards: Q-C-0131.  Test: Viewers/t_Keyboard.m (Command-A selects all).

### 2.4 Type-ahead

**S-CORE-072** Typing printable characters selects the first item, in name order,
whose name starts (ignoring case) with everything typed within the type-select
timeout.  The timeout is 1.0 second between keystrokes; after it the typed prefix
starts again.
Cards: Q-A-0192, Q-A-0191.  Test: Viewers/t_Keyboard.m (single letter selects the
matching item and only it).

**S-CORE-073** When no name starts with the typed prefix, the item that would
follow the typed text in name order is selected, or the last item if none follows.
A space typed as the first character of a run is not text (it is left to Look
Inside); a space inside a run (within the timeout) is text, so "n" then Space selects
"n n.txt".
Cards: Q-A-0192.  Test: unit `rewrite/Tests/Core/t_CollectionRules.m`.

**S-CORE-074** Typing reaches the item view of a folder window whichever part has
focus (a window just opened, or after a click in the sidebar), except combinations
with Command or Control, which stay with the window and its menu.  The same holds
in list view, and in Item Flow view the keys go to the list under its carousel
(S-VIEW-344).
Cards: Q-C-0131, Q-C-0091, Q-C-0108.  Test: Viewers/t_Keyboard.m.

### 2.5 Rename session

**S-CORE-075** Renaming starts when: a single click lands on the name of the only
selected item (no modifier except Option) and the double-click interval passes
with no second press; or Return or Enter is pressed with one item selected.  A
second click inside the interval opens the item instead and cancels the rename.
A key typed meanwhile also cancels it.  The interval is the toolkit's
double-click interval; a toolkit that reports none (GNUstep answers 0) counts
as 0.5 seconds.  The click that brings a window forward starts no rename.
Cards: Q-A-0198, Q-A-0197.  Test: Items/t_Rename.m; contract `Viewers/t_SelectionPointer.m`.

**S-CORE-076** While editing, the name is in a text field placed over the item's
name, sized for the theme's bezel and font.  In the icon view and on the desktop
the field is one line at the view's text size with the whole name on white,
centred over the name's first line (beside the icon: from its start) and as wide
as the whole name, over the neighbours' names, and the name itself is not drawn
while the field is up, so no second line or end of its pill shows around it, as
in the old application (`-renameRectForItem:`).  Only one rename session exists
application-wide.  A session belongs to its view: it is cancelled without any
question when the view goes away.
Cards: Q-A-0198, Q-A-0202.  Test: unit `rewrite/Tests/Workspace/t_RenameSession.m` (one session, the field; the view going away is not covered), `t_IconLabels.m` (the field's place and the pixels around it); contract `Viewers/t_IconLabels.m`, `Scale/t_ScaledIconLabels.m` (from a screenshot).

**S-CORE-077** The initial text selection is the base name without extension, unless
the item is a plain folder or the text differs from the real name (extension
hidden), in which case all of it.
Cards: Q-A-0198, Q-A-0203.  Test: unit `rewrite/Tests/Workspace/t_RenameStart.m`.

**S-CORE-078** Return, Enter and Tab commit the new name and leave the item selected
(Tab does not move on; the next Tab steps on from that item).  Escape cancels and keeps the old name.  Clicking elsewhere
or moving the focus commits.  Switching to another window or application keeps the
text typed.  However a rename ends, and whatever has the keyboard then, the window's
field editor is given back before the name field goes: it names the field it edits
for without keeping it, and the next rename asks it.  A rename that the selection
ends while its field is still taking the keyboard leaves the keyboard with the items.
The field lives until the event that ended its editing is over.
Cards: Q-A-0198.  Test: unit `rewrite/Tests/Workspace/t_RenameSession.m` (Escape, end of editing, click elsewhere), `rewrite/Tests/Workspace/t_RenameFieldEditor.m` (in a window: the field editor after the name field went, a rename ended while it starts, Return).

**S-CORE-079** An item can be renamed only if it is not name-locked and the user may
rename it.  A disk is renamed through its label, with no extension logic.  An item
inside the Trash cannot be renamed and the user is told so.  Without permission the
user is told the item cannot be renamed.
Cards: Q-A-0271, Q-A-0199.  Test: unit `rewrite/Tests/Core/t_Trash.m` (the Trash's refusal, and the queue's for any client), `rewrite/Tests/Workspace/t_RenameSession.m` (the name field never opens in the Trash), `rewrite/Tests/Workspace/t_OperationAlerts.m` (GWOperations refuses the queued rename with the same text); name-locked in `t_ItemCollection.m`, disk and permission in `t_InspectorModel.m`.

**S-CORE-114** After Duplicate, a Paste that copies and an Undo or Redo, the items the
operation made or brought back are the selection in the windows showing their folder
(the Desktop too); the old selection is dropped.  Moving to the Trash leaves nothing
selected.  Measured on the old application.
Test: contract `Keys/t_KeyRules.m` (Duplicate).

**S-CORE-080** A new name is refused with a message when it is empty, is "." or
"..", is longer than 255 bytes in UTF-8, or contains a slash, a colon or a control
character.  A name that is the same as another item in the folder is refused with
a message naming it; the same name as the old one is not a change.  The message
is an alert with only an OK button.  A taken name: the title "The name "y.txt" is
already taken. Please choose a different name.", no text.  A name that cannot be
used: the title "The name "a/b.txt" can't be used." with the text "Try using a name
with fewer characters or no punctuation marks.".  After OK the name editor is gone
and the item keeps its old name, selected.  An empty name raises no alert in the
old application, which leaves the name as it was; here the empty name still gets
its message, since the rule above says so.
Cards: Q-A-0199.  Test: unit `rewrite/Tests/Core/t_CollectionRules.m` (`GWNameIsUsable`), `rewrite/Tests/Workspace/t_OperationWords.m` (the wording); contract `Items/t_FileAlerts.m`.

**S-CORE-081** A new name that starts with a dot when the old one did not asks for
confirmation, saying the item will be hidden.  Changing or removing the extension
asks "keep the old extension or use the new one"; keeping is the default button and
re-applies the old extension.  Giving a plain folder an extension asks first, since
the folder may then appear as a single file.  The questions come in that order,
after the editor is gone, each as an alert titled "Rename": the dot question with
"Cancel" (default) and "Use Name"; the extension question with "Keep .old"
(default) and "Use .new", or "Remove" when the new name has no extension; the
folder question with "Cancel" (default) and "Add".  Cancel leaves the old name.
A name starting with a dot begins no extension, nor does a dot at the end.
Cards: Q-A-0199.  Test: Items/t_Rename.m.

**S-CORE-082** The displayed name of an item follows the extension display setting.
The text edited is what is displayed, and the name written back keeps a hidden
extension.  The dot in front of an extension belongs to the extension, so a
displayed name without its extension never ends in a dot.
Cards: Q-A-0203.  Test: unit `rewrite/Tests/Workspace/t_RenameSession.m` and `rewrite/Tests/Core/t_ItemOrderQuirks.m` (Q-A-0203).

**S-CORE-083** A rename is carried out as a file operation (so it can be undone
and redone) and goes through after every observer has taken the change in.  The
renamed item stays selected, also through undo and redo.  The session ends before
the editor is removed, so ending the edit is not reported as a second change.
Renaming goes on while an unrelated panel is open beside the window.
Cards: Q-A-0199, Q-A-0200, Q-A-0201.  Test: unit `rewrite/Tests/Core/t_CoreSpecPins.m` (rename as an undoable operation, identity kept through undo and redo) and `rewrite/Tests/Workspace/t_RenameStart.m` (one request, session ends before the editor goes); the wait for every observer needs a live model.

### 2.6 Drag source

**S-CORE-084** Dragging from an item that is part of the selection drags the whole
selection; dragging an unselected item drags that item (and makes it the
selection).  The drag offers a list of file paths, and permits move, copy, link and
generic (what the toolkit leaves of the offer while Command is held).  Dropped on
a terminal it arrives as the quoted path and nothing is moved.  Items are dragged
out of the icon, list and column views alike (in a column view from the column of
the selection), as in the old application.
Cards: Q-A-0144.  Test: unit `rewrite/Tests/Workspace/t_DragSource.m` (what the drag carries) and `rewrite/Tests/Workspace/t_DragMask.m` (the offer); Misc/t_TerminalDrop.m, Misc/t_ColumnDrag.m (out of a column view).

**S-CORE-085** The drag picture shows the dragged icons; out of the icon view each
with its name under it, opaque, as the view shows it selected (the name in its
selection pill), out of the list and the column view the small icons alone, as
measured on the old application.  It keeps a clear margin so
that a compositor does not draw a shadow around the whole square.  It is hidden
before a drop begins running, so that it never floats over a confirmation panel
that the drop may raise; a press that becomes a drag keeps its window in front.
The picture holds at most 32 icons, drawn at three quarters opacity where they
sit in the view, inside a clear margin of 4 points.  A drop answers the drag at
once and starts its file operation after the drag has ended.  The picture is held
where the items were grabbed, although the drag starts a few points later.
Cards: Q-A-0158, Q-A-0161.  Test: unit `rewrite/Tests/Workspace/t_DragPicture.m`; Misc/t_DragGestures.m (the picture under a real pointer), Misc/t_ColumnDrag.m (the names, per view).

**S-CORE-086** The pointer shows the operation: a plus badge for copy, a bent arrow
for link, no badge for move (the plain arrow), nothing for a refused drop.  The badge follows the
current answer (S-CORE-088), not the keys alone.  On GNUstep the toolkit draws
these badges (its drag copy and drag link cursors) from the operation the
target answers, so the view only has to answer correctly.
Cards: Q-A-0144, Q-A-0155.  Test: unit `rewrite/Tests/Workspace/t_ItemCollection.m` (S-CORE-088 set: the answer the view gives, which the toolkit badges); Misc/t_DragGestures.m (a move keeps the arrow).

**S-CORE-087** Moving icons to another place inside the same free-position view
repositions them and starts no file operation, and records the new positions in the
folder's store.  The icons stay inside the view: a move that would take them past
an edge stops there, by one offset for the whole selection, so a group meets the
edge in formation (a group larger than the view keeps to its left or top edge).
It is a move inside the view only while the view shows the folder the icons are
in: once a folder sprang open in the same window, a drop there moves the items
into that folder (S-CORE-096).
Cards: Q-A-0158, Q-A-0165, Q-A-0171.  Test: Items/t_StoreLayout.m (positions);
unit `rewrite/Tests/Workspace/t_GroupMove.m` (the edges),
`rewrite/Tests/Workspace/t_InteractionRules.m` (only in their own folder).

### 2.7 Drop target

**S-CORE-088** What a drop does (the answer for one drag over one destination with
the same keys is worked out once; unit `rewrite/Tests/Workspace/t_DropOperation.m`):

- Nothing dragged, a folder dropped into itself or into its own descendant, or items
  dropped into the folder they already are in: refused.  A drop into a folder that
  already holds a subfolder with the same name as a dragged folder is not refused: it
  raises the merge question of the operations (S-OPS-1xx, Q-A-0108).
- Otherwise, with no key held the items are moved; Option copies; Command makes an
  alias (link); Command with Option makes an alias too (the cursor shows the alias
  arrow).
- When the items cannot leave where they are (the destination is on another volume,
  or the source folder is not writable) the answer for "no key" is copy, and Command
  still links.
- Items dragged out of the Trash are put back (a move to where they came from); with
  no source folder the drop is a plain operation.
- A link dragged to become a location file is always a copy whatever the keys.
- Documents dropped on an application's icon open in that application, as on its
  Dock tile (S-DOCK-042): only documents of kinds it declares (a file without an
  extension is plain text), any document with Command and Option held; a folder or
  an application is no document, so the drop is refused.  The answer is Copy.
- Control held changes nothing.
- The toolkit's drag events carry no keys; it narrows the offer instead (Copy for
  Option, Link for Control, Generic for Command).  The keys are read from that, and
  Command from the keyboard when the offer is Copy.  The view answers an operation
  the offer shares, or the toolkit would refuse the drop, and runs the real one.
Cards: Q-A-0144, Q-A-0145, Q-A-0146, Q-A-0156.  Test: unit `rewrite/Tests/Workspace/t_ItemCollection.m` (the answer for each
key and place), `rewrite/Tests/Workspace/t_DropOperation.m` and `t_DragSource.m` (the narrowed offer); Misc/t_DragGestures.m (keys held during a real drag).

**S-CORE-089** The answer is settled when the drag enters a place and kept until it
leaves; held keys may change the operation while the offer stays.  Each view behind
a drag is told about the entry even when the drag was not forwarded to it.
Cards: Q-A-0145.  Test: unit `rewrite/Tests/Workspace/t_DragSource.m` (every view is told of the drag whatever it answers; the held-keys part needs a live drag).

**S-CORE-090** Dropping onto a folder icon puts the items into that folder;
dropping on the background puts them into the window's folder.  A drop lands where
the pointer was released.  Letting go on a title bar, a window edge or anywhere
that takes no drop does nothing; nothing lands on window chrome.
Cards: Q-A-0160.  Test: Misc/t_Navigation.m (drop lands in a subfolder, not the
parent).

**S-CORE-091** A drop does not create icons itself.  It starts a file operation;
the icons appear when the model reports the new names, at the positions remembered
at drop time (S-CORE-042).  Several items keep their places relative to each
other (the classic convention; the old application puts them on its grid), and the
items dropped into a window's own folder are selected there as they appear.
Cards: Q-A-0178.  Test: unit `rewrite/Tests/Workspace/t_RenameSession.m`; Misc/t_DragGestures.m (selection and formation).

**S-CORE-092** A URL or text dropped from another application onto a folder creates
a location file named after the URL without its scheme and slashes; for an ftp
location the name uses the protocol.  Location files are property lists written in
the Finder's form with a classic fork and Finder Info, so older Finders show them.
A relative URL is refused, and a name never contains a path separator.
Cards: Q-A-0263, Q-A-0264, Q-A-0265.  Test: unit `rewrite/Tests/Core/t_LocationFile.m`.

### 2.8 Spring-loading

**S-CORE-093** Spring-loading is on by default (setting `SpringLoadedFolders`) with a
delay of 0.5 seconds (`SpringLoadedFoldersDelay`, valid range 0.1 to 2.0, values
outside are clamped).  When the pointer rests on a folder during a drag for the
delay, the folder flashes twice (steps of 0.06 s, four steps) and then opens.  A
step is longer than the 30 ms between drag updates so no half of the flash is lost.
Pressing Space during a drag of ours springs the folder under the pointer at once,
without the delay and the flash; the Space is not typed anywhere afterwards.
Cards: Q-A-0306.  Test: unit `rewrite/Tests/Workspace/t_InteractionRules.m`,
`rewrite/Tests/Workspace/t_SpringWindows.m` (Space); contract `Misc/t_SpringNested.m`.

**S-CORE-094** Only a readable, searchable folder that is not a package qualifies,
and not one that is itself dragged or lies inside a dragged item (nothing could be
dropped there).  A symbolic link to a folder opens its target.  The window manager
side (the viewers) may refuse a folder.  The decision is made once per folder
rested on, not on every update.
Cards: Q-A-0306.  Test: unit `rewrite/Tests/Workspace/t_SpringLoader.m`.

**S-CORE-095** Springing from a window closes whatever was sprung beyond it before,
since the drag has left that branch.  A window opened this way closes again, last
opened first, when the pointer has left it for 0.3 seconds, but crossing a border or
the title bar on the way back in does not close it.  A window opens where it was
last, often away from the pointer, so it counts as left only once the pointer has
been over it: the pointer may take its time on the way there.  So a drag works its
way down a chain of folders, each springing in turn, and the whole chain stays
open while the pointer is in its last window; going back where the drag started
closes the chain.
Cards: Q-A-0306.  Test: unit `rewrite/Tests/Workspace/t_SpringWindows.m`; contract
`Misc/t_SpringNested.m` (a file dragged from the desktop through two nested folders
and dropped into the innermost one).

**S-CORE-096** When the drop happens, the window it lands in stays open (including
every level of a browsing window that moved down), and every window opened for the
drag elsewhere closes.  If the drag ends without a drop (refused, dropped on another
application, cancelled) all windows opened for it close, and a browsing window
that a folder sprang open in shows its folder again.  A drop ends the rest
time too: the folder dropped on does not spring open afterwards.  Escape cancels
a drag at once: nothing is dropped anywhere, also not on release.  A folder that
sprang open in the window the drag started from takes a drop on its background
like any other folder: the items move into it and the window stays there.  Decided
against the old application, which moved nothing there (it took the drop for a
move inside the view, S-CORE-087).
Cards: Q-A-0306.  Test: unit `rewrite/Tests/Workspace/t_SpringWindows.m`; contract
`Shell/t_DesktopLook.m` (a drop on a desktop folder opens no window),
`Misc/t_DragGestures.m` (Escape), `Misc/t_SpringNested.m` (a file dragged onto a
folder in its own window, dropped on the background once it sprang open).

**S-CORE-112** One rule decides a package: a folder whose name ends in a package
extension, or that carries the has-bundle Finder flag whatever its name.  The
extensions are those the old application shows as one item in its columns (an empty
folder of each name measured): app, bundle, plugin, service, prefpane, gorm, nib,
rtfd, wdgt, xcodeproj, xcworkspace, playground, saver, kext, mdimporter, qlgenerator,
component, appex, xpc, dsym, pages, key, numbers and photoslibrary, in any case.  A
framework, a Workspace extension (gwext), pkg, mpkg, docset, colorPicker,
sparsebundle, lproj, palette, inspector, tool and localized are folders to look
into.  The old application takes a folder named .app (or .debug) for a package only
once it holds Resources/Info-gnustep.plist; here a .app is one by its name, and a
.debug is a folder.  `GWPathIsPackage` and `GWItem.isPackage`
are the only places; the displayed name still hides only ".app" (S-CORE-015).  Only files
and folders (also through links) are opened for their contents: `GWPathOpensContents`
refuses FIFOs, sockets and devices, and Open does nothing for them.
Cards: Q-A-0270, Q-A-0224.  Test: unit `rewrite/Tests/Core/t_PackageRule.m`; contract
`Viewers/t_ColumnPackages.m`.

**S-CORE-113** The `.DS_Store` record store keeps its records in the order the file needs
(names without regard to case, then the exact name, then the four-letter code), and that
order is also its index: a record is found, replaced or inserted by binary search, never by
scanning the list or sorting it again, so writing the icon positions of a folder of
thousands of items takes a fraction of a second.  Setting a record that exists replaces it
in place; a record that does not exist is inserted at its place.
Cards: Q-A-0027.  Test: unit `rewrite/Tests/Core/t_DSStoreScale.m` (20000 sets of 10000 records in a few seconds, was about a minute with a scan and a sort per set; order and replacement kept).

**S-CORE-097** Drag updates repeat every 30 ms while a drag is over one of our
windows.  For a drag from another program, if none arrives for 0.6 seconds the
drag is taken to have ended and spring-opened windows close.  The toolkit also
goes quiet while the pointer rests, so silence counts as an end only once the
pointer has moved since the last update.  A drag of our own items is told when it
ends, so silence never ends it: the pointer crossing a title bar, the Dock or
anything else that takes no drop does not close the windows sprung for it.  Opening a folder this way uses the window's own way of opening
(a browsing window moves down, a spatial window opens a window); the windows
that appear are the ones opened for the drag.  While a large folder is opening, the time is counted
from the end of the opening, so a slow open does not look like a finished drag.
Cards: Q-A-0306 (isolate-external, platform fact), Q-A-0307.  Test: unit `rewrite/Tests/Workspace/t_SpringWindows.m` (silence only after the pointer moved, 0.6 s; the 30 ms repeat is the toolkit's).

**S-CORE-117** A drag from another program springs folders open and drops in the
windows it opened, every time, however many such drags came before.  The toolkit
lets go of its drag pasteboard whenever such a drag leaves one of our windows and
may then hand the released object to the next window entered: that window refused
the drag (no folder sprang, nothing was dropped) or the application crashed.  The
application therefore holds the drag pasteboard for its whole life, taken before
any window shows.  The old application crashes the same way.
Cards: Q-A-0306.  Test: unit `rewrite/Tests/Workspace/t_DragSource.m` (the hold);
contract `Misc/t_SpringNested.m` (two drags from another program onto a desktop
folder, each dropped in the window that sprang open).

### 2.9 Cut dimming and Escape

**S-CORE-116** The folder a drag would drop into is highlighted like a selected item
while the pointer is over it.
Cards: none.  Test: Misc/t_DragGestures.m.

**S-CORE-098** Edit > Cut puts the selected paths on the pasteboard and dims them in
every window showing them; Edit > Copy puts them on the pasteboard and clears any
dimming.  Items stay where they are until pasted.
Cards: Q-A-0154.  Test: Smoke/t_WTPSmoke.m (dimmed after Cut).

**S-CORE-099** Escape in an item view first ends a pending Cut (items undim, nothing
is deselected); with no pending Cut it deselects everything and forgets the typed
prefix.  A column view keeps its selection on Escape.  While a rename is open,
Escape cancels the rename instead.
Cards: Q-A-0154.  Test: unit `rewrite/Tests/Workspace/t_RenameSession.m`; also Smoke/t_WTPSmoke.m (Escape undims).

**S-CORE-100** Starting a Paste of cut items clears the dimming.  Decided: items
cut from the Trash move to where they are pasted, as any cut item does
(S-OPS-404); Put Back is the command that returns them to where they came
from.
Cards: Q-A-0146.  Test: unit `rewrite/Tests/Core/t_CutPaste.m` (GWCutSet
takePathsForPasteInto:, which the window controllers call to start a paste).

**S-CORE-115** Pasting cut items into the folder they already are in does
nothing: no alert, no operation, and the items stay cut and dimmed.  Measured on
the old application (it raises no alert here, unlike a drag into the same folder,
S-OPS-006).  Pasting them elsewhere is as S-CORE-100.
Test: unit `rewrite/Tests/Core/t_CutPaste.m`; contract `Items/t_FileAlerts.m`.

### 2.10 Source cards and design notes (Selection and collection)

Cards covered: Q-A-0144, 0145, 0146, 0155, 0156, 0158, 0160, 0161, 0165, 0171,
0178, 0184, 0185, 0186, 0188, 0189, 0190, 0191, 0192, 0193, 0194, 0195, 0196,
0197, 0198, 0199, 0200, 0201, 0202, 0203, 0225, 0237, 0239, 0256, 0263, 0264,
0265, 0290, 0306, 0307; Q-C-0091, 0108, 0109, 0131.  Cards 0155, 0157 and 0306
are platform (isolate-external) facts that the presentation layer must tolerate;
they appear above only where they set an observable timing.

| Card | Root cause of the old workaround | How the new design avoids it |
|---|---|---|
| Q-A-0158 | Three views each moved the drag picture window and each tried to hide it at a different time. | One drag source controller owns the picture and hides it before the drop runs (S-CORE-085). |
| Q-A-0184 | Each view reported selection per icon, and rename lived in the view. | One selection model reports per gesture and cancels rename on change (S-CORE-052). |
| Q-A-0185 | Views decided per icon what the model had already decided for all. | Presentations never decide; they apply the model (S-CORE-051). |
| Q-A-0196 | Hit tests in each cell class used window coordinates. | The collection controller converts to item coordinates once (S-CORE-064). |
| Q-A-0200 | Each view applied a rename change at its own time. | One diff reaches all views, then selection moves (S-CORE-083). |
| Q-A-0202 | A timer for a delayed rename could outlive its view. | The rename session is owned by the collection controller and ends with it (S-CORE-076). |
| Q-A-0237 / 0239 / 0256 | Matrix and table kept selection by row number and copied it per call. | Selection by identity; presentations are told only what changed (S-CORE-051, 053). |

---

## 3. Settings

Purpose: one typed settings object over the user defaults, with the same keys as
today so existing configurations keep working.  It reads each key with the default
stated here, writes only when the user changes something, and posts a specific
change notice per group so views do not re-read everything on
`NSUserDefaultsDidChangeNotification`.  Panels are generated from the setting
descriptions, with labels sized to their text and items found by identity, not by
position (cards Q-C-0238 and Q-C-0239, design-away: the old panels indexed their
controls by position and fixed label widths, so reordering a panel or translating
a label broke them; generated panels remove both causes).

### 3.1 Rules

**S-CORE-101** A setting that is absent reads as its default (table below).  The
object never writes a default value back just because it read it, with the one
exception that the application records its own process name under
`GSWorkspaceApplication` at launch.
Cards: Q-C-0237.  Test: unit `rewrite/Tests/Core/t_Settings.m`.

**S-CORE-102** Settings written by other tools while the application runs are
picked up (the defaults domain file is `org.gnustep.Workspace` under the user's
preferences folder).  The application's own writes do not undo another tool's
change: a key is written only when the user changes it through the application,
not at quit.  Keys that tools often set by hand (`dockmagnification` is the known
example) are never rewritten along with unrelated keys.
Cards: Q-B-0208.  Test: Misc/t_Settings.m (an external value survives the
application's own writes).

**S-CORE-103** Writing several keys that belong together is atomic from an
observer's point of view: the change notice is posted after the last key is
written, so observers never read a mix of old and new values.  The Settings
object writes such keys with `setValues:forGroup:`: one notice naming the group
(and the key only when one key was written).
Cards: Q-B-0208.  Test: unit `rewrite/Tests/Core/t_SettingsGroups.m`.

**S-CORE-104** A change notice names the group that changed and, where useful, the
key.  A view that does not show that group does no work.  Changes of unrelated
keys (window geometry saves, viewer state written on open and close) cause no
relabelling or redraw of any item view.
Cards: Q-C-0237 (design-away).  Test: unit `rewrite/Tests/Core/t_Settings.m`.

**S-CORE-105** A panel listening to settings (for example the Dock panel) updates
while open when the setting changes elsewhere, whether by another panel, the menu,
or the `defaults` tool.
Cards: Q-C-0237.  Test: unit `rewrite/Tests/Workspace/t_PrefsLive.m`.

**S-CORE-106** The extension display mode (`GSFilenameExtensionDisplayMode`) is
read once and kept, because every name a view lays out or draws asks for it;
the kept value is dropped when the defaults announce a change
(`NSUserDefaultsDidChangeNotification`), when a setting is written through
`GWSettings`, and when another process's notice is applied.  A change makes
every shown name relabel, once.
Cards: Q-A-0275, Q-C-0237.  Test: unit `rewrite/Tests/Core/t_Settings.m`.

**S-CORE-107** Invalid values are corrected on read, not written back: an unknown
extension display mode reads as 1; a history limit under 4 reads as 20; a spring
delay outside 0.1 to 2.0 is clamped; an extended-info name with no installed module
reads as "name".
Cards: Q-A-0306 (delay range), Q-B-0054 (text form).  Test: unit `rewrite/Tests/Core/t_Settings.m` (mode, delay) and `rewrite/Tests/Core/t_CoreRules.m` (history limit); the extended-info name has no code yet.

**S-CORE-108** The scale factor setting `GSScaleFactor` defaults to 1.0 and is read
and written in dot-decimal text, whatever the user's locale.
Cards: Q-B-0054.  Test: pinned by the old unit tests; no contract test.

**S-CORE-109** The "show preview" switch of a viewer is remembered per view type
(icon, list, column) in the defaults; switching view type shows each type's own
value.
Cards: Q-C-0074.  Test: unit `rewrite/Tests/Core/t_CoreSpecPins.m` (also `rewrite/Tests/Core/t_Settings.m`).

### 3.2 Observable change notices

Notices that other tools or other parts of the application can observe.  The
distributed ones are an external interface and keep their names.

| Notice | Kind | Posted when | Payload |
|---|---|---|---|
| `GSHideDotFilesDidChangeNotification` | distributed | another tool or panel changes the dot-file setting | `hide` boolean in the info |
| `GWSortTypeDidChangeNotification` | distributed | the default order changes (no object), or a folder's order changes (object is the folder path) | the order value |
| `GSReservedMountNamesDidChangeNotification` | distributed | the reserved mount names change | none |
| `GWAppForExtensionDidChangeNotification` | distributed | an application is assigned to file extensions | `app`, `exts` |
| `GWDefaultEditorChangedNotification` | local | the default editor changes in preferences | none |
| `GWBrowserColumnWidthChangedNotification` | local | the default browser column width changes | none |
| `GSWorkspacePreferencesChanged` | local | the application registry changes | none |
| Dock settings change | local | the Dock position, style, size or magnification changes | none (Dock spec owns it) |
| `NSUserDefaultsDidChangeNotification` | AppKit | any defaults write | none; views must not rely on it |

Cards: Q-C-0237, Q-B-0208.  Test: missing.  S-CORE-110 below is the rule.

**S-CORE-110** Each notice in the table is posted after the values it announces are
stored, and at most once per user action.  A distributed notice posted by another
tool is applied as if the user had made the change.
Cards: Q-B-0208.  Test: unit `rewrite/Tests/Core/t_CoreSpecPins.m` (stored before the notice, once per change).  `GWSettings observeExternalChanges` applies the distributed dot-file, default-order and reserved-mount-names notices of other tools as user changes; a notice carrying this process's id (`GWSenderPID`) is ignored, and the order notice with an object (a folder's own order) is not the default.  The reserved-mount-names notice (no payload) re-reads the defaults and is announced as a change of the Names group with key `GSReservedMountNames`.  The extension-application notice is applied by `GWOpenWith` (S-PREF-401), which now ignores its own post through the same sender key (`rewrite/Tests/Workspace/t_InteractionRules.m`).  Test: same file as above, set "a distributed notice from another tool is applied as a user change".

### 3.3 Keys owned by Core

| Key | Type | Default | Meaning |
|---|---|---|---|
| `GSFileBrowserHideDotFiles` | bool | false | Hide dot-prefixed names and items marked invisible (S-CORE-008).  Write on change. |
| `hiddendirs` | array of paths | empty | Paths hidden everywhere (S-CORE-010). |
| `default_sortorder` | integer | 0 | Order of folders without their own (0 name, 1 kind, 2 date, 3 size, 4 owner). |
| `fsn_info_type` | integer | 0 | Text shown under an icon: 0 name, 1 kind, 2 date, 3 size, 4 owner, 5 parent, 6 extended module, 7 description. A folder record can override it. |
| `extended_info_type` | string | none | Menu name of the extra-information module used when `fsn_info_type` is 6.  If no module of that name is installed the value reads as name. |
| `iconsize` | integer | 48 | Icon edge in points for icon views; folder record overrides. |
| `labeltxtsize` | integer | 12 | Point size of icon names; folder record overrides. |
| `iconposition` | integer | label below the icon | Label position relative to the icon; folder record overrides. |
| `FSNWrapsIconLabels` | bool | true | Long names go on two lines (only with the label below the icon). |
| `hligh_table_col` | integer | per list | Identifies the highlighted (sort) column of a list; folder record overrides. |
| `use_thumbnails` | bool | true | Show previews instead of generic icons. |
| `GSFilenameExtensionDisplayMode` | integer | 1 | 0 show all extensions, 1 hide extensions of packages, 2 hide all extensions. |
| `SpringLoadedFolders` | bool | true | Spring-loading on or off. |
| `SpringLoadedFoldersDelay` | seconds | 0.5 | Rest time before a folder springs, clamped to 0.1 to 2.0. |
| `history_cache` | integer | 20 | Number of navigation steps kept; values under 4 read as 20. |
| `defaultViewerType` | integer | browsing | Whether a new folder window is browsing or spatial. |
| `browserColsWidth` | text | per theme | Not read: column views keep their own width (S-PREF-102). |
| `NoWarnOnQuit` | bool | false | Skip the confirmation on quit. |
| `no_desktop` | bool | false | Do not show the desktop. |
| `moveConfirm`, `copyConfirm`, `linkConfirm`, `recycleConfirm`, `duplicateConfirm`, `destroyConfirm` | bool each | true, `destroyConfirm` false | A true value skips the confirmation for that operation; the key is the operation name followed by "Confirm".  Unset, only Delete Immediately and Empty Trash ask (S-OPS-008). |
| `defaulteditor` | string | built-in | Name of the editor application. |
| `defxterm`, `defaultxtermargs`, `terminal_services` | string, string, bool | built-in, none, false | Terminal program, its arguments, and whether the terminal service is used. |
| `GSMetadataIndexingEnabled` | bool | false | Start the content indexer. |
| `DSDontWriteNetworkStores` | bool | false | Do not write folder stores on network volumes; their view settings go to the per-volume cache (S-VIEW-326). |
| `GSScaleFactor` | text | 1.0 | Interface scale (S-CORE-108). |
| `GSReduceMotion`, `GSWindowAnimationEnabled` | bool | false, true | Reduce or disable open and close animations. |

Cards: Q-A-0139, Q-A-0306, Q-B-0054, Q-B-0208.  Test: Misc/t_Settings.m for the
external-write rule; the defaults themselves are missing a contract test (a test
with a scratch HOME and no preferences file should read each default through WTP
once it can report settings).

### 3.4 Keys owned by other specs (listed for completeness)

Per-folder viewer state and window geometry (`viewersinfo`, `geometry`,
`viewtype`, `lastselection`, `sidebarwidth`, `iconspos`, `iconsarr`, the
ColumnView* keys, the per-viewer preference dictionaries); Dock and desktop
(`dockposition`, `dockstyle`, `dockmagnification`, `dockmagnifiedsize`,
`docklargesize`, `hidedock`, `applications`, `folders`,
`folderstacks`, `desktopinfo`, `xbundle`, `GWDockLiveMiniatures`,
`GWDockLiveMiniatureLimit`); panels (`GWLookInsideFrameSize`,
`GWViewOptionsPanelPlacement`, `GWProgressPanelTopLeft`, `InfoWindowOpenSections`);
search and network (`lsfolders_paths`, `SidebarSmartFolders`, `GWSMBHostCacheV1`);
system (`GSFirstAlternateKey`, `GSSecondAlternateKey`, `NSMenuInterfaceStyle`,
`GSReservedMountNames`).  Their meaning and defaults belong to the Viewers, Shell
and Dock specs.

---

## 4. Decided and open questions

Decided (2026-12-16):

- Kind order (S-CORE-018) follows the card: alphabetical by kind string, then
  by name; folders take no precedence.  The old grouping is not kept.
- Hide-dot-files (S-CORE-011): the View menu item and Command-Shift-period
  toggle it, the choice persists in `GSFileBrowserHideDotFiles` and the
  distributed notice is posted.  Finder-invisible items follow the same switch.
- A folder renamed or moved while its window is open (S-CORE-043): the window
  follows the folder, as Finder does.  Only removal closes it.
- The legacy `.gwsort` file (S-CORE-006) is not read or migrated: the folder
  store is the only source of the sort order.  It stays hidden.  With that, the
  reserved-names list of the old application has no entry left and is dropped
  (S-CORE-055).
- `defaultViewerType` keeps its stored values and default.

Open:

1. Settled: a folder made unreadable while its window is open keeps the
   window open and shows no items until it is readable again; then the items
   come back.  The old application keeps the window too, but goes on showing
   the items it had.  Test: Shell/t_LiveChanges.m.
2. Count of settings keys.  PLAN says 216 keys; this spec found about 100
   distinct key names in the product code (more exist inside per-folder
   dictionaries).  Recount when the Settings area is built.
3. Settled: Option-Return and Control-Return in an item view open the
   selection as File > Open does, as in the old application (S-CORE-070).
4. Mouse and drag contract tests need WTP additions (point-level mouse events,
   held drags, drops at a point; see `Tests/Contract/Items/WTP-NEEDS.md`).
   Until they exist, S-CORE-056 to 064 and 084 to 097 have no contract test.
