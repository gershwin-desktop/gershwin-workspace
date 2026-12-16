<!-- SPDX-License-Identifier: BSD-2-Clause -->
<!-- Copyright (c) 2026 Simon Peter -->

# Behaviour spec: views and viewer windows

Status: draft 1 for review by the lead, 2026-12-16.  Written clean room
(PLAN section 3): prose only, no code, no identifiers of the inherited
implementation.  Public AppKit and GNUstep names, .DS_Store record names,
defaults keys and EWMH names are used where they are the contract.

Scope (PLAN section 7, items 3 and 5): four areas, one section each.

1. IconLayout: grid, free placement, arranging, name plates, positions.
2. ListLayout: columns, sorting, disclosure, dates, sizes.
3. ColumnLayout: browser columns, preview column, keyboard.
4. ViewerWindow: one window class with a spatial or browsing policy,
   chrome, history, persistence, scrollers, Item Flow.

Selection, rename, drag and drop, type-ahead and the context menu content
belong to the SelectionModel and ItemCollectionController spec and appear
here only where a layout shows them.  The Desktop is a client of
IconLayout; its own rules belong to the Desktop spec.

Conventions.  Rule ids are S-VIEW-NNN.  The hundreds digit names the area
(0xx icons, 1xx list, 2xx columns, 3xx windows).  Each rule ends with its
source cards and its test.  Tests are paths below `Tests/Contract/`; "missing"
means no contract test exists yet.  "Finder" means Finder 10.6.8, the oracle
of `Documentation/FEATURES.md`; "E<n>" cites
`Documentation/interop/evidence.md`.  Lengths are points unless stated.
Where a rule says "decision" it records a choice that departs from Finder or
was taken on 2026-12-16.

---

## 1. IconLayout

Purpose.  Show the items of a folder as an icon above or beside a name
plate, in a scrollable area, in every window kind and on the Desktop.  The
layout is a pure function of the item list, the view options, the saved
positions and the size of the area that holds it.  It never decides where
user data is stored; it reports positions and the persistence layer writes
them.

### 1.1 Grid and cell

- **S-VIEW-001** The grid cell pitch is the distance between the starts of
  neighbouring cells, the same in both directions.  A stored grid spacing of
  0 means "computed from icon size and text size".  The options panel offers
  54 to 100.  Cards: Q-A-0169.  Test: missing.
- **S-VIEW-002** A cell is tall enough for the name plate (up to two lines)
  plus the item info line at every text size from 10 to 16, so that a name
  never overlaps the icon of the row below.  Cards: none (assertion list
  MI-ICN-55).  Test: missing.
- **S-VIEW-003** Icons without a saved position fill the grid in reading
  order: left to right, top to bottom.  The Desktop fills column by column
  from the top right; that direction is a property of the grid given by the
  client, not a second algorithm.  Cards: Q-A-0165.  Test: missing.
- **S-VIEW-004** Each icon has a placement mode: automatic (the layout may
  move it when it reflows) or manual (the user placed it, and only the user
  or an arrangement moves it).  Cards: Q-A-0165.  Test: missing.
- **S-VIEW-005** Automatically placed icons are packed at the plain cell
  width.  An icon whose frame was widened for a long name (S-VIEW-025) that
  falls into automatic placement drops the widening so it does not overlap
  its neighbour.  Cards: Q-A-0175.  Test: missing.
- **S-VIEW-006** When the area is resized, automatically placed icons reflow
  at once; manually placed icons keep their positions.  An area that cannot
  scroll has exactly the size of its holder, so the layout never grows it to
  reach an icon outside.  Cards: Q-A-0173.  Test: missing.
- **S-VIEW-007** Icon size is 16 to 512 points (Finder `iconSize`), text
  size 10 to 16 (clamped on read and write), label position bottom or right
  of the icon.  Sizes are read as reals or integers and written as reals.
  Cards: Q-A-0209 (same clamp in columns), Q-C-0029.  Test:
  Misc/t_DSStoreState.m (partly).
- **S-VIEW-008** The info line is off by default.  When on, a folder shows
  its item count ("Zero items", "1 item", "N items" in English; hidden files
  count as the folder lists them), an image shows its pixel size with a
  multiplication sign and the language's thousands separator, other items
  show nothing.  The cell grows by the line when the option is on and
  returns to its old height when it is turned off (E23).  Cards: none.  Test:
  missing.
- **S-VIEW-009** Icon preview is on by default: an image file draws its own
  thumbnail and a document draws a content preview.  With it off, every file
  draws the document type icon of its type, never a blank generic icon
  (E26).  Cards: none.  Test: missing.
- **S-VIEW-010** Icon images and tag colours arrive after the first paint.
  The rows or cells in view are decorated first and synchronously, bounded to
  one screenful, so the first paint is complete; the rest is decorated in the
  background in visible-first order.  Opening a folder of thousands of
  items must not wait for the icon pipeline.  Cards: Q-A-0235.  Test:
  missing (perf scenario "open a 10k-item folder").
- **S-VIEW-011** A label colour is part of the picture drawn for the item,
  as a dot composited into the icon image, so it costs no second drawing
  pass.  Cards: Q-A-0234.  Test: missing.

### 1.2 Free placement, snap to grid, arranging

- **S-VIEW-012** With no arrangement and Snap to Grid off, an icon stays
  exactly where it was dropped, with sub-cell precision, in every window
  kind.  A folder reopened in a browsing window shows an icon where it was
  left, as in a spatial window.  Cards: Q-A-0176.  Test:
  `Tests/browsing_free_placement.uitest` (uitest, not contract).
- **S-VIEW-013** Snap to Grid is a view switch of its own.  While it is on
  and no arrangement is set, icons with a saved position are drawn at the
  centre of the nearest cell; the saved positions are not rewritten by the
  switch.  An icon dropped on an occupied cell takes that cell too; no
  collision handling exists, and both items keep the same stored position
  (E25).  Cards: Q-A-0167, Q-A-0166.  Test: missing.
- **S-VIEW-014** Saved positions are mapped to the nearest cell whenever a
  grid is in force (snap or arrangement fallback).  Two icons may share a
  cell.  Cards: Q-A-0166.  Test: missing.
- **S-VIEW-015** Arrange By (the arrangement) lays icons out in reading
  order of the chosen key and ignores their saved positions.  "None" keeps
  every icon where it is.  An arrangement wins over Snap to Grid; the store
  keeps one arrange-by value per folder (`arrangeBy`: none, grid, name, kind,
  dateModified, dateCreated, size, label).  Cards: Q-A-0168, Q-C-0042.  Test:
  Items/t_FolderModel.m (order only, Q-A-0139).
- **S-VIEW-016** Keep Arranged (decision 2026-12-16).  Choosing a key from
  View > Sort By while an icon view shows keeps the icons arranged by that
  key: the arrangement is stored with the folder's other view options and
  applies again whenever the folder is shown.  A new, renamed or changed
  item takes its place in the order without a manual action.  The submenu
  offers the same keys as Clean Up By.  The order is the window's own: other
  windows of the same folder keep theirs.  Cards: Q-C-0042.  Test:
  Viewers/t_Arranging.m.
- **S-VIEW-017** The orders (also used by list and column sorting where
  named so): name is alphabetical, case-insensitive, with digit runs compared
  by value and folders taking no precedence; kind is alphabetical by the
  kind string, then by name; dates are newest first; label puts unlabelled
  items first, then the localized label name, never the colour number; ties
  fall back to name.  Size by decision puts folders first and then the
  largest file first in every view (Finder puts the smallest first, E25).
  Cards: Q-A-0139,
  Q-A-0140, Q-A-0251.  Test: Items/t_FolderModel.m (name, kind, date, size,
  icons laid out in that order).
- **S-VIEW-018** A stored arrangement the view cannot show (for example a
  newer Finder's date-added) is kept as stored and shown as "none" until the
  user changes the arrangement; only then is it replaced.  Cards: Q-C-0048,
  Q-C-0245.  Test: Misc/t_DSStoreState.m.
- **S-VIEW-019** Clean Up moves every icon of the shown icon view into the
  grid in name order, the icons animate to their new cells, and the new
  positions are written to the folder store.  Wide-label icons leave the
  cells they would overlap empty.  Clean Up is a one-shot action; it does not
  turn on an arrangement.  Cards: Q-A-0174.  Test: missing.
- **S-VIEW-020** Clean Up By does the same by the chosen key (Name, Kind,
  Date Modified, Date Created, Size, Label) after dropping every manual
  position.  With no folder window in front it tidies the Desktop.  Both are
  offered only when an icon view is the target (disabled in list, column and
  Item Flow views), from the View menu and from a window's empty-space
  menu, which acts on the window it was opened in.  Cards: Q-B-0099.  Test:
  missing.
- **S-VIEW-021** On the Desktop, Clean Up orders the root volume first, then
  other mounted volumes, then everything else in the chosen order.  Cards:
  none.  Test: missing.
- **S-VIEW-022** Arrange Logically is a deterministic semantic arrangement
  offered for folder windows (not for the Desktop).  It classifies the visible
  items by role, puts entry material (a README and its notes) near the top,
  the main artifact in the centre, preparation (sources, build files) on
  the left, reference (documentation, examples) on the right, secondary
  material lower and technical machinery (dot files, CI configuration) on the
  far edge.  Every row is centred on a shared set of rows and columns, a
  long label reserves extra empty columns instead of widening the pitch, and
  the only variation is a stable hash of folder path and item name, so the
  same folder always produces the same result.  A window with no stored
  geometry is arranged logically before it first appears.  Cards: Q-C-0073.
  Test: Viewers/t_SpatialWindows.m (Q-C-0073).

### 1.3 Name plates

- **S-VIEW-023** A name is drawn on a plate at the chosen text size: below
  the icon, centred, or to its right.  A title keeps a small margin on the
  left that it must leave free or be shortened.  Cards: Q-A-0308.  Test:
  missing (pixel golden).
- **S-VIEW-024** Titles of icons are shortened to at most two lines.  The
  break is after the last space, hyphen or underscore that keeps the first
  line within the width; when no such character exists the first line takes
  as many characters as fit, at least one, so the name always advances.  When
  the second line is cut it ends in an ellipsis with no space before it.
  Cards: Q-A-0222, Q-A-0223.  Test: missing (unit: Tests/FSNodeModel does
  not run against the rewrite).
- **S-VIEW-025** A long label widens its icon's frame up to twice the cell
  width so more of the name draws before it is shortened.  Cards: Q-A-0174.
  Test: missing.
- **S-VIEW-026** A title is measured once and the measurement reused, since
  icon views redraw labels many times.  Cards: Q-A-0231.  Test: missing (perf).
- **S-VIEW-027** Plate metrics and colours follow the theme (default theme
  and Eau) and the user-space scale factor; the plate has a descender margin
  so letters like g and y are not clipped.  A selected plate and the dimmed
  state of a cut item follow the selection spec.  Cards: none in this area
  (see Q-A-0231 and `Tests/FSNodeIcons`).  Test: pixel goldens only.
- **S-VIEW-028** A folder that is named like an application but has no
  information file shows no application icon.  Cards: Q-A-0279.  Test:
  missing.
- **S-VIEW-029** Hiding an item for a flight animation hides the icon and its
  shared name label together; hidden items are always shown again after the
  flight, whatever its result.  List rows and browser cells keep showing
  their item until the file change removes it.  Cards: Q-B-0102.  Test:
  missing.

### 1.4 Positions in the store

- **S-VIEW-030** A position is the icon centre in the store's own
  coordinates: origin top left, y downward, as the `Iloc` record of the
  .DS_Store of the folder that contains the item (16 bytes).  Views flip y by
  the view height.  Cards: Q-A-0030.  Test: Items/t_StoreLayout.m.
- **S-VIEW-031** Restoring: the position carried by the file itself
  (the FinderInfo `fdLocation`) is read first, then the folder store, then the
  per-volume cache.  A position of (0, 0) in `fdLocation` means "none",
  because Finder writes zero by default.  Cards: Q-A-0171.  Test: missing.
- **S-VIEW-032** Only the first icon claiming a given stored position keeps
  it; later ones fall back to automatic placement so that a store that was
  edited elsewhere does not stack icons.  (Contrast with S-VIEW-013, where a
  grid is in force by the user's choice.)  Cards: none (interop notes).
  Test: missing.
- **S-VIEW-033** A stored position that maps off screen is rescued onto a
  reachable place through one position conversion.  A view that cannot
  scroll drops positions outside its usable area and uses the grid.  The
  usable area is the whole visible view, except on the Desktop where the
  Dock and menu bar strips are excluded so an icon never hides behind them.
  Cards: Q-A-0172, Q-A-0305.  Test: missing.
- **S-VIEW-034** Position keys are the on-disk names, never the display
  names, so positions survive a change of language.  Entries whose name is not
  a child of the folder are ignored on read and removed on write.  Cards:
  Q-A-0177, Q-C-0017.  Test: Misc/t_DSStoreState.m (ghost entries).
- **S-VIEW-035** When positions are written.  (a) After a drag or Clean Up the
  moved icons' positions are batched: the folder store is updated first, then
  the FinderInfo of each moved file.  (b) A drop that starts a file operation
  records the wanted positions before the operation runs, because the icons
  are created later when the file system change arrives, and they land where
  they were dropped.  (c) On window close the positions written are those the
  layout shows, replacing all stored per-file positions.  (d) A real removal
  forgets the transient position, so a file of the same name created later is
  placed fresh.  Cards: Q-A-0178, Q-A-0182, Q-C-0016, Q-C-0098.  Test:
  Items/t_StoreCarry.m (carry), missing for the drop case (needs WTP).
- **S-VIEW-036** Opening a folder never writes it.  A folder's settings are
  read before they are written so positions stored since the window opened
  survive, and only options the user changed are written.  Cards: Q-C-0098,
  Q-C-0014.  Test: Viewers/t_ViewStateStore.m.
- **S-VIEW-037** An existing position record is patched in place, keeping
  trailing bytes written by another program.  Cards: Q-C-0032.  Test:
  missing in Contract (Tests/FileViewer/t_DSStorePreserve.m is white-box).
- **S-VIEW-038** A selection that was in view when the folder changed is
  followed with a scroll; a selection the user had scrolled away from is not
  pulled back.  Cards: Q-A-0183.  Test: Items/t_NeedsWTP.m (needs scroll).
- **S-VIEW-039** The scroll position is stored per folder in `icvp`
  (`scrollPositionX`, `scrollPositionY`), in points from the left and from
  the top of the content.  A fresh folder is at the top left.  It is applied
  when the folder is opened, held inside the content, and not re-applied when
  a window only comes to the front.  Cards: Q-A-0261, Q-C-0041.  Test:
  Items (`Tests/FSNodeIcons` white-box only); contract missing.
- **S-VIEW-040** The icon view reacts to size changes of its holder through
  the holder's own bounds change and re-tiles even where the scroll view does
  not propagate a resize; a change of backing scale is observed by name.
  Cards: Q-A-0240, Q-A-0241.  Test: missing.

### 1.5 Interaction owned by the layout

- **S-VIEW-041** A click on the background drops the selection unless Shift
  or Command starts a band.  The rubber band follows the newest pointer
  position, and acts on the final position even when the button is already
  up.  Cards: Q-A-0194.  Test: Items/t_NeedsWTP.m.
- **S-VIEW-042** A right click or Control-click on an icon's image or name
  leaves the selection alone when the icon is already selected (the menu is
  about the whole selection); on an unselected icon it first selects that
  icon.  Cards: Q-A-0195.  Test: Items/t_NeedsWTP.m.
- **S-VIEW-043** A right click on empty space shows the empty-space menu
  even when a left click at that point would first have dropped a selection.
  Cards: Q-C-0107.  Test: Viewers/t_NeedsWTP.m.
- **S-VIEW-044** Page Up, Page Down, Home and End scroll without changing the
  selection.  Cards: Q-A-0225.  Test: Misc/t_Navigation.m.
- **S-VIEW-045** A view showing a folder that is removed reloads the nearest
  folder that still exists.  Cards: Q-A-0153.  Test: Misc/t_Navigation.m.
- **S-VIEW-046** A drop lands only where it was released and never on window
  chrome (title bar, edge).  Cards: Q-A-0160.  Test: Misc/t_Navigation.m.

Design-away notes (area 1).

- Q-A-0173 and Q-A-0176: one IconLayout takes the holder bounds and a
  recording policy as inputs, so there are no "position-honouring" and
  "browsing" code paths; S-VIEW-012 is the observable outcome.
- Q-A-0235: FolderModel owns a decoration queue (per client, urgent first,
  deduplicated, generation checked), so the view needs no loader protocol.
- Q-B-0102: the item collection controller hides item and label as one.
- Q-A-0184, Q-A-0185: one selection model reports once per gesture.

---

## 2. ListLayout

Purpose.  Show the items of a folder as rows with sortable, resizable,
reorderable columns and, in the browsing and spatial windows alike, folder
disclosure.  The 10.6 columns are the contract, because the `lsvp` record
names them.  Rows are driven by FolderModel; selection is by item identity.

### 2.1 Columns

- **S-VIEW-101** The columns are Name, Date Modified, Date Created, Size,
  Kind, Label, Version, Comments and Date Last Opened, named in the store as
  `name`, `dateModified`, `dateCreated`, `size`, `kind`, `label`, `version`,
  `comments`, `dateLastOpened` in that default order.  Columns with no Finder
  name are left out of the stored order.  Cards: Q-A-0260.  Test: Items
  (`Tests/FSNodeListView` white-box); contract missing.
- **S-VIEW-102** Name is always the first column at the left edge, cannot be
  hidden, and cannot be dragged away from the left edge: dropping another
  column to its left puts it second, and dragging Name away puts it back.
  A reorder renumbers all columns, visible or not, as one contiguous order
  (E21).  Cards: Q-A-0245.  Test: Items/t_NeedsWTP.m (needs list columns).
- **S-VIEW-103** A hidden column keeps its place in the column order, its
  width and its own sort direction.  It comes back with them.  Cards:
  Q-C-0049.  Test: Misc/t_DSStoreState.m.
- **S-VIEW-104** Applying stored list options happens in a fixed order:
  visibility, order, sort, widths, text size, icon size, relative dates,
  calculate all sizes, so the sort column is a visible one when it is applied.
  Applying stored options announces no user change; only a user's own change
  is announced and stored.  Cards: Q-C-0043, Q-A-0259.  Test: missing.
- **S-VIEW-105** When the width of the list changes, the columns the user has
  not resized are refitted from their default widths and the room gained goes
  to the flexible columns; a folder with no column data of its own shows all
  default columns when they fit.  A user-set width is kept.  Cards: Q-A-0244.
  Test: missing.
- **S-VIEW-106** A column header click sorts; a header drag that reorders
  columns does not.  The sort happens on click, not on mouse down.  Cards:
  Q-A-0257.  Test: Items/t_NeedsWTP.m.
- **S-VIEW-107** The sort column's header shows an arrow, up for ascending,
  down for descending, drawn by the list itself.  Cards: Q-A-0242.  Test:
  missing (pixel golden).
- **S-VIEW-108** The Size column is never truncated: it keeps room for the
  longest size.  Cards: Q-A-0248.  Test: missing.

### 2.2 Sorting

- **S-VIEW-109** The list sorts by Name, ascending, at first.  Every column
  remembers its own direction.  The first click on a column sorts it in its
  default direction: ascending for name, kind, label, version and comments;
  descending (newest or largest first) for the three dates and size.  A
  further click on the sorted column reverses it.  Leaving a column keeps the
  direction it had.  The stored `ascending` value is literal (E20).  Cards:
  Q-A-0249.  Test: Items/t_NeedsWTP.m.
- **S-VIEW-110** Hiding the sort column sorts by Name in the direction Name
  last had; the hidden column keeps its own direction.  Cards: none (E20).
  Test: missing.
- **S-VIEW-111** Rows with equal sort values keep a stable order by name, in
  either direction.  Label sorts as in S-VIEW-017 and reverses exactly.
  Cards: Q-A-0252, Q-A-0251.  Test: missing.
- **S-VIEW-112** The selection is kept by item identity across a sort, so the
  same items stay selected after rows move.  Cards: Q-A-0256.  Test:
  missing.
- **S-VIEW-113** Rows move only after the numbers they depend on have
  arrived; a batch of arrivals during a mouse drag reports the new order once
  the drag settles, so rows do not reshuffle under the pointer.  Cards:
  Q-A-0246.  Test: missing.

### 2.3 Rows, text and icons

- **S-VIEW-114** Row height is the text size plus 7 with 16-point icons (10 to
  16 gives 17 to 23), and 39 for every text size with 32-point icons.  A text
  size larger than the icon needs makes the rows taller by the same rule.
  List icon sizes are 16 and 32 only.  Cards: Q-A-0247.  Test: missing
  (E24).
- **S-VIEW-115** The text size is 10 to 16 and applies to every column's cell.
  The Label column shows the localized label name (no label shows "--"), the
  Comments and Version columns show "--" when empty, a package's version is
  its short version string, else its build version.  Cards: none (E22,
  E24).  Test: missing.
- **S-VIEW-116** Icon and tag colour come later through the same
  decoration queue as in the icon view.  Cards: Q-A-0255, Q-A-0235.  Test:
  missing.
- **S-VIEW-117** A right click on an unselected row makes it the only
  selection before the menu is built; Control-click is the context menu.  A
  press on any row starts a drag in any direction without selecting first.
  Cards: Q-C-0109, Q-C-0167, Q-A-0258.  Test: Viewers/t_Browsing.m
  (Q-C-0167); Viewers/t_NeedsWTP.m (Q-C-0109).

### 2.4 Dates

- **S-VIEW-118** Dates are plain by default: a short date and time in the
  user's language without seconds or weekday.  With relative dates on, today
  reads "Today" plus the time, yesterday "Yesterday" plus the time (the words
  and the join come from the localization), and every other date, including
  future dates, the plain short form.  The three date columns share the
  wording (E22).  Cards: none.  Test: missing.
- **S-VIEW-119** A date cell too narrow for its text drops the time first,
  then shows the numeric short date.  Cards: Q-A-0233, Q-A-0232.  Test:
  missing.
- **S-VIEW-120** Date Last Opened shows the last use date when one exists
  and otherwise the best equivalent the platform has (access time).  The
  column sorts newest first, like the other dates.  Cards: none.  Test:
  Viewers/t_ListView.m, unit `rewrite/Tests/Core/t_ListSupport.m`.

### 2.5 Sizes

- **S-VIEW-121** Sizes are base 10 and mean the space the item takes: bytes
  below 1000, then KB without a fraction, MB and larger with one decimal
  when below 10 and not .0 ("4 KB", "1 MB", "5.5 MB" with the language's
  decimal separator) (E23).  Cards: none.  Test: missing.
- **S-VIEW-122** A folder's size is "--" until sizes are calculated, except
  packages, which are sized as one thing at once.  With Calculate All Sizes
  on, the size of a folder is the space of everything below it, symbolic
  links not followed, other file systems mounted below not entered.  A
  folder's size counts its files as the size column shows each of them.
  Cards: Q-A-0250.  Test: Viewers/t_ListView.m, unit
  `rewrite/Tests/Core/t_ListSupport.m`.
- **S-VIEW-123** Calculation runs on a background thread without building an
  object per entry, never blocks the list, is cancelled when the folder goes
  away (nothing of it is delivered later) and when the option is turned off
  (sizes are forgotten, folders show "--").  Folders sort by their calculated
  size and the order is redone when the walk ends; in the size order folders
  still come first (S-VIEW-017), the largest first, a folder not yet walked
  as empty.  Each walk carries a generation; a result of an older one is
  never delivered.  Cards: Q-A-0262.  Test: Viewers/t_ListView.m, unit
  `rewrite/Tests/Core/t_ListSupport.m`.

### 2.6 Disclosure, scroll, storage

- **S-VIEW-124** A disclosure triangle expands a folder in place; option-click
  expands recursively but stops after one thousand rows so a huge tree
  cannot hang the list.  Folder contents of expanded folders load on demand
  and reload when something at or below them changes.  Cards: Q-A-0253,
  Q-A-0254.  Test: Viewers/t_ListView.m, unit
  `rewrite/Tests/Core/t_ListSupport.m`.
  Detail (T-033): the folder clicked always opens, as a plain click would;
  the limit applies to the folders below it, taken in the order the list
  shows them, each opened only while the rows added stay within one
  thousand, and the first that does not fit ends the expansion.  A plain
  click opens one level and keeps the open state of the folders below; an
  option-click on an open folder folds it and every folder below it.  A
  click on a triangle does not change the selection.  The rows of an open
  folder are indented one step per level, sorted like the list, and can be
  selected like the folder's own items.  Packages have no triangle.
- **S-VIEW-125** The scroll position is stored per folder in `lsvp`
  (`scrollPositionX`, `scrollPositionY`) as in S-VIEW-039.  Cards: Q-A-0261.
  Test: missing.
- **S-VIEW-126** The `lsvp` record holds `sortColumn`, `textSize`, `iconSize`,
  `calculateAllSizes`, `useRelativeDates` and a `columns` dictionary with
  `ascending`, `index`, `visible` and `width` per column.  A column width
  alone does not create list options.  Only options the user changed are
  written, and keys the app does not own are carried through.  Cards:
  Q-C-0020, Q-C-0033, Q-C-0034.  Test: Misc/t_DSStoreState.m,
  Viewers/t_ViewStateStore.m.

Design-away notes (area 2).

- Q-A-0256: a selection by item identity survives a sort, so no
  "selection is read before the sort" step exists.
- Q-A-0254: FolderModel loads an expanded folder on demand.
- Q-A-0258: one cell protocol offers tag colour and path to every view.
- Q-A-0242, Q-A-0243, Q-C-0167 (libs-gui): the sort arrow, the missing
  superview-frame notice and the drag refusal of unselected rows live in one
  Platform helper if the outline view still shows them; each keeps its
  quirk id.  The old list's header arrow and drag fix are then needed again
  with the real outline view, so the spike in P6 must check them.

---

## 3. ColumnLayout

Purpose.  A browser of side-by-side columns, one per folder along the
current path, with a preview column after a selected file.  Options are
global, not per folder (E30).

### 3.1 Columns

- **S-VIEW-201** Each column shows one folder, selected item highlighted;
  selecting a folder opens its contents in the next column, selecting a single
  file shows its preview column, and several selected files show no preview.
  Cards: Q-A-0213.  Test: Items/t_NeedsWTP.m (needs column query).
- **S-VIEW-202** A column is 205 wide by default and widths are whole points,
  never below 100.  Columns do not stretch to fill the view; empty columns
  fill the remaining space.  The column at the right edge is cut off, not
  squeezed, and the deepest column is scrolled into view whole.  Cards:
  Q-A-0211.  Test: missing.
- **S-VIEW-203** A plain drag of a column's grip, which sits under the
  column's vertical scroller, widens only that column for this window only
  and stores nothing.  An Option-drag at the end of the drag widens every
  column and stores the new width as the global width, which later windows
  and relaunches use (E32).  Cards: Q-A-0215, Q-A-0210.  Test:
  Items/t_NeedsWTP.m.
- **S-VIEW-204** Showing the folder again does not scroll the columns when
  the next column already shows it.  Cards: Q-A-0212.  Test: Items/t_NeedsWTP.m.
- **S-VIEW-205** Rows are built from the directory snapshot without a stat
  per entry; the attributes needed by a size, date or label arrangement are
  fetched once per item during the sort.  Cards: Q-A-0236.  Test: missing
  (perf).
- **S-VIEW-206** Selection changes apply to the column only when they differ
  from the model's.  Cards: Q-A-0237.  Test: missing.
- **S-VIEW-207** Items appear and vanish in place as the folder changes, each
  taking its place in the arrangement.  Cards: none (MI-CLM-52).  Test:
  missing.
- **S-VIEW-208** A column's item can be found by path across all loaded
  columns, because one browser shows many folders; the Trash flight uses this
  when other code passes paths.  Cards: Q-A-0216.  Test:
  Items/t_NeedsWTP.m.

### 3.2 Options

- **S-VIEW-209** The options are global in the application's defaults, one
  key each, written typed (integer, boolean, four-character code string) and
  only when changed: text size, show icons, show icon preview, show preview
  column, arrange by, column width.  Each setter writes only its own key,
  so a default can still change later.  A change applies to every column
  view at once and is announced once; a change made in the defaults from
  outside is taken over.  Cards: Q-A-0208, Q-A-0210, Q-C-0243.  Test:
  missing in Contract (white-box in `Tests/FSNodeBrowser`).
- **S-VIEW-210** Text size is 10 to 16, default 12; icons, icon preview and
  the preview column are on by default; columns are 205 wide; arranged by
  name (E30).  Cards: Q-A-0209.  Test: missing.
- **S-VIEW-211** Arrange By codes are `dnam` (name), `modd` (date modified),
  `ascd` (date created), `phys` (size), `kipl` (kind), `labl` (label); "none"
  (the folder's own order) exists only in Workspace.  In column view, size
  puts folders first and the largest first, as in every other view
  (S-VIEW-017), although Finder puts the smallest first (E31).  Cards: none.
  Test: missing.
- **S-VIEW-212** Column view icon preview off draws type icons, as in
  S-VIEW-009; Finder greys the option out while icons are off.  Cards: none.
  Test: missing.
- **S-VIEW-213** The per-folder state is only the view style (`vstl` = `clmv`
  in the parent store) and the window record (`bwsp`).  No selected path or
  column scroll offset is stored per folder.  Cards: none (E33, E34).  Test:
  Misc/t_DSStoreState.m (Q-C-0027 and related).

### 3.3 Preview column

- **S-VIEW-214** The preview column shows the provider's preview view when
  one exists, otherwise the file's large icon, and under it Name, Kind, Size,
  Created and Modified.  A provider's view is built for one frame and never
  resized: a new size asks for a new view.  A selected folder gets its own
  column instead.  Cards: Q-A-0213, Q-A-0214.  Test: missing.
- **S-VIEW-215** The show-preview setting of the window's inspector pane is
  remembered per view type (icons, list, columns).  Cards: Q-C-0074.  Test:
  Viewers/t_ViewStateStore.m.

### 3.4 Keyboard

- **S-VIEW-216** Arrow keys move the selection through the current column,
  Right opens the selected folder's column or moves into the preview, Left
  goes up a column, and typing selects by name in the column that holds the
  keyboard.  A window that has just opened and has not been clicked gives
  the keyboard to its items.  Cards: Q-C-0091, Q-C-0131.  Test:
  Viewers/t_Keyboard.m.
- **S-VIEW-217** Typing in a folder window selects items in its item view
  whichever part (sidebar, toolbar, path bar) has focus, except Command and
  Control shortcuts, which stay with the window.  Cards: Q-C-0131.  Test:
  Viewers/t_Keyboard.m.

Design-away notes (area 3).

- Q-A-0216, Q-A-0217: one ColumnLayout owns the cells, scroller and timers,
  so there is no per-column search and no dangling target.
- Q-A-0164, Q-A-0238, Q-A-0239: FolderModel indexes and generations replace
  last-row caches and per-column queues.
- If the real browser is used (PLAN 7.2) the spike must show width
  persistence (S-VIEW-203), empty-column fill (S-VIEW-202) and the preview
  column; if it cannot, the custom layout stays.

---

## 4. ViewerWindow

Purpose.  One window class shows one folder in one of four views (icons,
list, columns, Item Flow) under a policy that is either spatial or
browsing.  The policy decides chrome, window-per-folder, navigation and what
is persisted; everything else is shared.

### 4.1 Policy

- **S-VIEW-301** A spatial window has no toolbar, path bar or sidebar; it
  shows a status line with the item count and free space and a one-point top
  separator.  A browsing window shows toolbar, sidebar, optional path bar and
  status bar.  A spatial window opens a new window per folder; a browsing
  window navigates inside itself.  Cards: Q-C-0078, Q-C-0111.  Test:
  Viewers/t_SpatialWindows.m (Q-C-0078).
- **S-VIEW-302** The kind of window a folder opens in follows its stored
  `ShowToolbar`: 0 opens spatial, 1 browsing; a folder with no flag uses the
  default kind.  The flag is always written, so a spatial window does not
  reopen as browsing.  View > View Behavior switches a window's kind
  (Command-B browsing, Command-S spatial) and sets the default.  Cards:
  Q-C-0045, Q-C-0050, Q-C-0143.  Test: Misc/t_DSStoreState.m (Q-C-0045),
  `Tests/views.uitest`.
- **S-VIEW-303** An existing window is reused for a folder only when it is of
  the requested kind.  Cards: Q-C-0147.  Test: Viewers/t_FrontWindow.m.
- **S-VIEW-304** A replacement window (kind change) inherits the old frame
  and identity before it is shown, and the old window closes last, so
  nothing flashes at another position.  Cards: Q-C-0140.  Test:
  Viewers/t_FrontWindow.m.
- **S-VIEW-305** One open entry point serves double click, menus, Dock,
  Desktop, services and the bus.  A folder opens a window (growing from the
  source icon when it is visible); other items go to the system; packages
  open as folders when asked; a network service entry mounts instead of
  opening as a folder; a smart folder is raised if already open, else opens
  over the folder it searches.  Cards: Q-C-0132, Q-C-0145, Q-B-0244.  Test:
  Viewers/t_Browsing.m (Q-C-0132); Viewers/t_NeedsWTP.m (others).
- **S-VIEW-306** A window titled for the Trash is titled "Trash", never by
  the hidden folder that holds it; a disk is titled by its own name.  Cards:
  Q-C-0040.  Test: Misc/t_ViewOptionsPanel.m (Trash).
- **S-VIEW-307** Window commands (toolbar and menu) act on the front window
  only; Cycle Windows lists windows front to back without the Desktop and
  panels and raises the backmost.  Cards: Q-B-0099, Q-B-0246.  Test:
  Viewers/t_FrontWindow.m.
- **S-VIEW-308** One view options panel follows the front viewer window.  A
  change applies at once and is written to the folder's records 0.4 s after
  the last change, so a slider drag writes once; moving to another window
  first flushes a pending write to the window it belongs to.  The panel
  shows whether the folder's records hold its settings.  Its place is its
  upper-left corner in pixels plus its width in points; only the width is
  adjustable.  Cards: Q-C-0247, Q-C-0248, Q-C-0249, Q-C-0246, Q-C-0251.  Test:
  Viewers/t_FrontWindow.m (Q-C-0247, Q-C-0251); others missing.

### 4.2 Chrome

- **S-VIEW-309** Toolbar.  One configuration is shared by all browsing
  windows (one stored identifier, so customizing one changes all).  Default
  items: Back and Forward, flexible space, view mode, Look Inside, Action,
  flexible space, Search.  The palette adds Path, New Folder, Delete, Get
  Info, Eject, Connect, Customize, separator, space and flexible space.
  Item identifiers are stored user data and never change.  Cards: Q-C-0128,
  Q-C-0129.  Test: Viewers/t_NeedsWTP.m (Q-C-0128).
- **S-VIEW-310** Toolbar actions go along the responder chain exactly like
  menu items, reaching the window or the application, and are enabled by the
  same validation.  Items revalidate after any change, also one that arrives
  without an event in the window (a menu command, a history step, a
  selection change).  Cards: Q-C-0123, Q-C-0124, Q-C-0092.  Test:
  Viewers/t_NeedsWTP.m.
- **S-VIEW-311** Back is enabled when there is an earlier item, Forward when
  there is a later one; Get Info, Delete and Look Inside need a selection,
  New Folder needs a writable folder.  The search field's text is read from
  the field itself.  The path menu is rebuilt only when the window shows
  another folder, so an open menu is not replaced under the pointer.  Cards:
  Q-C-0125, Q-C-0126.  Test: Viewers/t_NeedsWTP.m.
- **S-VIEW-312** Sidebar.  Sections list places (Desktop, then the home folder,
  then the standard folders that exist; the home folder is always listed),
  disks and network services.  A mount point on the same device as its
  parent is an empty stub and is not listed.  A network mount made outside
  the app is recognized through the system mount table.  Saved searches are
  not folders and never highlight a place.  Option on a place does what
  Option on its Go menu item does.  Network discovery never blocks the
  sidebar.  Cards: Q-C-0067, Q-C-0068, Q-C-0114, Q-C-0116, Q-C-0117,
  Q-C-0120.  Test: Viewers/t_Browsing.m (Q-C-0116), Viewers/t_NeedsWTP.m
  (Q-C-0117, Q-C-0120), `Tests/FileViewer/t_GWSidebarPlaces.m` (white-box).
- **S-VIEW-313** The sidebar changes when disks mount or unmount, when a
  listed folder or an ancestor moves or is removed, and when items change
  inside a mount root; other file operations do not refresh it.  Rows carry
  their decorated state (such as "mounted") computed once per rebuild, never
  inside drawing.  The sidebar width is stored per folder in `bwsp`
  `SidebarWidth`.  Cards: Q-C-0066, Q-C-0113, Q-C-0115, Q-C-0118.  Test:
  Viewers/t_NeedsWTP.m.
- **S-VIEW-314** Path bar.  A compact bar shows the path components, each an
  icon plus its name at its natural width with a small gap, never in equal
  cells.  Visibility is a global setting of all windows ("Show Path Bar").
  Cards: Q-C-0105.  Test: missing.
- **S-VIEW-315** Status bar.  Under the contents: "N items" or "N of M
  selected", followed by ", X available" when the disk reports free space and
  nothing when it does not.  Visibility is global ("Show Status Bar").  It
  tracks the folder: items that appear or vanish without a selection change
  update the count.  With the toolbar hidden the text moves under the title
  bar (E13).  Cards: Q-C-0084, Q-C-0093.  Test: Viewers/t_Browsing.m
  (Q-C-0093); text format missing in Contract.
- **S-VIEW-316** The three bar flags in a folder's `bwsp` are a snapshot of
  the global settings: written, never applied on read (Finder 10.6 ignores
  them).  `ShowToolbar` and `SidebarWidth` are per folder.  Cards: Q-C-0095.
  Test: Viewers/t_ViewStateStore.m.
- **S-VIEW-317** Preview pane.  A pane of fixed width at the right can be
  shown in every view type; showing it never breaks selection or opening,
  whatever the item (empty, unreadable, dangling link, huge).  The window
  lays out content and pane explicitly on every resize and re-tiles the
  browser columns.  Cards: Q-C-0077, Q-C-0081, Q-C-0090.  Test:
  Viewers/t_Browsing.m (Q-C-0081); Viewers/t_NeedsWTP.m (others).
- **S-VIEW-318** Keyboard focus.  A new browsing window gives the keyboard to
  its items.  Cards: Q-C-0091.  Test: Viewers/t_Keyboard.m.
- **S-VIEW-319** Minimum size.  The minimum window size covers the toolbar,
  so a window restored from the store opens at the stored size, not larger.
  Cards: Q-C-0089.  Test: Viewers/t_ViewStateStore.m.
- **S-VIEW-320** The top one-point separator exists in spatial windows only,
  does not catch clicks, and stays pinned to the top on resize.  Cards:
  Q-C-0111.  Test: missing.

### 4.3 Navigation

- **S-VIEW-321** Back and forward history holds at most 20 items by default;
  a stored limit below 4 counts as not chosen.  Items that no longer exist
  are dropped before any step; when the current folder has vanished the next
  item becomes current and the position is clamped; going back and forth
  between two folders collapses to one pair.  Cards: Q-C-0054, Q-C-0055,
  Q-C-0056, Q-C-0057.  Test: missing in Contract
  (`Tests/FileViewer/t_GWNavigationHistory.m` white-box; Misc/t_Navigation.m
  covers keys).
- **S-VIEW-322** Unmounting a volume closes every window that shows the
  mount path or any folder below it.  A folder window whose folder is
  deleted closes or moves to the nearest existing folder per S-VIEW-045.
  Cards: Q-C-0146.  Test: missing.
- **S-VIEW-323** A new window of a folder with no stored place opens down and
  to the right of the key window by a cascade step scaled by the user-space
  scale factor, past any window already at that corner, within the screen.
  Cards: Q-C-0088, Q-C-0159.  Test: Viewers/t_FrontWindow.m.
- **S-VIEW-324** A window beginning to show a folder it has not read before
  reads that folder's records once and hands them to the window, not twice.
  Cards: Q-C-0144.  Test: missing.

### 4.4 Persistence

- **S-VIEW-325** A folder's window and view records (`bwsp`, `icvp`, `lsvp`,
  `vstl`) live in the .DS_Store of its parent, under the folder's name.  The
  parent rule: records under the folder's own name in the parent win over a
  `.` record in the folder's own store; a volume root and the home folder,
  which have no parent record, keep theirs as `.` in their own store;
  when the folder store has nothing, FinderInfo supplies the window bounds
  and view style (0 means icon with no chosen view).  Per-item records (`Iloc`)
  stay in the store of the folder containing the item.  Cards: Q-C-0018,
  Q-C-0019, Q-C-0026, Q-C-0028.  Test: Misc/t_DSStoreState.m,
  Viewers/t_ViewStateStore.m.
- **S-VIEW-326** Read order of view settings: the parent store, then the
  per-volume cache, then defaults; the stored settings win over preferences
  and are re-read before a window is reused and before a view type change.
  Write order: the parent store when writable and policy allows, else the
  per-volume cache (merged with what is there, ghost entries ignored on
  read), and the cache is cleaned on success.  The remainder (such as the
  last selection) goes to user defaults.  A parent that cannot be written
  keeps the cache as the only record (a root, home folder and read-only
  parent included).  Cards: Q-C-0069, Q-C-0083, Q-C-0085, Q-C-0160.  Test:
  Viewers/t_ViewStateStore.m.
- **S-VIEW-327** Legacy per-folder settings migrate once into the store,
  filling only missing fields, then are deleted.  Legacy records
  (`fwi0`, `fwsw`, `icvo`, legacy column array) fill only fields the modern
  records left open and are never written.  Cards: Q-C-0015, Q-C-0027,
  Q-C-0037, Q-C-0070.  Test: Viewers/t_ViewStateStore.m, Misc/t_DSStoreState.m.
- **S-VIEW-328** A save changes only what the user changed.  An icon, list or
  window record, when written, starts from the full default key set Finder
  writes (an icon record missing a required key is ignored by Finder, and a
  record with a view options version other than 0 is ignored), then stored
  values, then ours; an equal value keeps its stored type.  The view style
  `vstl` is written only for "Always open in" or when the folder already had
  one; untouched options and window records without a known frame are not
  written.  Records Workspace does not own survive.  Cards: Q-C-0014,
  Q-C-0020, Q-C-0033, Q-C-0034, Q-C-0036, Q-C-0044, Q-C-0244.  Test:
  Misc/t_DSStoreState.m, Items/t_StoreCarry.m.
- **S-VIEW-329** The stored `WindowBounds` is the whole window with the
  title bar included: origin bottom left, y up, height including the 22
  point title bar, in points, whereas frames inside the app are device
  pixels under the GNUstep scale factor.  One conversion in the Platform
  layer serves read and write at every scale factor.  The path bar and
  status bar flags are snapshots (S-VIEW-316).  Cards: Q-C-0013, Q-C-0021,
  Q-C-0022.  Test: missing in Contract (white-box
  `Tests/FinderViewOptions/t_FinderRecords.m`).
- **S-VIEW-330** What is persisted is the content rectangle (without title bar
  and border), measured from the real window geometry, not a tracked frame
  that can be a few pixels off; restore adds the real frame extents so that
  closing and reopening never makes the window drift or grow.  Only a mapped,
  framed window is saved.  A stored rectangle is moved in from the screen
  edges it hangs over and shrunk only when larger than the screen including
  its title bar.  Cards: Q-C-0100, Q-C-0101, Q-C-0104, Q-C-0071.  Test:
  Viewers/t_ViewStateStore.m (Q-C-0071, Q-C-0100), `Tests/window_placement.uitest`.
- **S-VIEW-331** The same folder opens at the same frame on every open of a
  session, including the first.  Frame extents come from the window manager's
  live `_NET_FRAME_EXTENTS` after framing; when it has not set them (zeros)
  the window waits a bounded time, then falls back to the last known
  extents.  Cards: Q-C-0071, Q-C-0072, Q-C-0097, Q-C-0102.  Test:
  `Tests/window_placement.uitest`.
- **S-VIEW-332** The viewer reloads when another program changes the
  folder's .DS_Store.  Cards: Q-C-0082.  Test: Viewers/t_ViewStateStore.m.
- **S-VIEW-333** The settings key of a viewer encodes the kind of window
  (browsing or spatial), the path, and a uniquing number for extra root
  windows; a legacy key shared by both kinds is read only as a fallback and
  never written.  Cards: Q-C-0110.  Test: missing in Contract.
- **S-VIEW-334** Background picture: stored as an alias record that Finder
  resolves by path (the older path records still written for old Workspace
  versions); the volume name is the mount point name, the name the oracle gives
  for the root volume.  Colour backgrounds are `icvp`
  `backgroundType` 1 with three reals.  Cards: Q-C-0035, Q-C-0046.  Test:
  Viewers (needs WTP, see Items/WTP-NEEDS.md Q-A-0032).

### 4.5 Full screen, activation, animations

- **S-VIEW-335** Full screen (View > Enter Full Screen, Control-Command-F) is
  asked of the window manager through `_NET_WM_STATE_FULLSCREEN`; the app
  never resizes the window itself.  Leaving restores the earlier frame.
  Cards: none in this area (PLAN section 4.1, an inventory example).  Test:
  missing.
- **S-VIEW-336** Revealing a window another application asked for activates
  it through the window manager (`_NET_ACTIVE_WINDOW`), which also restores a
  minimized window; ordering front alone does not raise it above another
  application's windows.  Cards: Q-C-0139.  Test: missing.
- **S-VIEW-337** A window taking the keyboard from the closing key window
  keeps a handover in force until the window manager has left focus alone
  for a while; during it a window refuses the manager's focus offers, so a
  menu command never reaches the wrong window.  Cards: Q-C-0051, Q-C-0052.
  Test: missing in Contract (white-box `Tests/FileViewer/t_GWKeyHandover.m`).
- **S-VIEW-338** Close animation.  A closing window asks the window manager to
  shrink it into its folder's icon in the visible, unminimized window that
  shows it, with the rectangle in root coordinates (top-left origin, whole
  pixels), or to fade when the icon is not visible.  The window and its
  chrome stay alive and unchanged in size until the animation has finished.
  Cards: Q-C-0038, Q-C-0039, Q-C-0099, Q-C-0135, Q-B-0123.  Test: missing.
- **S-VIEW-339** Birth animation.  A window that opens from an icon grows from
  a source rectangle at least 16 by 16 that belongs to that one open request
  only; an open that reuses a window drops it.  The animation property is
  written only when the window manager lists the protocol as supported, is
  on the server before the window maps, uses the platform long type, and
  the window is drawn synchronously once mapped.  The icon is the one the
  user acted on, taken at the request, and the animation plays only after
  the open is committed (after questions), not when it fails or is
  cancelled.  Cards: Q-C-0133, Q-C-0134, Q-C-0142, Q-C-0148, Q-C-0149,
  Q-C-0150, Q-C-0157, Q-C-0158, Q-C-0103, Q-B-0043.  Test:
  missing in Contract (white-box `Tests/FileViewer/t_GWWindowBirthRequest.m`).
- **S-VIEW-340** The folder path is published as a window property so the
  window manager can show a path popup when the title bar is clicked with
  its modifier; navigation requests it writes are read from the connection
  in the run loop, with no polling.  Every viewer window publishes it, and
  publishes it again when it shows another folder; a request names a folder,
  which a spatial window opens in its own window and a browsing window shows
  in place.  Cards: Q-C-0072, Q-C-0075, Q-C-0153.  Test:
  Misc/t_ViewOptionsPanel.m (the property).
- **S-VIEW-341** Rewind (restoring from a snapshot) never overwrites: a
  restored item takes its own name when free, else a numbered name before
  the extension; availability is cheap because it runs on every menu
  validation.  Cards: Q-C-0059, Q-C-0063.  Test: missing in Contract.

### 4.6 Scrollers and layout during resize

- **S-VIEW-342** Resizing a window never makes the scrollers flicker or
  toggle: the decision whether scrollers are needed waits until the content
  view has its real frame, and an icon view that cannot need a horizontal
  scroller never shows one.  Live resizing 800 to 690 to 800 gives no extra
  relayouts that change visibility.  Cards: Q-C-0112, Q-A-0240.  Test:
  missing in Contract (white-box `t_GWViewerIconsViewNoHScroll.m`,
  `t_GWSpatialScrollResize.m`); the perf harness counts relayouts.
- **S-VIEW-343** Scroller autohide is exact at fractional scale factors; no
  slack leaves a scroller visible with nothing to scroll.  Cards: none in
  this area (PLAN section 4.1).  Test: missing.

### 4.7 Item Flow

- **S-VIEW-344** Item Flow (optional build, kept by decision 6) shows a
  carousel over a list.  Keyboard input goes to the list under the carousel
  and the carousel follows the selection; a click turns it; a double click
  opens the front item.  In builds without it, and in spatial windows, a
  stored flow view shows as list view.  Its `vstl` is `Flwv` with the code
  for flow.  Cards: Q-C-0108.  Test: Viewers/t_Keyboard.m (Q-C-0108,
  skips until WTP can set the view type).

Design-away notes (area 4).

- Q-C-0079, Q-C-0080, Q-C-0086, Q-C-0138, Q-C-0140: one window class owned
  by a window controller; no second class that can lack a method, no
  delegate to restore on reuse, no dangling observers because FolderModel
  posts on the main thread.
- Q-C-0092, Q-C-0123, Q-C-0124: toolbar actions use the responder chain
  and validation, and models post the changes that revalidate.
- Q-C-0094: the stored scroll position is applied after the first layout by
  one path, not ordered against other scroll events.
- Q-C-0090, Q-C-0077: explicit tiling of content and pane.
- Q-C-0096, Q-C-0136, Q-C-0137, Q-C-0152, Q-C-0155, Q-C-0156: the Platform
  layer owns window ids, the one persistent X connection, event-driven
  property writes and the stubs for platforms without X11.
- Q-C-0113, Q-C-0115, Q-C-0118, Q-C-0119, Q-C-0066: volume model plus
  FolderModel diffs give the sidebar its changes; no timer defers navigation.
- Q-C-0130: drag target negotiation is owned by the item collection
  controller.
- Q-C-0022: screen metrics are injected through the Platform layer.

External causes kept as isolated Platform workarounds (not designed away):
Q-C-0038, Q-C-0039, Q-C-0051, Q-C-0052, Q-C-0071, Q-C-0088, Q-C-0089,
Q-C-0097, Q-C-0100 to Q-C-0103, Q-C-0106, Q-C-0112, Q-C-0116, Q-C-0121,
Q-C-0122, Q-C-0125, Q-C-0127, Q-C-0134, Q-C-0139, Q-C-0150, Q-C-0158,
Q-C-0167, Q-C-0168, Q-C-0246, Q-C-0250, Q-C-0251.  Their observable rules
are in the sections above; the workaround itself belongs in the Platform
spec and `upstream.md`.

---

## 5. Cards covered and left out

Covered (cited above): Q-A-0030, 0139, 0140, 0153, 0160, 0164 to 0169,
0171 to 0178, 0182, 0183, 0194, 0195, 0208 to 0217, 0222, 0223, 0225, 0231
to 0239, 0240 to 0262, 0279, 0305, 0308; Q-B-0043, 0099, 0102, 0123, 0244,
0246; Q-C-0013 to 0021, 0022, 0026 to 0050, 0051 to 0063, 0066 to 0075,
0077 to 0086, 0088 to 0112, 0113 to 0133, 0134 to 0160, 0243 to 0251.

Left out here because another spec owns them: Q-A-0151, 0152, 0157, 0158,
0159, 0161 to 0163, 0184, 0185, 0197, 0206, 0230, 0306 (drag image,
decoration queue API, selection, double click, spring loading, toolkit
plumbing); Q-B-0021, 0044, 0103, 0124, 0247, 0249, 0252 (Info window, open
and Trash flight animations, window ownership, activation); Q-C-0058, 0061
(Rewind schedule), 0062, 0064, 0065 (dropped), 0076 (duplicate), 0087
(dropped), 0053 (dropped), 0162 to 0166 (volume identity, mount table);
Q-C-0023 to 0025 (record format mapping, owned by the Metadata spec),
Q-C-0031 (reverse-engineered `lsvo`), Q-C-0141 (help text size), Q-C-0151,
Q-C-0154 (Xlib details, Platform spec).

## 6. Decided and open questions

Decided (2026-12-16):

- Size order is folders first, then the largest file, in the icon, list and
  column views alike (S-VIEW-017, S-VIEW-211).
- Clean Up and Clean Up By are one-shot: they move the icons once and change
  neither the stored sort order nor the arrangement.  Only Sort By keeps the
  icons arranged (S-VIEW-016).
- Sort By offers the same keys as Clean Up By (S-VIEW-016).  Dragging an icon
  inside a view whose icons are kept arranged leaves the arrangement on and
  the icon goes back to its place in the order.
- While an arrangement is active, the positions written on close are left
  untouched, so turning the arrangement off brings the manual layout back
  (S-VIEW-015).
- Toolbar identifier strings are stored user data and may be listed in a spec
  as literals, like defaults keys.
- The Platform spec owns the frame conversion; this spec states only the
  observable results (S-VIEW-329 to 331).
- Column view PreviewDisclosureState stays unimplemented, as Finder ignores it
  on read (E31).

Open:

1. Default icon text size and icon size for a folder with no `icvp` are not in
   any card or evidence.  Pick values (Finder: icon 64, text 12 is assumed,
   unmeasured).
2. Arrange Logically has no written spec file in the tree; the description in
   S-VIEW-022 comes from a header comment of our own file.  The Desktop spec
   is to carry the full algorithm.  Not implemented in the rewrite yet
   (T-033 left it for a card of its own).  Proposed detail, to be confirmed:
   roles by name, case ignored, first match wins: machinery (a leading dot,
   CI files such as `.gitlab-ci.yml`), entry (README, NOTES, INSTALL,
   CHANGELOG), preparation (src, source, build files: Makefile, GNUmakefile,
   configure, CMakeLists.txt, meson.build, *.c, *.m, *.h), reference (doc,
   docs, examples, LICENSE, COPYING, *.md, *.txt), main artifact (an
   application, or the item whose name without extension is the folder's),
   everything else secondary.  Entry takes the top row, centred; the main
   artifact the centre of the next row; preparation fills columns to its
   left and reference to its right, top down, in name order; secondary rows
   follow below, centred; machinery takes the rightmost column from the
   bottom up.  The cell grid is the view's own; a label wider than its cell
   leaves the next cell of its row empty; the only variation is a shift by
   one cell chosen by a stable hash (FNV-1a) of folder path and item name,
   applied only where the target cell is free.
5. Rewind (S-VIEW-341) has only its restore rule: no spec names the snapshot
   source (file system snapshots, their mount points or naming) or the
   Rewind window, so it is not implemented (T-033).
3. Full screen (S-VIEW-335) and scroller fractional-scale autohide
   (S-VIEW-343) have no cards yet; they need cards from the PLAN items.
4. Many rules here wait for WTP calls (scroll, mouse events, list columns,
   column query); they are tested once WTP has them.
