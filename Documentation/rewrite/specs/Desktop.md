<!-- SPDX-License-Identifier: BSD-2-Clause -->
<!-- Copyright (c) 2026 Simon Peter -->

# Behaviour spec: Desktop and Dock

Status: draft 1 for review by the lead, 2026-12-16.  Written clean room
(PLAN section 3): prose only, no code, no identifiers of the inherited
implementation.  Public AppKit and GNUstep names, EWMH and freedesktop names,
defaults keys, DO and DBus interface names are used where they are the
contract.

Scope (PLAN section 7, items 3 and 6): two areas, one section each.

1. Desktop: the desktop window, its icons and layout rules, the root and the
   volumes on the desktop, the background, Clean Up, drag and drop onto the
   desktop, monitors, window type.
2. Dock: tiles, pinned and running applications, the Trash tile, stacks,
   magnification, position and style, persistence, launching, dead pinned
   tiles, drag to reorder, badges and progress, miniatures.

The icon grid, free placement, arranging and the persistence of positions are
IconLayout rules (Views.md, S-VIEW-001 to S-VIEW-038) and appear here only
where the desktop adds to them.  Selection, rename, drag and drop negotiation
and spring loading belong to the SelectionModel spec.  Mount tables, the
disk image helpers and X11 plumbing belong to the Volumes and Platform specs;
only their observable results appear here.

Conventions.  Rule ids are S-DESK-NNN and S-DOCK-NNN.  Each rule ends with
its source cards and its test.  Tests are paths below `Tests/Contract/`;
"missing" means no contract test exists yet.  Where the old unit tests under
`Tests/Desktop/` and `Tests/Dock/` pin a rule white-box, the rule names them
as "old unit"; they are evidence, not contract tests.  "Finder" means Finder
10.6.8, the oracle of `Documentation/FEATURES.md`.  Lengths are points
unless stated; "pixels" are device pixels.  Where a rule says "decision" it
records a choice that departs from the old app or was taken on 2026-12-16.
"Note" marks a place where the old app is wrong and the rule states the
correct behaviour.

---

## 1. Desktop

Purpose.  A full-screen window behind everything else that shows the
contents of the user's Desktop folder, the root volume and the mounted
volumes as icons over a picture or a colour.  Its icons are the same icons
as in folder windows (one model, one set of behaviours); the Desktop adds
placement rules, the volume list, the background and its relation to the
Dock and the menu bar.

### 1.1 The window

- **S-DESK-001** There is one desktop window per session.  Its frame is the
  whole X screen: the union of all monitors, taken from the X server itself
  and not from the toolkit's screen list, because after a live RandR resize
  the list keeps reporting the old geometry and the root window would show
  through.  Cards: Q-B-0209.  Test: Shell/t_Desktop.m (there is one desktop
  window).
- **S-DESK-002** The window has the desktop window type
  (`_NET_WM_WINDOW_TYPE_DESKTOP`), is below all other windows
  (`_NET_WM_STATE_BELOW`), sticky on every workspace (`_NET_WM_DESKTOP` of
  all desktops) and carries its process id (`_NET_WM_PID`), so the window
  manager can tell a click on the desktop from the application whose window
  already has the focus.  The properties are written after the window is
  first ordered front, once the X window exists.  Its level in the toolkit
  is the desktop level.  Cards: none.  Test: unit `rewrite/Tests/Platform/t_WindowServer.m`.
- **S-DESK-003** The window covers exactly the screen.  A theme that shows
  menus inside windows must not make it grow; its content size is the screen
  size in every theme.  Cards: none.  Test: unit `rewrite/Tests/Platform/t_WindowServer.m` (the frame covers the root; the theme part needs a window).
- **S-DESK-004** A click on the desktop makes Workspace the frontmost
  application, but only a click does: the desktop also receives the focus
  when a folder window goes away or is replaced, and that must not activate
  the application or take the active window from another one.  The menu
  bar shows the menus of the application the window manager names frontmost
  (`_ACTIVE_APPLICATION`), and the window manager never sees a press on the
  desktop, so every left or right press on it (empty or on an icon) sends
  the window manager's `_ACTIVATE_APPLICATION` message with Workspace's
  process id, whether or not the toolkit believes it is active already:
  focus alone left the menus of the application in front.  Cards: none.
  Test: Workspace/t_DesktopStart.m (the click rule, GWDesktopEventActivates,
  GWDesktopEventReportsFrontmost), Shell/t_DesktopActivation.m (real clicks
  on the empty desktop and on an icon after clicks into the text editor make
  Workspace frontmost every time).
  The desktop window lies at the desktop level and a click never makes it
  key, so while a folder window or a panel is key every press on the desktop
  is a first mouse event: the icon view takes it (`acceptsFirstMouse`), or the
  icons would stop answering clicks, double clicks and drags as soon as the
  first folder window is open.  Test: unit `Workspace/t_DesktopHit.m` (the
  view takes the first mouse event) and `Contract/Shell/t_DesktopClicks.m`
  (real pointer clicks select and open desktop icons while a folder window is
  key).
- **S-DESK-005** A press on the empty desktop clears the desktop's
  selection, also when it puts away an open Dock stack (S-DOCK-047).  That
  press goes no further, so the stack reports its point on the screen and
  the desktop judges it: it clears the selection only when the point is on
  no other window of Workspace (folder windows, panels, the Dock's bar, or
  the Dock's whole room while magnification is armed), on no window of
  another program and on no desktop icon; a press on an icon puts the stack
  away and selects nothing.  It leaves a name being edited alone.  (The old
  application puts the stack away and keeps the selection.)  Cards:
  Q-B-0186.  Test: unit `rewrite/Tests/Workspace/t_DesktopArea.m` (the
  decision) and `rewrite/Tests/Workspace/t_DockController.m` (the point
  reported), contract `Contract/Shell/t_DockStackClick.m` (real pointer
  clicks on the empty desktop, a folder window and a desktop icon).
- **S-DESK-006** When the application activates, the desktop window takes
  the global menu and is made the active X window, so the menu server shows
  the menus at start-up; when the menu is cleared the desktop is off the menu
  bar.  Cards: Q-B-0206.
  Test: not unit (needs a live window server and menu server).
- **S-DESK-007** The default `no_desktop` (bool, default false) starts
  Workspace with no desktop window and no desktop icons.  The Dock still
  runs (S-DOCK-001).  Cards: none.  Test: not unit (one defaults read in
  GWAppDelegate startDesktop, which needs NSApp).
- **S-DESK-008** The desktop is the first thing on the screen at start-up:
  it is shown before the menu is built and before the Dock's last sources are
  known, and no viewer window opens by itself.  Cards: Q-B-0110.  Test:
  missing.

### 1.2 Monitors, scale and the usable area

- **S-DESK-009** Desktop coordinates are in points: device pixels divided by
  `GSScaleFactor` of the desktop.  Icons, margins, the picture and the Dock
  keep one physical size at every scale factor, and a factor below 1.0 is
  honoured.  The desktop window itself covers the whole screen in device
  pixels at every factor (S-PLAT-206).  A changed `GSScaleFactor` is laid out at once, not at the next
  restart: the desktop watches the defaults, and a new factor rebuilds the
  monitor geometry and lays out the desktop, its picture and the Dock again.
  Cards: Q-B-0201, Q-B-0220.  Test: unit `rewrite/Tests/Workspace/t_DesktopRules.m` (old unit: Tests/Desktop/t_GWDesktopGridGeometry.m; the watch of the defaults needs the desktop).
- **S-DESK-010** The primary monitor is chosen by one rule, shared with the
  menu bar and the Dock so all three land on the same monitor: (1) the RandR
  primary output's rectangle, if one is set and lit; else (2) the lit monitor
  that contains the origin of the root window; else (3) the first lit monitor
  in output order; else (4) the whole X screen.  Cards: Q-B-0146, Q-B-0202,
  Q-B-0198.  Test: unit `rewrite/Tests/Platform/t_Geometry.m`.
- **S-DESK-011** Icons live only on the primary monitor.  The area they may
  use is the primary monitor minus the menu bar strip at its top, minus a
  small margin at top and bottom, minus the edge the Dock takes (its width at
  the left or right, its height at the bottom).  Other monitors show only the
  background.  A hidden Dock (S-DOCK-006) takes no part of the area.  Cards:
  Q-B-0202, Q-A-0305.  Test: unit `rewrite/Tests/Workspace/t_DesktopArea.m`
  (GWDesktopUsableArea and GWDesktopIconArea).
- **S-DESK-012** When the primary monitor changes, or a monitor is plugged
  in or out, the window is re-framed to the server's current geometry, the
  usable area is recomputed and the icons and Dock follow the new primary.
  Re-tiling waits until the backend has settled, because right after a
  resolution change the backend may still convert coordinates with the old
  height; the re-frame is debounced and skipped when the frame already
  matches.  Manual positions that now fall outside the usable area are
  rescued (S-VIEW-033).  Cards: Q-B-0209, Q-B-0146.  Test: not unit (the debounced re-frame
  needs a window and a window server; t_Geometry covers the conversion).
- **S-DESK-013** The desktop reserves no strut of its own.  The Dock
  reserves its strut (S-DOCK-004); the menu bar's strut belongs to the menu
  application.  Cards: Q-B-0198.  Test: not unit (a negative property of a window; the
  Dock strut is in t_Geometry, S-PLAT-103).

### 1.3 Contents

- **S-DESK-014** The desktop shows the contents of the Desktop folder in the
  user's home folder, and the volumes of S-DESK-016.  The folder is created
  when missing at start-up; if it cannot be created an alert says so and the
  application ends.  The Trash folder in the home folder is created the same
  way.  A file moved away from the folder disappears from the desktop and is
  never kept as a phantom icon.  Cards: Q-B-0111.  Test: Workspace/t_DesktopStart.m (the folders are made,
  GWDesktopEnsureFolders; the alert and the vanishing file are not unit:
  need NSApp and a watcher).
- **S-DESK-015** The Desktop shows no Trash icon.  The Trash is the Dock's
  last tile (S-DOCK-013), as in Finder.  Cards: none.  Test: unit `rewrite/Tests/Workspace/t_DockController.m` (the Trash is the last tile).
- **S-DESK-016** The root file system and every mounted volume appear as disk
  icons on the desktop, before the items of the Desktop folder, whatever the
  sort order (S-CORE-023).  The root is named by the localized name of the
  system disk.  The list of volumes is read from the kernel mount table and
  never by asking each mount for its status, because one hung network or FUSE
  mount would freeze the desktop.  Pseudo file systems are excluded by the
  same list the rest of the application uses; a device's partition number is
  stripped by a heuristic for the name, and its type is read from the device
  tree, not from the mount point.  The root is drawn with the hard disk
  picture the installed theme provides (a grey drive seen from above), not
  with a computer or monitor picture (T-039).  A volume whose mount point
  has a component that starts with a dot (`/media/.hidden`,
  `/run/user/1000/.cache/x`) is one a program keeps for itself and is shown
  neither on the desktop nor in the sidebar.  Cards: Q-B-0098, Q-B-0120,
  Q-B-0061, Q-B-0212.  Test: Shell/t_Desktop.m (root before files; skips until WTP
  lists the desktop), Shell/t_DesktopVolumes.m (a share under a dot folder),
  unit `rewrite/Tests/Platform/t_Volumes.m`, old unit Tests/Desktop/t_GWVolumeIDMountTable.m.
- **S-DESK-017** Once a path is a desktop disk, every presentation of that
  path is a disk: the path bar, the window of its parent folder and the Info
  window show the disk's icon and kind, not a folder's (the pictures of a
  disc is S-DESK-050).  Volumes that the
  workspace's own list does not report (FUSE mounts made by the network
  volume manager) are tracked by the desktop itself.  Cards: Q-B-0217.  Test:
  missing (Shell/t_NeedsWTP.m skips).
- **S-DESK-050** A mounted volume wears the hard disk of the installed
  theme (S-DESK-016) or, when it is an optical disc, `CD.icns`; never the
  globe, which only the Network place wears (S-NET-110).  This holds for a
  share as well: a mount of a network file system or of a FUSE program that
  reaches a server is a disk where it is shown.  A disc is a volume of a
  drive named sr, scd, cd or acd with a number, of the file system iso9660,
  cd9660 or udf, or mounted by the FUSE program fuseiso.  Any other volume,
  an image of a hard disk mounted through a loop device included, wears the
  theme's hard disk, also in the path
  bar, the sidebar and the Info window.  The picture is the same wherever the volume is
  drawn: the desktop icon, the path bar, the sidebar's rows and the Info
  window; the three files ship as `.icns` in the application's Resources,
  which GNUstep reads itself, so nothing is converted.  Cards: none (old
  application's A/B shots).  Test: unit
  `rewrite/Tests/Workspace/t_VolumePictures.m`, Shell/t_DesktopVolumes.m (an sshfs
  share beside the System Disk).
- **S-DESK-051** Close Window closes the window that has the keyboard: a panel
  in front (Preferences, About, History, View Options, Get Info) goes and the
  folder window behind it stays.  The modal Go to Folder dialog has no close
  box, so Command-W leaves it and the window behind it as they are.  The
  same holds with the Desktop clicked last or no folder window open at all:
  Preferences, About, Look Inside, Get Info and Get Summary Info close by
  Command-W in front of the Desktop too.  Test: Keys/t_KeyCommands.m,
  Keys/t_KeyWindows.m, unit `rewrite/Tests/Workspace/t_CloseTarget.m`.
- **S-DESK-052** Over the desktop the pointer is the arrow and the icons take
  every click and double click.  The I-beam shows only over the name field of
  a rename, and the field goes with the rename however it ends (Return,
  Escape, Tab, a click beside it).  Workspace leaves no window of its own,
  seen or not, over the desktop, and a window of another program that was
  minimized while it lay over the icons does not keep the pointer there,
  whichever way it was minimized (WM_CHANGE_STATE, _NET_WM_STATE, Command-M).
  The window manager may keep a minimized window mapped while the Dock shows
  it live; it then must let the pointer through it.  Test:
  Shell/t_DesktopPointer.m.
- **S-DESK-053** A disk's name on the desktop is edited in place like a
  file's (S-CORE-075: a click on the name of the only selected icon, or
  Return), with the same name field, where its label can be written by the
  rules of the Info window (S-INSP-202, S-PLAT-611).  The startup disk, a
  read-only disk, a disc, a disc image and a share open no field.  The name
  typed goes through the same disk rename as the Info window's Name field:
  it is shaped to what the disk's format takes, a name that changes is shown
  first, the label is written by the helper, and a failure shows one alert
  titled "The disk could not be renamed." with the reason.  The rules for
  renaming files (S-CORE-080, S-CORE-081) are not asked.  The sidebar's
  disks and the window of the startup disk are not renamed in place, as in
  the old application.  Test: unit `rewrite/Tests/Workspace/t_DiskNameEdit.m`.
- **S-DESK-018** A volume's icon reads its label again when it is shown, so
  a rename made since is visible.  Cards: none.  Test: unit `rewrite/Tests/Platform/t_Volumes.m` (a rename shows at once).

### 1.4 Icons and layout

- **S-DESK-019** New desktop icons fill the grid column by column, from the
  top of the rightmost column downwards, then to the next column on the left.
  This is Finder's desktop order.  The grid is a property of the desktop, not
  a second algorithm (S-VIEW-003).  The icons of the first row have their
  top at the top of the usable area, 12 points below the menu bar, and a
  name starts 3 points below its icon, as in folder windows (T-039).
  When items come or go, every other icon keeps its place, the gap stays
  open and a new item takes a free cell, as in the old application; a
  changed screen lays the grid out anew.  Test: unit
  `rewrite/Tests/Workspace/t_CleanUpOrder.m`, Keys/t_DesktopArrange.m.
  Cards: Q-A-0165.  Test: Shell/t_Look.m (the system disk's icon and name).
- **S-DESK-020** The grid is right-aligned.  As many whole columns as fit in
  the usable area are used; the rightmost column keeps half a gap from the
  right edge of the area, as columns keep half a gap from each other; the
  space left over is on the left.  Flush against the edge, long names would
  run into it and the column would look out of step.  Desktop columns are
  at least 128 points wide, so names of a full plate in neighbouring columns
  never touch; the half column is the whole margin at the right edge (the
  monitor's edge, or the Dock's when it is at the right), and the side
  margin applies at the left only.  With the default icons the system
  disk's centre is then 64 points from the right edge, as in the old
  application's empty desktop (T-039).  Cards: Q-B-0201.  Test: unit `rewrite/Tests/Workspace/t_DesktopGrid.m`.
- **S-DESK-021** Icons honour saved positions.  A position comes from the
  per-file FinderInfo location first and from the folder's `Iloc` record
  second; a stored (0, 0) or (-1, -1) means "none" and the icon is placed
  automatically.  Only icons without a stored position are placed by the
  grid.  Cards: Q-A-0170.  Test: unit `rewrite/Tests/Workspace/t_DesktopRules.m` (none-means-none) and `rewrite/Tests/Core/t_IconPositionPriority.m` (the per-file location first, then the folder's store, then the cache).  Built: the desktop reads its positions through the same `GWFolderViewState` as every viewer (spatial reading, S-VIEW-031), so there is one rule and the per-file location is read first.
- **S-DESK-022** Position writes follow S-VIEW-035, and on the desktop all of
  them go through one writer: a drag, Clean Up, or a dropped file's wanted
  position produces one coherent write, debounced by about 0.35 s, a later
  position for a file replacing an earlier one, to the folder's store and the
  per-file attribute (or the per-volume cache).  A dropped file that its
  operation brings only after that write ran (an operation slower than the
  delay) is written when it arrives.  Cards: Q-B-0079, Q-A-0178.
  Test: unit `rewrite/Tests/Workspace/t_DesktopArea.m` (which arrivals a drop
  still waits for); the one writer, scheduleWrite and writePositions, lives in
  the window controller and needs a window and a folder store.
- **S-DESK-023** The usable area also decides what is "off screen": a stored
  position under the Dock, under the menu bar or on another monitor is
  rescued onto a reachable place by the single position conversion of
  S-VIEW-033, never hidden.  Cards: Q-A-0305, Q-A-0172.  Test: unit `rewrite/Tests/Workspace/t_PositionRescue.m`.
- **S-DESK-024** The desktop's view options (icon size, text size, label
  position, info line) are those of the Desktop folder's own store, so a
  size set in a folder window of the Desktop, or by Finder, shows on the
  desktop too.  The `desktopinfo` default holds the same values as a
  fallback for the time before the folder has a store (keys `iconsize`,
  `labeltxtsize`, `iconposition`, `fsn_info_type`, `ext_info_type`) and
  holds the background alone (S-DESK-029).  With neither the icon size is
  the app's (`iconsize`, set by the Icons preferences slider, S-PREF-104),
  as for every folder without a size of its own (S-VIEW-349), so a new
  account shows 48-point icons with 12-point names, never a folder
  window's 64-point default (T-039).  A change of the app's size shows on
  the desktop at once, live while the slider moves, and also when another
  tool writes the default.  Stored places keep their cells: each takes the
  same cell of the grid at the new size, so larger icons never overlap and
  a column that no longer fits goes on in the next one, in the same order;
  of two places nearest one cell the nearer keeps it and the other takes a
  free cell.  The new places are written to the store, so size and places
  hold after a restart, and returning to the old size gives the old places
  back.  Decided: the desktop shares the app's size, as the old
  application does when it starts (it does not follow a change while it
  runs, and lets enlarged icons overlap).  A setting is
  written to the
  store only when it really changes, so a same-value apply does not touch
  the folder or wake the watcher.  Cards: none.  Test: Shell/t_Look.m
  (48-point icons without stored options), Shell/t_DesktopIconSize.m and
  Scale/t_ScaledDesktopIconSize.m (the size followed at once, no overlap
  after Clean Up), unit `rewrite/Tests/Workspace/t_DesktopGrid.m` (the
  size chosen, the places kept in their cells).
- **S-DESK-025** Names on the desktop are drawn light, each with a dark copy
  one point lower as its shadow,
  so they read over any picture; hit testing and renaming use the same cell
  as in a folder window and the point is converted to the icon's own
  coordinates before it is tested.  Note: the old label test used the window
  point and started a rename on any icon when the click was near the window
  origin.  Cards: Q-A-0196, Q-B-0203.  Test: unit `rewrite/Tests/Workspace/t_DesktopHit.m` (pixels of the name and
  its shadow; old unit: Tests/Desktop/t_GWDesktopIconLabel.m), contract
  `Shell/t_DesktopLook.m`.
- **S-DESK-026** Clean Up and Clean Up By on the desktop follow S-VIEW-019 to
  S-VIEW-021 with the desktop's grid (S-DESK-019, S-DESK-020): the root first,
  then the other volumes, then the rest in the chosen order.  Both are in the
  empty-space menu of the desktop and in the menu bar when no folder window
  is in front.  Arrange Logically is not offered on the desktop.  Cards:
  Q-B-0099, Q-B-0089.  Test: Shell/t_Desktop.m (the empty-space menu has
  Clean Up and Clean Up By).

### 1.5 Background

- **S-DESK-027** The background is a colour, or a picture over a colour.  The
  stored style is one of four codes: 0 center (default), 1 fit, 2 tile, 3
  scale.  Center draws the picture at its own size at the middle of the
  monitor; fit stretches it over the whole monitor; tile repeats it from the
  top left; scale makes it as large as fits with its aspect kept and centers
  it.  Tile keeps the picture at its own size (S-DESK-028) whatever that
  size is, and every monitor is tiled from its own top left, so a picture
  larger than the monitor shows its top left corner.  Decided: the old app
  showed such a picture centered, so tile looked like center with the usual
  screen-sized pictures and seemed not to work; the classic convention
  tiles it.  Note: the names "fit" and "scale" are
  the stored codes and the preference labels; the behaviour above is what
  they must keep to stay compatible with stored values.  Cards: none.  Test: unit `rewrite/Tests/Workspace/t_DesktopPicture.m` (the places, and the
  rendering of a tiled picture at 1 and 2 pixels a point).
- **S-DESK-028** The picture is rendered once per monitor into that monitor's
  device pixels and drawn 1:1, so it is resampled once and is sharp at any
  scale factor and with monitors of different scale.  A centered or tiled
  picture has its own size at that monitor's scale, so its physical size does
  not change with the factor.  The rendering is kept until the image, the
  style or a monitor's geometry changes; a cache keyed by size alone is not
  reused for another monitor of the same size.  The wallpaper never fills
  with a stale monitor rectangle: when the screen list and the X geometry
  disagree, the whole view is painted as one monitor.  The picture is
  upright: its top edge is at the top of the monitor.  The desktop's view
  counts y downwards and a rendering is a cached image, which the toolkit
  draws upside down into such a view unless told to respect the flip; the
  same holds for every icon drawn into a flipped view (T-039).  Cards:
  Q-B-0220, Q-B-0209, Q-B-0200.  Test:
  rewrite/Tests/Workspace/t_DesktopBackground.m (upright in a flipped and a
  plain view); old unit: Tests/Desktop/t_GWDesktopBackImageGeometry.m,
  Tests/Desktop/t_GWDesktopBackImageBitmap.m.
- **S-DESK-054** The desktop holds its picture only while it makes the
  renderings of S-DESK-028.  The file is read when the desktop is first
  drawn, not when the setting is read, once for all monitors; when every
  monitor has its rendering the decoded picture is let go, and it is read
  again when the picture, the style, the colour or a monitor changes.  The
  picture is drawn without the copy the toolkit would keep of it in the
  window server (its cache mode is never), since it is drawn once per
  monitor.  A file that cannot be read is asked for once, not at every
  drawing.  Before, the decoded picture (a 1536 x 1024 photo is 6 MB, and
  as much again in the window server) stayed for the whole session beside
  the renderings.  Measured with the default picture on an 800 x 600
  screen: 12 MB less pixmap memory in the X server and 10 MB less resident
  memory.  Cards: none.  Test: unit
  `rewrite/Tests/Workspace/t_DesktopPictureLoad.m`.
- **S-DESK-029** The background's settings are in the `desktopinfo` default:
  `usebackimage` (bool), `imagepath`, `imagestyle`, and `backcolor` with
  `red`, `green`, `blue`, `alpha`.  They are written only when Workspace's
  own preferences change the background, not at quit, and the write starts
  from the stored dictionary so keys written elsewhere stay.  A change made
  by another tool (the System Preferences pane, the `defaults` tool) while
  Workspace runs is followed at once.  An image that cannot be read shows no
  picture; the chosen style is still saved.  A removed `backcolor` brings
  back the one default colour (GWPreferencesDescriptions), which the layout,
  the desktop and the Preferences well all take through one conversion.
  Cards: Q-B-0208.  Test: Workspace/t_BackgroundColor.m (the picture half
  is missing).
- **S-DESK-030** The context menu of empty desktop space is the empty-space
  menu of a folder window (it has the Clean Up and Label submenus, S-VIEW-020)
  plus, after a separator, "Change Desktop Background..." when a System
  Preferences pane for it is installed (it opens that pane) and "Workspace
  Preferences".  A click on empty space first clears the selection.  Cards:
  Q-B-0089.  Test: Shell/t_Desktop.m (the empty-space menu has the clean-up
  submenus).
- **S-DESK-031** A new or changed icon image (an application icon found
  late, a label colour) reaches the desktop like every other presentation of
  the item; no view keeps a generic icon for the rest of the session.  Cards:
  Q-B-0018.  Test: Misc/t_NeedsWTP.m (Q-B-0018, skips: needs WTP).

### 1.6 Interaction

- **S-DESK-032** A press hits an icon only on its image or its name, the same
  test a click goes through.  Double click opens (S-VIEW-305); the opening
  entry point is the one used everywhere.  Return renames, Space and the arrow keys act as in folder windows, and a space typed while a name is edited is part of the name.  Cards:
  Q-B-0203.  Test: unit `rewrite/Tests/Workspace/t_DesktopHit.m`; the keys (arrows through the grid, Tab, typing, Return and Enter, Command-Delete, Command-O, Command-Down, Command-` between folder windows only) are measured on the old application in Keys/t_DesktopKeys.m.  A renamed icon keeps its place on the Desktop and in folder windows (S-VIEW-035 b; Keys/t_RenamePlace.m).
- **S-DESK-033** The desktop reports its selection like a viewer window does,
  so Look Inside, the menus and WTP use one query, and an arrow key typed in
  the Look Inside panel moves the desktop selection.  Cards: Q-C-0207.  Test:
  Items/t_LookInside.m.
  The desktop is also where the menu commands go when no folder window is in
  front, and a click on it makes its window key, though it lies at the
  desktop level; the window manager's focus lands on it, not on the Dock, so
  the application stays active and its menu bar stays.  Test:
  Shell/t_DesktopMenus.m.
- **S-DESK-034** A right click on a selected icon opens the item menu for the
  whole selection; on an unselected icon it first selects only that icon.  The
  menu of a disk has Eject and Copy.  Cards: Q-B-0203.  Test: Shell/t_Desktop.m (the
  root disk can be selected and offers Eject).
  With only the desktop open the menu bar answers as the old application
  does: Look Inside, Find (a search of the Desktop folder, in a window of
  it), Print, the labels, New Folder and Clean Up are enabled with nothing
  selected, Paste waits for something cut or copied, and the Compress item
  names a single item by its last path component, so the root disk is "/".
  With the Desktop key, Close Window closes the frontmost folder window, as
  the old application does (it offers the item for the System Disk window it
  opens at start); with no folder window open it is dimmed.  A selected disk enables the same File and Edit items
  a file does: Cut, Copy, Duplicate, Make Alias, Compress, Move to Trash and
  Delete Immediately (measured on the old application); its context menu is
  Open, Open in Terminal, Eject, Format Disk... (only for a disk that may be
  formatted, S-ISO-501), Get Info, Look Inside, Copy and Git
  (S-EXT-110), without Duplicate, Make Alias or Move to Trash.  Duplicate,
  Compress and Make Alias act on the disk as on any item, beside it, where
  the engine asks to authenticate when the folder is not writable: the old
  application answers Make Alias on "/" with "You don't have permission to
  change \"/\"" and the authenticate question.  Cut, Move to Trash and
  Delete Immediately take no disk along (S-DESK-039): they were not tried on
  the old application because trashing or deleting the root is destructive,
  so they do nothing for a disk alone.  Open as Folder is also on offer for
  a selected disk or folder, and Look Inside in the context menu of a disk.
  Test: Shell/t_DesktopMenus.m, Shell/t_ParityMenus.m.
- **S-DESK-035** Ejecting the root file system is refused with an alert and
  the root icon stays; other items in the same selection are not touched.
  The alert names the disk as it is shown ("System Disk"), not by its path.
  Cards: Q-B-0107.  Test: Shell/t_Desktop.m, unit
  `rewrite/Tests/Workspace/t_InteractionRules.m`.

### 1.7 Drag and drop onto the desktop

- **S-DESK-036** Icons dragged inside the desktop only change position, with
  no file operation.  Icons that left the desktop during the drag and come
  back are put down where they were released, not "moved onto themselves".
  Cards: Q-A-0165.  Test: unit `rewrite/Tests/Workspace/t_DesktopDrag.m`.
- **S-DESK-037** Files dropped on empty desktop space from elsewhere move
  into the Desktop folder when their source folder is writable and are copied
  otherwise; the copy and link modifiers do as in folder windows.
  The wanted drop positions are recorded before the operation starts, so the
  icons that appear when the file system change arrives land where they were
  dropped (S-VIEW-035).  Files from the Trash are put out (S-CORE put-back
  rule, Q-A-0146).  Cards: Q-A-0146, Q-B-0079.  Test: unit `rewrite/Tests/Workspace/t_ItemCollection.m` (S-CORE-088), `rewrite/Tests/Workspace/t_RenameSession.m` (S-CORE-091).
- **S-DESK-038** A file or selection dropped on a folder icon of the desktop
  moves into that folder at once, without a question (a move can be undone).
  Cards: none.  Test: unit `rewrite/Tests/Workspace/t_ItemCollection.m` (S-CORE-088: a drop onto a folder is a move); missing in Contract (`Tests/dnd_drop_onto_desktop_folder.uitest` is a uitest, not contract).
- **S-DESK-039** Disk icons are never moved into the Desktop folder by a drop;
  a drag that contains only disks is a drag of disks (it can end on the Dock's
  Trash, S-DOCK-040, where it ejects).  The folder drop rule
  (`GWFolderDropOperation`) refuses any drag that holds a mount point, by the
  mount table, which is read once per drag session (the dragged paths do
  not change during a drag), not at every update.  Cards: Q-B-0203.  Test: unit `rewrite/Tests/Workspace/t_InteractionRules.m` (set S-DESK-039; the Trash eject needs the desktop).
- **S-DESK-040** While a drag is over the desktop, the feedback follows the
  pointer without grid snapping; the drop target highlights are those of
  folder windows.  Cards: none.  Test: unit `rewrite/Tests/Workspace/t_DesktopDrag.m` (the layout gives the feedback at the pointer, snapToGrid off).

### 1.8 Volumes appearing and going

- **S-DESK-041** A newly mounted volume gets its icon at once, also while an
  alert is open (the watcher hands its result over in modes that include
  modal alerts).  Viewers showing the volume's parent folder show it, the
  sidebar lists it, and a viewer that was showing the parent folder
  navigates to the new volume so the user sees its contents.  Cards:
  Q-B-0214, Q-B-0217.  Test: unit `rewrite/Tests/Platform/t_Volumes.m` (the diff of mounts; the icon, viewers and sidebar need the desktop).
- **S-DESK-042** Unmounting a volume removes its icon, closes every viewer
  window that shows it and rebuilds the sidebar.  An ejected or unmounted
  volume that is still in a tracked list is removed from it so a timer does
  not process it again.  Cards: Q-B-0213, Q-B-0219.  Test: unit `rewrite/Tests/Platform/t_Volumes.m` (the diff and the removal record; the windows need the desktop).
- **S-DESK-043** A volume that disappears without having been announced shows
  one alert, but only a disk, image or disc this user's desktop shows: not
  an image some program mounted outside the volume folders (a test or a
  build under /mnt or /tmp), which the desktop never showed, not a hidden
  mount, and not a volume under another user's volume folder (the old
  application shows and alerts for the latter; on a shared machine every
  other session's unmount then stopped this one with a modal alert, so
  this is a decision).  The alert, "Volume Removed Unexpectedly", names the
  volume and advises ejecting before unplugging.  An announcement (from Workspace,
  from another application, or from the eject and umount command line tools
  through their flag file, which is read once and removed) covers exactly one
  removal and expires after 30 seconds; a new mount resets it; a failed
  unmount does not silence a later real removal.  The command line tools
  are the application's own (`rewrite/Tools`, installed as `eject` and
  `umount` in the system Tools folder, which the session's search path and
  sudo's secure path put ahead of the system's directories): they write the
  paths named on the command line, one a line, to `/tmp/.gw-umount-flag`,
  run the system's command with the same arguments and return its status;
  when it fails they remove the file again.  The file is written with the
  rights of the user who asked (the one sudo, doas or pkexec ran them for),
  never through a link, nor into a file with other names or of another
  owner, so a root eject cannot be pointed at another file.  The
  application takes the file on the mount watcher's thread when the table
  changes; a named mount point, device or whole disk covers every volume
  on it, and the 30 seconds count from when the file was written.  The
  path and the line format are those the old application's tools use (seen
  by running them), so either copy of the tools serves either application
  (checked by hand as root in a private mount namespace, all four pairings,
  with an ext4 stick under /media: a wrapped unmount raises no alert, the
  system's own umount does).  Network volumes are flagged as expected for a
  short time so a reconnecting share raises no alert;
  ordinary volumes never are.  A volume that vanishes from the mount table
  for a moment and is back is not removed.  The alert is not raised from
  inside the mount watcher's own callback, because its modal loop would
  re-enter the handler while the volume is still listed.  Cards: Q-B-0218,
  Q-C-0225.  Test: unit `rewrite/Tests/Platform/t_Volumes.m` (also the
  announcement),
  `rewrite/Tests/Workspace/t_InteractionRules.m` (the wording).
- **S-DESK-044** The mount watcher blocks in the kernel for changes and never
  runs a status call per mount on a timer.  The sources are the mount table
  (polled on Linux, stopping on an invalid-descriptor event), the file system
  change filter on the BSDs, the disk-arbitration helper on NextBSD, and
  polling every 5 seconds on OpenBSD (1.5 seconds where polling is the
  fallback).  Stopping the watcher wakes it through a pipe and waits a
  bounded time.  Verification of volumes runs off the main thread; changes
  to the desktop are always made on the main thread.  Cards: Q-B-0215,
  Q-B-0216, Q-B-0212, Q-C-0227.  Test: unit `rewrite/Tests/Platform/t_Volumes.m`.

- **S-DESK-049** When the startup disk has less than 3% free, a notice titled
  "Low Disk Space" says "The startup disk has less than 3% free space." and
  "Only 2.3% (5881 MB) available." with the share to one decimal and the
  megabytes (1024 x 1024 bytes) left, under the system's caution sign, with
  one OK button, at launch and whenever the disk falls below the line later:
  the disk is read again every two minutes, each time on a thread of its own
  so a slow disk never stalls the main thread.  The notice comes once each
  time the free space falls below 3%, not again while it stays below, also
  after OK (the old application, run with a starved disk: one notice at the
  first reading below the line, none at the readings after it, open or
  dismissed), so the alert never nags.  It is the toolkit's alert
  (S-OPS-009), queued with the operations' questions; the launch does not
  wait for it.  Decision (the user asked for the standard alert for every
  message): it replaces the non-modal panel of its own used before.  A
  read-only root, or an overlay root over
  read-only layers (live and install media), gets no notice.  Cards: Q-B-0121
  (and the old application's A/B shots).  Test: unit
  `rewrite/Tests/Workspace/t_LowDiskWarning.m`, `t_Alerts.m`.

### 1.9 Refresh and settings notices

- **S-DESK-045** The desktop redraws and reloads for file operations and
  changes only while it is visible and active, and only when its own folder
  is affected.  A flood of thumbnail updates is one whole-desktop refresh.
  The model publishes batches (S-CORE FolderModel); a hidden desktop ignores
  them and redraws when shown.  Cards: Q-B-0211.  Test: Misc/t_NeedsWTP.m
  (Q-B-0211, skips: needs a redraw counter).
- **S-DESK-046** A change of a Desktop or Dock setting posts its settings
  notice after the change is applied, so an observer that reads at once sees
  the new state; a setter runs only for a real change, because the notice
  also fires for the manager's own writes.  Cards: Q-B-0204, Q-B-0208.  Test:
  unit `rewrite/Tests/Core/t_PreferencesDescriptions.m` (the set
  "S-DESK-046").

### 1.10 The menu bar

- **S-DESK-047** The menu bar reads, from the left: Workspace, File, Edit,
  View, Go, Tools, Window, Help.  The first menu is the application menu and
  carries the product's name, Workspace, whatever the executable is called
  (WorkspaceNext during A/B); there is no second menu named after the
  executable.  The toolkit puts a menu named after the application in front
  of the menu bar unless one of that name exists, so the application's
  information names it Workspace.  Cards: none (T-039, from the old
  application's screenshots).  Test: Shell/t_Look.m.
- **S-DESK-047a** The items of the menus, in order (a dash is a separator;
  keys: C Command, S Shift, O Option, T Control).  Workspace: About
  Workspace - Preferences... (C,) - Empty Trash... (CS Delete) - Services -
  Hide Workspace (CH), Hide Others (COH), Show All.  There is no Quit,
  in any menu, and closing the last window does not end Workspace: it runs
  for the whole session, as the old application does.  Test:
  Workspace/t_MainMenu.m (no Quit).  A Shift shortcut carries the upper-case
  letter, so that a real key press matches it; Command-K is Connect to Server
  and Command-Shift-K is Network.  Test: contract Shell/t_ShortcutKeys.m,
  Shell/t_MenuTree.m (letter case).
  File: New Workspace Window (CN; it opens the root of the system disk in a
  browsing icon window, as the old application does; Test: Keys/t_NewWindow.m), New Folder (CSN) - Open (CO), Open With,
  Open as Folder (CTO), Open in Terminal (CST), Print (CP), Close Window
  (CW) - Get Info (CI), Get Summary Info (CTI) - Compress, Extract, Mount
  (both enabled for one archive only, S-OPS-702, S-OPS-707), Duplicate (CD),
  Make Alias (CL), Show Original (CR), Look Inside (CY), Share - Move to
  Trash (C Delete), Delete Immediately... - Find (CF), Label (None, Red,
  Orange, Yellow, Green, Blue, Purple, Gray) - Eject (CE), Write Image to
  Disk...  Edit: Undo (CZ), Redo (CSZ) - Cut, Copy, Paste, Select All.
  View: as Icons (C1), as List (C2), as Columns (C3), as Item Flow (C4) -
  Show Preview - View Behavior (Browsing CB, Spatial CS - Set Browsing as
  Default, Set Spatial as Default; the default is checked) - Show (Role) -
  Sort By - Clean Up, Clean Up By, Arrange Logically - Show Sidebar, Show
  Path Bar, Show Status Bar - Hide Toolbar (COT; "Show Toolbar" while
  hidden), Customize Toolbar... - Show View Options (CJ) - Enter Full
  Screen (CTF).  Go: Back (C[), Forward (C]) - Enclosing Folder (CUp) -
  Recents (CSF), Documents (CSO), Desktop (CSD), Downloads (CSL), Music
  (CSM), Pictures (CSP), Videos (CSV), Home (CSH), Computer (CSC),
  Transfer, Network (CSK), Applications (CSA), Utilities (CSU) - Recent
  Folders - Go to Folder... (CSG), Connect to Server... (CK).  Tools and
  Help: S-DESK-048.  Window: Minimize (CM), Zoom - Cycle Through Windows
  (C`) - Bring All to Front, then the folder windows (not the Desktop).
  Hiding the toolbar hides the sidebar and the path bar with it, and Show
  Sidebar waits while it is hidden.  Recents opens a "History" window with
  the Back and Forward list of the window in front, as the old application:
  each folder as "name - enclosing folder" ("System Disk - /" for the root),
  the one shown selected, the list following the window the user turns to;
  a double click takes that window to the folder.  One column as wide as
  the longest entry or the window (a narrow window scrolls sideways; Test:
  `rewrite/Tests/Workspace/t_HistoryWindow.m`).  Show > Role, Transfer, Customize Toolbar... and
  Share are items of the old menu with no function there or here yet: they
  are present and dimmed (Share is an empty submenu).  Print shows the
  standard Print panel for the selected files (S-OPS-908).  Context menus, same order, no keys: a file:
  Open, Open With, Open in Terminal - Move to Trash - Get Info, Compress
  (for one archive Extract and Mount instead, Mount only when it holds a
  folder, S-OPS-702), Duplicate, Make Alias, Look Inside - Copy, Cut -
  Label; a disk on the
  Desktop: Open, Open in Terminal - Eject - (Format Disk... -) Get Info, Look Inside; empty
  space of a folder window: New Folder, Open in Terminal, Get Info - Paste
  - Clean Up, Clean Up By, Arrange Logically, Sort By - Show View Options;
  empty Desktop space: the same up to Clean Up By - Change Desktop
  Background... (when its pane is installed), Workspace Preferences.
  Enabled as in the old application: Hide Workspace, Hide Others, Show All,
  Minimize, Zoom, Bring All to Front, the window list and Workspace Help are
  on offer with a folder window key; Paste only with something cut or copied
  (menu and context menu); Open as Folder for one selected folder, disk or
  application, and Print always.  Go > Back, Forward and Enclosing Folder
  follow the window's history and place, not the old menu's always-on answer.
  Differences from the old menus, on purpose: items of the rewrite's own
  (as Item Flow, Sort By None, Date Created and Label, Eject, Write Image to
  Disk..., Cut in context menus, Sort By in the folder window's empty-space
  menu); Command-Up on Enclosing Folder and Command-Option-Delete on
  Delete Immediately..., which the specification names (S-OPS-405) and the
  old menu does not show.  The Git item of the old application's context
  menus comes from the Git extension (S-EXT-101, S-EXT-102).  Delete
  Immediately... is on offer with files selected on the Desktop as in a
  folder window, in the File menu only; no context menu has it.  Cards: Q-B-0086,
  Q-B-0089.  Test: unit `rewrite/Tests/Workspace/t_MainMenu.m` (the whole
  tree with separators), `Shell/t_MenuTree.m` (against both applications),
  `Shell/t_ParityMenus.m` (the enabled states above, Recent Folders naming
  the root "System Disk"), unit `rewrite/Tests/Workspace/t_SidebarLook.m`.
- **S-DESK-048** Tools has one item, "Run..." on Command-Shift-R.  It opens a
  dialog with no title text, 500 points wide, centred horizontally just
  below the menu bar (Go to Folder and Connect to Server open there too,
  Shell/t_PanelPlace.m): the line "Type the command to execute:", a text field,
  and the buttons Cancel and Run (the default).  Run splits the line into
  words at spaces, double quotes keeping spaces inside one word, and starts
  the program the first word names (a path, or a name looked up in `PATH`)
  with the rest as its arguments, without a shell: `~`, `$HOME` and the like
  stay as typed.  When the first word names nothing, the longest run of words
  joined by spaces that names a program or an application bundle in the
  application folders is the program and the rest are arguments (Q-C-0012);
  a URL is started as it is, without a file check (Q-C-0011).  The field
  completes in grey after a pause, taken over with Right Arrow or Tab, using
  the editor Go to Folder shares: a word with a slash or a leading `~`
  completes like a folder; a name completes from the application folders
  first (bundles without ".app"), and from the `PATH` folders only on an
  explicit Tab (Q-C-0003, Q-C-0005); the first name in name order wins
  (Q-C-0004); directory listings are reused for 10 seconds (Q-C-0002).
  A program that cannot be found or started is refused
  with a beep and the dialog stays with the line in it; Cancel and Escape
  close it.  Help has, in order: "Workspace Help" (the toolkit's standard
  help, which says how to get help on an element when the application
  ships no help book), "Gershwin Help" (opens
  https://github.com/gershwin-desktop/gershwin-desktop/wiki), a separator,
  "Feedback" (opens https://github.com/orgs/gershwin-desktop/discussions)
  and "Legal & Regulatory" (opens the licence text,
  https://raw.githubusercontent.com/gershwin-desktop/gershwin-workspace/refs/heads/main/COPYING).
  A page that no application opens is answered with a beep.  Decision: the
  old application asks for an application with its Open With dialog in that
  case; the rewrite does not, as no file is being opened.  Cards: Q-C-0002,
  Q-C-0003, Q-C-0004, Q-C-0005, Q-C-0011, Q-C-0012 (T-039).  Test:
  Shell/t_Look.m (titles and the key), rewrite/Tests/Workspace/t_RunPanel.m
  (the line), rewrite/Tests/Workspace/t_RunCompletion.m (completion, cache,
  targets).  The 50 ms pause and the caret rules (Q-C-0007 to Q-C-0009) are
  GUI-only and not covered.
- **S-DESK-048a** Go > Go to Folder... (Command-Shift-G) opens a dialog made
  like the Run dialog: no title text, 500 points wide and 120 high, centred
  just below the menu bar, with the line "Go to Folder:", a text field, and
  the buttons Cancel and OK (the default).  Cards: Q-C-0009.  Test:
  Misc/t_QuestionPlacement.m (size and place), Shell/t_Completion.m, unit
  `rewrite/Tests/Workspace/t_GoToFolderPanel.m` (words and buttons).

### 1.11 Design notes (Desktop)

Designed away in the new architecture:

- Q-B-0203, Q-A-0196: the desktop icon is the same cell as in a folder view,
  with one hit test in icon-local coordinates; there is no desktop fork of
  drag, drop and rename.
- Q-B-0079: one position writer in the Metadata layer; debounce lives there.
- Q-B-0211: a hidden presentation does not subscribe to model batches; no
  schedule of its own.
- Q-B-0204, Q-B-0208: the typed Settings object posts one notice per group
  after the last key is written (S-CORE-103); there is no "notice before the
  keys" ordering to get wrong.
- Q-B-0212, Q-B-0214, Q-B-0215, Q-B-0216: the Volumes model owns the mount
  table, the watcher and its stop; the desktop only renders model diffs on
  the main thread.
- Q-B-0201, Q-B-0220: one point-to-pixel conversion in the Platform layer;
  the wallpaper renderer takes device pixels from it.
- Q-B-0209: an observer of screen changes in the Platform layer delivers
  the server's geometry; no thread is started by the desktop for it.

Kept as isolated Platform workarounds (not designed away): the X-server
geometry for the desktop frame (the toolkit's screen list is stale after a
live RandR change; report in `upstream.md`), the PNG alpha flag the image
reader sets even without alpha (Q-B-0200), and the desktop window properties
written after the first order-front.

---

## 2. Dock

Purpose.  A bar of tiles at one screen edge: the Workspace tile, the
applications that are pinned or running, the folders the user keeps, and the
Trash.  It starts and activates applications, shows what runs, takes drops
and shows badges and progress.  It is part of the Workspace application,
not a separate process.

### 2.1 Window, edge, size and visibility

- **S-DOCK-001** The Dock is its own window with the dock window type
  (`_NET_WM_WINDOW_TYPE_DOCK`), floating, never key or main, on all
  workspaces, asking to skip the taskbar and the pager and to be sticky, and
  not asking to be above (a dock-typed window already has the dock layer;
  above would place it over menus).  Its level is above normal windows and
  below the main menu, and is set again after every order-front because the
  windowing system may reset it.  The type, the state and the strut are set
  before the window is mapped and again after, and once more after the level
  is set, which would otherwise turn a panel into a dialog that the window
  manager gives the focus to (leaving the application inactive, and its menu
  bar hidden).  The type is set again after every ordering in as well: a
  press on the Dock while the application is active orders the panel front,
  which marks it a dialog, and no activation follows to mark it again.  It
  runs also when
  `no_desktop` is set.  Cards: Q-B-0195, Q-B-0196, Q-B-0198.  Test: unit `rewrite/Tests/Workspace/t_DockController.m` (panel, level; type, state and strut: `rewrite/Tests/Platform/t_WindowServer.m`), contract Shell/t_DockClickBusy.m (the type after a click).
  The window is centred on its edge and only as long as the bar and the room
  it grows into, not the whole screen: a drag is offered to a window wherever
  in it the pointer is, so the desktop beside the bar stays free.  Test:
  Shell/t_DockDrop.m.
- **S-DOCK-002** There is one Dock per session and it is on the primary
  monitor (S-DESK-010).  It follows when another monitor becomes primary.  On
  a monitor that does not reach the root window's edge, the strut is its own
  (S-DOCK-004).  When the root window becomes smaller than the screen was
  (a smaller mode, a virtual machine's window, or the output switched off
  while the root shrinks), the Dock moves into what is left of the root and
  sits on its edge, as the old application's does: it lays itself out once
  the screen has settled, as the desktop does, because the toolkit brings
  its own idea of the screen up to date only after the change notice, and
  it is placed again even when its frame is unchanged, since the same frame
  on a screen of another height is another place.  Cards: Q-B-0146,
  Q-B-0198, Q-B-0210.  Test: unit `rewrite/Tests/Platform/t_Geometry.m`,
  contract `Shell/t_DockScreenShrink.m`.
- **S-DOCK-003** The edge is the default `dockposition`: 0 left, 1 right
  (default), 2 bottom.  The values are stored user data and never change.  An
  unknown value is ignored and leaves the edge as it is.  Choosing an edge
  re-lays out the Dock, the desktop's usable area (S-DESK-011) and the strut,
  and is stored at once.  Cards: Q-B-0199.  Test: unit `rewrite/Tests/Workspace/t_DockController.m`.
- **S-DOCK-004** The Dock reserves a strut (`_NET_WM_STRUT` and
  `_NET_WM_STRUT_PARTIAL`) for its bar only, not for the room it keeps for
  magnification.  Struts are measured from the edges of the root window with
  the y origin at the top; for a monitor that stops short of the root edge
  the partial strut names that monitor's own span.  The strut is updated when
  the Dock moves to another monitor, to another edge, or changes length or
  height.  Cards: Q-B-0198, Q-B-0210.  Test: unit `rewrite/Tests/Platform/t_Geometry.m`.
- **S-DOCK-005** At rest only the bar takes pointer input; clicks above or
  beside it reach the windows and the desktop underneath.  While the pointer
  is on the Dock and magnification has armed, the whole room the magnified
  tiles grow into takes input.  The input shape is changed only when it
  changes.  A drag is offered to the window wherever in it the pointer is,
  whatever its input shape, so the Dock hands a drag beside its bar at rest
  (tiles keep their size under a drag, S-DOCK-039) to the desktop, at the
  same point of the screen: a file dropped there lands on the desktop as it
  would beside the window, and the desktop shows what it would show there
  while the drag moves.  Cards: Q-B-0140.  Test: unit
  `rewrite/Tests/Workspace/t_DockController.m` (input shape, the drag handed
  on), contract `Contract/Shell/t_DesktopBesideDock.m` (a real click and a
  real drop beside the bar).
- **S-DOCK-006** The default `hidedock` (bool, default false), "Show Dock" in
  Workspace Preferences, hides the Dock window and its strut when true.  The
  desktop's usable area then takes no space for it.  Switching it is applied
  at once, by the preferences, the separator menu or another tool writing the
  default.  Cards: Q-B-0204.  Test: unit `rewrite/Tests/Workspace/t_DockController.m`.
- **S-DOCK-007** When the application is deactivated the Dock window is
  ordered out; reactivating the desktop shows it again, unless it is hidden
  by S-DOCK-006.  Cards: Q-B-0207.  Test: Shell/t_Dock.m.
- **S-DOCK-008** Tile size.  Icons are drawn at most 48 points, at least 16,
  in steps of 4 when they must shrink; they are made smaller only when the
  bar would use more than 95 percent of the screen's length along the Dock.
  A tile is its icon with 8 points of room on every side, so 64 by 64
  points at rest; the bar is as thick as a tile, and the running dot sits
  in the room between the icon and the screen edge (T-039).
  The divider between sections takes 12 points.  Tile frames scale with
  `GSScaleFactor`; the icon art is never scaled above 48 points, only the
  pointer's neighbourhood magnifies it.  Cards: Q-B-0145.  Test:
  Shell/t_Look.m (tiles 64 points along the Dock); old unit:
  Tests/Dock/t_DockStyleGeometry.m.
- **S-DOCK-009** The Dock window is sized to the screen rectangle of the bar
  (plus its magnification room), not to the frame of its view, because the
  two differ during magnification.  The bar spans from the start of the first
  tile to the end of the last.  Cards: Q-B-0136, Q-B-0145.  Test:
  Shell/t_Dock.m (enlarged tiles stay inside the Dock window).

### 2.2 Tiles, order and the divider

- **S-DOCK-010** The tiles are, in order: the Workspace tile; application
  tiles (pinned and running, in the order the user left them; a newly started
  unpinned application goes after the last application, as do the tiles of
  plain X11 programs, S-DOCK-068); a divider; folder
  tiles; the Trash tile.  Applications never go past the divider, whatever
  index is stored.  The divider is drawn, with its menu (S-DOCK-034), only
  when tiles lie on both sides of it.  At rest the tiles form one row (or
  column) of equal, non-overlapping, evenly spaced icons, and asking again
  gives the same layout.  Cards: Q-B-0146, Q-B-0144.  Test: Shell/t_Dock.m
  (at rest one row of equal tiles; Workspace and Trash tiles exist).
- **S-DOCK-011** The Workspace tile is always first and cannot be dragged or
  removed.  A click opens the root viewer.  Its context menu lists
  Workspace's windows (the active one marked) and "New Workspace Window";
  it has no Quit and no Remove from Dock (the old Dock shows no menu for
  it; the classic convention).  Test: unit `rewrite/Tests/Workspace/t_DockController.m`,
  Shell/t_DockMenus.m.  Its count badge is drawn from the
  application's standard dock tile (`NSApplication` `dockTile` badge label),
  so any code in Workspace sets it without the custom service.  The tile
  shows the application's own icon, the one the menu and the window manager
  show too: the Workspace picture (`Resources/Workspace.png`, made by the
  author and cleared for the new tree on 2026-12-21; `ApplicationIcon` and
  `NSIcon` in the Info.plist), set at launch as a 128 pixel bitmap redrawn
  from it, before the Dock and the menu are made.  An application bundle
  without an icon shows the toolkit's black and white logo instead, so
  Workspace always has one.
  The tile carries the running dot, as Workspace is running (T-039).
  Cards: Q-B-0169, Q-B-0153.  Test: Shell/t_Look.m (first tile,
  running), rewrite/Tests/Workspace/t_AppIcon.m.
  While an operation with a progress row runs, the tile carries a progress
  bar with the mean of their progress.  Test: unit
  `rewrite/Tests/Workspace/t_DockController.m`.
- **S-DOCK-012** Workspace's own application never gets a second tile, and an
  application that asks for none gets none: `GSSuppressAppIcon` set in its
  bundle's information (the window manager declares it there) or in its
  defaults domain, which is named by the bundle identifier or, without one,
  by the executable.  Reading only the domain of the bundle identifier gave
  the window manager, which has no identifier, a tile with its "X" picture
  (T-039).  Cards: Q-B-0184.  Test: Shell/t_Dock.m (the window manager has
  no Dock tile), Shell/t_Look.m (no tile for a bundle that sets the key),
  rewrite/Tests/Workspace/t_DockWindowMatch.m.
- **S-DOCK-013** The Trash tile is always last and cannot be dragged or
  removed.  It shows a full icon while the Trash holds anything but its
  reserved entries and an empty icon otherwise, updated as the Trash changes.
  A click opens the Trash in a viewer by the user's default viewer mode (a
  window titled "Trash", S-VIEW-306).  Its context menu is "Empty Trash".
  Cards: Q-C-0040.  Test: Shell/t_Dock.m (tile named Trash exists); emptying:
  missing.
- **S-DOCK-014** Application tiles are keyed by application, not by process:
  there is one tile for an application however it was started and whichever
  path (domain copy, symlink) names it.  When a second launch notice arrives
  while the first tile is still being created, the existing tile is used, not
  a second one that would bounce for ever.  Starting the same application
  from the Dock a second time activates the running copy and starts no second
  one.  Activating a running application: a GNUstep application is asked,
  on the name it serves, to unhide (it shows the windows it hid and makes
  itself active; an answer is awaited at most 1.5 s); then the window
  manager raises the windows of the application and of the processes it
  started, bottom one first, so they come forward even when the toolkit
  thinks the application is active already.  A hidden application gets
  back exactly the windows its Hide put away (S-DOCK-061), in the stacking
  order they kept, so the one that was key is on top and active; windows
  that were minimized before the Hide stay minimized, also for an
  application hidden from the Dock menu.  Otherwise minimized windows stay
  minimized unless the application shows no other window, when the one on
  top comes back.  An application without windows is named frontmost by process id.
  Plain X11 programs take the window-manager part only.  The menu's "Bring
  to Front" does the same.  Cards: Q-B-0237, Q-B-0232.  Test: Shell/t_Dock.m
  (one process after a second click), Shell/t_DockClick.m (real clicks
  bring a running, a self-hidden and a minimized program forward),
  Shell/t_DockHide.m (after TextEdit hid itself a real click brings back
  its two hidden documents in their order, the key one active, and its
  document minimized before stays minimized).
- **S-DOCK-015** Folder tiles are for directories only: a package, a file or
  an invalid path is never kept, and a kept folder is never treated as an
  application, whatever its name is.  A kept folder that is deleted or moved
  away leaves the Dock like an application that is gone.  Folder tiles are
  shown with the folder's own name, extension and all.  Cards: Q-B-0149.
  Test: unit `rewrite/Tests/Workspace/t_DockController.m`.

### 2.3 Pinned applications and persistence

- **S-DOCK-016** A pinned ("kept in Dock") tile stays when its application
  quits or dies, not running; the tile of an application that is not pinned
  exists only while it runs.  A running unpinned application's menu offers
  "Keep in Dock"; a pinned tile's menu offers "Remove from Dock".  Removing
  a pinned tile whose application is not running removes it at once; for a
  running one the tile stays, unpinned, until it quits.  This holds also for
  an application started through a shell wrapper whose process exit is not
  reported as a termination.  A plain X11 program is kept the same way
  (S-DOCK-068).  Cards: Q-B-0160, Q-B-0167.  Test:
  `Tests/dock_pin_unpin.uitest` (uitest); Shell/t_Dock.m (killed pinned
  tile stays); Shell/t_DockMenus.m (Remove from Dock and Keep in Dock
  chosen in the menu opened by a real right press, the tile stays in its
  place when the program quits and after the application is restarted).
- **S-DOCK-017** The stored configuration is three defaults: `applications`,
  a dictionary keyed by position (a decimal string) whose value has the
  application's `name` and `path`; `folders`, an array of paths; and
  `folderstacks`, a dictionary keyed by folder path with the stack's `view`
  and `sort` codes (S-DOCK-045).  An application is saved by both name and
  path so applications that are not GNUstep applications are restored.  A
  value that is a bare name string (the oldest format) is still read.  Cards:
  Q-B-0149.  Test: Shell/t_Dock.m (the saved entry has name and path).
- **S-DOCK-018** The configuration is saved at once after every change
  (pin, unpin, reorder, a drop, a removal), never only at quit, so it
  survives a Dock that is killed.  The save does not write the magnification
  settings or any key the user did not change in Workspace; the obsolete key
  `dockmagnifiedsize` is not read.  Cards: Q-B-0143, Q-B-0137, Q-B-0208.
  Test: Shell/t_Dock.m (new order on disk right after a drag; magnifying and
  leaving write nothing), Misc/t_Settings.m (a value written by another tool
  survives).
- **S-DOCK-019** Restoring.  Entries are read in position order.  An entry
  whose path is missing is looked up by name; an entry that still finds no
  application is dropped, and the stored list is rewritten without the dropped
  entries (the key is removed when nothing is left).  A tile is created only
  for something that really is an application.  The Workspace tile and the
  Trash tile are not stored.  Cards: Q-B-0149.  Test: unit `rewrite/Tests/Workspace/t_DockController.m`.
- **S-DOCK-020** A dead pinned tile (its application is not running) is drawn
  without a running dot.  A click launches it again, after the Dock has made
  sure the application is not still alive under another process (after a
  re-exec under sudo, or a restart of Workspace), in which case the click
  activates it.  Cards: Q-B-0167, Q-B-0160.  Test: Shell/t_Dock.m (click
  launches it again, one process).

### 2.4 Running and launching

- **S-DOCK-021** An application tile has one launch state: idle, launching or
  running.  A launch request moves idle to launching, leaves launching as it
  is, and leaves running as it is (the application is only activated).  The
  application's did-launch notice and the sight of an on-screen window of the
  application each move any state to running.  The end of the process, a
  failed launch or a termination move any state to idle.  "Launching and
  running" cannot occur: an application whose launch notice is late or lost
  is running once its window appears.  The bounce (S-DOCK-022) is not this
  state but its own: a registered application shows its running dot while
  its tile may still hop, waiting for its window.  Cards: Q-B-0174, Q-B-0165,
  Q-B-0166.  Test: unit `rewrite/Tests/Workspace/t_DockMagnification.m`.
- **S-DOCK-022** A launching tile bounces: it hops, pauses about half a second
  and hops again, until the application's first window shows.  The figures are the earlier
  Workspace's, measured frame by frame on the screen: a hop starts every
  0.9 s and is 0.4 s in the air, the icon rises 17 points at its top (26
  pixels at scale 1.5) on a thrown body's arc (fast off the tile, slow at
  the top), and rests for the other 0.5 s.  A Dock on the left or right
  bounces sideways, away from the screen edge.  Where the window has no
  room above the bar (magnification off), the hop is cut at the window's
  edge, as in the earlier Workspace.
  The bounce starts with the launch request, in the same turn of the run
  loop and before the process is started, whoever asked: the launcher
  (S-SHELL-100) posts `GWLauncherWillStartApplicationNotification` before it
  starts a new process of an application and
  `GWLauncherDidStartApplicationNotification` with its process id (0 when
  the start failed) after; the Dock puts in a tile for an application that
  has none, makes it launching and bouncing, and draws it at once.  So a
  double click in a viewer (any view) or on the desktop, a Dock click, Open
  (Cmd-O), Open With, opening a document (its application bounces), Run,
  and the NSWorkspace requests of other GNUstep programs (handed to
  Workspace as the workspace application, S-SHELL-156; the menu bar
  starts its applications through `gopen`, which asks NSWorkspace) all
  bounce.  A running application only comes forward and does not bounce.
  The bounce stops at the first on-screen window of the application, a
  window of the launched process or one it started, or whose class names
  the application (S-DOCK-025), including utility windows and panels: the
  hop in the air lands and no other starts.  The windows are looked for at
  each change of the window manager's list and twice a second while a tile
  bounces.  The application's did-launch notice shows the running dot at
  once and lets the bounce go on for at most 2 seconds more, for an
  application on the global menu bar that shows no window.  The end of the
  process, or a failed start, stops it at once; a launch that shows nothing
  stops bouncing after 30 seconds (its liveness is S-DOCK-023's).  The
  launch process id is
  recorded only when none is known; a later notice naming another process
  does not replace it.  The applications running when the Dock starts are
  taken from NSWorkspace's list; an entry that is no application description
  is passed over and never ends the start-up.  Cards: Q-B-0165, Q-B-0166.  Test: unit `rewrite/Tests/Workspace/t_DockBounce.m` (height, rhythm, curve, side; start, stop at a window, at the end, after registration, time-out; the window rule), `rewrite/Tests/Workspace/t_DockController.m` (the launcher's notices, the process rule, the list rule), `rewrite/Tests/Workspace/t_Launcher.m` (the notices come before and after the start), Contract Shell/t_LaunchBounce.m (a viewer double click and an NSWorkspace request of another program bounce the tile until the window shows).
- **S-DOCK-023** A failed launch must not bounce for ever.  A launch can be a
  launcher or wrapper that exits after starting the program, so liveness is
  decided by walking the process table: the launched process or any process
  it started counts, a live child keeps the launch alive, a zombie does not,
  and a name match uses the 15 characters the kernel keeps and only
  processes of the same user.  A launch that leaves no process at all is
  given a short grace period and then checked by the application's name.
  When the launch is dead an unpinned tile is removed and a pinned tile goes
  to idle.  Answers are cached for half a second.  Cards: Q-B-0161, Q-B-0048,
  Q-B-0129, Q-B-0167.  Test: unit `rewrite/Tests/Platform/t_ProcessLiveness.m` (zombies, children, process names) and `rewrite/Tests/Workspace/t_DockLiveness.m` (the grace-then-name decision, the half-second cache).
  A launch notice is acted on only when its program belongs to this
  session: it runs as the current user and on the same X display and screen.
  The per-user notification centre carries the launches of the user's other
  sessions, so a notice of another user's process, or of a program on another
  display or screen, gets no tile.  The display is the one the notice names
  (`GWLaunchDisplay` in its user info), else the one in the program's
  environment where the system lets it be read; ":N", ":N.S" and "unix:N"
  are the local server, a missing screen is 0, and "localhost:N" is another
  server (usually a forwarded connection).  A notice naming neither a process
  nor a display is not ours; a fact the system cannot tell does not exclude a
  notice.  Cards: Q-B-0051.  Test: unit `rewrite/Tests/Platform/t_ProcessOwnership.m`.
- **S-DOCK-024** A process counts as launched by another when it is a direct
  child or a descendant through any number of intermediate processes, because
  wrapper scripts put windows two or more levels below the launched pid.
  The walk is capped at 64 steps and ends at the init process, because a pid
  can be reused during the walk and close a cycle.  Cards: Q-B-0052.  Test: unit `rewrite/Tests/Platform/t_AppWindows.m`.
- **S-DOCK-025** A window belongs to an application if its process is that
  process or one it started.  Without a known process, the window's class
  (`WM_CLASS` instance or class) must name the application (its bundle name
  or a class the bundle declares), compared without case, spaces, hyphens or
  underscores.  A title alone never identifies a window, and a window whose
  class names another known bundle never belongs to this one.  Windows marked
  skip-taskbar (tooltips, splash screens, helpers) never identify an
  application.  The owner of a window is the process that owns it, not the
  `DISPLAY` found in its environment, because one browser overwrites its
  environment.  Cards: Q-B-0124, Q-B-0151, Q-B-0252.  Test: unit `rewrite/Tests/Platform/t_AppWindows.m`.
- **S-DOCK-026** A running application shows the running dot under its tile
  whether or not it has windows: the dot says the process is alive.  Its exit
  is noticed through the kernel (a pidfd on Linux, exit notes on the BSDs,
  with a polling fallback), the handler runs on the main thread at most
  once, never after it is cancelled, and a second watch of the same process
  replaces the first.  The dot for an application that has no connection
  to Workspace (a program of a bundle, or a plain X11 program, S-DOCK-068)
  comes from a window scan instead; no
  duplicate fallback timers exist for one application.  Cards: Q-B-0164,
  Q-B-0045, Q-B-0046, Q-B-0159, Q-B-0109, Q-B-0231.  Test: unit `rewrite/Tests/Platform/t_AppWindows.m`.
- **S-DOCK-027** Termination arrives by several paths (the application's
  connection ending, the process exit, the workspace notice for applications
  with no connection); each is handled once.  Entries are removed from the
  list before the run loop runs again and released later, because releasing
  a proxy talks to a dead peer.  Cards: Q-B-0232.  Test: Shell/t_Dock.m (a
  killed application is noticed once, other tiles stay).
- **S-DOCK-028** An application started outside Workspace (a terminal, a
  launcher) gets a tile.  When its tile was idle or absent, it bounces from
  the did-launch notice until its window shows (S-DOCK-022), which is most
  often one hop; a program first seen by its window (a plain X11 program,
  S-DOCK-068, or one adopted by the window scan) hops once.  It is registered by its process id from the notice,
  not by waiting on its connection; Workspace stays responsive while this
  happens.  An application with no windows is reported to the window manager
  as frontmost so the menu bar shows its menu.  Cards: Q-B-0238, Q-B-0252.
  Test: Shell/t_Dock.m (TextEdit started from outside gets a tile; Workspace
  stays responsive).
- **S-DOCK-029** At start-up the Dock adopts applications that were already
  running.  GNUstep applications come from the launched registry; X11
  applications are matched to an application bundle by their window class only
  when the match is unambiguous, and a process that fits no bundle, or
  several, is left out (guessing would attach the wrong icon).  Adoption runs
  after the registry, so a restored GNUstep application is not adopted twice.
  After Workspace restarts or re-executes under sudo, an application whose
  recorded process is gone is found again by its window class; while its
  process lives, its windows and those of its children are its own.  Cards:
  Q-B-0150, Q-B-0163, Q-B-0237, Q-B-0239.  Test: unit `rewrite/Tests/Platform/t_AppWindows.m`.
- **S-DOCK-030** Window scans run off the main thread and their result is
  applied on the main thread, tagged with the launch they began for; a result
  for a launch that is over is discarded.  One X connection and one read of
  the client list serve all tiles.  Decided: while a tile bounces and knows
  no process, its window is looked for half a second after the launch
  starts, then backing off as in S-PLAT-505 (1, 2, 4, 8, then every 10
  seconds) until the launch is seen or times out (S-DOCK-023); the old
  fixed 2-second round is not kept, so an idle Dock does not wake for it.
  Cards: Q-B-0131, Q-B-0132, Q-B-0133, Q-B-0134, Q-B-0162.  Test: unit
  `rewrite/Tests/Workspace/t_DockController.m` (the looks of a launch) and
  `rewrite/Tests/Workspace/t_DockAdoption.m` (the start-up scan off the main
  thread, tagged with its scan, a replaced one discarded).

### 2.5 Clicking and menus

- **S-DOCK-031** A click on an application tile launches or activates the
  application: a stopped one starts (bouncing), a running one comes to the
  front and unhides.  One click is always enough; there is no setting for
  it (the old `singleclicklaunch` default is not read), while items in
  windows and on the desktop always open on a double click.  The second
  click of a double click does nothing; a click the toolkit counts as the
  second of a pair whose first click opened nothing on that tile (its press
  went to another window or the window manager kept it) is the one click
  and answers.  A release within the drag
  distance of the press is a click on the pressed tile even when the
  growing tiles moved another one under the pointer.  A press on the
  magnified Dock takes the tile drawn under the press point: the
  magnification is laid out for that point before the hit test, so a
  press that comes before the next frame read the pointer after a fast
  move does not land on the tile of the pointer's last place (the old app
  misses that click).  A press that moves is
  a drag (S-DOCK-036), never a click.  Cards: Q-B-0237.  Test: unit
  `rewrite/Tests/Workspace/t_DockController.m`, Shell/t_Dock.m (one click
  on a dead pinned tile launches it), Shell/t_DockClick.m (a real click
  on a tile right after the pointer arrives launches it) and
  Shell/t_DockClickBusy.m (one click answers at once right after the
  Workspace tile opened a viewer, while a viewer or another program is
  active, on a running program and on the Trash; nothing the viewers do
  holds the main thread up, S-EXT-107; one click right after a jump along
  the magnified Dock starts the program).  Open question 1.
  The square of a held tile is shaded until the button is released or the
  press becomes a drag.  Test: Shell/t_DockDrop.m.
- **S-DOCK-032** The menu of a running application tile starts with its
  windows by title, the active one marked; a choice brings that window to the
  front.  It then has "Show In File Viewer"; for a running application "Hide"
  or "Show", "Bring to Front" and "Quit", which reads "Force Quit" while
  the Option key is down and then kills the process (both the classic
  convention; the old Dock has neither, and a hung application could not be
  ended from it); for an application that does not run "Open" (the classic
  convention; the old Dock has none); then "Keep in Dock" for a running
  unpinned application and "Remove from Dock" for a pinned one.  The Trash
  tile has "Open" (an addition, the classic convention) and "Empty Trash",
  which asks first as Empty Trash in the menu does.  There is no "Open at
  Login": the session has no store of login items.  A choice for an application that ended while the menu
  was open does nothing.  Hide, Unhide and Quit reach a GNUstep application
  on the name it serves, as one-way requests the Dock does not wait for: it
  hides, unhides or terminates itself (asking about unsaved work as it
  likes).  Show is the click on the tile (S-DOCK-014).  A program that
  serves no name is handled through the window manager and its process
  (S-PLAT-305).  The Dock records which applications it hid, since that is
  not reported, and offers Show for them.  Cards: Q-B-0160.  Test: unit
  `rewrite/Tests/Workspace/t_DockController.m`, Shell/t_DockPrograms.m
  (the window list), Shell/t_DockClick.m (Hide, Show and Quit of a
  running program) and Shell/t_DockMenus.m (the items of each kind of
  tile).
- **S-DOCK-033** The menu of a folder tile has, in this order, the three stack choices of
  S-DOCK-045, a separator, "Open", "Show In File Viewer" and "Remove from
  Dock".  Cards: none.
  Test: unit `rewrite/Tests/Workspace/t_DockController.m`.
- **S-DOCK-034** The divider has a menu of the Dock settings: "Position on
  Screen" with Left, Bottom and Right (the current one checked), "Style"
  with Classic, Modern and 3D (the current one checked; stored as
  `dockstyle` 0, 1, 2 and applied live; the old Dock's menu has no such
  choice, it is an addition at the user's request), "Turn
  Magnification On" or "Off", and "Dock Preferences...".  A choice is applied
  through the same settings path as Workspace Preferences, so the menu, the
  preferences panel and the Dock cannot disagree, and the preferences panel
  that is open follows (S-CORE-105).  The check marks come from the settings,
  not from validation.  Cards: Q-B-0179, Q-C-0237.  Test: unit `rewrite/Tests/Workspace/t_DockController.m`.
- **S-DOCK-035** A context menu of the Dock opens beside the bar, towards the
  middle of the screen and clear of the pointer, not at the pointer: against
  the screen edge the Dock sits on, the menu would be pushed back over the
  pointer and a short click would choose the item under it.  Cards:
  Q-B-0142.  Test: unit `rewrite/Tests/Workspace/t_DockController.m`.

### 2.6 Drag and drop

- **S-DOCK-036** A tile can be dragged along the Dock to reorder it.  A drag
  stays in the tile's section (applications among applications, folders among
  folders), the tiles make room as it moves (the dragged tile stands where it
  would land) and the new order is saved at once.  The
  Workspace and Trash tiles cannot be dragged.  Cards: Q-B-0143, Q-B-0197.
  Test: Shell/t_Dock.m (drag the first kept application behind the last; the
  order is on disk right after the drag).
  The Dock does not magnify while a tile or files are dragged over it, so
  that they can be aimed.  Test: Shell/t_Dock.m, Shell/t_DockDrop.m.
- **S-DOCK-037** An item never leaves the Dock by being dragged.  Wherever
  the drag ends (on the Dock, on the desktop, on the Trash, on a window, on
  nothing, however far out) the tile stays where the Dock has it; "Remove
  from Dock" in its menu is the only way out, so a drag that slips over the
  edge never costs the user an item.  Decision (the old app, kept): this
  differs from Finder, which removes a tile dropped outside the Dock.  Cards:
  Q-B-0143, Q-B-0197.  Test: unit `rewrite/Tests/Workspace/t_DockController.m`.
- **S-DOCK-038** An application dropped from a window or a folder is kept in
  the Dock after the application tile under the pointer, on whichever half
  of it the pointer is (the Workspace tile counts: the application is kept
  first), or last when the pointer is past them; a copy of the same application reached by another
  path (domain copy, symlink) is matched by name and produces no duplicate.
  Several dropped applications are all kept.  The configuration is saved at
  once.  Cards: none.  Test: unit `rewrite/Tests/Workspace/t_DockController.m`.
- **S-DOCK-039** Folders dropped on the Dock from outside it are kept as
  folder tiles when the pointer is between icons (a gap opens) and only
  folders qualify, never files.  Among the applications they can be kept only
  at the start of the folder section.  A folder already in the Dock moves to
  the place it is dropped.  The middle of a folder tile takes the items into
  that folder (S-DOCK-041) and the middle of the Trash discards them
  (S-DOCK-040); between icons nothing opens.  Cards: none.  Test: unit `rewrite/Tests/Workspace/t_DockController.m`.
  While the drag is held there, and while applications are held over an
  application tile (they will be kept after it), a tile's room is open at the
  landing place.  Test: Shell/t_DockDrop.m.
- **S-DOCK-040** The Trash tile takes dropped items: they are recycled by the
  same operation as "Move to Trash" but without the flight animation (the
  dragged icons were already carried there).  The Trash refuses items that
  are already in it, items that cannot be removed from their folder and a
  folder the user may not change (an alert says so).  When the drag holds
  only mount points the tile shows its Eject icon (`Eject.icns`, in place of
  the bin, from the moment the drag is over the Dock anywhere until it
  leaves or ends) and the drop ejects the volumes; the root is refused.  A drop ends the drag and leaves nothing
  open; a spring-opened item is closed before the drop is handled.  Cards:
  Q-B-0197, Q-B-0101.  Test: Shell/t_Opening.m (an item dropped on the Trash
  tile is trashed); the picture of the tile: unit
  `rewrite/Tests/Workspace/t_VolumePictures.m`.
  A drag from a window offers move, copy and link but not delete, and a drop
  answered with an operation that was not offered is never delivered, so the
  Trash (and an eject) answer with a move then.  Test: Shell/t_DockDrop.m.
  Whether a drag is over the bar or beside it is judged in the view's
  points, so a drop reaches the Trash at any scale factor.  Test:
  Scale/t_ScaledDockTrash.m (a real drag from the desktop onto the Trash
  tile at 1.5), Scale/t_ScaledDockClick.m (the real clicks of
  Shell/t_DockClick.m at 1.5).
- **S-DOCK-041** Items dropped on a folder tile go into that folder, unless
  they are already there, the folder is one of them, or the folder is inside
  one of them, or the folder is not writable.  A move is the default when the
  source folder is writable and on the same volume as the folder, and a copy
  when it is not; the copy and link modifiers do as in folder windows
  (S-CORE-088, one shared rule); items dragged out of the Trash are put out
  by the operation.  The pointer's answer and the drop use the same
  operation.  Cards: Q-A-0146.  Test: unit
  `rewrite/Tests/Workspace/t_DockController.m` (the copy for a source that is
  not writable is not tested, since the tests run with rights that ignore it;
  a source on another volume is).
- **S-DOCK-042** Plain files, and packages that are not applications, dropped
  on an application tile are opened with that application if it declares
  their extension in its document types (a file without one counts as plain
  text); otherwise the tile refuses them, so that no program is started with a
  file it cannot read.  Command and Option together force the drop.  Folders are refused by an
  application tile; applications are kept after it (S-DOCK-038).  A file that the
  application cannot open shows the cannot-open alert.  Cards: Q-A-0279.
  Test: unit `rewrite/Tests/Workspace/t_DockController.m` (offer rules; the cannot-open alert is not in the rewrite).
- **S-DOCK-043** A file drag that rests on a tile springs it open after the
  spring-loading delay: a running application comes to the front, the
  Workspace tile opens the root disk, a folder opens.  While the tile flashes
  before opening, the flash owns the highlight and drag updates are
  suspended so the two do not fight.  The drag keeps working while the
  window opens.  A window the drag opened this way closes when the files are
  dropped on the Dock.  Cards: Q-B-0157.  Test: Shell/t_DockDrop.m, unit `rewrite/Tests/Workspace/t_InteractionRules.m`.
- **S-DOCK-044** A newly added tile grows in: its cell opens from nothing
  over 0.3 seconds with a fast start and a gentle end, the items beside it
  slide apart instead of jumping, and the Dock window takes its whole new
  size at once while the bar inside grows, so the tiles already there do not
  move on the screen.  (Deliberate difference: the old Dock instead opens a gap under an
  application drag and shows the dropped tile at once; the grow-in after the
  drop is kept here.)  Cards: Q-B-0170.  Test: unit `rewrite/Tests/Workspace/t_DockController.m`.

### 2.7 Stacks

- **S-DOCK-045** A click on a folder tile shows its stack, a click on the
  tile of the stack that is open closes it, and the second click of a double
  click on the tile the first one opened is ignored (waiting for the double click would make the stack late).
  The view is one of Automatic (0), Fan (1), Grid (2), List (3), stored per
  folder as `view` in `folderstacks`; Automatic is a fan for up to 12 items on
  a Dock at the bottom and a grid otherwise; a fan needs a Dock at the
  bottom (beside a Dock on a side it would run off the screen) and a fan shows at most 15 items (more would reach far up the screen; the rest are in the folder, one click away).  The sort is Name (0), Date
  Added (1), Date Modified (2), Kind (3), stored as `sort`; both are chosen
  in the folder tile's menu ("View Content as", "Sort Content by").  How the
  tile looks is "Display as" Folder (0, the folder's own icon) or Stack (1,
  its first three items in the stack's order piled up, the first on top,
  each a little turned), stored as `display`; the old Dock has only the
  folder's icon, the choice is the classic convention.  A tile shown as a
  stack follows its folder through the folder model, which lists it off the
  main thread, and shows the folder's icon until the listing comes or when
  the folder is empty.  Cards:
  Q-B-0168, Q-B-0189.  Test: unit `rewrite/Tests/Workspace/t_DockStack.m`,
  `rewrite/Tests/Workspace/t_DockController.m` (Display as).
  A fan has rows of 56 points with icons of 48, the row at the tile having its
  icon over the tile and each row above standing further right
  (1.44 n squared points for row n).  Each name is white bold on a dark pill
  left of its icon; the pill under the pointer is light blue with black text.
  The row farthest from the tile is the folder itself, "Open in Workspace" (or
  "N More in Workspace"), and no more rows are shown than the screen holds.
  Test: Shell/t_DockDrop.m.
- **S-DOCK-046** Items in a stack are ordered by the same rule as a folder
  window (numbers by value, case ignored), not by the code point order of
  the C locale.  An item opens with a click and can be dragged out of the
  stack; "Open in Workspace" opens the folder itself.  The list view is a
  menu of at most 60 items (a menu longer than the screen cannot scroll);
  folders in it are submenus filled when they open.  The scroller of a grid
  or fan is always visible, not auto-hiding.  Cards: Q-B-0189, Q-B-0187,
  Q-B-0190, Q-B-0191.  Test: unit `rewrite/Tests/Workspace/t_DockStack.m`.
- **S-DOCK-047** A stack is put away by: a press anywhere but in it (the
  press is not passed on, so it does not reopen the stack on release), the
  Escape key, a press on the desktop, a click on its tile, or its tile going
  away.  The stack is not always the key window, so dismissal is learned from
  the events its window passes on and not from loss of the keyboard.  The
  stack holds the pointer while it is up, so every press reaches its window:
  one outside it puts the stack away and is not passed on (on the empty
  desktop it still clears the desktop's selection, S-DESK-005), and a click
  elsewhere reaches Workspace even when the window manager does not activate
  the application.  The X server lets a window hold the pointer only once the
  window manager has mapped it, so the hold is tried again every 0.05
  seconds, for up to 2 seconds, until it takes; a list holds it through its menu, and when its menu goes away the stack is unregistered so the next
  click is not counted as a put-away.  A submenu is attached to its item only
  after the item is in the list, because adding an item changes its action.
  Cards: Q-B-0186, Q-B-0188, Q-B-0191.  Test: unit `rewrite/Tests/Workspace/t_DockController.m`,
  contract `Contract/Shell/t_DockStackClick.m` (real pointer clicks).

### 2.8 Magnification and style

- **S-DOCK-048** The settings are `dockmagnification` (bool, default true)
  and `docklargesize` (real, default 96): the size, in the same units as the
  tile's own size (48 at rest), that the tile under the pointer is drawn at.
  Values up to 128 are used; a value at or below the resting size means no
  magnification.  The room around the icon grows with it: at the default
  the tile under the pointer is 128 points with an icon of 96.  Both can be set by hand with the `defaults` tool and are
  followed while Workspace runs; with magnification off the Dock does not
  watch the pointer.  Neither is written back at quit or together with an
  unrelated key.  Cards: Q-B-0137, Q-B-0208.  Test: Shell/t_Dock.m (magnifying
  and leaving write no settings), Misc/t_Settings.m.
- **S-DOCK-049** The effect.  The tile under the pointer grows to the large
  size; tiles up to about four tiles away to either side grow less and less
  smoothly (a sinusoidal falloff); tiles beyond are only moved away to make
  room; neighbours always share an edge, so there are no gaps and no overlaps
  at any pointer position, and the bar grows by twice the spread.  A growing
  tile is drawn at its enlarged cell and is not clipped.  Cards: Q-B-0145,
  Q-B-0147.  Test: Shell/t_Dock.m (pointing at the Dock magnifies the tiles
  and they return to the same layout; old unit:
  Tests/Dock/t_DockMagnification.m).  Open question 3.
- **S-DOCK-050** The effect fits the room beside the bar.  The effect region
  is narrowed first, so the tile under the pointer keeps its size; the icons
  are drawn smaller only when even the narrowest region would push the bar
  past the screen edge.  A pointer past the end of the bar is taken as at
  the end it is coming for, so that end stays put and the Dock spreads the
  other way, and the icons do not walk off as the pointer nears.  Cards:
  Q-B-0148.  At the left and the right the room ends at the menu bar, which
  a magnified bar on a short screen (an 800 by 600 screen at 1.5 is 400
  points tall) covered.  Test: unit `rewrite/Tests/Workspace/t_DockController.m` (red: a crowded bar passes the screen edge); contract `Tests/Contract/Scale/t_ScaledShell.m`.
- **S-DOCK-051** The effect eases up over about 0.2 seconds as the pointer
  comes onto the Dock and back down after it leaves.  The window keeps the
  room it needs from before the effect is visible until a moment after it is
  gone, and keeps the same size while magnification is on; it is not resized
  with the pointer, because the window manager moves a resized window after
  Workspace has drawn, which flickers.  The tiles stay inside the window.
  Cards: Q-B-0135, Q-B-0136.  Test: Shell/t_Dock.m (the window keeps its
  frame while the tiles grow).
- **S-DOCK-052** The pointer is read once per frame while the Dock's frames
  run, and far less often when it is far away (a speed bound of about 1000
  pixels per second decides), because each read is a round trip to the X
  server.  The frames start when the pointer shows on the Dock's window (a
  move, a press, a release, the wheel, or a drag entering or moving over
  it) and when the Dock's window is shown, and the pointer is read at once
  then; nothing reads the pointer while it is elsewhere and the Dock is at
  rest (S-DOCK-072).  While the tiles are grown the frames run on, also
  while a menu, a drag or a modal alert of Workspace is running, so a Dock
  left half grown is brought back.  Decided: the Dock used to ask the
  server for the pointer several times a second for as long as it ran;
  the classic convention is a Dock that does nothing until the pointer
  comes to it.  A pointer that comes to rest on the Dock while another
  program holds a grab of it is seen at its next move.  Cards: Q-B-0128,
  Q-B-0138, Q-B-0139.  Test: unit `rewrite/Tests/Platform/t_Geometry.m`,
  `rewrite/Tests/Workspace/t_DockController.m`.
- **S-DOCK-053** The style is `dockstyle`: 0 Classic (default), 1 Modern, 2
  3D.  An unknown value is Classic, so a value written by a later version
  never leaves the Dock unstyled.  Classic is a flat, opaque, square-cornered bar (60 percent white); Modern is a
  light frosted translucent panel at the screen edge (white at 95 percent
  brightness and 60 percent opacity, a one-pixel line of the same white at
  90 percent opacity around it, the corners away from the screen edge
  rounded with a radius of 6 points and those at the edge square, flush
  with the tiles: T-039); 3D at the bottom is a
  glass shelf seen from above that the icons appear to stand on (with a
  reflection under each icon: a mirrored strip a quarter of the icon high,
  at 40 percent opacity fading to nothing, cut where the bar ends, kept per
  tile and size), and at a side a dark translucent panel.  The
  style is applied before the layout is computed, and a style change
  redraws every tile's highlight at once.  Classic is not opaque while it
  holds room for magnification; only the bar is drawn.  Cards: Q-B-0130,
  Q-B-0144, Q-B-0141, Q-B-0154.  Test: unit `rewrite/Tests/Workspace/t_DockController.m`,
  `rewrite/Tests/Workspace/t_DockReflection.m` (old unit: Tests/Dock/t_DockStyle.m).
- **S-DOCK-066** The background keeps its thickness.  Whatever animates
  (magnification, a tile growing in, a launch bounce, a tile being removed)
  the bar's thickness across the Dock (height at the bottom, width at a
  side) is always that of a resting tile; only its length follows the tiles.
  Magnified icons and the tile growing in are drawn over the screen edge
  side of the bar's room without widening it, as in the old Dock.  The 3D
  shelf at the bottom is 26 points high, its back edge drawn 16 points in
  at each end, with the icons standing 9 points above the screen edge.
  Cards: none.  Test: unit `rewrite/Tests/Workspace/t_DockController.m`.
- **S-DOCK-067** The Dock follows the defaults while it runs.  The Dock pane
  writes `org.gnustep.Workspace` and posts nothing, and the toolkit reads
  the file again only every 30 seconds, so the Dock watches the folder of
  the preferences through the change source (an event, no timer) and reads
  the defaults again when it changes; the toolkit then posts its change
  notice.  A changed position, style, magnification size, magnification or
  Show Dock is laid out or redrawn at once; a style change needs only a
  redraw.  Cards: none.  Test: unit `rewrite/Tests/Workspace/t_DockController.m`.
- **S-DOCK-054** Art fills a fixed fraction of the tile with its larger side
  (the icon box, 48 of 64 points at rest), measured on its visible part:
  transparent margins of the image are left out, and the visible part is
  centred in the box, so an icon with wide margins looks as large as one
  without (T-039).  It is never drawn smaller than that; it stands on the shelf line and a
  magnified icon grows up and sideways.  A tilted art uses its bounding box,
  and the geometry does not depend on the image's size.  Border lines are
  drawn half a device pixel inside their rectangle so a one-pixel line covers
  exactly one pixel row at every scale, and a corner radius is at most half
  the shorter side.  Cards: Q-B-0193, Q-B-0194, Q-B-0154, Q-B-0155.  Test:
  rewrite/Tests/Workspace/t_DockArt.m; old unit:
  Tests/Dock/t_DockStyleGeometry.m.
- **S-DOCK-055** A tile's icon is a fresh image of the size it is drawn at, in
  device pixels, rounded up to a step while magnifying so it is not made anew
  for every frame.  Images load a moment after the tiles exist; the Dock is
  not shown before the tiles' images are ready (S-DOCK-063).  A link's icon is
  its target's icon with the link arrow drawn over it by the Dock.  Cards:
  Q-B-0155.  Test: unit `rewrite/Tests/Workspace/t_DockController.m`.  The
  rounding step is 16 pixels; the image is made while drawing and kept for
  its size.

### 2.9 Labels

- **S-DOCK-056** A tile's name is shown in a label, not a native tooltip: a
  rounded box with a small arrow pointing at the tile, on the side that
  faces the middle of the screen and kept on the screen.  It appears 0.35
  seconds after the pointer rests, so sweeping across the Dock flashes no
  labels, moves at once to the next tile, follows a magnified tile even while
  the pointer stands still, and goes away when a drag or a menu begins.  The
  label window has a clear border of 4 pixels, gets no shadow from the
  window manager (S-PLAT-313), is never key or main, and its frame is in
  pixels.  The box is 20 points high, 8 points wider than the name on each
  side, 8 points from the tile, with an arrow 6 points deep; it takes no
  clicks and stays inside the screen with its border.  Without magnification
  the pointer is read once a frame while a label is up and four times a
  second otherwise.  Cards: Q-B-0171, Q-B-0172, Q-B-0173.  Test: Misc/t_DockMenuLabel.m (no label over a tile's menu), Shell/t_DockLabelShadow.m (no shadow, clear border), unit `rewrite/Tests/Workspace/t_InteractionRules.m`.

### 2.10 Badges, progress and urgency

- **S-DOCK-057** An application changes its own tile through a Distributed
  Objects service registered as `DockIcon` on the default connection.  The
  operations are: set the badge count, show or hide the count, set the
  progress value, show or hide the progress, set urgent, and clear all.  The
  Dock identifies the caller by the connection's process id, so an
  application can change only its own tile and registers nothing.  Calls are
  one-way, so a caller never waits for a reply.  The service answers also
  while menus or modal panels are open.  An application name that is empty
  falls back to the bundle name, and to the process name for a sudo re-exec
  with no bundle.  Progress from a client that died mid-operation is cleared.
  Cards: Q-B-0180, Q-B-0181, Q-B-0182, Q-B-0183, Q-B-0185.  Test: unit `rewrite/Tests/Platform/t_DockIcon.m` and, for the name fallback, `rewrite/Tests/Workspace/t_DockLiveness.m`.
- **S-DOCK-058** The same properties come over the session bus for legacy
  applications that speak the Unity launcher protocol: service and interface
  `com.canonical.Unity.LauncherEntry`, object path
  `/com/canonical/unity/launcherentry`, method `Update(app_id, properties)`.
  The `app_id` is `application://<Name>.desktop` or just `<Name>`; the prefix
  and the suffix are stripped before it is matched with a tile.  Properties
  are optional and only those present apply: `count` (int64, below 0 treated
  as 0), `count-visible`, `progress` (double clamped to -1..1, -1 means
  indeterminate), `progress-visible`, `urgent`.  The transport exists when
  the build has DBus support.  Cards: Q-B-0169.  Test: unit `rewrite/Tests/Platform/t_DockIcon.m`.
- **S-DOCK-059** Drawing.  A count badge is a red pill at the tile's top right
  with a white bold count, a circle for one digit, wider for more, capped at
  "99+".  Progress is a thin bar along the tile's lower edge: a dark track
  with a green fill to the value, track only when indeterminate.  Urgent is
  an orange glow behind the tile.  The label colour of the tile's item is a
  dot drawn last, on top.  The running dot is centred under the tile, not under the part being redrawn (T-039).  It is the earlier Workspace's mark, measured off its screen: a sunken box lit from the top left (a shaded left side, a black rim at the top and left, a white rim at the bottom, a light right side whose ends catch the light when the box is three pixels deep), on whole pixels, 4 by 2 pixels 2 pixels from the screen edge at scale 1 and 5 by 3 pixels 4 from it at scale 1.5 (`floor(3s)+1` by `round(2s)`, `floor(2.5s+0.25)` from the edge).  On a Dock at the left or right it stands upright beside the tile, turned so it keeps the same light.  On the 3D shelf it is a blue glow of the same box.  Cards: Q-B-0169.  Tests: unit `rewrite/Tests/Platform/t_DockIcon.m`, `rewrite/Tests/Workspace/t_DockRunningMark.m`; Contract Shell/t_RunningMark.m, Scale/t_ScaledRunningMark.m.

### 2.11 Miniatures of minimized windows

- **S-DOCK-060** Minimized windows can be shown as live miniature tiles.
  `GWDockLiveMiniatures` (bool, default true) turns it off;
  `GWDockLiveMiniatureLimit` (integer, default 8) is the most shown at once.
  The window manager lists the windows being minimized or shown; the Dock
  keeps a tile for each in the order they came, those already shown keeping
  their places.  A window beyond the limit gets no tile and minimizes into
  its application's icon as every minimized window did before; it stays out
  while it is listed, because a tile made later would show nothing.  The
  window manager cannot take an answer back, so a tile already shown stays
  while its window is listed, also when the limit is lowered or the setting
  turned off; those stop only new tiles.  Cards: Q-B-0178.  Test:
  Shell/t_Extensions.m; white-box `rewrite/Tests/Platform/t_LiveMiniatures.m`
  (old unit: Tests/Dock/t_DockMiniatures.m).
- **S-DOCK-061** The Dock answers the window manager's protocol for each
  listed window, and the window manager paints the live content at the
  tile's rectangle, following the magnification.  The rectangle is written
  only when it changes, and the answer goes out after the rectangle, so the
  window manager never sees a window answered while holding the application
  icon's rectangle.  The watcher uses its own X connection (the backend reads
  all events on its own and root property changes need a separate display)
  and wakes on the connection's socket, with no polling timer.  Cards:
  Q-B-0175, Q-B-0176, Q-B-0177.  Test: Shell/t_Extensions.m (the answer
  names the Dock's window and the rectangle lies inside it); white-box
  `rewrite/Tests/Platform/t_LiveMiniatures.m` (plays the window manager on a
  private X server; old unit: Tests/Dock/t_DockMiniatures.m,
  Tests/Dock/t_DockPoll.m).
  Hide is not minimize: the windows a Hide put away get no miniature
  (the classic convention; the old Dock gives them miniatures).  Nobody
  reports a Hide: a GNUstep application that keeps no application icon
  (GSSuppressAppIcon, as on this desktop) hides by minimizing all its
  windows and does not count itself hidden.  So each window the window
  manager newly lists waits 0.15 s for the rest of its Hide (within the
  0.4 s minimize flight, which a later tile still catches); the windows of
  a process are then taken as hidden when two or more came together and
  the process has no other window on the screen.  A single window is taken
  as minimized, since one window minimized and one hidden cannot be told
  apart.  The windows the Dock menu's Hide puts away are known.  A window
  put away keeps that while the window manager minimizes it the old way and
  drops it from its list; it is forgotten when it comes back, when it goes
  away, or when it is minimized again on its own.  An application found
  hidden offers Show (S-DOCK-032).  Test: unit
  `rewrite/Tests/Workspace/t_DockHiddenWindows.m`,
  `rewrite/Tests/Workspace/t_DockController.m`; Shell/t_DockHide.m (the
  two documents TextEdit's Hide took away get no miniature and no answer,
  the one minimized before keeps its own).
- **S-DOCK-064** A miniature tile stands after the folder tiles, before the
  Trash.  The Dock draws a frame for it and the window manager paints the
  window inside.  A click on it, or Restore in its menu, brings the window
  back and the tile goes; Close in its menu closes the window.  It cannot be
  dragged or kept.  Its name is the window's `_NET_WM_NAME`, else its
  `WM_NAME`.  No new tile is made while the setting is off or the Dock is
  hidden.  Cards: T-031.  Test: Shell/t_Extensions.m (a tile before the
  Trash while the window is minimized, gone after it is restored).

- **S-DOCK-068** A plain X11 program has a tile too, the classic convention
  (the old Dock shows nothing for it, so it cannot be seen, raised or ended
  from there).  There is one tile for each `WM_CLASS` among the windows of
  the client list that are not the toolkit's, not of a process that has a
  tile and not of a class that names an application bundle (those are
  adopted, S-DOCK-029).  Dialogs, transient and helper windows make no tile,
  but keep one their program has; the tile goes within a second of the last
  window.  Its name is the desktop entry's `Name`, else the class; the entry
  is the one declaring the class in `StartupWMClass`, else the one whose file
  id is the class, else the one whose program is the instance.  Its picture
  is the window's `_NET_WM_ICON`, else the entry's `Icon`, else the generic
  application icon.  It has the running dot and a click raises its windows.
  Its menu is that of a running application (S-DOCK-032): the windows,
  "Show In File Viewer", "Hide" or "Show" (the windows are minimized and
  brought back), "Bring to Front", "Quit", which asks each window to close,
  or with Option "Force Quit", which kills the processes and ends their
  connections, and "Keep in Dock".  Keep in Dock turns it, in its place,
  into a kept application tile of its desktop entry when that is a
  launcher (S-SHELL-140), else of the program file its first process runs
  (`/proc/<pid>/exe` on Linux, `KERN_PROC_PATHNAME` on FreeBSD; OpenBSD
  keeps none, so there only an entry that is a launcher); it is stored
  with the kept applications by name and path (S-DOCK-017).  With neither
  known, Show In File Viewer and Keep in Dock are disabled.  The windows of
  a kept program belong to its tile, which takes their window class: a
  kept desktop entry claims the class it names (as the entry lookup above
  chooses), a kept program file the instance it is named as, so after a
  restart, or when the program is started from elsewhere, the kept tile
  runs and no second tile appears; it goes idle, not away, when the
  program ends.  The client list is read off the main thread when
  the window manager changes it; nothing polls.  Cards: none.  Test:
  Shell/t_DockPrograms.m, Shell/t_DockMenus.m (an xterm kept through the
  real menu stays after it ends and after a restart, and runs the same
  tile when started again), unit `rewrite/Tests/Workspace/t_DockPrograms.m`
  and `rewrite/Tests/Workspace/t_DockController.m`.
- **S-DOCK-071** Windows minimized before the Dock started get miniature
  tiles too (the classic convention; the old Dock shows none for them after
  a restart).  On its first window scan the Dock takes every client window
  that is minimized (`_NET_WM_STATE_HIDDEN`, or unmapped with a `WM_STATE`
  of Iconic), is no dialog and is not Workspace's own, in the order of the
  client list, the oldest first, as many as `GWDockLiveMiniatureLimit`
  allows and none while the setting is off or the Dock is hidden; they
  stand before the live miniatures, after the folders.  The window manager
  paints only windows it is minimizing live, so such a tile shows a plain
  window, a white page under a title bar, with its application's badge
  (S-DOCK-069) and the window's title as its name.  A click or Restore
  brings the window back and the tile goes; it also goes when the window
  comes back another way or goes away, and a window minimized again
  becomes a live miniature.  The windows a Hide put away (S-DOCK-061) are
  marked on their window with `_WORKSPACE_DOCK_PUT_AWAY` (CARDINAL 1), which
  lives as long as the window: a new Dock gives them no tile, their
  application offers Show, and a click on its tile brings back exactly
  them.  Cards: none.  Test: unit
  `rewrite/Tests/Workspace/t_DockAdoption.m`,
  `rewrite/Tests/Workspace/t_DockController.m`; Shell/t_DockHide.m (after
  a restart a minimized TextEdit document and a minimized xterm have tiles
  in their order before the Trash, the documents TextEdit hid have none and
  come back on a click on its tile while the minimized one stays, and a
  click on a tile restores its window).
- **S-DOCK-085** Without a compositing manager the Dock shows nothing but
  its bar: no magnification, no launch hop, the flat opaque Classic bar
  whatever the style, and the window shaped to the bar.  This is read when
  the Dock is laid out.
- **S-DOCK-072** A Dock at rest wakes nothing: it has no timer.  The frame
  timer (30 frames a second) runs only while the next frame may differ
  from this one: a tile bounces, grows in or is being launched, the tiles
  are magnified or return to rest, a label is shown or due, or the
  pointer was on the Dock's window in the last half second (S-DOCK-052).  The frame that finds none of these ends the timer,
  and the next cause starts it again with a fresh clock, so the pause is
  not taken for one long frame.  What the frames used to look at from time
  to time now comes as an event: a kept folder that is deleted or moved
  away is told by a watch of the folder it is in (one watch per such
  folder, kept in step with the tiles); the application's own badge is
  looked at when the application has handled an event and drawn again only
  when its text changed; a running application's end is told by its
  process watch (S-PLAT-506).  The window scans of the Dock's start (for
  applications that were starting meanwhile) follow the schedule of
  S-PLAT-505 only until its interval reaches the cap, five scans in the
  first 16 seconds; afterwards a scan follows a change of the window
  manager's client list, never the clock.  The threads that serve other
  programs (the file panel service, the network browser) wait without a
  time limit and are woken to stop.  Measured on the test machine: an idle
  session went from 62 wakeups and 0.9 percent of a processor each second
  to about one wakeup, none of them the Dock's.  Cards: none.  Test: unit
  `rewrite/Tests/Workspace/t_DockController.m` (no timer before the Dock is
  shown, none after the frame that finds it at rest, one while a tile
  bounces and none after, one after the pointer shows and none once it has
  left; a deleted kept folder leaves the Dock with no timer running),
  `rewrite/Tests/Workspace/t_DockAdoption.m` (five start-up rescans, then
  none).
- **S-DOCK-069** A miniature tile carries its application's icon on the lower
  right corner (the classic convention; the old Dock shows none), so windows
  of different applications can be told apart.  A window of Workspace's own
  has its icon.  The badge is a window above the Dock, as the live miniature
  is painted over what the Dock draws.  Cards: none.  Test:
  Shell/t_DockPrograms.m.

- **S-DOCK-070** Program files in the Dock.  A launcher (S-SHELL-140) and an
  executable program can be dragged between the tiles or onto the Workspace
  tile and are kept like an application, the launcher under its Name and
  Icon; on an application tile they are files like any other (S-DOCK-042).  A
  click runs a kept one and the tile shows it running while its process
  lives.  Test: Contract Shell/t_Opening.m.
  A running program belongs to a kept tile, whatever the tile points at (an
  application bundle, a desktop entry, an AppImage or a program file) and
  however the program was started, by one matcher (`GWAppIdentity`): the
  first reason that holds, from the strongest, is (1) the launch: a process
  of its windows carries the launch ID the tile's launch was given
  (S-SHELL-102) or descends from the process the launch started, so a
  wrapper script that forks a program of another name and ends is still the
  tile's; (2) the program file: a process runs the program file the tile
  starts (a bundle's executable, a desktop entry's Exec program found on
  PATH, the file itself), links resolved, or comes from the tile's AppImage
  (its `APPIMAGE` variable); (3) the window class: the class or instance,
  folded, is one the file declares or is named as (`GWWindowClass` or
  `GSX11WindowClass`, which the wrapper maker writes, the
  bundle name, `StartupWMClass`, the desktop id and its last part, the
  Exec program's name, an AppImage's name without version and processor).
  A title never identifies a program.  A matched program shows on its kept
  tile: the tile bounces while it starts, rests when its window shows and
  then has its running dot, and no second tile appears, also for a program
  started outside Workspace while the tile is kept.  The tile then follows a
  process of the program's windows, not the process its launch started,
  once that one has ended (a wrapper script ends at once): the dot stays
  for as long as the program runs, whenever the Dock looks at its tiles,
  and goes when the program ends.  The processes are read
  from /proc on Linux and the process table on FreeBSD; on OpenBSD and
  Windows, whose systems do not give another process's environment or
  program file, the launch's processes and the class decide.  Tests: unit
  `rewrite/Tests/Workspace/t_AppIdentity.m`, `t_DockLiveness.m`,
  `t_DockController.m`, Contract Shell/t_DockWrapperLaunch.m.

### 2.12 Start-up

- **S-DOCK-062** The Dock appears once, with all its items: the saved tiles,
  the adopted running applications and the Workspace and Trash tiles.  It
  waits for the sources of running applications (the registry and the X
  window scan, which runs off the main thread) only up to a bounded time, and
  a user's switch of "Show Dock" in that time ends the wait.  Cards:
  Q-B-0192, Q-B-0205, Q-B-0110, Q-B-0239.  The wait is at most 1.5 seconds
  and ends when the first window scan is applied.  Test: unit
  `rewrite/Tests/Workspace/t_DockController.m`.
- **S-DOCK-063** The tiles' images are ready when the Dock is first shown, so
  the bar does not appear with empty places that fill a few frames later.
  Cards: none.  Test: unit `rewrite/Tests/Workspace/t_DockController.m`.

### 2.13 Design notes (Dock)

Designed away in the new architecture:

- Q-B-0174, Q-B-0166, Q-B-0129: the launch state is one value of an explicit
  state machine, set only through its four events; there is no pair of flags.
- Q-B-0131, Q-B-0132, Q-B-0133, Q-B-0134, Q-B-0162: no per-icon threads or
  timers; one scan service on one worker with one connection, started on
  demand and stopped by cancelling that worker only.
- Q-B-0045, Q-B-0046, Q-B-0159: process exit watching is a Platform service
  with explicit states Watching, Exited, Cancelled; tiles hold no handler that
  retains them.
- Q-B-0109, Q-B-0231: window scans give the running dot for plain X11
  applications; there are no per-path fallback timers.
- Q-B-0179, Q-B-0204, Q-B-0208, Q-C-0237: the divider menu, the preferences
  panel and the Dock read one settings object; a change posts one notice
  after the last key is written.
- Q-B-0157, Q-B-0158: the drag and spring-load machinery is the item
  collection controller's; the Dock only supplies drop targets.
- Q-B-0189: stacks use the FolderModel's order, not a second sort.
- Q-B-0155, Q-B-0154: the art box and the reflection are computed by one tile
  renderer and cached in it.

Kept as isolated Platform workarounds (not designed away):

- Q-B-0195, Q-B-0196, Q-B-0198, Q-B-0140: the dock type, the level reset
  after order-front, the strut writes and the input shape are the X11 window
  manager's reality.
- Q-B-0135, Q-B-0136: the window keeps its magnification room all the time
  because resizing it per frame flickers (window manager).
- Q-B-0139, Q-B-0138: the pointer is read from the X server on a timer in
  every run loop mode, because no event reports it.
- Q-B-0172: a 4 pixel clear border on the label window.
- Q-B-0141: fills copy their alpha into the window, so lines over the glass
  are drawn blended.
- Q-B-0133, Q-B-0156, Q-B-0158, Q-B-0153, Q-A-0328: GNUstep toolkit
  workarounds (a dummy run loop source for a waiting thread, a gradient
  instead of a stretched bitmap, an explicit display flush in the drag loop,
  the dock tile method that is implemented but undeclared).
- Q-B-0187, Q-B-0190, Q-B-0191: Menu and scroller behaviour in stacks.
- Q-B-0181: the service transport on Linux and the BSDs.

---

## 3. Cards covered and left out

Covered (cited above): Q-A-0146, 0165, 0170, 0172, 0178, 0196, 0279, 0305,
0328; Q-B-0018, 0045, 0046, 0048, 0052, 0061, 0079, 0089, 0098, 0099, 0101,
0107, 0109, 0110, 0111, 0120, 0124, 0128, 0129, 0130, 0131, 0132, 0133,
0134, 0135, 0136, 0137, 0138, 0139, 0140, 0141, 0142, 0143, 0144, 0145,
0146, 0147, 0148, 0149, 0150, 0151, 0153, 0154, 0155, 0156, 0157, 0158,
0159, 0160, 0161, 0162, 0163, 0164, 0165, 0166, 0167, 0168, 0169, 0170,
0171, 0172, 0173, 0174, 0175, 0176, 0177, 0178, 0179, 0180, 0181, 0182,
0183, 0184, 0185, 0186, 0187, 0188, 0189, 0190, 0191, 0192, 0193, 0194,
0195, 0196, 0197, 0198, 0199, 0200, 0201, 0202, 0203, 0204, 0205, 0206,
0207, 0208, 0209, 0210, 0211, 0212, 0213, 0214, 0215, 0216, 0217, 0218,
0219, 0220, 0231, 0232, 0237, 0238, 0239, 0252; Q-C-0040, 0207, 0225, 0227,
0237.

Left out here because another spec owns them: Q-A-0100, 0111, 0125, 0126
(Trash semantics and put-back, the Operations spec); Q-A-0216, Q-B-0103,
0247, 0248 (Trash flight animations, viewer windows and opening specs);
Q-B-0001 to 0008, 0236 (AVFS, data-trash dialog); Q-B-0021, 0043, 0044
(Info window, open animation); Q-B-0026, 0104 (file-manager bus and external
trash requests, Services spec); Q-B-0032 (Command key is Alt, Platform); Q-B-0152 (a licence note, no behaviour);
Q-B-0054, 0055, 0062 to 0066, 0106, 0227 (mount helpers, disk images and
mount bookkeeping, Volumes spec; the observable desktop results are in
S-DESK-016, S-DESK-017 and S-DESK-041 to S-DESK-044); Q-B-0060, 0068, 0114 to
0116 (application registry and URL opening); Q-B-0123, 0249 (window geometry
for animations, Platform); Q-B-0243, 0244, 0246 (opening, smart folders,
Cycle Windows, Views); Q-B-0262 (single instance, Services); Q-C-0067, 0115
(sidebar, Views); Q-C-0161 (duplicate of Q-B-0222); Q-A-0293, Q-C-0190,
0206, 0241 (thumbnails, ISO write, Look Inside).

## 4. Decided and open questions

Decided (carried from the old app and the contract tests; 2026-12-16 unless
stated):

- The Dock is a window of the Workspace application, not a process of its
  own; it runs also when the desktop is disabled by `no_desktop`.
- The Desktop shows no Trash icon; the Trash is the Dock's last tile.
- An item leaves the Dock only through "Remove from Dock", never by a drag
  (S-DOCK-037).  This keeps the old, tested behaviour and differs from
  Finder.
- The stored `dockposition` values (0 left, 1 right, 2 bottom) and the
  `dockstyle` values (0 Classic, 1 Modern, 2 3D) are permanent
  (S-DOCK-003, S-DOCK-053).
- The three Dock configuration keys, `applications`, `folders` and
  `folderstacks`, are saved after every change (S-DOCK-017, S-DOCK-018).
- Pointer, strut and window-type behaviour follows EWMH exactly as the old
  app's tests pin it (S-DOCK-001, S-DOCK-004).

- A Dock tile launches with one click, as the classic Dock does and the
  contract test expects; there is no opt-out for two clicks and the old
  `singleclicklaunch` key is not read (S-DOCK-031).
- The desktop grid keeps the measured margins: 26 points at the left side,
  12 at the top, 8 at the bottom, unless the IconLayout metrics define them;
  at the right side the half column of S-DESK-020 is the margin (T-039).
- The magnification curve is derived from the public text of the expired
  patent (Q-B-0147) and the observable description of S-DOCK-049 and
  S-DOCK-050; implementers never see the old formulas.

Open:

1. Hiding: should a hidden Dock (`hidedock`) offer an auto-hide that shows it
   again at the screen edge?  The old app only hides it completely.
2. Many rules here wait for WTP calls (the desktop's items and their
   positions, a drop at a point, the Dock's tile list with badge and
   progress, stack windows, label window); they are tested once WTP has them
   (`Tests/Contract/Shell/WTP-NEEDS.md`).
