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
  neighbouring cells.  On the Desktop it is the same in both directions.
  Folder windows use the old app's wide cells: as wide as twice the icon
  (at least 120) plus 20, as tall as the icon plus 42 or the name plate
  and info line if taller, 140 by 90 at 48 points, the first icon's centre
  94 points in; a stored spacing above the default 54 widens both.  A
  stored grid spacing of 0 means "computed from icon size and text size".
  The options panel offers 54 to 100.  Cards: Q-A-0169, T-040.  Test:
  Viewers/t_FolderLook.m.
- **S-VIEW-349** A folder whose icon record holds no icon size shows the
  app's (`iconsize`, 48 points), not the size of Finder's default record.
  The first change to the folder's icon options writes the size it shows,
  so the look is kept.  The options panel shows the same size.  Cards: T-040.  Test: Viewers/t_FolderLook.m, unit
  `rewrite/Tests/Core/t_FolderViewState.m`, `rewrite/Tests/Core/t_Settings.m`.
- **S-VIEW-002** A cell is tall enough for the name plate (up to two lines)
  plus the item info line at every text size from 10 to 16, so that a name
  never overlaps the icon of the row below.  Cards: none (assertion list
  MI-ICN-55).  Test: unit `rewrite/Tests/Workspace/t_IconLayout.m`.
- **S-VIEW-003** Icons without a saved position fill the grid in reading
  order: left to right, top to bottom.  The Desktop fills column by column
  from the top right; that direction is a property of the grid given by the
  client, not a second algorithm.  Cards: Q-A-0165.  Test: unit `rewrite/Tests/Core/t_CollectionRules.m`.
- **S-VIEW-004** Each icon has a placement mode: automatic (the layout may
  move it when it reflows) or manual (the user placed it, and only the user
  or an arrangement moves it).  Cards: Q-A-0165.  Test: unit `rewrite/Tests/Workspace/t_IconLayout.m`.
- **S-VIEW-005** Automatically placed icons are packed at the plain cell
  width; a long name never widens its cell, it keeps to it (S-VIEW-025).
  Cards: Q-A-0175.  Test: unit `rewrite/Tests/Workspace/t_ViewGaps.m`.
- **S-VIEW-006** When the area is resized, automatically placed icons reflow
  at once; manually placed icons keep their positions.  An area that cannot
  scroll has exactly the size of its holder, so the layout never grows it to
  reach an icon outside.  Cards: Q-A-0173.  Test: unit `rewrite/Tests/Workspace/t_IconLayout.m` (placement and reflow; the holder-sized frame is not).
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
  returns to its old height when it is turned off (E23).  Cards: none.  Test: unit `rewrite/Tests/Workspace/t_IconLayout.m` (folder count, image size line).  The size is read from the file head with `GWImageHeadSize` (PNG, GIF, JPEG, BMP).  Both are read off the main thread, for the items near the viewport only (S-VIEW-424).
- **S-VIEW-009** Icon preview is on by default: an image file draws its own
  thumbnail and a document draws a content preview.  With it off, every file
  draws the document type icon of its type, never a blank generic icon
  (E26).  Cards: none.  Test: unit `rewrite/Tests/Workspace/t_IconLayout.m` (partly).
  Detail (T-040): items that look alike share one cached picture, but the
  root, the home folder, the folders in them and every application bundle
  each keep their own, since the system may draw them as a disk or a
  special folder; none lends its picture to a plain folder.  Test: unit
  `rewrite/Tests/Workspace/t_IconCacheToken.m`.
  Detail (Q-A-0285, Q-A-0287): the icon caches (types, composed label
  dots, custom icons) hold at most 1024 entries each, dropping the ones
  used longest ago first (S-PLAT-653), and are emptied and
  the windows drawn again when a theme is activated.  The pictures held
  elsewhere are fetched again from the new theme at the same time, with no
  polling: the sidebar's rows, the path bar's places, and the Dock's Trash
  and folder tiles (an application's tile keeps its own icon).  Test: unit
  `rewrite/Tests/Workspace/t_IconCacheTheme.m`, `t_SidebarLook.m` (sidebar
  and path bar), `t_DockController.m` (the Dock).
- **S-VIEW-010** Icon images and tag colours arrive after the first paint.
  The rows or cells in view are decorated first and synchronously, bounded to
  one screenful, so the first paint is complete; the rest is decorated in the
  background in visible-first order.  Opening a folder of thousands of
  items must not wait for the icon pipeline.  Cards: Q-A-0235.  Test:
  missing (perf scenario "open a 10k-item folder").
- **S-VIEW-011** A label colour is part of the picture drawn for the item,
  as a dot composited into the icon image, so it costs no second drawing
  pass.  One function (`GWImageWithLabel`) draws a dot with a darker rim at the
  bottom-right corner, 10 points wide and 2 in on a 64-point icon, and still 10
  points wide on a smaller one (a list row's 16-point icon, as the old
  application draws it); the icon, list,
  column and desktop presentations all get it through `GWIconForItem`, which
  caches the composed picture by item, label and size.  Cards: Q-A-0234.
  Test: unit `rewrite/Tests/Workspace/t_LabelDot.m`.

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
  (E25).  Cards: Q-A-0167, Q-A-0166.  Test: unit `rewrite/Tests/Core/t_CollectionRules.m` and `rewrite/Tests/Core/t_IconPlacement.m`.
- **S-VIEW-014** Saved positions are mapped to the nearest cell whenever a
  grid is in force (snap or arrangement fallback).  Two icons may share a
  cell.  Cards: Q-A-0166.  Test: unit `rewrite/Tests/Core/t_IconPlacement.m`.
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
  positions are written to the folder store.  Clean Up is a one-shot action; it does not
  turn on an arrangement.  Cards: Q-A-0174.  Test: unit `rewrite/Tests/Workspace/t_IconLayout.m` (partly),
  Keys/t_DesktopArrange.m (the Desktop: disks first, then by name).
- **S-VIEW-020** Clean Up By does the same by the chosen key (Name, Kind,
  Date Modified, Date Created, Size, Label) after dropping every manual
  position.  With no folder window in front it tidies the Desktop.  Both are
  offered only when an icon view is the target (disabled in list, column and
  Item Flow views), from the View menu and from a window's empty-space
  menu, which acts on the window it was opened in.  Cards: Q-B-0099.  Test:
  missing.
- **S-VIEW-021** On the Desktop, Clean Up orders the root volume first, then
  other mounted volumes, then everything else in the chosen order.  Cards:
  none.  Test: unit `rewrite/Tests/Workspace/t_CleanUpOrder.m`.
- **S-VIEW-022** Arrange Logically is a deterministic, one-shot semantic
  arrangement offered for folder windows in icon view (not for the Desktop).
  It classifies the shown items by role, puts entry material (a README and
  its notes, then examples) in a band at the top, the main artifact centered
  below it, and everything else in one shared grid below that, ordered by
  importance.  Every row is centered on the visible width, all rows share one
  column pitch, and a long label reserves extra empty columns instead of
  widening the pitch.  There is no random or hashed variation: the same items
  in the same view give the same positions.  A source checkout opened for the
  first time is arranged logically before its window first appears.  The full
  algorithm is section 1.6 (S-VIEW-050 to S-VIEW-066).  Cards: Q-C-0073.
  Test: Viewers/t_SpatialWindows.m (Q-C-0073).

### 1.3 Name plates

- **S-VIEW-023** A name is drawn on a plate at the chosen text size: below
  the icon, centred, or to its right.  A title keeps a small margin on the
  left that it must leave free or be shortened: the text is drawn 3 points inside the plate
  (`GWPlateTitleRect`) and the margins count against the plate width, so a long title is
  shortened to leave them.  Cards: Q-A-0308.  Test: unit `rewrite/Tests/Workspace/t_IconLayout.m` (placement; the pixels are not), `rewrite/Tests/Workspace/t_TitleMargin.m`.
- **S-VIEW-024** Titles of icons are shortened to at most two lines.  The
  break is after the last space, hyphen or underscore that keeps the first
  line within the width; when no such character exists the first line takes
  as many characters as fit, at least one, so the name always advances.  A
  second line that is too long loses its middle to an ellipsis, with no space
  before it, so the end of the name still shows.  Below a desktop icon a line
  is at most 114 points wide, so a name keeps to its column.  With "Show
  long names on two lines" off (S-PREF-104) a name below its icon keeps to
  one line, losing its middle to an ellipsis, and the cell holds one line.
  Cards: Q-A-0222, Q-A-0223.  Test: unit `rewrite/Tests/Workspace/t_IconLayout.m`
  and `t_DesktopHit.m`; contract `Shell/t_DesktopLook.m`.
- **S-VIEW-025** Names never overlap.  A name keeps to its cell: below the
  icon a line is at most the cell pitch less 7 points on each side, the
  title margins (S-VIEW-023) included, so neighbouring names, pills
  included, stay apart; beside the icon a line is at most twice the icon
  (at least 120) less 7.  A longer name is broken and shortened as
  S-VIEW-024 says, never drawn into the next cell, at every icon and text
  size, grid spacing and scale.  A selected name shortened on one line
  (long names on one line, S-PREF-104) shows whole on that line, centred
  where it was: its plate grows to the whole name, is drawn after every
  other name over the background put back under it, with its opaque
  selection pill, and a click or band there takes it, as the same plate
  rectangle serves drawing, hit tests and the band.  A selected name on two
  lines keeps its lines.  (The old application lays names out so in
  browsing windows: two lines within the cell, the second shortened in the
  middle, a selected one-line name shown whole over its neighbours; its
  spatial windows ignore a folder's icon size for the grid and let names
  run into neighbouring icons, which is not copied.)  Cards: Q-A-0174 (its
  widening to twice the cell is not what the old application shows, and let
  names overlap).  Test: unit `rewrite/Tests/Workspace/t_IconLabels.m` (the
  recordings folder a user showed, at icon sizes 32 to 128, text sizes 10
  to 16, spacings and both label positions, with pixels of the whole name
  on top), `t_ViewGaps.m`; contract `Viewers/t_IconLabels.m`,
  `Scale/t_ScaledIconLabels.m`.
- **S-VIEW-026** A title is measured once and the measurement reused, since
  icon views redraw labels many times.  A title is measured when its item
  comes near the viewport or a question needs its plate, not when the folder
  opens (S-VIEW-421).  Cards: Q-A-0231.  Test: unit `rewrite/Tests/Workspace/t_IconLayout.m`.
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
  the view height.  Cards: Q-A-0030.  Test: Items/t_StoreLayout.m, unit `rewrite/Tests/Core/t_StoreLayoutRules.m`.
- **S-VIEW-031** Restoring: the position carried by the file itself
  (the FinderInfo `fdLocation`) is read first, then the folder store, then the
  per-volume cache.  A position of (0, 0) in `fdLocation` means "none",
  because Finder writes zero by default.  The per-volume cache is keyed by
  full path, since one file serves the whole volume.  The volume is named by its
  mount point and file system type, never the device number, which changes on
  every insert of a removable medium.  Cards: Q-A-0171, Q-C-0165.
  Test: unit `rewrite/Tests/Core/t_IconPositionPriority.m` (reading;
  writing is S-VIEW-035 a), `rewrite/Tests/Core/t_VolumeCacheKey.m`.
- **S-VIEW-032** Only the first icon claiming a given stored position keeps
  it; later ones fall back to automatic placement so that a store that was
  edited elsewhere does not stack icons.  (Contrast with S-VIEW-013, where a
  grid is in force by the user's choice.)  Cards: none (interop notes).
  Test: unit `rewrite/Tests/Core/t_CollectionRules.m`.
- **S-VIEW-033** A stored position that maps off screen is rescued onto a
  reachable place through one position conversion.  A view that cannot
  scroll drops positions outside its usable area and uses the grid.  The
  usable area is the whole visible view, except on the Desktop where the
  Dock and menu bar strips are excluded so an icon never hides behind them.
  Cards: Q-A-0172, Q-A-0305.  Test: Workspace/t_PositionRescue.m.
- **S-VIEW-034** Position keys are the on-disk names, never the display
  names, so positions survive a change of language.  Entries whose name is not
  a child of the folder are ignored on read and removed on write.  Cards:
  Q-A-0177, Q-C-0017.  Test: Misc/t_DSStoreState.m (ghost entries).
- **S-VIEW-035** When positions are written.  (a) After a drag or Clean Up the
  moved icons' positions are batched: the folder store is updated first, then
  the FinderInfo of each moved file.  (b) A drop that starts a file operation
  records the wanted positions before the operation runs, because the icons
  are created later when the file system change arrives, and they land where
  they were dropped; a rename does the same for the new name at the old
  icon's place, so a renamed icon stays where it was (Keys/t_RenamePlace.m,
  unit `rewrite/Tests/Workspace/t_RenameSession.m`).  (c) On window close the positions written are those the
  layout shows, replacing all stored per-file positions.  (d) A real removal
  forgets the transient position, so a file of the same name created later is
  Items/t_StoreCarry.m (carry), unit `rewrite/Tests/Core/t_IconPositionPriority.m` (a, store then FinderInfo), missing for the drop case (needs WTP).
  Items/t_StoreCarry.m (carry), missing for the drop case (needs WTP).
- **S-VIEW-036** Opening a folder never writes it.  A folder's settings are
  read before they are written so positions stored since the window opened
  survive, and only options the user changed are written.  Cards: Q-C-0098,
  Q-C-0014.  Test: Viewers/t_ViewStateStore.m.
- **S-VIEW-037** An existing position record is patched in place, keeping
  trailing bytes written by another program.  Cards: Q-C-0032.  Test: unit `rewrite/Tests/Core/t_DSStore.m`.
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
  Cards: Q-A-0240, Q-A-0241.  Done for the holder: `GWIconLayout` observes
  the frame of its superview and tiles for its size (a change the viewer
  already tiled for is not laid out again).  The backing-scale change is not
  observed (no such notification in this toolkit's headers).  Test:
  Workspace/t_ViewAbsent.m "S-VIEW-040".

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
- **S-VIEW-045** A view inside a window (a column or an expanded row)
  showing a folder that is removed reloads the nearest folder that still
  exists.  A window whose own folder is removed closes (S-CORE-043), a
  browsing window as well as a spatial one.  Cards: Q-A-0153.  Test: Misc/t_Navigation.m.
- **S-VIEW-046** A drop lands only where it was released and never on window
  chrome (title bar, edge).  Cards: Q-A-0160.  Test: Misc/t_Navigation.m.

### 1.6 Arrange Logically

The rules below are the complete algorithm behind S-VIEW-022.  They are
written so that two implementations give the same positions for the same
folder, view options and window width.  Where the old app behaved
differently and that was judged a bug, the rule states the fixed behavior
and says so.

- **S-VIEW-050** Command.  View > Arrange Logically sits directly after
  Clean Up By and before the separator above Show Sidebar.  The empty-space
  menu of a folder window offers the same item directly after Clean Up By
  and acts on the window it was opened in; the Desktop's empty-space menu
  never offers it.  It has no key equivalent.  From the main menu it acts on
  the folder window in front, resolved as for Clean Up (S-VIEW-020), except
  that it never falls back to the Desktop.  It is enabled only when that
  window shows an icon view; it is disabled for list, column and Item Flow
  views and when no folder window is in front.  It is one-shot: it changes
  neither the sort order nor the stored arrangement value of S-VIEW-015.
  (Bug in the old app, not carried: the item was enabled for any folder
  window, also in list or column view, where choosing it raised an internal
  error and did nothing; with the Desktop in front it acted on some other
  open folder window.)  Cards: none.  Test: unit `rewrite/Tests/Workspace/t_ViewGaps.m` (menu position and no key; enabling and context menu are not).
- **S-VIEW-051** Preconditions.  Nothing happens, and nothing is written,
  when the view shows no items, or when the icon view is narrower or lower
  than 80 points.  The items considered are exactly the items the view
  shows (hidden files only when the view shows them).  Cards: none.  Test: unit `rewrite/Tests/Workspace/t_IconLayout.m`.
- **S-VIEW-052** Name terms used below.  The *name* is the on-disk name,
  never the display name, compared in lower case.  The *extension* is the
  part after the last dot, in lower case; a name with no dot, or whose only
  dot is its first character, has none.  The *stem* is the lower-case name
  without its last dot and extension.  An item is a *folder* when it is a
  directory or a symbolic link to one; every other item is a *file*.
  Cards: none.  Test: unit `rewrite/Tests/Core/t_LogicalArrangement.m`.
- **S-VIEW-053** Role of a folder, first match wins:
  1. an application (a bundle the system opens as an application) is the
     *main artifact* (bug fix: the old app tested folders first, so a real
     application bundle never became the main artifact by kind, only test
     fixtures that were plain files named `*.app` did);
  2. `.github`, `.git`, `.svn`, `.hg`, `.circleci`, `.gitlab`, `.idea`,
     `.vscode`, and (bug fix, see the list of bugs in section 6) any other
     name that starts with a dot: *infrastructure*;
  3. `src`, `source`, `sources`, `lib`, `libs`, `include`, `includes`,
     `library`, `libraries`, `code`, `impl`, `implementation`: *source*;
  4. `docs`, `doc`, `documentation`, `manual`, `manuals`, `guide`,
     `guides`, `reference`, `ref`, `help`, `documents`: *documentation*;
  5. `example`, `examples`, `sample`, `samples`, `demo`, `demos`,
     `tutorial`, `tutorials`: *example*;
  6. `test`, `tests`, `spec`, `specs`, `fixtures`, `snapshots`, `testing`:
     *test*;
  7. `asset`, `assets`, `resources`, `images`, `img`, `icons`, `icon`,
     `fonts`, `sounds`, `audio`, `music`, `themes`, `theme`, `templates`,
     `artwork`, `media`: *asset*;
  8. `util`, `utils`, `utilities`, `tools`, `bin`, `helpers`, `scripts`,
     `tool`: *utility*;
  9. any other folder: *container*.

  The folder lists compare the whole lower-case name.  Cards: none.  Test: unit `rewrite/Tests/Core/t_LogicalArrangement.m`.
- **S-VIEW-054** Role of a file, first match wins:
  1. the extension is `app`, `exe`, `dmg`, `pkg` or `installer`: *main
     artifact*;
  2. the stem is `readme`, or starts with `readme.`, or is one of
     `welcome`, `start`, `start-here`, `getting-started`, `install`,
     `index`, `about`, or starts with `install-`: *entry point* (so
     `index.html` and `install.sh` are entry points);
  3. the stem is one of `license`, `licence`, `copying`, `authors`,
     `contributors`, `contributing`, `history`, `notice`, `copyright`:
     *project metadata*;
  4. the stem is one of `todo`, `changelog`, `changes`, `news`,
     `release-notes`, `faq`, `credits`, `thanks`, `roadmap`,
     `known-issues`: *entry note*;
  5. the name is `gnumakefile`: *main artifact*;
  6. the name is one of `makefile`, `cmakelists.txt`, `package.json`,
     `cargo.toml`, `setup.py`, `configure`, `configure.ac`, `setup`,
     `install.sh`, `build.sh`, `build`, `cmake`; or the extension is `mk`
     or `cmake`; or the extension is `sh` and the stem starts with `build`
     or `setup`: *build*;
  7. the name starts with a dot: *project metadata* for `.env.example`,
     `.editorconfig`, `.envrc`, `.gitmessage`, *infrastructure* for every
     other one;
  8. the extension is one of `c`, `h`, `m`, `mm`, `cpp`, `cc`, `cxx`, `hpp`,
     `swift`, `py`, `rb`, `js`, `ts`, `tsx`, `jsx`, `go`, `rs`, `java`,
     `kt`, `kts`, `scala`, `php`, `pl`, `sh`, `s`, `asm`, `cs`, `m4`, `y`,
     `yy`, `l`, `ll`, `xib`, `nib`: *source*;
  9. the extension is one of `md`, `markdown`, `txt`, `rtf`, `pdf`, `html`,
     `htm`, `tex`, `rst`, `adoc`, `asciidoc`, `info`, `man`:
     *documentation*;
  10. the name ends in `_test`, `-test` or `.test`, or the extension is
      `spec`: *test*;
  11. the extension is one of `png`, `jpg`, `jpeg`, `gif`, `svg`, `ico`,
      `tiff`, `bmp`, `webp`, `heic`, `wav`, `mp3`, `ogg`, `flac`, `aiff`,
      `otf`, `ttf`, `woff`, `woff2`, `css`, `scss`, `less`, `json`, `xml`,
      `yaml`, `yml`, `plist`: *asset*;
  12. anything else: *unknown*.

  Cards: none.  Test: unit `rewrite/Tests/Core/t_LogicalArrangement.m`.
- **S-VIEW-055** Importance of each role, used for ordering: entry point
  1.0, main artifact 1.0, entry note 0.8, source 0.8, documentation 0.75,
  example 0.6, container 0.55, build 0.5, asset 0.5, test 0.45, utility 0.4,
  unknown 0.4, project metadata 0.3, infrastructure 0.15.  Cards: none.
  Test: unit `rewrite/Tests/Core/t_LogicalArrangement.m`.
- **S-VIEW-056** One entry point.  When several items have the entry point
  role, each gets a rank: stem `readme` with extension `md` or `markdown`
  1.0, with no extension 0.9, with `txt` 0.8, with any other extension 0.6;
  stem `welcome`, `start`, `start-here`, `getting-started` or `index` 0.7;
  stem `about`, or a stem starting with `install`, 0.5; anything else (for
  example `readme.de`) 0.0.  The highest rank wins, ties going to the name
  that sorts first by plain character-code comparison of the on-disk
  names.  Every other entry point becomes *documentation* (importance 0.75).
  Cards: none.  Test: unit `rewrite/Tests/Core/t_LogicalArrangement.m`.
- **S-VIEW-057** Main artifacts.  Every item whose stem equals the stem of
  the folder's own name (both in lower case, the folder's stem taken the same
  way) becomes a *main artifact* with importance 1.0, whatever its role was.
  The main row (S-VIEW-058) holds every item that is a main artifact.  When
  there is none, the first *source* item in the view's current item order
  (the folder's sort order, S-VIEW-017) goes to the main row instead,
  keeping its role and importance.  Cards: none.  Test: unit `rewrite/Tests/Core/t_LogicalArrangement.m`.
- **S-VIEW-058** Bands, top to bottom, each starting on a new row:
  1. the entry point (at most one item);
  2. the entry notes;
  3. the examples;
  4. one empty row, only when at least one row was used above;
  5. the main row group (S-VIEW-057);
  6. all other items together in one group: source, build, documentation,
     container, asset, test, utility, unknown, project metadata and
     infrastructure.  There is no left/right split by role; importance
     alone orders them (S-VIEW-061).

  There is no empty row between groups 5 and 6.  A group with no items
  uses no rows.  Cards: none.  Test: unit `rewrite/Tests/Core/t_LogicalArrangement.m`.
- **S-VIEW-059** Grid.  Let S be the icon size of the view (48 when it has
  none) and W the width of the visible content area of the window's icon
  view, measured as if the vertical scroller were always shown (the view's
  own width when that is unknown or under 80).  The column pitch is S + 44
  and the row pitch S + 28.  The usable width is W - 28.  The column count
  is the usable width divided by the pitch, rounded down, at least 1, and
  reduced by one when it is even, so it is always odd.  The grid width is
  column count times pitch, and the grid starts at x = 14 + (usable width -
  grid width) / 2, so the middle column is centered on W / 2.  Columns are
  numbered from 0; the center column is (count - 1) / 2.  The same grid is
  used for every group.  Example: S = 48, W = 500 gives pitch 92 by 76,
  five columns, grid start x = 20, center column 2 at x = 250.  Cards:
  none.  Test: unit `rewrite/Tests/Core/t_LogicalArrangement.m`.
- **S-VIEW-060** Column span of an item.  Measure the full on-disk name on
  one line in the regular system font at the view's text size (13 when it
  has none) and add 16; where no font can be measured, use 8 per character
  plus 24 instead.  The item's width is the larger of the column pitch and
  that value plus 8, but no more than the grid width.  Its span is that
  width divided by the pitch, rounded up, at least 1, raised by one when
  even (so the icon stays on a column line), and at most the column count.
  The extra columns of a span stay empty: a long name overhangs into them
  instead of widening the pitch.  Cards: none.  Test: unit `rewrite/Tests/Core/t_LogicalArrangement.m`.
- **S-VIEW-061** Order and rows within a group.  The items of a group are
  ordered by: files before folders; then the larger span first; then the
  higher importance first; then the on-disk name by plain character-code
  comparison.  Rows are then filled greedily in that order: a row takes
  items while they are of the same kind (file or folder) as its first item
  and while (items in the row + 1) times the largest span in the row,
  counting the candidate, is no more than the column count.  Every item in
  a row takes the row's largest span, so spacing within a row is even.  A
  row never mixes files and folders.  Cards: none.  Test: unit `rewrite/Tests/Core/t_LogicalArrangement.m`.
- **S-VIEW-062** Placing a row.  Let n be the number of items in the row,
  s the shared span and the row span n times s.  When the row span is odd,
  the items take adjacent blocks of s columns, the first block starting at
  column center - (row span - 1) / 2.  When it is even (n even), the first
  n / 2 items take adjacent blocks starting at column center - row span / 2,
  the center column stays empty, and the other n / 2 items take adjacent
  blocks starting at center + 1.  An item's center is x = grid start +
  (middle column of its block + 0.5) times pitch, and y = 14 + (row index +
  0.5) times row pitch, where row index counts from 0 at the top of the
  view (y grows downward, as the stored positions do, S-VIEW-030).  Cards:
  none.  Test: unit `rewrite/Tests/Core/t_LogicalArrangement.m`.
- **S-VIEW-063** No variation.  The positions depend only on the shown
  items, their kinds and names, the folder name, the view's icon size, text
  size and font metrics, the visible width, and (for the fallback of
  S-VIEW-057 only) the view's item order.  No hash, random value or time
  enters the result.  (The header of the old implementation promised a
  stable hash of folder path and item name, and S-VIEW-022 repeated it; the
  old code never used one.)  Cards: none.  Test: unit `rewrite/Tests/Core/t_LogicalArrangement.m`.
- **S-VIEW-064** Applying and storing.  Every shown icon takes its computed
  center and becomes manually placed (S-VIEW-004).  The positions are
  written like a Clean Up (S-VIEW-035 a): one batch per folder, the folder
  store first, then the FinderInfo of each item; stored coordinates are
  whole points, truncated toward zero (test: `t_IconPositionPriority.m`).  The icons move with the Clean Up
  animation (0.35 s, ease in and out) from where they were.  Decided:
  when an arrangement is in force (S-VIEW-015,
  S-VIEW-016), Arrange Logically first sets it to none, so the result shows;
  the old app wrote the new positions while the arrangement kept the icons
  where they were, so nothing visibly happened.  Cards: none.  Test: unit `rewrite/Tests/Core/t_LogicalArrangement.m` (positions; applying and animating are not).
- **S-VIEW-065** Labels.  Before the positions are written, the chosen entry
  point (S-VIEW-056) gets the Green label (Finder color number 2) and every
  item whose name is `gnumakefile` gets the Blue label (Finder color number
  4), each stored both in the item's FinderInfo and in the folder store's
  label record, and drawn at once.  Existing labels of those items are
  replaced.  This changes user data beyond positions; it is kept because
  the user asked for the arrangement by its command (decided, section 6),
  and never happens on the first open of S-VIEW-066.  Cards: none.  Test: unit `rewrite/Tests/Workspace/t_IconLayout.m` and `rewrite/Tests/Core/t_LogicalArrangement.m`.
- **S-VIEW-066** First open of a source checkout.  When a folder window
  opens with no stored window frame for its folder, the window's view is an
  icon view, the folder holds a directory named `.git` (a `.git` file, as in
  a worktree or submodule, does not count), and none of its shown icons has
  a stored or user-given position, the folder is arranged logically before
  the window first appears, without animation, so it looks as if it had
  always been arranged.  Any other folder opens with the normal automatic
  placement.  This arrangement only lays the icons out: it writes no
  positions and sets no labels (S-VIEW-036, decided in section 6); the old
  app wrote both as a side effect of opening.  Cards: Q-C-0073.  Test: Viewers/t_SpatialWindows.m
  (Q-C-0073, frame only).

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
  name are left out of the stored order.  The Kind column names the kind as
  the old application does (measured on it): by the name's extension from
  one table in GWItem (Plain Text Document, Rich Text Document, TIFF Image,
  WAV Audio, Compressed Archive for every compressed archive...), a
  document package such as Doc.rtfd by the document it holds, an
  application folder Application, any other package Package, else Folder,
  Executable or Document.  Test: unit `rewrite/Tests/Core/t_ItemInfo.m`,
  Viewers/t_ListParity.m.  Cards: Q-A-0260.  Test: Items
  (`Tests/FSNodeListView` white-box); contract missing.
- **S-VIEW-102** Name is always the first column at the left edge, cannot be
  hidden, and cannot be dragged away from the left edge: dropping another
  column to its left puts it second, and dragging Name away puts it back.
  A reorder renumbers all columns, visible or not, as one contiguous order
  (E21).  Cards: Q-A-0245.  Test: Items/t_NeedsWTP.m (needs list columns).
- **S-VIEW-103** A hidden column keeps its place in the column order, its
  width and its own sort direction.  It comes back with them.  Cards:
  Q-C-0049.  Test: Misc/t_DSStoreState.m, unit `rewrite/Tests/Workspace/t_ListColumnLayout.m`.
- **S-VIEW-104** Applying stored list options happens in a fixed order:
  visibility, order, sort, widths, text size, icon size, relative dates,
  calculate all sizes, so the sort column is a visible one when it is applied.
  Applying stored options announces no user change; only a user's own change
  is announced and stored.  Cards: Q-C-0043, Q-A-0259.  Test: unit `rewrite/Tests/Workspace/t_ListColumnLayout.m` (announcement and a hidden sort column; the apply order is moot since the layout takes one dictionary).
- **S-VIEW-105** When the width of the list changes, the columns the user has
  not resized are refitted from their default widths and the room gained goes
  to the flexible columns; a folder with no column data of its own shows all
  default columns when they fit.  A user-set width is kept.  Cards: Q-A-0244.
  Test: unit `rewrite/Tests/Workspace/t_ListColumnLayout.m`.
  Detail (T-040): a folder with no columns of its own shows Name 201, Date
  Modified 126, Size 90, Kind 101 and Description 100 points wide, in that
  order; the last column shown takes the room left.  Description is not a
  column of the stored format's defaults: it shows the item's comment,
  blank when there is none, and is stored only when the user's change
  writes all the columns.  Test: Viewers/t_FolderLook.m.
- **S-VIEW-106** A column header click sorts; a header drag that reorders
  columns does not.  The sort happens on click, not on mouse down.  Cards:
  Q-A-0257.  Test: Items/t_NeedsWTP.m.
- **S-VIEW-107** The sort column's header shows an arrow, up for ascending,
  down for descending, drawn by the list itself.  Cards: Q-A-0242.  Test:
  missing (pixel golden).
- **S-VIEW-108** The Size column is never truncated: it keeps room for the
  longest size: the column is never narrower than the widest size text
  plus its insets, whatever width is stored.  The widest is that of the
  rows shown so far in this folder (those on screen and a screen each way,
  once their size is read, S-VIEW-128), so the column may grow as the list
  is scrolled and never shrinks until the window shows another folder: no
  folder has all its sizes measured to be opened.  Cards: Q-A-0248.  Test:
  unit `rewrite/Tests/Workspace/t_ListColumnLayout.m`.

### 2.2 Sorting

- **S-VIEW-109** The list sorts by Name, ascending, at first.  Every column
  remembers its own direction.  The first click on a column sorts it in its
  default direction: ascending for name, kind, label, version and comments;
  descending (newest or largest first) for the three dates and size.  A
  further click on the sorted column reverses it.  Leaving a column keeps the
  direction it had while the window shows the folder; the column the folder
  came sorted by counts as sorted in it.  When the window shows a folder anew
  (opened again, or another folder in a browsing window), the first click on
  any other column takes its default direction again, whatever direction the
  folder's store holds for it (measured on the old application).  A click on
  a column title shows the top of the list, keeps the selection and does not
  scroll to it.  The stored `ascending` value is literal (E20).  View >
  Sort By marks the key the list is sorted by, and in a column view its sort
  key (Name when none is chosen); choosing a key in the list sorts it by that
  column, a column that is no key (Version, say) marks nothing.  Cards:
  Q-A-0249.  Test: Items/t_NeedsWTP.m, Viewers/t_ListParity.m,
  Viewers/t_ListHeaderSort.m, unit `rewrite/Tests/Workspace/t_ListColumnLayout.m`.
- **S-VIEW-110** Hiding the sort column sorts by Name in the direction Name
  last had; the hidden column keeps its own direction.  Cards: none (E20).
  Test: unit `rewrite/Tests/Workspace/t_ListColumnLayout.m`.
- **S-VIEW-111** Rows with equal sort values keep a stable order by name, in
  either direction.  Label sorts as in S-VIEW-017 and reverses exactly.
  Cards: Q-A-0252, Q-A-0251.  Test: unit `rewrite/Tests/Core/t_ItemOrderQuirks.m` and `rewrite/Tests/Core/t_Sort.m`.
- **S-VIEW-112** The selection is kept by item identity across a sort, so the
  same items stay selected after rows move.  Cards: Q-A-0256.  Test: unit `rewrite/Tests/Core/t_Selection.m`.
- **S-VIEW-113** Rows move only after the numbers they depend on have
  arrived; a batch of arrivals during a mouse drag reports the new order once
  the drag settles, so rows do not reshuffle under the pointer.  Cards:
  Q-A-0246.  Test: unit `rewrite/Tests/Workspace/t_ListColumnLayout.m` (the deferral while a button is held is not).

### 2.3 Rows, text and icons

- **S-VIEW-114** Row height is the text size plus 7 with 16-point icons (10 to
  16 gives 17 to 23), and 39 for every text size with 32-point icons.  A text
  size larger than the icon needs makes the rows taller by the same rule.
  List icon sizes are 16 and 32 only.  Cards: Q-A-0247.  Test: unit `rewrite/Tests/Workspace/t_ListColumnLayout.m`.
- **S-VIEW-115** The text size is 10 to 16 and applies to every column's cell.
  The Label column shows the localized label name (no label shows "--"), the
  Comments and Version columns show "--" when empty, a package's version is
  its short version string, else its build version.  Cards: none (E22,
  E24).  Test: unit `rewrite/Tests/Workspace/t_ListColumnLayout.m` (version cell, text size clamp).
- **S-VIEW-116** Icon and tag colour come later through the same
  decoration queue as in the icon view (S-CORE-027): the list and column
  views draw the plain picture and are redrawn when the queue has read the
  item.  A list row whose item is not read yet shows its name as the folder
  lists it, its kind and the plain picture; the size, date, label, version
  and comments cells stay empty until the queue has read it, and then that
  row alone is drawn again.  Cards: Q-A-0255, Q-A-0235.  Test: unit
  `rewrite/Tests/Core/t_DecorationQueue.m`,
  `rewrite/Tests/Workspace/t_ListVirtual.m`.
- **S-VIEW-117** A right click on an unselected row makes it the only
  selection before the menu is built; Control-click is the context menu.  A
  drag from a row's Name column drags the item, whether it was selected or
  not.  A drag that starts in another column selects the rows it passes over,
  and one that starts below the rows is a selection band: a list row is as wide
  as the window, so dragging is how a range is picked (the old app does the
  same).  Cards: Q-C-0109, Q-C-0167, Q-A-0258.  Test: Viewers/t_Browsing.m
  (Q-C-0167), Viewers/t_ListSweep.m, Workspace/t_ItemCollection.m;
  Viewers/t_NeedsWTP.m (Q-C-0109).
  Multiple selection in the list, measured on the old application with the
  real pointer: a plain click selects one row and sets the anchor, also on
  the one selected row; Command-click toggles a row and moves the anchor
  there, even when it takes the row out; Shift-click selects the rows from
  the anchor to the clicked one in the order shown and replaces the range
  the last Shift-click added, so a shorter range gives rows up again, and
  leaves rows selected apart from it alone; Shift with Up or Down moves the
  end of that range; type-ahead selects only the row it finds and makes it
  the anchor; a band from the empty space below the rows selects only the
  rows it crosses, with Shift or Command it adds them.  A file added or
  removed, another sort and a folder expanded keep the selection, the anchor
  and the last range with their items (S-CORE-053); the range is taken in
  the order on screen, never in the folder's own order.  The old application
  loses the anchor when a file is added.  Test: Viewers/t_ListSelection.m,
  unit `rewrite/Tests/Core/t_Selection.m`, `Workspace/t_ItemCollection.m`.
- **S-VIEW-127** Look of the list (T-040, from the old application).  The
  column titles are the scroll view's header, 17 points tall, drawn with the
  theme's table header cells, the sort column's cell highlighted with its
  arrow 5 points from the right edge; the vertical scroller starts below
  the header and the corner above it is the theme's.  Rows are 19 points
  tall at the default text size (S-VIEW-114) and alternate the theme's
  row colors down to the bottom of the view, empty rows included.  The
  name's icon starts 27 points into the column (one indent further per
  level, the disclosure triangle left of it), its text 7 points after the
  icon; the other columns' text starts 14 points in; sizes end 13 points
  before the column's right edge.  Each title starts a point left of its
  cells' text (Name's two points), and the Size title ends 17 points
  before the edge.  A list that fits the width never shows a horizontal
  scroller, also once the vertical scroller appears.  Cards: none.  Test:
  Viewers/t_FolderLook.m.

- **S-VIEW-128** The list makes nothing per row to show a folder, whatever
  its size.  A row's place is its number in the sorted rows times the row
  height, so hit testing, the band, the arrow keys and the rows in a
  rectangle are arithmetic.  Only the rows on screen and one screen above
  and below are asked of the decoration queue (the ones on screen first);
  what was asked for rows that scrolled away unread is taken back.  Only
  rows that were drawn keep their cell texts, and lose them when they leave
  that range.  A change of the folder keeps the rows sorted by placing the
  items that came or changed with a binary search (the model hands
  unchanged items over as the same objects), and draws again only the rows
  on screen that now show something else; a file that comes or goes out of
  sight draws nothing.  A selection change draws the rows whose selection
  changed.  Plain text (space to tilde) that fits its cell is drawn from a
  table of the glyphs and advances the toolkit's layout gives the font,
  with no layout made per string; it comes out pixel for pixel as the
  toolkit's string drawing draws it, and all other text is drawn by the
  toolkit.  The row of an item is found in a table of the rows; an item
  that is another object than the row's (or is shown no more) is found by
  its name in a second table, never by a walk over all rows per question.
  Cards: none (performance, PERF-04 to PERF-06, PERF-23).  Test:
  unit `rewrite/Tests/Workspace/t_ListVirtual.m` (counts of reads, requests,
  texts made, rows drawn and comparisons; a pixel comparison of both ways
  of drawing text).

### 2.4 Dates

- **S-VIEW-118** Dates are relative by default, as in the old app (the list
  option "use relative dates" is on until the user turns it off): a short date
  and time in the user's language without seconds or weekday, and with relative
  dates off the plain form for every date.  With relative dates on, today
  reads "Today" plus the time, yesterday "Yesterday" plus the time (the words
  come from the localization), and every other date, including future
  dates, the plain short form.  Date and time are joined by a space, never
  a comma, as the old app shows them.  The three date columns share the
  wording (E22).  The column view's preview lines are never relative: they
  show the plain form, as the old app's do (S-VIEW-214).  Cards:
  T-040.  Test: unit `rewrite/Tests/Core/t_CollectionRules.m`,
  `rewrite/Tests/Core/t_FolderViewState.m` (the default), Viewers/t_ListParity.m.
- **S-VIEW-119** A date cell too narrow for its text drops the time first,
  then shows the numeric short date (`GWDateTextFitting`, used where the
  list draws dates).  Cards: Q-A-0233, Q-A-0232.  Test: unit
  `rewrite/Tests/Core/t_CollectionRules.m`.
- **S-VIEW-120** Date Last Opened shows the last use date when one exists
  and otherwise the best equivalent the platform has (access time).  The
  column sorts newest first, like the other dates.  Cards: none.  Test:
  Viewers/t_ListView.m, unit `rewrite/Tests/Core/t_ListSupport.m`.

### 2.5 Sizes

- **S-VIEW-121** Sizes are base 10 and mean the space the item takes:
  "Zero bytes" for none, like an empty count, bytes below 1000, then KB
  without a fraction, MB and larger with one decimal when below 10 and not
  .0 ("4 KB", "1 MB", "5.5 MB" with the language's decimal separator)
  (E23).  KB are rounded, so one 4096 byte block reads "4 KB".  The list's
  Size column and a folder's calculated size use the space taken (disk
  blocks); sorting files by size uses their length, as the old app does.
  Cards: none.  Test: unit `rewrite/Tests/Core/t_CollectionRules.m`,
  `t_ListSupport.m`; Viewers/t_ListParity.m, Items/t_FolderModel.m.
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
  as empty.  That order is a sort by one key per item like the others: each
  folder's size is asked once, not at every comparison.  Each walk carries a generation; a result of an older one is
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
  Test: unit `rewrite/Tests/Core/t_ItemOrderQuirks.m`.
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
  A folder's row ends in a disclosure triangle, the same shape as the list's.
  Cards: Q-A-0213.  Test: Items/t_NeedsWTP.m (needs column query).
  Drops go onto a folder row of any column, or into the folder a column
  lists; the empty columns past the last take none (S-CORE-090).  Test:
  Viewers/t_ColumnDrop.m.
- **S-VIEW-202** A column is 205 wide by default and widths are whole points,
  never below 100.  Columns do not stretch to fill the view; empty columns
  fill the remaining space.  The column at the right edge is cut off, not
  squeezed, and the deepest column is scrolled into view whole.  Cards:
  Q-A-0211.  Test: unit `rewrite/Tests/Workspace/t_ListColumnLayout.m` (width limits).
  Detail (T-040): a row's icon starts 3 points into its column, its name 7
  points after the icon; columns that fit the width show no horizontal
  scroller, also once a vertical one appears.  Test: Viewers/t_FolderLook.m.
  Each column scrolls on its own with its own scroller: a folder selected
  low in a long column shows its contents from the top in the next column,
  and a column scrolls only to bring a newly highlighted row into view.
  Test: Viewers/t_ColumnScroll.m, unit `rewrite/Tests/Workspace/t_ListColumnLayout.m`.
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
  fetched once per item during the sort.  Cards: Q-A-0236.  Test: unit `rewrite/Tests/Core/t_ViewRows.m` (the stat count itself is perf).
- **S-VIEW-206** Selection changes apply to the column only when they differ
  from the model's.  Cards: Q-A-0237.  `GWColumnLayout refreshSelection`
  rebuilds the columns only when the selected paths differ from the ones
  shown, else it redraws.  Test: Workspace/t_ViewAbsent.m "S-VIEW-206".
- **S-VIEW-207** Items appear and vanish in place as the folder changes, each
  taking its place in the arrangement.  Cards: none (MI-CLM-52).  Test:
  missing.
- **S-VIEW-208** A column's item can be found by path across all loaded
  columns, because one browser shows many folders; the Trash flight uses this
  when other code passes paths.  Cards: Q-A-0216.  Test:
  Items/t_NeedsWTP.m.
- **S-VIEW-430** A column costs what it shows.  A column is the folder's
  items in the view's order and nothing else: the place of a row is its
  index times the row height, the item at a point is found by dividing, and
  the row of an item by halving the rows.  No path, identity or table is
  made per row.  A folder whose model keeps the view's order shows the
  model's own array, unsorted and uncopied.  Only rows in sight, and a
  screen of them each way, are read for their looks, and a row that was
  read repaints alone.  A selection change (an arrow key, a typed name)
  rebuilds only the column after the window's folder; the columns before it
  are not read, sorted or measured again.  A change in a folder is applied
  to its column: rows that went are taken out and new ones put at their
  place, without sorting the column again.  Cards: none (performance).
  Test: unit `rewrite/Tests/Workspace/t_ColumnCost.m`.

### 3.2 Options

- **S-VIEW-209** The options are global in the application's defaults, one
  key each, written typed (integer, boolean, four-character code string) and
  only when changed: text size, show icons, show icon preview, show preview
  column, arrange by, column width.  Each setter writes only its own key,
  so a default can still change later.  A change applies to every column
  view at once and is announced once; a change made in the defaults from
  outside is taken over (each viewer compares the options it applied).
  `GWSetColumnViewDefault` writes only a changed value.  Cards: Q-A-0208,
  Q-A-0210, Q-C-0243.  Test: unit `rewrite/Tests/Workspace/t_ColumnOptionQuirks.m`.
- **S-VIEW-210** Text size is 10 to 16, default 12; icons, icon preview and
  the preview column are on by default; columns are 205 wide; arranged by
  name (E30).  Cards: Q-A-0209.  Test: unit `rewrite/Tests/Workspace/t_ColumnOptionQuirks.m` and `rewrite/Tests/Workspace/t_ListColumnLayout.m`.
- **S-VIEW-211** Arrange By codes are `dnam` (name), `modd` (date modified),
  `ascd` (date created), `phys` (size), `kipl` (kind), `labl` (label); "none"
  (the folder's own order) exists only in Workspace.  In column view, size
  puts folders first and the largest first, as in every other view
  (S-VIEW-017), although Finder puts the smallest first (E31).  The column
  width has its own key (`GWColumnViewWidth`, 205).  Never set, the
  arrangement is `dnam` and the pop-up shows Name, as the old application's
  does (the columns are in name order either way).  Cards: none.  Test: unit `rewrite/Tests/Workspace/t_ColumnOptionQuirks.m`
  (codes); size order in `rewrite/Tests/Core/t_FolderModel.m`.
- **S-VIEW-212** Column view icon preview off draws type icons, as in
  S-VIEW-009; Finder greys the option out while icons are off.  Cards: none.
  Test: unit `rewrite/Tests/Workspace/t_ViewGaps.m`.
- **S-VIEW-213** The per-folder state is only the view style (`vstl` = `clmv`
  in the parent store) and the window record (`bwsp`).  No selected path or
  column scroll offset is stored per folder.  Cards: none (E33, E34).  Test:
  Misc/t_DSStoreState.m (Q-C-0027 and related).

### 3.3 Preview column

- **S-VIEW-214** The preview column shows the provider's preview view when
  one exists, otherwise the file's large icon, and under it Name, Kind, Size,
  Created and Modified.  A provider's view is built for one frame and never
  resized: a new size asks for a new view.  A selected folder gets its own
  column instead; a package (S-CORE-112: an application, a bundle and so
  on) is one item, as a file is, and gets the preview column, no
  disclosure triangle, and Right does not go into it, as on the old
  application.  Each fact has its title in gray before it ("Name:" with
  the whole file name), and the dates are absolute, the short date and
  time.  A text file's page uses type large enough to read.  Cards:
  Q-A-0213, Q-A-0214.  Test: unit `rewrite/Tests/Workspace/t_ListColumnLayout.m` (the column of a folder, a file or an application; the provider's view is not built yet), `rewrite/Tests/Workspace/t_LookInsideFacts.m` (the page); contract `Viewers/t_ColumnPackages.m`.
- **S-VIEW-215** The show-preview setting of the window's inspector pane is
  remembered per view type (icons, list, columns).  Cards: Q-C-0074.  Test:
  Viewers/t_ViewStateStore.m.

### 3.4 Keyboard

- **S-VIEW-216** Arrow keys move the selection through the current column,
  Right opens the selected folder's column or moves into the preview, Left
  goes up a column, and typing selects by name in the column that holds the
  keyboard.  A window that has just opened and has not been clicked gives
  the keyboard to its items.  Cards: Q-C-0091, Q-C-0131.  Test:
  Viewers/t_Keyboard.m.  With nothing selected Right selects the first item
  and Left does nothing; Escape leaves the selection alone (S-CORE-066,
  S-CORE-099).  Test: Keys/t_KeyRules.m.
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
  (Command-B browsing, Command-S spatial) and leaves the default alone, so a
  folder without a stored flag still opens in the default kind; only Set
  Browsing as Default and Set Spatial as Default change it.  Cards:
  Q-C-0045, Q-C-0050, Q-C-0143.  Test: Misc/t_DSStoreState.m (Q-C-0045),
  Viewers/t_FrontWindow.m (the switch keeps the default), `Tests/views.uitest`.
- **S-VIEW-303** An existing window is reused for a folder only when it is of
  the requested kind.  Cards: Q-C-0147.  Test: Viewers/t_FrontWindow.m.
- **S-VIEW-304** A replacement window (kind change) inherits the old frame
  and identity before it is shown, and the old window closes last, so
  nothing flashes at another position.  The old window leaves the screen
  just before the replacement shows, so the focus it held has moved on when
  the replacement maps and the replacement is key, whatever lies under the
  pointer.  It also keeps the items
  selected in the window it replaces (Viewers/t_ViewSwitchParity.m).  The
  replacement's ShowToolbar is written when it closes even if nothing else
  changed, so a window switched and closed at once opens as the chosen kind
  again (Viewers/t_ViewToggles.m, unit `rewrite/Tests/Core/t_FolderViewState.m`).
  Cards: Q-C-0140.  Test:
  Viewers/t_FrontWindow.m.  View > Hide Toolbar is a kind change of another
  sort, measured on the old application: the window turns into a spatial
  window of the same folder and View > Show Toolbar (the item's title in a
  spatial window) turns it into a browsing window again, for that window
  only; the default kind (S-VIEW-302) stays.  The new window does not take the
  old window's live frame.  It opens where the folder's record (`bwsp`
  WindowBounds, shared by both kinds) held the window when the switch began,
  moved onto the free screen area if it overhangs, else at the default place
  of its kind (spatial 516 by 322 points with its title bar at 100, 100 from
  the top left, browsing 860 by 622 at 100, 32); the old window writes its own
  frame only after that, so Hide then Show Toolbar returns a browsing window
  to where it was and a window moved shortly before the switch may come
  back where the record still had it.  In the spatial window Show Sidebar is
  dimmed and keeps its mark, Customize Toolbar... is dimmed, and Show Path
  Bar keeps the global setting's mark although no path bar is shown;
  choosing it there changes the setting for browsing windows.  The status line
  is shown.  The record's `ShowToolbar` is 0 once the spatial window has
  written it.  Test: Viewers/t_ToolbarCustomize.m (default size, menu items,
  and Show Toolbar bringing a browsing window back).
- **S-VIEW-305** One open entry point serves double click, menus, Dock,
  Desktop, services and the bus.  A folder opens a window (growing from the
  source icon when it is visible); other items go to the system; packages
  open as folders when asked; a network service entry mounts instead of
  opening as a folder; a smart folder is raised if already open, else opens
  over the folder it searches.  Cards: Q-C-0132, Q-C-0145, Q-B-0244.  Test:
  Viewers/t_Browsing.m (Q-C-0132); Viewers/t_NeedsWTP.m (others).
- **S-VIEW-306** A window titled for the Trash is titled "Trash", never by
  the hidden folder that holds it; a disk is titled by its own name.  Its
  window has a "Trash" bar over the items with an Empty button, on while the
  Trash holds anything, which asks the question of Empty Trash; its path bar
  names the folder "Trash" with the Trash picture.  Open, Duplicate, Make
  Alias and New Folder are dimmed there; Cut, Copy and Open as Folder (for a
  folder) stay, and Delete Immediately too (S-OPS-405).  Cards: Q-C-0040.
  The root disk's window carries the disk's name, as its Desktop icon does.
  Test: Misc/t_ViewOptionsPanel.m (Trash), Viewers/t_WindowParity.m (root),
  Shell/t_ParityMenus.m, unit
  `rewrite/Tests/Workspace/t_SidebarLook.m`.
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

- **S-VIEW-309** Toolbar.  The toolkit's toolbar (identifier
  `GWBrowsingViewerToolbar`, customizable, the choice stored by the toolkit
  under the defaults key `NSToolbar Config GWBrowsingViewerToolbar` of the
  application domain: `items`, `displayMode`, `sizeMode`, `isVisible`).  One
  configuration is shared by all browsing windows, open ones included, so
  customizing one changes all; a spatial window has none.  Default items:
  Back and Forward, flexible space, view mode, Look Inside, Action, flexible
  space, Search.  The palette, in this order, offers Back/Forward, Path, View,
  Action, Eject, Customize, New Folder, Delete, Connect, Get Info, Search,
  Look Inside, separator, space and flexible space; items are dragged in,
  within the bar and out of it, and the palette has the display mode, the
  small size and Reset.  View > Customize Toolbar... opens the palette and is
  enabled only while the front window shows a toolbar (dimmed with no folder
  window, with a spatial window and while the toolbar is hidden).  Path
  pulls down the folders up to the root, Delete moves the selection to the
  Trash, Eject ejects disks among the selection, Connect is Go > Connect to
  Server....  Path, New Folder, Delete, Connect and Get Info are bordered
  picture buttons like Look Inside and Action, with the old application's
  16-point pictures drawn at their size (`GWToolbarPath`, `...NewFolder`,
  `...Delete`, `...Connect`, `...GetInfo`) and 44, 58, 40, 40 and 40 points
  wide, 22 high; Eject is 40 wide.  The Search field is 97 points wide in the
  palette and grows to 240 in a wide window.  The window labels Back and
  Forward "Back" (a wider label would widen the item), the palette
  "Back/Forward"; Get Info needs a selection.  A stored display mode is kept
  at the next start (the default is Icon Only).  Item identifiers (`GWToolbarBackForwardItem`, `...PathItem`,
  `...ViewModeItem`, `...ActionItem`, `...EjectItem`, `...NewFolderItem`,
  `...DeleteItem`, `...ConnectItem`, `...GetInfoItem`, `...SearchItem`,
  `...LookInsideItem` and the toolkit's standard ones) are stored user data
  and never change.  Cards: Q-C-0128, Q-C-0129.  Tests: Workspace/t_ToolbarConfig.m,
  Viewers/t_ToolbarCustomize.m (the palette's dragging is not reachable
  over WTP: Viewers/t_NeedsWTP.m).
- **S-VIEW-347** The toolbar looks like the old app's: 41 points tall,
  drawn with the theme's toolbar gradient; Back and Forward one segmented
  control of 28-point picture segments 10 points from the left; the view
  control a segmented control of pictures that shows the current view;
  Look Inside and Action 57-point picture buttons; the three centred
  between, 20 points apart; a 240-point search field 11 points from the
  right.  Cards: T-040.  Test: Viewers/t_FolderLook.m.
- **S-VIEW-310** Toolbar actions go along the responder chain exactly like
  menu items, reaching the window or the application, and are enabled by the
  same validation.  Items revalidate after any change, also one that arrives
  without an event in the window (a menu command, a history step, a
  selection change).  Menus are validated on every event, so validation
  answers from what is already known (whether the folder can be written, or
  takes items as S-VIEW-311 says, as of its last listing, the selected items' kind and alias flag) and does not
  wait for the disk.  Cards: Q-C-0123, Q-C-0124, Q-C-0092.  Test:
  Viewers/t_NeedsWTP.m, Viewers/t_Validation.m, unit
  `rewrite/Tests/Core/t_FolderModel.m`, `rewrite/Tests/Workspace/t_ItemCollection.m`.
- **S-VIEW-311** Back is enabled when there is an earlier item, Forward when
  there is a later one; Get Info, Delete and Look Inside need a selection,
  New Folder needs a folder that takes items: a writable one, or one an
  administrator could change (S-OPS-012).  The search field's text is read from
  the field itself.  The path menu is rebuilt only when the window shows
  another folder, so an open menu is not replaced under the pointer.  The
  Action button and the Path button open their menus when the mouse goes
  down, with the menu's top left corner at the pointer and the button shown
  pressed while it is open; the menu stays open when the button is released
  (measured on the old application for both).  The Path menu lists the
  folder and each folder above it up to the root, each with its small
  picture, the root as "System Disk".
  The menu is always New Folder, Open, separator, Move to Trash, separator,
  Get Info, Compress (Compress "name" for one item, Compress N Items for
  several), Duplicate, Make Alias, Look Inside, separator, Copy, separator,
  Clean Up, Show View Options, with no shortcuts shown.  With nothing
  selected Open, Move to Trash, Compress, Duplicate, Make Alias and Copy are
  dimmed; New Folder needs a folder that takes items (S-VIEW-311), Clean Up the icon view, and
  Get Info and Look Inside are always enabled (Look Inside only toggles the
  panel, S-LOOK-001, S-LOOK-011).  The toolbar's own Look Inside button is
  dimmed with nothing selected, unlike the menu item (S-LOOK-011).  The spatial and Desktop windows have no such button.
  Cards: Q-C-0125, Q-C-0126.  Test: Viewers/t_NeedsWTP.m; unit
  Workspace/t_ActionMenu.m (the list and titles).
- **S-VIEW-312** Sidebar.  Sections list places (Desktop, then the home folder,
  then the standard folders that exist; the home folder is always listed),
  disks and disc images (S-VIEW-372) and network services.  A mount point
  on the same device as its parent is an empty stub and is not listed.  A network mount made outside
  the app is recognized through the system mount table.  Saved searches are
  not folders and never highlight a place.  Option on a place goes to its
  counterpart in the other domain (S-VIEW-363).  Network discovery never blocks the
  sidebar.  Cards: Q-C-0067, Q-C-0068, Q-C-0114, Q-C-0116, Q-C-0117,
  Q-C-0120.  Test: Viewers/t_Browsing.m (Q-C-0116), Viewers/t_NeedsWTP.m
  (Q-C-0117, Q-C-0120), `Tests/FileViewer/t_GWSidebarPlaces.m` (white-box).
- **S-VIEW-373** A drag onto a place of the sidebar drops into that folder with the
  operations of a folder window (S-CORE-088), highlights the row, and resting on
  it opens the folder in the window (spring-loading, S-CORE-093).  Test:
  Misc/t_DragGestures.m.
- **S-VIEW-372** The sidebar's volumes section lists the system disk and the
  disks of this user, by name: a mount that is held on a device (`/dev/...`),
  lies in a volume folder (S-PLAT-602) and not in another user's folder
  (`/media/<other>/...`, `/run/media/<other>/...`; the folder is judged, not
  the owner of the files) and not under a dot folder (S-DESK-016).  A disc image this user mounted is listed too,
  also one mounted through FUSE, which has no device (a double-clicked
  `.iso`, S-PLAT-609), and it leaves the list when it is unmounted by any
  route.  This is a deliberate difference: the old application lists such
  an image on the desktop only.  A share mounted through FUSE is not in
  this section but in SHARED (S-NET-114); a mount outside the volume folders
  such as one under `/mnt` is on the desktop only.  An ejectable disk or image has a small eject
  glyph (`GWToolbarEject.tiff`) at the right end of its row; pressing it
  ejects the disk exactly as Eject on the disk's desktop icon does
  (S-DESK-035).  Cards: none (old application's A/B shots).  Test: unit
  `rewrite/Tests/Workspace/t_SidebarLook.m`, `rewrite/Tests/Platform/t_Volumes.m`;
  contract Shell/t_DiskImages.m (run by `Tests/run-disk-images.sh`).
- **S-VIEW-373** A browsing window keeps its view (icons, list, columns, Item
  Flow) while it moves from folder to folder: entering a folder, Enclosing
  Folder, Back, Forward, the Go commands, the sidebar, the path bar and
  spring-loading, unless the folder reached has a style of its own: the
  `vstl` record under the folder's name in its parent's store (or in the
  per-volume cache for a read-only parent, S-VIEW-326), written whenever the
  user chooses a view for the folder (toolbar, View menu, keys, as the old
  application does; "Always open in" then shows as ticked, S-PREF-304), or
  by another system.  Then the window shows the folder in that style.  A
  view shown only because the window kept it is no choice and stores
  nothing; neither does a view chosen while the window shows a search.
  Moving within the column view's own columns keeps the columns.  A new
  window shows the folder in its style; without one, in what its kind of
  window remembered for the folder; else icons (the old application ignores
  the style when a window moves into the folder).  The style is read from
  the store, so it holds after a restart.  Command-Left
  and Command-Right are Back and Forward, as Command-[ and Command-] are.
  Test: Keys/t_KeyCommands.m, Viewers/t_FolderViewStyle.m and
  Viewers/t_WorkspaceRestartViewStyle.m (after a restart), unit
  `rewrite/Tests/Core/t_FolderViewState.m` (the rule and the records as the
  other system writes them), `rewrite/Tests/Workspace/t_ItemCollection.m`.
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
  One selected item is appended after the folder with its picture and name
  (none for several); it leads nowhere when clicked.  Cards: Q-C-0105.
  Test: unit `rewrite/Tests/Workspace/t_SidebarLook.m`, Viewers/t_PathBarItem.m.
- **S-VIEW-346** The path bar looks like the old app's: it starts at the
  "System Disk" with the theme's hard disk, each component a 20-point
  picture of its place and its name in the 12-point system font, a small
  solid triangle between components two points above the middle, a
  darker line at the top and a lighter one at the bottom.  A disc wears
  its own picture there (S-DESK-050) and the Network window's
  bar holds only the Network place (S-NET-110).  On a mounted volume the path
  starts at the volume, under the volume's name.  Cards: T-040.
  Test: unit `rewrite/Tests/Workspace/t_SidebarLook.m`,
  the volume of a path in the same file, Shell/t_SystemVolumes.m.
- **S-VIEW-315** Status bar.  Under the contents: "N items" or "N of M
  selected", followed by ", X available" when the disk reports free space and
  nothing when it does not.  Visibility is global ("Show Status Bar").  It
  tracks the folder: items that appear or vanish without a selection change
  update the count.  The free space is read off the main thread once the
  folder is shown, so selecting never waits for a slow disk (unit
  `rewrite/Tests/Workspace/t_StatusBarText.m`).  With the toolbar hidden the text moves under the title
  bar (E13).  Cards: Q-C-0084, Q-C-0093.  Test: Viewers/t_Browsing.m
  (Q-C-0093); text format: unit `rewrite/Tests/Workspace/t_StatusBarText.m`.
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
  A spatial window is at least 344 points wide.
  Cards: Q-C-0089.  Test: Viewers/t_ViewStateStore.m,
  Viewers/t_WindowParity.m (344).
- **S-VIEW-320** The top one-point separator exists in spatial windows only,
  does not catch clicks, and stays pinned to the top on resize.  Cards:
  Q-C-0111.  `GWTopSeparator` (hit test nil, width-sizable, top margin
  flexible) is added over the content of spatial windows only.  Test:
  Workspace/t_ViewAbsent.m "S-VIEW-320" (the view; the window wiring needs a
  display).
- **S-VIEW-345** At launch the standard folders of the home folder
  (Applications, Documents, Downloads, Music, Pictures, Public, Templates,
  Videos) are made when missing, as the old app makes them, so the sidebar
  has them to list.  One that cannot be made is not listed.  The sidebar
  shows the old app's foldable sections: LOCAL USER (Desktop, the home
  folder under the user's name, then Applications, Documents, Downloads,
  Music, Pictures and Videos that exist), DOMAINS (/Local, /Network,
  /System that exist), VOLUMES (the System Disk, then the volumes a user
  mounted), SHARED (the servers of the network and the shares mounted,
  S-NET-114) and SEARCH FOR.  Rows are 20 points, icons 16 points
  at 17 with the theme's picture of the folder's role or the hard disk,
  names from 40; a section title has its fold triangle at 3 and its bold
  title from 16.5.  Folding is shared by every window of the session.
  Cards: T-040.  Test: Viewers/t_FolderLook.m, unit
  `rewrite/Tests/Workspace/t_SidebarLook.m`.

### 4.3 Navigation

- **S-VIEW-321** Back and forward history holds at most 20 items by default;
  a stored limit below 4 counts as not chosen.  Items that no longer exist
  are dropped before any step; when the current folder has vanished the next
  item becomes current and the position is clamped; going back and forth
  between two folders collapses to one pair.  Cards: Q-C-0054, Q-C-0055,
  Q-C-0056, Q-C-0057.  Test: unit `rewrite/Tests/Core/t_NavigationHistory.m`.m
  covers keys).
- **S-VIEW-322** Unmounting a volume closes every window that shows the
  mount path or any folder below it.  A folder window whose folder is
  deleted closes (S-CORE-043, S-VIEW-045).
  The desktop's volume watch names the mount points that went in its
  volumes-changed notice; the application closes every viewer whose folder
  is one of them or below one (never the root).  Cards: Q-C-0146.
  Test: unit `rewrite/Tests/Workspace/t_ViewerWindowRules.m` (the path rule;
  closing the windows needs the application).
- **S-VIEW-323** A new window of a folder with no stored place has, inside,
  860 by 600 points (a browsing window; 860 by 622 with the title bar) or
  516 by 300 (a spatial one; 516 by 322), measured on the old application.
  The first has its top left 100 points in from the top left of the screen;
  each later one is 100 points right and 141 (browsing) or 100 (spatial)
  down from the key window.  It stays 50 points clear of the right edge, and
  a browsing window of the bottom of the free area (the screen without the
  menu bar and the Dock), as far as the room allows; a window larger than the
  free area is shrunk to it.  A window already at that corner is stepped past
  (Q-C-0088): a spatial one by another 100 points right and down, kept on the
  free area, sharing the corner when it can step no further; a browsing
  window, or one with a stored place, by 24.  Cards: Q-C-0088, Q-C-0159.  Test: unit
  `rewrite/Tests/Workspace/t_WindowPlace.m` (the arithmetic) and
  Viewers/t_WindowPlacement.m, Viewers/t_WindowParity.m,
  Viewers/t_FrontWindow.m.
- **S-VIEW-348** The first browsing window of a folder with no stored place
  is as large as S-VIEW-323 says, and fills the screen's free area where
  that is smaller: the window manager's work area, which leaves out the menu
  bar and, where reserved, the Dock, as the old app opens it.  The sidebar, 166 points wide, runs from the toolbar to the
  window's bottom edge; the path bar (30 points) and the status bar (17
  points, the toolbar's gradient) sit beside it under the items.  Cards:
  T-040.  Test: Viewers/t_FolderLook.m.
- **S-VIEW-324** A window beginning to show a folder it has not read before
  reads that folder's records once and hands them to the window, not twice:
  the stored kind of window is read from the state, which is then turned to
  that kind (`adoptSpatial:`, only the defaults are read again) and passed
  to the window.  Cards: Q-C-0144.  Test: unit
  `rewrite/Tests/Core/t_FolderViewState.m` (`adoptSpatial:`); the hand-over
  needs the application.

### 4.4 Persistence

- **S-VIEW-325** A folder's window and view records (`bwsp`, `icvp`, `lsvp`,
  `vstl`) live in the .DS_Store of its parent, under the folder's name.  The
  parent rule: records under the folder's own name in the parent win over a
  `.` record in the folder's own store; a volume root and the home folder,
  which have no parent record, keep theirs as `.` in their own store;
  when no record gives the window bounds, the folder's own Finder
  information (frRect, the fwi0 layout) does; its view code (frView) chooses
  no view, as in the old application, and the Finder information is never
  written (contract Misc/t_FolderInfoState.m, unit t_FolderViewState.m).  Per-item records (`Iloc`)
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
  parent included), and so does a folder on a network share while the
  user's `DSDontWriteNetworkStores` default is set (stores there are still
  read; unit t_FolderViewState.m, the type rule `GWFileSystemTypeIsNetwork`).  Cards: Q-C-0069, Q-C-0083, Q-C-0085, Q-C-0160.  Test:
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
  `vstl` is written only when the user chooses a view for the folder or
  ticks "Always open in" (S-VIEW-373); untouched options and window records without a known frame are not
  written.  Records Workspace does not own survive.  Cards: Q-C-0014,
  Q-C-0020, Q-C-0033, Q-C-0034, Q-C-0036, Q-C-0044, Q-C-0244.  Test:
  Misc/t_DSStoreState.m, Items/t_StoreCarry.m.
- **S-VIEW-329** The stored window geometry is Finder's, measured on a real
  Finder 10.6.8 (evidence E7, E30): `WindowBounds` is `{{x, y}, {w, h}}` in
  points, origin bottom left of the screen, y up, where the origin and width
  are those of the window's content rectangle and the height is the content
  height plus 22, Finder's own title bar, a constant of the format that is
  not the title bar of this window manager (content 500 x 400 is stored as
  500 x 422).  The legacy `fwi0` rectangle and the folder's FinderInfo
  `frRect` hold the same content rectangle as int16 top, left, bottom, right
  counted from the top of the screen, y down (E30 c1: fwi0 575, 10, 728, 1014
  and `WindowBounds` `{{10, 40}, {1004, 175}}` on a 768 high screen).  Frames
  inside the app are device pixels under the GNUstep scale factor, the store
  holds points.  One pure conversion in the Platform layer
  (`GWContentRectFromStoredBounds`, `GWStoredBoundsFromContentRect`,
  `GWContentRectFromLegacyRect`, `GWLegacyRectFromContentRect` in
  `GWGeometry`) serves every read and write at every scale factor: restore
  turns the record into a content rectangle and gives it the real frame
  extents of the window manager (S-VIEW-330); save measures the content
  rectangle and converts it, rounding to whole points, so a trip settles
  after one round and never drifts.  The path bar and status bar flags are
  snapshots (S-VIEW-316).  Cards: Q-C-0013, Q-C-0021, Q-C-0022, Q-C-0027,
  Q-C-0069.  Test: unit `rewrite/Tests/Platform/t_Geometry.m`, contract
  Misc/t_DSStoreState.m and Viewers/t_ViewStateStore.m, which state the
  content size (the old application takes the stored size as its frame and
  fails them as a known bug).
- **S-VIEW-330** What is persisted is the content rectangle (without title bar
  and border), measured from the real window geometry, not a tracked frame
  that can be a few pixels off; restore adds the real frame extents so that
  closing and reopening never makes the window drift or grow.  Only a mapped,
  framed window is saved.  A stored rectangle is moved in from the edges of
  the free area (the screen without the menu bar and the Dock) it hangs over
  and shrunk only when larger than it including its title bar
  (`GWWindowPlaceFit`); a window manager takes a larger one for too large for
  the screen and shrinks it to a fraction.  Cards: Q-C-0100, Q-C-0101, Q-C-0104,
  Q-C-0071.  Test: Viewers/t_ViewStateStore.m (Q-C-0071, Q-C-0100),
  `rewrite/Tests/Workspace/t_WindowPlace.m` (Q-C-0104),
  Viewers/t_WindowParity.m (a large window), `Tests/window_placement.uitest`.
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
  never written.  Cards: Q-C-0110.  Test: unit `rewrite/Tests/Core/t_FolderViewState.m` (kind, path and uniquing number).  Built: the number is 0 for the first window of a folder, whose key is the plain one so stored settings keep working, and 1, 2, ... (the lowest not in use) appended as `#n` for an extra browsing window of a folder that another window already shows (the New Browser command); a window keeps its number when it navigates.  The old key's exact text for the number is not documented in the cards, so this form is a decision.
- **S-VIEW-334** Background picture: `icvp` `backgroundType` 2 with the
  picture's alias record (`GWAlias`, the one alias writer) under
  `backgroundImageAlias`, so the choice travels with the folder; nothing of
  it is kept in the user's defaults.  It is read by the path the record
  names, never by a search: an alias of a picture that is not on this system
  shows no picture and is written back unchanged.  Choosing no picture
  stores `backgroundType` 0.  Colour backgrounds are `icvp`
  `backgroundType` 1 with three reals.  Cards: Q-C-0035, Q-C-0046.  Test:
  unit t_FolderViewState.m, contract Misc/t_FolderInfoState.m (the old
  application's protocol hook does not store the picture: a dashed hope).
- **S-VIEW-383** The .DS_Store records (S-VIEW-325) and the user defaults
  are the only places a folder's view and window state is kept: none of it
  is mirrored into the other system's file manager preferences file in the
  home, not on a change, on close nor on quit, and that file is never read.
  An early version of the old application mirrored the window bounds and
  view style there; it dropped the mirror because the other system reads
  per-folder state from the stores and never from that file, and the old
  application running now writes none, so building one would be neither
  parity nor interop.  Test: contract Misc/t_WorkspaceQuitPreferences.m
  (both applications pass).

### 4.5 Full screen, activation, animations

- **S-VIEW-335** Full screen (View > Enter Full Screen, Control-Command-F) is
  asked of the window manager through `_NET_WM_STATE_FULLSCREEN`; the app
  never resizes the window itself.  Leaving restores the earlier frame
  (the window manager does).  Without a window manager nothing changes.
  Cards: none in this area (PLAN section 4.1, an inventory example).  Test: unit `rewrite/Tests/Platform/t_WindowServer.m` (the _NET_WM_STATE request only), Viewers/t_FullScreen.m (the window covers the screen and gets its frame back, against both applications).
- **S-VIEW-336** Revealing a window another application asked for activates
  it through the window manager (`_NET_ACTIVE_WINDOW`), which also restores a
  minimized window; ordering front alone does not raise it above another
  application's windows.  Cards: Q-C-0139.  Test: unit `rewrite/Tests/Platform/t_WindowServer.m` (the _NET_ACTIVE_WINDOW request only), Viewers/t_FullScreen.m (a folder asked for again brings its window, key, also from minimized).
- **S-VIEW-337** A window taking the keyboard from the closing key window
  keeps a handover in force until the window manager has left focus alone
  for a while; during it a window refuses the manager's focus offers, so a
  menu command never reaches the wrong window.  Cards: Q-C-0051, Q-C-0052.
  Built: `GWKeyHandover` (the rule, with the quiet interval of 0.5 s) and
  `GWViewerWindow` (drops refused focus offers); the application
  starts a handover for the previously key viewer when the key viewer closes.
  Only the manager's focus offer (the toolkit's focus-in event) is
  refused: a window the application makes key, or a mouse press in a
  window, ends the handover, and it lasts at most 2 s however often the
  manager offers focus.  The window manager's focus shows a second way,
  as its active window (S-SHELL-340), and that one is refused during a
  handover as well: followed, it made the other window key, which ended
  the handover, and the offer after it took the keyboard for good (a
  folder window that had just opened took it back from the Preferences
  window, which stayed in front without it).  A focus offer is also
  dropped, handover or not, while another window of the application that
  can be key holds the keyboard: the window manager sets the focus before
  it offers it, so it has focused that other window since, and the offers
  are read on the toolkit's connection, after news of the active window
  that came later.  Test: unit `rewrite/Tests/Workspace/t_KeyHandover.m`
  (the rule, the limit and the endings), `rewrite/Tests/Workspace/t_KeyFocus.m`
  (a late focus during a handover, a stale offer) and contract
  Viewers/t_Keyboard.m Q-C-0091 (a new window is key),
  Scale/t_ScaledPreferencesFront.m.
- **S-VIEW-338** Close animation.  A closing window asks the window manager to
  shrink it into its folder's icon (the icon image, 48 by 48 at the standard
  size) or to fade when no icon is visible.  The icon is the first one found
  in: the desktop, then the folder windows front to back (the key one
  first); only in a window that is visible and not minimized, and only an
  icon in sight in it (not scrolled out of view).  The desktop is preferred
  even when the window was opened from a folder window.  Its rectangle is in
  root coordinates (top-left origin, whole pixels, rounded outward).  The
  request is made while the window is still mapped and a moment before it is
  ordered out, the same for the close button, the keyboard and Option plus
  the close button (Option does not close other windows).  The window and its chrome stay alive and unchanged
  in size until the animation has finished.  Cards: Q-C-0038, Q-C-0039,
  Q-C-0099, Q-C-0135, Q-B-0123.  Test: unit `rewrite/Tests/Platform/t_WindowServer.m`
  and `t_Geometry.m` (the message values), `rewrite/Tests/Workspace/t_CloseTarget.m`
  (which icon is the target).
- **S-VIEW-339** Birth animation.  A window that opens from an icon grows from
  a source rectangle at least 16 by 16 that belongs to that one open request
  only; an open that reuses a window drops it.  The animation property is
  written only when the window manager lists the protocol as supported, is
  on the server before the window maps, uses the platform long type, and
  the window is drawn synchronously once mapped.  The icon is the one the
  user acted on, taken at the request (a double click or Open from the
  keyboard or menu, on the desktop as in a spatial folder window; an open
  from outside, such as the command line, or into a browsing window that
  navigates in place has none), the icon image rectangle in root
  coordinates, and the animation plays only after
  the open is committed (after questions), not when it fails or is
  cancelled.  The Look Inside window asks for this animation and the close
  animation of S-VIEW-338 through the same calls (S-LOOK-012).  Cards:
  Q-C-0133, Q-C-0134, Q-C-0142, Q-C-0148, Q-C-0149, Q-C-0150, Q-C-0157,
  Q-C-0158, Q-C-0103, Q-B-0043.  Test:
  unit `rewrite/Tests/Workspace/t_OpenAnimationGate.m`;
  missing in Contract (white-box `Tests/FileViewer/t_GWWindowBirthRequest.m`).
- **S-VIEW-340** The folder path is published as a window property so the
  window manager can show a path popup when the title bar is clicked with
  its modifier; navigation requests it writes are read from the connection
  in the run loop, with no polling.  Every viewer window publishes it, and
  publishes it again when it shows another folder; a request names a folder,
  which a spatial window opens in its own window and a browsing window shows
  in place.  Cards: Q-C-0072, Q-C-0075, Q-C-0153.  Test:
  Misc/t_ViewOptionsPanel.m (the property).
- **S-VIEW-341** Rewind (restoring from a snapshot) never overwrites.  A
  restored item takes its own name when no entry of that name exists in the
  target folder (a dangling symbolic link counts as an entry).  Otherwise it
  takes the first free name of "STEM (restored).EXT", "STEM (restored
  2).EXT", "STEM (restored 3).EXT" and so on, where STEM is the name without
  its last extension and ".EXT" is left out when the name has no extension
  (the word "restored" is localizable).  Availability is cheap because it
  runs on every menu validation.  The rest of Rewind is section 4.8
  (S-VIEW-350 to S-VIEW-362).  Cards: Q-C-0059, Q-C-0063.  Test: unit `rewrite/Tests/Core/t_Rewind.m`.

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
  this area (PLAN section 4.1).  `GWDocumentExtent` (GWLayoutHost.h) gives
  content that overshoots the room by up to a point the room, in the icon,
  list and column views; the scroll view allows the same point before it
  shows a scroller, so the two never disagree.  A list wider than its window
  shows the horizontal scroller alone when the rows fit above it
  (`GWRoomForDocument`).  Test: Workspace/t_ViewAbsent.m "S-VIEW-343",
  Viewers/t_FindParity.m.
- **S-VIEW-382** A window just about as tall as its content settles at once.
  The icon view chooses its scrollers itself, as the scroll view will: it
  lays the items out for the room with no scroller, gives content taller
  than that room the vertical scroller, and lays out again for the narrower
  room only when the scroller's width costs a column.  Content that needs
  the scroller at the full width needs it at the narrower one too, so the
  choice is final: the frame change its own new size brings about is not
  laid out again, a second pass at the same size changes nothing, and no
  size takes more than two layouts.  Should the scroll view round to other
  scrollers all the same, the view takes the room it was left, once.  Grid
  icons never widen the view, however wide their name plates (S-VIEW-342);
  only icons the user placed do, and only a scroll view that shows a
  horizontal scroller at all takes height for one.  Before this, a window
  whose content fit only without the scroller (a folder of pictures shown
  as a list and then as icons, at the size where the scroller's width costs
  a column) laid out for one width, toggled the scroller, laid out for the
  other and toggled it back until the stack ran out.  Cards: none (crash
  report).  Tests: unit `rewrite/Tests/Workspace/t_ScrollerThreshold.m`
  (every size around both thresholds from 300 to 760 points wide, with 32
  and 64 point icons, settles within two layouts), Contract
  Viewers/t_ScrollerThreshold.m and Scale/t_ScaledScrollerThreshold.m (a
  folder of generated pictures, its window swept pixel by pixel across the
  threshold in the icon, list and column views; the old application keeps
  its icons in place on resize and dashes the icon sweep).

### 4.6a What a window costs

- **S-VIEW-431** A window is on screen before its folder is shown in it.
  While a new window is being put on screen (ordered front and placed by
  the window manager) what its folder reports is noted and applied right
  after, so the time until the window is there does not grow with the
  folder.  Cards: none (performance).  Test: the performance harness
  (`Tools/ab/run perf --suite deep`, `to_window` of `open_10000_*` and
  `open_50000_column`); no unit test builds a viewer window.
- **S-VIEW-432** The bars (status bar, path bar, sidebar highlight, preview
  pane, Item Flow pane, toolbar) follow once per turn of the run loop,
  however many changes of the selection or the folder the turn saw, and a
  window with bars still to follow counts as busy.  Where a bar shows only
  how many items are selected, the selected items are not gathered.  The
  free space in the status bar is read again when the folder's item count
  changes and otherwise at most every two seconds.  A bar that is hidden
  is not updated.  Cards: none (performance).  Test: the performance
  harness (`arrow_keys_10000_column`, `select_all_10000`); Contract
  Viewers and Shell read the bars after every step.
- **S-VIEW-433** A window that nothing happens to does nothing: no timer
  runs for it.  The folder's store (S-VIEW-332) is looked at when the
  change service reports the store's name, or a change without names, in
  the folder; the watch starts once the folder has answered.  Cards: none
  (performance).  Test: Viewers/t_ViewStateStore.m (the store written by
  another program shows); the performance harness (`idle`: wakeups per
  second).
- **S-VIEW-434** A closed window holds nothing of its folder.  On close the
  window gives up its items, the rows of its layouts, its columns' folders
  and what it asked of the decoration queue, whoever still refers to the
  window object; the folder's model goes when no other window shows it.
  Cards: none (performance).  Test: unit
  `rewrite/Tests/Workspace/t_SelectionCost.m` (the collection),
  `rewrite/Tests/Workspace/t_ColumnCost.m` (the columns).
- **S-VIEW-435** The pictures of places (sidebar rows, the folders of the
  path bar) are shared by all windows: a place has one picture per size,
  made when first asked for, so a new window draws pictures that were drawn
  before and the toolkit makes nothing anew to draw them.  They are made
  again after a theme change, when volumes or servers come or go, when an
  item is given an icon of its own, and after five minutes at the latest.
  The path bar keeps its folders when only the selected item changes: the
  item's part alone is made and drawn again, with one picture per item
  picture, not one per selection.  The sidebar is drawn again only when
  the highlighted place changes.  Cards: none (performance).  Test: unit
  `rewrite/Tests/Workspace/t_SidebarLook.m`.
- **S-VIEW-436** A selection that moves costs what changes on the screen.
  When the bars are brought up to date, a toolbar control is told only
  what is new: its enabled state when it differs, the selected view when
  another view is shown; a control told what it already shows would draw
  itself again for every arrow key.  The Open With menu of the menu bar
  names applications alone, so it is built again only when the names
  differ.  What only describes the selection, that menu and the preview
  pane, follows it once it has rested for a tenth of a second: while an
  arrow key repeats, nothing is looked up, read or drawn for the items
  passed over.  The columns of the column view follow at once, since the
  next key may enter them.  Cards: none (performance).  Test: unit
  `rewrite/Tests/Workspace/t_ToolbarSearchField.m` (validating the same
  state marks nothing for display; a changed state marks its control).
- **S-VIEW-437** What every folder window shows is ready before the first
  one opens.  The toolkit draws an image through a copy it keeps in a
  window of the window server, which it makes, with questions to the
  window manager, when the image is first drawn; an image set never to be
  kept that way gets such a window for every single drawing.  The first
  folder window made about 25 of them on its way to the screen: for the
  pictures of the sidebar's places, of the path bar and of the toolbar's
  controls.  Half a second after the start has finished, the application
  makes the pictures of the places a sidebar lists and draws them and the
  toolbar's pictures once into nothing that is shown.  Until that is done
  the application does not count as idle to the test protocol.  The
  pictures are shared by all windows (S-VIEW-435), so no window makes
  them again while they are valid.  Measured: the first folder window
  showed after 124 to 151 ms before and after 94 ms now, with 80 instead
  of 110 ms of processor time; the 40 ms the preparation takes pass after
  the desktop is shown.  Cards: none (performance).  Test: unit
  `rewrite/Tests/Workspace/t_SidebarLook.m` (a picture drawn once is
  ready and showing it makes nothing more; all places of a sidebar are
  made ready at once).
- **S-VIEW-438** A scroll moves what stays in view and paints only the
  strip that came into it: the scroll view of a folder window copies on
  scroll.  What a strip painted by itself shows is what a painting of the
  whole view shows there.  For that the icon view paints every item that
  can reach into the strip (an item paints up to 9 points past its icon and
  its name: the selection frame, the pills), and starts the row of a name
  on a whole pixel, because the toolkit draws text that starts at a
  fraction of a pixel differently when a part of it is clipped away.
  Decision: the window turned copying off before, which hid both (every
  step painted the whole viewport: the harness scenarios
  `scroll_10000_icon`, `_list` and `_column` cost 830, 1090 and 490 ms of
  CPU, and 350, 470 and 90 ms with copying and the toolkit changes named
  here and in gershwin-developer's `toolbar-validation-coalesced.patch`).
  Needs the toolkit to mark only the strip that came into view
  (gershwin-developer,
  `clipview-scroll-exposed-strip.patch`); without it twice the strip is
  painted and nothing else differs.  At a display scale that is not whole,
  a view painted in parts differs from one painted whole by edge pixels
  with and without copying; copying adds nothing to that.  Cards: none
  (performance).  Test: unit `rewrite/Tests/Workspace/t_IconLayoutVirtual.m`
  (the pixels after each of 40 scroll steps against a painting of the whole
  view; the strip above a selected icon).

### 4.7 Item Flow

- **S-VIEW-344** Item Flow (optional build, kept by decision 6) shows a
  carousel over a list.  The carousel is the ItemFlowView of the ItemFlow
  framework of gershwin-components (BSD-2-Clause), never a drawing of
  Workspace's own; `rewrite/Workspace/GNUmakefile` builds the view in
  (`GWFlowPane.m`, `-DGW_HAVE_ITEMFLOW`, `-lItemFlow`) when
  `ItemFlow/ItemFlowView.h` is installed in a GNUstep domain.  The pane is
  black: the carousel (the front item large, the others turned away to
  either side, with reflections), under it the front item's name (bold,
  white) and kind (grey), centered, and a dark rounded scroller 11 points
  tall, 4 points above the pane's bottom edge, 64 % of the pane's width.
  Keyboard input goes to the list under the carousel and the carousel
  follows the selection, the first selected item in front.  A click on
  the left or right third of the carousel turns it one item and selects
  that item in the list; a click on the middle does nothing; a double
  click on the middle opens the front item as a double click on its row
  would (a folder in the window); the left and right arrow keys turn it
  once the carousel was clicked, other keys go to the list.  The wheel
  turns one item per step, and the scroller's knob scrubs through the
  items, the list following.  The pane exists only while the window shows
  Item Flow, as the framework draws in an X subwindow of its own that
  would cover the other views; its items are loaded once it has drawn, so
  the subwindow follows the pane from then on.  In builds without it, and
  in spatial windows, a stored flow view shows as list view, the menu item
  and toolbar segment are disabled, and the test protocol cannot choose
  it.  Its `vstl` is `Flwv` with the code for flow.  WTP reports the pane
  (`flowFrame`) and its front item (`flowFront`).  Cards: Q-C-0108.  Test:
  Viewers/t_ItemFlow.m, Viewers/t_Keyboard.m (Q-C-0108),
  Scale/t_ScaledItemFlow.m.
- **S-VIEW-380** The pane takes 55 % of the height the pane and the list
  share (rounded down), at least 90 points, while the list keeps at least
  100 points (the list wins).  The share holds as the window is resized,
  so the carousel is laid out again at its new height; the width does not
  matter.  This is the earlier Workspace's behaviour: 257 of 468 points,
  187 of 340, 120 of 220, 90 of 190.  Cards: none (black-box measurement
  of the earlier Workspace).  Test: unit
  `rewrite/Tests/Workspace/t_FlowSplit.m`, Viewers/t_ItemFlow.m.
- **S-VIEW-381** The pane's bottom edge is a split view divider: a thin
  line (1 point) at the bottom of a 4-point black grip under the scroller,
  with the up-down resize pointer.  Dragging it sets the pane's height
  live, the list below giving or taking the difference, held within the
  limits of S-VIEW-380.  The share it leaves is kept per window of the
  folder in the folder's view state (the remainder in the user defaults,
  key `ItemFlowShare`; an extra window of the folder has its own), saved
  when the button comes up, and comes back when the folder opens again;
  a stored value that is no number or not between 0 and 1 is ignored.
  The earlier Workspace has no divider: its pane height cannot be
  changed.  Cards: none.  Test: unit `rewrite/Tests/Workspace/t_FlowSplit.m`,
  Viewers/t_ItemFlow.m (a real pointer drag), Scale/t_ScaledItemFlow.m.

### 4.7a The dsutil command

Purpose.  Read and change a folder's store file (`.DS_Store`, S-VIEW-325)
from a shell, for scripts and for finding out why a folder looks the way it
does.  The command uses the application's own reader and writer
(`GWDSStore`), so what it writes is what the windows read, and records it
does not know are carried over untouched.  Observed of the shipping
`dsutil`: the same command names (below) and a usage listing them; its
background commands write the older `BKGD` record, which WorkspaceNext's
windows do not read, and its `get-view` reports the icon style after
`set-view list`.

- **S-VIEW-390** `dsutil <command> [arguments]`.  A store argument is a
  store file or the folder that holds it; relative paths are taken from the
  current folder.  `dsutil <folder>` alone is `summary`.  `-h`/`--help`
  print the usage on the standard output and exit 0, no command prints it
  on the error output with status 1 (installed as S-PLAT-734 says), `-v`
  is accepted and changes nothing.  An unknown command, too few arguments, a
  store that does not exist (for reading) or a value of the wrong kind
  prints `dsutil: ...` on the error output with status 1.  A file that is
  no store is never written over.  The folder's own settings are the
  records of the name `.` in the store.  Cards: none.  Test: unit
  `rewrite/Tests/Tools/t_StoreCommand.m`.
- **S-VIEW-391** The file commands: `create` writes an empty store;
  `list [store]` names each record (name, code, type), the current folder's
  store by default; `dump [store]` adds each value as a person reads it
  (numbers, codes, strings, positions as `(x, y)`, property lists on one
  line, other data in hex); `info` gives the size, date, counts of records
  and names, the background and the view style; `validate` says whether the
  file is a store (status 1 when not) and counts the records by type;
  `files` lists each name with its number of records; `summary` gives the
  window bounds, view style, icon size, background and every icon
  position.  Cards: none.  Test: unit `rewrite/Tests/Tools/t_StoreCommand.m`,
  Items/t_DsutilCommand.m (the strict reader accepts what it writes).
- **S-VIEW-392** `get-pos <store> <name>` and `set-pos <store> <name> <x>
  <y>` read and write an icon position (`Iloc`): the icon's center, from
  the top left of the window's items, y down, in whole points.  The window
  shows the icon there.  Cards: none.  Test: unit
  `rewrite/Tests/Tools/t_StoreCommand.m` (the folder state reads it),
  Items/t_DsutilCommand.m.
- **S-VIEW-393** `get-bg`, `set-bg-color <r> <g> <b>` (0.0 to 1.0),
  `set-bg-image <picture>` and `remove-bg` read and write the background in
  the icon view record (`icvp`: `backgroundType` 0 default, 1 color with
  its three components, 2 picture with `backgroundImageAlias`, an alias
  record of the picture), the record the windows read.  A record made new
  gets the full default key set (S-VIEW-328).  Writing drops an older
  `BKGD` record of the folder, so no reader finds two answers; reading
  falls back to `BKGD` when there is no icon view record.  Decision: the
  shipping tool writes only `BKGD`.  Cards: none.  Test: unit
  `rewrite/Tests/Tools/t_StoreCommand.m`.
- **S-VIEW-394** `get-view` and `set-view icon|list|column|gallery|flow`
  read and write the folder's view style (`vstl`).  `get-`/`set-` options
  of the view records: `iconsize` (16 to 512), `gridspacing`, `textsize`,
  `labelpos` (bottom, right), `arrangement` (none, grid), `sortby` (name,
  date, size, kind, label, none; the icon view's arrangement),
  `showinfo`, `preview` (icvp); `sidebar-width`, `toolbar`, `sidebar`,
  `pathbar`, `statusbar` (bwsp); `relative-dates` (lsvp); switches are 0
  and 1.  `get-column-width`/`set-column-width` and
  `get-column-visible`/`set-column-visible` take a column (name, date,
  size, kind, label, version, comments) of the list record.  A value of a
  record's default reads as stored.  Cards: none.  Test: unit
  `rewrite/Tests/Tools/t_StoreCommand.m` (the folder state reads the style,
  icon size and column width).
- **S-VIEW-395** The records of a name: `get-comment`/`set-comment` (the
  `cmmt` string), `fields <store> <name>` (codes and types), `get <store>
  <name> <code>`, `set <store> <name> <code> <type> <value>` (types bool,
  long, shor, comp, dutc, type, ustr, and blob given as hex digits) and
  `remove <store> <name> <code>`.  Decision: the shipping tool's label
  commands are left out: labels are kept with the item (S-CORE-026), not
  in the store.  Cards: none.  Test: unit `rewrite/Tests/Tools/t_StoreCommand.m`.

### 4.8 Rewind

Purpose.  Let the user see the past versions of a folder that file system
snapshots hold, open one read-only, and copy items from it back into the
folder, without ever replacing anything.  The snapshots are taken by a
system job outside Workspace; Workspace only reads them and edits the job's
schedule file.

- **S-VIEW-350** Snapshot source.  Only ZFS snapshots are used, through the
  snapshot directory every ZFS file system exposes at its root as
  `.zfs/snapshot` (reachable even when the file system keeps it hidden).
  The *snapshot root* of a folder is found by walking from the folder up
  through its parents, staying on the folder's own file system (the device
  of each path, links followed, must equal the folder's): the first path on
  the way that has a directory `.zfs/snapshot` is the root.  There is no
  root when the walk leaves the file system or reaches `/` first, when the
  folder path is empty or relative, or when the path already lies inside a
  snapshot (it has a component `.zfs` directly followed by `snapshot`), as
  snapshots are read-only and have no snapshots of their own.  Stopping at
  the file system boundary keeps a disk mounted inside a ZFS file system
  from borrowing its snapshots.  Other snapshot schemes (btrfs, snapper,
  LVM, the snapshots of UFS or HAMMER) are not looked for; decision: out of
  scope, as in the old app.  Cards: Q-C-0063.  Test: unit `rewrite/Tests/Core/t_Rewind.m`.
- **S-VIEW-351** Snapshots of a folder.  The folder's path relative to its
  snapshot root is looked up in every entry of the root's `.zfs/snapshot`
  directory; an entry counts only when that relative path is a directory in
  it, so a snapshot taken before the folder existed is not listed.  An
  entry's name is the snapshot name.  A name of exactly the form
  `rewind-YYYYMMDD-HHMMSS` (22 characters, digits where the letters are) is
  a *dated* snapshot taken at that local time, provided the date and time
  are real (a month 13 or a minute 60 makes it undated).  The list is: dated
  snapshots newest first, then undated ones by name in plain character-code
  order.  Cards: Q-C-0060.  Test: unit `rewrite/Tests/Core/t_Rewind.m`.
- **S-VIEW-352** Menu items.  When the Go menu opens, it is rebuilt at its
  end: if Rewind is available for the front folder or the schedule is
  available, a separator follows Connect to Server..., then "Rewind..." when
  Rewind is available, then "Rewind Schedule..." when the schedule is
  available.  Neither item is present otherwise, so the Go menu is unchanged
  on systems and folders without snapshots.  Neither has a key equivalent.
  Rewind is available when the folder shown by the folder window in front
  (the key window, else the main window; never the Desktop and never any
  other window) has a snapshot root (S-VIEW-350); this does not list the
  snapshots.  The schedule is available when the user's home folder is
  itself a snapshot root and the snapshot job is installed (an executable
  file at `/usr/libexec/nextbsd/rewind`).  Validation checks both again,
  because the front window can change while the menu stays built.
  "Rewind..." opens the Rewind window on that folder; "Rewind Schedule..."
  opens the Rewind window on the home folder if it is not already on
  screen, then the schedule sheet on it.  Cards: Q-B-0096, Q-C-0063.  Test: unit `rewrite/Tests/Core/t_Rewind.m` (partly).
- **S-VIEW-353** The Rewind window.  One shared, non-modal panel titled
  "Rewind", closable and resizable, 640 by 420 points of content when first
  made, centered on first show, and its frame saved and restored across
  launches.  Minimum size: the minimum window width of the UI metrics and
  300 points high.  From top to bottom: a title line 18 points high, "Past
  versions of NAME" with NAME the folder's display name; below it two
  bordered lists with vertical scrollers side by side, the left one 220
  points wide with the single column "Snapshot" (grows in height only), the
  right one filling the rest with the single column "Name" (grows in both
  directions); and a bottom row with "Schedule..." on the left, a small
  spinner 16 points square and a status line in the small system font to
  its right, and on the right "Show Snapshot" then "Restore", which is the
  default button (Return).  Margins, button sizes and spacings follow the
  UI metrics (gershwin-ui-metrics); "Show Snapshot" is 20 points wider than
  the minimum button width.  "Schedule..." is hidden when the schedule is
  not available (S-VIEW-352).  Showing the window for another folder
  replaces its whole content.  Cards: none.  Test: unit `rewrite/Tests/Workspace/t_RewindRules.m`.
- **S-VIEW-354** List contents.  The snapshot list shows each snapshot of
  S-VIEW-351 in that order: a dated snapshot as its date and time in the
  user's locale, medium date style and short time style; any other by its
  raw name.  When the listing arrives the first (newest) row is selected.
  The item list shows the names of the entries of the selected snapshot's
  copy of the folder, leaving out names that start with a dot, in localized
  case-insensitive order, as plain text without icons; it allows multiple
  selection and loses its selection whenever another snapshot is selected.
  Cards: none.  Test: unit `rewrite/Tests/Core/t_Rewind.m` (partly).
- **S-VIEW-355** Buttons.  "Show Snapshot" is enabled when a snapshot is
  selected and opens a folder window on the selected snapshot's copy of the
  folder (read-only; Rewind is not available there, S-VIEW-350).  "Restore"
  is enabled when a snapshot is selected, at least one item is selected and
  no restore is running.  "Schedule..." opens the schedule sheet on the
  window unless a sheet is already attached.  Cards: none.  Test: unit `rewrite/Tests/Core/t_Rewind.m` (partly).
- **S-VIEW-356** Spinner and status line.  Two activities can run at the same
  time: listing (looking for snapshots) and restoring.  The spinner turns
  while either runs and is hidden when both are idle.  The status line
  belongs to a running restore first, then to a running listing, else it
  keeps what the last activity to end left there.  Texts: while listing,
  "Looking for snapshots..."; when a listing ends with snapshots, empty;
  when it ends with none, "No snapshot has this folder in it yet."; while
  restoring, "Restoring..."; when a restore ends, "Looking for snapshots..."
  if a listing still runs, else "N items restored." with N the number of
  items copied (decision: "1 item restored." for one; the old app said "1
  items restored.").  A listing that ends while a restore runs leaves
  "Restoring..." in place.  Cards: none.  Test: unit `rewrite/Tests/Core/t_Rewind.m`.
- **S-VIEW-357** Threading.  Nothing that touches a snapshot runs on the
  main thread: looking into a snapshot directory can make the system mount
  it, which takes a while with hundreds of snapshots.  Listing the snapshots
  of a folder, listing the items of the selected snapshot, and copying
  restored items each run in the background and report to the main thread.
  Every listing carries the number of the request it answers; a result for
  a folder or snapshot the window has since left is dropped, so a slow
  listing never overwrites the one shown.  (Bug in the old app, not
  carried: the items of a selected snapshot were listed on the main
  thread.)  Only the cheap availability check of S-VIEW-352 runs on the main
  thread.  Cards: Q-C-0062.  Test: unit `rewrite/Tests/Workspace/t_RewindRules.m` (request numbering).
- **S-VIEW-358** Restore.  Restore copies the selected items, in list order,
  from the selected snapshot into the folder the window shows, each with
  its contents and to the name of S-VIEW-341.  It stops at the first item
  that fails; items copied before it stay.  An item that is no longer in the
  snapshot fails with "NAME is not in the snapshot."; a failed copy fails
  with the system's description of the error.  On failure an alert titled
  "Rewind" shows that text with the single button "OK", after the status
  line has been set (S-VIEW-356).  Decided: a
  partially copied item of a failed copy is removed, since only Rewind made
  it; the old app left it.  The folder window shows the restored items
  through the normal file system change notifications.  Cards: Q-C-0059.
  Test: unit `rewrite/Tests/Core/t_Rewind.m` (partly).
- **S-VIEW-359** Schedule sheet.  A sheet titled "Rewind Schedule", 460
  points wide, on the Rewind window.  From top to bottom: the check box
  "Take snapshots of my home folder"; the right-aligned label "Take one:"
  with a pop-up of "Every 15 Minutes", "Every Hour", "Every Day", "Every
  Week"; "At:" with a time field 60 points wide, tool tip "The time of day,
  as HH:MM"; "Keep them for:" with a pop-up of "1 Week", "2 Weeks", "30
  Days", "90 Days"; the check boxes "After two days, keep one snapshot a
  day", "Take a snapshot before each system update" and "Remove the oldest
  when the disk is almost full"; a status line in the small system font,
  two lines high; and a button row with "Snapshot Now" (20 points wider than
  the minimum) on the left and "Cancel" (Escape) and "Save" (Return) on the
  right.  Labels are 120 points wide and pop-ups 180.  With the first check
  box off, every other control is disabled; the time field is enabled only
  for Every Day and Every Week.  The status line shows, when the job has
  written a status: "C snapshots, the latest from DATE, using U." when the
  latest snapshot name is dated (DATE in medium date and short time style),
  else "C snapshots, using U.", with U the used bytes divided by 1,048,576,
  one decimal, then " MB"; empty when there is no status.  Cards: none.
  Test: unit `rewrite/Tests/Core/t_Rewind.m` (partly).
- **S-VIEW-360** Schedule file, reading.  The schedule is the text file
  `Library/Rewind/Schedule` in the home folder, read the way the job reads
  it: lines of KEY=VALUE, the key trimmed of blanks; for each key the last
  line counts; the value is trimmed of blanks and cut at the first
  character that is not a letter, a digit or a colon.  Keys and defaults
  used when a key is missing or its value is not allowed: `enabled` (on only
  for `1`), `freq` (`15m`, `hourly`, `daily`, `weekly`; default `hourly`),
  `at` (exactly HH:MM with hours under 24 and minutes under 60; default
  `02:00`), `keep` (7, 14, 30 or 90 written without leading zeros; default
  14), `thin`, `before`, `low` (each off only for `0`).  The pop-ups map in
  order: the four frequencies, and 7, 14, 30, 90 days to the four keep
  choices.  Every other non-blank line is kept as it is.  Cards: Q-C-0061.
  Test: unit `rewrite/Tests/Core/t_Rewind.m`.
- **S-VIEW-361** Schedule file, writing.  Save refuses a value the job does
  not allow (in practice a badly typed time) with an alert titled "Rewind",
  text "The schedule has a value Rewind does not accept." and button "OK",
  and keeps the sheet up so it can be corrected.  Otherwise it writes, in
  this order, `enabled`, `freq`, `at`, `keep`, `thin`, `before`, `low` as
  KEY=VALUE lines (flags as 1 or 0), then the kept lines, each ending in a
  newline, creating `Library/Rewind` when needed, atomically, because the
  job reads the file every minute and must never see half of it; then the
  sheet closes.  Cancel closes it without writing.  Cards: Q-C-0058.  Test: unit `rewrite/Tests/Core/t_Rewind.m`.
- **S-VIEW-362** Snapshot Now and status.  Snapshot Now writes an empty file
  `Library/Rewind/SnapshotNow` in the home folder (atomically, creating the
  folder when needed), which asks the job for a snapshot on its next run,
  and sets the sheet's status line to "A snapshot will be taken within a
  minute."; a failure shows the alert of S-VIEW-361 with the system's
  description of the error.  The job reports in `Library/Rewind/Status`,
  KEY=VALUE lines read with the value trimmed but not cut, of which `count`,
  `latest` (a snapshot name) and `used` (bytes) are shown (S-VIEW-359).
  Decision: "1 snapshot" for one (the old app said "1 snapshots").  Cards:
  Q-C-0058.  Test: unit `rewrite/Tests/Core/t_Rewind.m`.
- **S-VIEW-363** Option goes to the other domain.  Holding Option when a Go
  menu item is chosen, or a sidebar place is clicked, opens the same place
  of the other domain, SYSTEM against USER.  The pairs are exactly two:
  Home (the user's home folder) with Computer (the root folder, "/"), and
  Applications of the SYSTEM domain with Applications of the USER domain.
  The Applications folders are the first answers of
  `NSSearchPathForDirectoriesInDomains` for `NSApplicationDirectory` in
  `NSSystemDomainMask` and `NSUserDomainMask` (on the installed system
  `/System/Applications` and `~/Applications`), never written as strings.
  The pairing is the same in both directions: Go > Home with Option opens
  Computer, Go > Computer opens Home, Go > Applications (Shift-Command-A,
  which opens the SYSTEM folder) opens the USER one; the sidebar's
  Applications place (the USER folder) opens the SYSTEM one, and its Home
  and Computer rows swap the same way.  Every other Go item and sidebar
  place (Desktop, Documents, Downloads, Music, Pictures, Videos, Network,
  the domain rows) has no counterpart and opens as without Option, and so
  does the path bar.  Paths are compared standardized, so a trailing slash
  does not matter; a home folder that is the root pairs with nothing.
  The menu shows no alternate items: its items keep their titles while
  Option is held, because the global menu sends the choice with no modifier
  flags (S-PLAT-403); the command asks the keyboard for Option when it runs
  (the event's flags count as well, which a click in the sidebar carries).
  The keys of these three items work with Option held as well:
  Option-Shift-Command-A opens the USER Applications folder,
  Option-Shift-Command-H Computer and Option-Shift-Command-C Home, and the
  keys without Option open the places themselves.  The toolkit takes a key
  as an item's only with exactly the item's modifiers, so the menu bar
  matches the key of an item whose command reads Option once more with
  Option added to the item's modifiers when nothing matched as it is; the
  command then finds Option in the key press, the same decision as for a
  choice with the pointer.  A key that is an item's with Option among its
  own modifiers still wins, and Option with the key of any other item
  (Desktop, Utilities, the other places) is no key of the menu and does
  nothing, as in the old app.
  If the counterpart folder does not exist, the place itself opens, so the
  choice never does nothing and no folder is created.  A Go place shows in
  the browsing window that was active last, and never in one that has
  closed: a window can still become key on its way out, which does not
  make it the active one again.  Decision: the old
  app opens the counterpart the same way and shows no alternate titles;
  the Utilities, Documents and the other places do nothing different with
  Option there either.  Cards: Q-B-0038, Q-B-0091, Q-B-0245.  Test: unit
  `rewrite/Tests/Workspace/t_PlaceCounterpart.m` and
  `rewrite/Tests/Workspace/t_OptionKeyEquivalents.m` (the keys); contract
  `Tests/Contract/Shell/t_PlaceCounterpart.m` and
  `Tests/Contract/Keys/t_GoDomainKeys.m` (real key presses), both
  applications.
- **S-VIEW-364** Modal dialogs and the menu.  While a dialog runs modally,
  the application's commands must not act behind it: every menu command the
  application validates is disabled, except Cut, Copy, Paste, Select All,
  Undo and Redo, which are enabled only when the dialog's first responder
  can do them now.  Cut needs an editable text with a selection, Copy a
  selection, Paste an editable text, Undo and Redo a step to undo or redo
  in the responder's undo manager; Select All goes to the text with or
  without a selection.  The editing items of a dialog's own text field are
  validated by the field itself, as always.  Cards: Q-B-0040.  Test: unit
  `rewrite/Tests/Workspace/t_ModalEditMenu.m` (the rule; the menu hook needs
  a running application and is not tested).
- **S-VIEW-365** Stationery pads open as copies.  A file whose Finder
  information carries the stationery flag (a folder never does) is a
  template: opening it, by double-click, Open, the keyboard or Open With,
  opens a new copy and never the pad, so the pad is never changed.  The copy
  is made beside the pad and named as Duplicate names a copy (S-OPS-103:
  "Letter copy.txt", then "Letter copy 2.txt"); when the pad's folder
  cannot be written to it goes to a private folder of the user's temporary
  files, under the same name.  The copy has the pad's data, type, creator,
  label and comment, and not the stationery flag, so it opens as any file;
  the pad keeps all of its own.  A copy that cannot be made opens nothing
  (and is logged), because opening the pad itself would edit the template.
  Decisions (the cards give no place or name): the Duplicate name and the
  pad's own folder, so the new document is where the user sees it.  The
  table that maps classic creator codes to application names (Q-B-0241,
  second half) is not part of this: the application is the one that opens
  the file's type as usual, so no table is needed.  Cards: Q-B-0241,
  Q-B-0057.  Test: unit `rewrite/Tests/Workspace/t_Stationery.m` (the copy,
  its metadata, the naming, the read-only folder); the rule sits in
  `GWLauncher openFile:withApplication:`, where every file open ends (the
  viewer, Open With, the Dock stack, Look Inside, the desktop background and
  the request services), and `rewrite/Tests/Workspace/t_Launcher.m` shows the
  application is given the copy.
- **S-VIEW-370** One layout per resize step.  The icon view lays out once for
  a step of a live resize, however many parts of the window report the new
  size: asking it to tile for the size it already has, with no option, item
  or stored place changed since, does nothing, and a change of the visible
  size alone keeps what does not depend on the size: the requests for the
  items' decorations, the stored places and the name plates measured so far
(S-VIEW-421: a layout measures none but the lowest row's).  Every
  other change of an input (icon or text size, spacing, the info line, label
  position, cell shape, grid or arrangement, the items, the stored places, the
  extension display mode) still lays out in full, and an explicit reload
  always does.  Cards: none (performance; profile of the 10 000 item folder,
  `Documentation/rewrite/perf.md`).  Test: unit
  `rewrite/Tests/Workspace/t_IconLayoutScale.m` (counts of layouts and of
  plates measured).
- **S-VIEW-371** Drawing and hit tests touch only the items near them.  The
  icon view works the icon, plate and whole rectangle of an item out when a
  question needs them, from the place of the item and its measured plate
  (S-VIEW-421); on a grid the rows a rect can reach follow from division, and
  freely placed icons are indexed by the height of their centre.  A redraw
  of a dirty rect, the item under a point and the items in a rect look only at
  the items whose rows the rect or point can reach, so their cost does not
  grow with the size of the folder; freely placed icons are found as well as
  grid ones, and the result is what a walk over every item would give (the
  last item in order is on top).  Cards: none (performance).  Test: unit
  `rewrite/Tests/Workspace/t_IconLayoutScale.m` (counts of rectangles
  examined, and the same answers as the plain walk).
- **S-VIEW-420** The stored icon positions of a folder cost nothing until
  they are asked for.  Opening a folder's view state does not read them; the
  first question does, once: the entries of the settings file and of the
  folder's metadata store that still name a file, and the position each file
  carries itself (S-VIEW-031).  Which files carry one the folder's listing
  already knows, from the one read of each entry's information attribute
  that its hidden test makes, so no entry is asked a second time; a folder
  nobody listed, or whose listing tested nothing (dot files are shown), is
  gone through in one pass that makes no object for a file without a
  position.  When the folder is likely to show freely placed icons (icon
  view, no arrangement but the grid) the stores are read on a worker thread
  as the state is made (with the pass over the entries, where the listing
  will not know them), so the view that asks finds it done or waits for the
  rest of it only; a folder shown as a list, in columns or arranged never
  pays for it.  How many positions the stores hold is known without the
  entries (`countInStores`), which is what a view asks while the folder is
  still being listed.  A folder on a mount that may stall is read by the
  guard as before.  Cards: none (performance;
  PERF-07).  Test: unit `rewrite/Tests/Core/t_LazyIconPositions.m` (counts
  of passes, of entries looked at and of waits on the main thread).
- **S-VIEW-421** The icon view is virtual.  Arranged on the grid with no
  stored place in use, the place of item i of the sorted array is the centre
  of grid cell i, worked out when asked; nothing is stored per item.  The
  grid cell is fixed and already has room for the icon, the most lines a
  name may take and the info line, so a place needs no measured name and
  labels cannot overlap.  With stored places (and on the desktop's grid) one
  point per item is kept and nothing else.  A name is measured when its item
  comes into the viewport or one viewport above or below it, or when a hit
  test, a selection rect or a scroll needs that plate; laying out measures
  only the lowest row, which gives the content height, and the placed icons
  that can reach past the known width.  Only the items in the viewport and
  one viewport above and below are asked of the decoration queue (the
  visible ones first), have an info line read, and have a record kept; when
  they leave that band their pending requests are given up and their
  records, measured plates past a cap, and text layouts are dropped.
  Decision: the margin is one viewport each way, so a page scroll lands on
  decorated items.  A view taken out of its scroll view (the window shows
  another view of the folder and keeps this one) has no viewport, and the
  toolkit calls all of it visible: set aside it lets go of what it asked
  for, asks for nothing and looks at none of its items when a batch of
  decorations arrives, and asks anew for what is near its viewport when it
  is shown again.  Cards: none (performance; PERF-07, PERF-11, PERF-12).
  Test: unit `rewrite/Tests/Workspace/t_IconLayoutVirtual.m` (counts of
  names measured, items requested and records kept for 50 000 items, and
  after a scroll), `t_IconLayoutScale.m`.
- **S-VIEW-422** A change repaints the items it touched.  The view remembers
  for each item near the viewport where and how it was last painted
  (selected, active, dimmed, drop target, decorated, info line, the item
  object).  A selection change, a drop target change, a decoration that
  arrived, an info line that arrived and a batch of the folder's model that
  left the size of the content alone repaint only the items whose look or
  place differs, each over its old and its new rectangle; the rubber band
  repaints where it was and where it is.  The whole view is repainted when
  it is first shown, when the content or visible size changes and when an
  option changes.  Cards: none (performance; PERF-12).  Test: unit
  `rewrite/Tests/Workspace/t_IconLayoutVirtual.m` (the rects asked to be
  painted).
- **S-VIEW-423** A line of a name is laid out once while its item stays
  near the viewport: the text storage, layout manager and container of each
  drawn line are kept by line text and reused by every redraw, so a redraw
  allocates nothing per item; a change of ink (selected, active, dimmed) or
  room lays that line out again.  The kept layout draws the same pixels as
  the toolkit's string drawing, which it follows step by step.  The kept
  lines are dropped on a change of text size, label position or theme, and
  when there are more than about a thousand.  The drag picture, which is
  drawn unflipped, uses the toolkit's string drawing.  Cards: none
  (performance; PERF-12).  Test: unit
  `rewrite/Tests/Workspace/t_IconLayoutVirtual.m` (count of lines laid
  out), pixel tests `t_IconLabels.m`, `t_TitleMargin.m`,
  `t_InactiveSelection.m`, `t_BusyItemsDimmed.m`.
- **S-VIEW-424** The info line is never read while laying out or drawing.
  The count of a folder's entries and the pixel size of a picture are read
  on a worker thread for the items near the viewport and handed to the main
  thread, which repaints those items.  A folder's plate has the line from
  the start, so nothing moves when the count arrives; a picture's plate
  gets the line when its size is known.  A changed item (a new object from
  the model) is read again.  Cards: none (performance; PERF-24).  Test:
  unit `rewrite/Tests/Workspace/t_IconLayoutVirtual.m`, `t_IconLayout.m`.
- **S-VIEW-425** An arrow key does not sort.  On the grid the reading order
  is the item array itself and the target is looked for among the rows
  above, of and below the item only; with freely placed icons the reading
  order is sorted once per layout and reused.  The target is the one the
  plain walk over every item gives (S-VIEW-371).  Cards: none (performance;
  PERF-11).  Test: unit `rewrite/Tests/Workspace/t_IconLayoutVirtual.m`.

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
to 0239, 0240 to 0262, 0279, 0305, 0308; Q-B-0043, 0096, 0099, 0102, 0123,
0244, 0246; Q-C-0013 to 0021, 0022, 0026 to 0050, 0051 to 0063, 0066 to 0075,
0077 to 0086, 0088 to 0112, 0113 to 0133, 0134 to 0160, 0243 to 0251.

Left out here because another spec owns them: Q-A-0151, 0152, 0157, 0158,
0159, 0161 to 0163, 0184, 0185, 0197, 0206, 0230, 0306 (drag image,
decoration queue API, selection, double click, spring loading, toolkit
plumbing); Q-B-0021, 0044, 0103, 0124, 0247, 0249, 0252 (Info window, open
and Trash flight animations, window ownership, activation); Q-C-0064,
0065 (dropped), 0076 (duplicate), 0087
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
2. Arrange Logically is now specified in full (section 1.6, S-VIEW-050 to
   S-VIEW-066, written from the old app's behavior on 2026-12-16).  It
   replaces the proposal that stood here: the old app has no left/right
   split, no machinery column and no hash (S-VIEW-058, S-VIEW-063).  Decided
   on 2026-12-16: (a) the command sets the README and GNUmakefile labels
   (S-VIEW-065), as the user asked for it; (b) the first-open arrangement
   (S-VIEW-066) lays the icons out without writing positions or labels
   (S-VIEW-036); (c) an active arrangement is turned off first (S-VIEW-064).
5. Rewind is now specified in full (section 4.8, S-VIEW-341, S-VIEW-350 to
   S-VIEW-362): ZFS `.zfs/snapshot` as the only snapshot source, the Go menu
   items, the Rewind window, restore, threading, and the schedule sheet and
   files.  Decided
   on 2026-12-16: (a) a partial copy of a failed restore is removed
   (S-VIEW-358); (b) restoring stays a plain background copy, as in the old
   app; (c) ZFS is the only snapshot source until other schemes are asked
   for (S-VIEW-350).
6. Bugs of the old app found while writing sections 1.6 and 4.8, listed so
   they are not carried: Arrange Logically was enabled in list and column
   views, where it raised an internal error (S-VIEW-050); with the Desktop
   in front it arranged some other folder window (S-VIEW-050); application
   bundles were classified as plain folders, never as the main artifact
   (S-VIEW-053); dot folders other than the eight listed ones were treated
   as ordinary folders instead of infrastructure, unlike dot files
   (S-VIEW-053); with an arrangement active, Arrange Logically rewrote the
   stored positions while nothing moved (S-VIEW-064); the items of a
   snapshot were listed on the main thread (S-VIEW-357); "1 items
   restored." and "1 snapshots" (S-VIEW-356, S-VIEW-362).  Dead logic that
   needs no rule: a per-role "user-facing" score and a ranking among several
   main artifacts were computed but never changed a position.
3. Full screen (S-VIEW-335) and scroller fractional-scale autohide
   (S-VIEW-343) have no cards yet; they need cards from the PLAN items.
   Full screen is checked against both applications by Viewers/t_FullScreen.m.
4. Many rules here wait for WTP calls (scroll, mouse events, list columns,
   column query); they are tested once WTP has them.
