<!-- SPDX-License-Identifier: BSD-2-Clause -->
<!-- Copyright (c) 2026 Simon Peter -->

# Behaviour spec: operations, Inspector and Get Info, platform

Status: draft 1 for review by the lead, 2026-12-16 (task T-017).  Written
clean room (PLAN section 3): prose only, no code, no identifiers of the
inherited implementation.  Public AppKit and GNUstep names, EWMH and
freedesktop names, DBus and Distributed Objects interface names, defaults
keys, .DS_Store record names and documented 10.4 to 10.6 API names are used
where they are the contract.

Scope (PLAN section 7, items 6, 8 and 9, and the platform half of 10.2):

1. Operations: the user-visible file operations, their questions, progress
   windows, Trash handling, undo, requests from other processes, and the
   `FSFileOperation` shape the engine exposes (PLAN 7.2).
2. Inspector and Get Info: the Info window, its sections, editing, live
   updates, and the summary window for many items.
3. Platform: X11 and EWMH behaviour, volumes and the Disk Arbitration
   shape, the freedesktop `FileManager1` bus service and the Distributed
   Objects services, and the Windows stubs.

Conventions.  Rule ids are S-OPS-NNN, S-INSP-NNN and S-PLAT-NNN.  The
hundreds digit names the sub-area inside each part (see the section
headings).  Each rule ends with its source cards and its test.  Tests are
paths below `Tests/Contract/`, except where a white-box path under `Tests/`
is named; "Test: missing" means no contract test exists yet.  Where a rule
is pinned by a test of the old application that is expected to fail there
(`WTP_PASS_FIXED`), the rule says so in a Note.  "Finder" means Finder
10.6.8, the oracle of `Documentation/FEATURES.md`.  Lengths are points
unless stated.  Where a rule says "decision" it records a choice that
departs from the old application or from Finder.

Writer's note on tests.  Almost all rules here need a file-system fixture
and either a modal panel answer (`-pressButton:inWindow:`) or an
operations query (`-operations`).  Where the protocol cannot yet reach a
panel or a root-owned fixture, the rule is marked "Test: missing" and the
need is listed in section 4.3.

---

# Part 1. Operations

Purpose.  One engine performs every file operation of the application, for
every way a user can ask for one: menu command, keyboard shortcut,
drag and drop, paste, the Dock, Undo and Redo, another process.  It has no
user interface of its own.  A thin layer on top asks the user the
questions of sections 1.1 and 1.2 and shows the progress of section 1.3.
Every operation, whatever started it, shows the same progress row, takes
the same locks, posts the same change notices and enters the same undo
history.

## 1.1 Requests, confirmation, authorisation (0xx)

- **S-OPS-001** The operations are: copy, move, link (a symbolic link),
  make alias (a Finder alias file), duplicate, move to Trash, put back
  from the Trash, delete immediately, empty the Trash, rename, new folder
  and new file.  There is exactly one code path for all of them; alias
  creation, Undo and Redo are not separate paths.  Cards: Q-A-0138,
  Q-B-0094, Q-B-0104.  Test: Items/t_FileOps.m (copy, rename, Trash only).
- **S-OPS-002** A request names the kind, a source folder, a destination
  folder and the item names (relative to the source folder).  A rename
  names the old and the new full path instead.  Move to Trash defaults its
  destination to the Trash.  Delete and Empty Trash have the Trash or the
  folder as both.  Items are always named inside one source folder: a
  caller with items from several folders makes one request per folder.
  Cards: none.  Test: unit `rewrite/Tests/Core/t_OpsSpecPins.m`.
- **S-OPS-003** Drop and paste mapping.  Dropping items on a folder moves
  them when no modifier is held and the destination is on the same
  volume, and copies them when the destination is on another volume; Option
  copies; Command makes aliases; Command and Option together make aliases
  with the alias drag cursor.  Pasting copied items copies; pasting cut
  items moves.  Items dragged out of the Trash and dropped, or cut in the
  Trash and pasted, are moved out of the Trash (S-OPS-404).  A drop whose
  meaning cannot be told (no source folder) is a plain operation.  Cards:
  Q-A-0144, Q-A-0146, Q-A-0156.  Test: Misc/t_Drops.m (drops from outside
  only).  The drag cursors are owned by the Core spec.
- **S-OPS-004** Before anything starts, the source folder and every named
  item must exist (a broken symbolic link counts as existing).  If not, an
  alert names the missing path and says it does not exist, and the views are
  told the item is gone by the same change notices as a delete, so a stale
  icon disappears.  Nothing else is done.  Cards: none.  Test: unit `rewrite/Tests/Core/t_OpsRefusals.m`, `rewrite/Tests/Workspace/t_OperationWords.m`.
- **S-OPS-005** Moving, trashing, deleting or renaming the user's
  Applications, Library, Documents or Desktop folder (in any domain) is
  refused with an alert saying the folder is protected.  Copying them is
  allowed.  Cards: none.  Test: unit `rewrite/Tests/Core/t_OpsRefusals.m`, `rewrite/Tests/Workspace/t_OperationWords.m`.
- **S-OPS-006** Copy, move, link and put back refuse, with an alert and
  without starting, to put items into the folder they are already in ("The
  items are already in this folder.") and to put a folder into itself or
  into something inside it ("\"name\" cannot be put into itself.").  The
  comparison resolves symbolic links in the folders, so a link leading into
  the item is caught, but not in the items themselves: a link is copied or
  moved as the link.  Cards: none.  Test: unit `rewrite/Tests/Core/t_OpsRefusals.m`, `rewrite/Tests/Core/t_OpsSpecPins.m`.
  Exception: an Option-drag (copy) into the folder the items are already in
  makes duplicates, as Finder does (section 4.2).
- **S-OPS-007** One operation may not touch what another running operation
  works on.  A new request is refused with the alert "Some files are in use
  by another operation!" when any of its paths is, or is inside, or holds,
  one of the paths the running operation changes.  What a running move,
  Trash or rename takes away may not be touched at all, while a copy may
  still be read as a source.  The destination of any running operation
  and the folders around and inside it are locked against changes.  A
  delete locks only the paths it deletes.  Cards: none.  Test: unit `rewrite/Tests/Core/t_OpsRefusals.m`.
- **S-OPS-007a** Busy items.  Once an operation has run for 0.5 s (the
  delay of the Progress window, S-OPS-201) and until it ends, whether it
  is done, stopped or failed, or its confirmation is cancelled, its items
  are busy: the items it reads, takes away or deletes, with everything
  inside them, the new items whose names are known before it runs (a copy,
  move, link or alias in another folder, a rename, a put back), and the
  folder it puts them in (alone, not what else that folder holds).  An
  operation that ends sooner never shows.  Every item view (icon, list,
  column, the list under Item Flow and its picture, the desktop) draws a
  busy item as it draws a cut one: icon and name at 40 percent.  A busy
  item starts no drag, a drag that carries one is refused, and nothing is
  dropped on a busy folder; it can still be selected and opened.  A
  command on it that would change it is refused by S-OPS-007 with its
  alert.  The views hear of the change from the engine, not by asking.
  Whether a path is busy is answered from hash tables, in a time that
  does not grow with the number of busy items, and a folder learns the
  busy names it holds in one question; a folder that no operation touches
  is not looked at when the busy items change (ten thousand busy items
  once cost a minute of processor time after the copy had ended).
  The earlier Workspace was meant to do this (its locked items) but dims
  nothing and drags busy items, which an operation then refuses with the
  S-OPS-007 alert.  Cards: none.  Test: unit
  `rewrite/Tests/Core/t_OpsBusyItems.m`, `rewrite/Tests/Workspace/t_BusyItemsDimmed.m`,
  `rewrite/Tests/Workspace/t_DragSource.m`; contract `Tests/Contract/Items/t_BusyItems.m`.
- **S-OPS-008** Confirmation.  Delete immediately and Empty Trash ask
  before they start; no other operation asks by default, because a copy or
  move the user just dragged needs no second thought and the others can be
  undone or recovered from the Trash.  A per-operation setting
  (`<operation>Confirm` in the defaults, set from the Confirmation boxes
  of the File Operations preferences, S-PREF-108) turns the question on or
  off for any operation: a ticked box asks, from every entry point (the
  menu, the key, a drag and drop, the Dock).  Move covers Put Back, Link
  covers Make Alias and the alias drop, Delete Immediately covers Empty
  Trash.  An untouched setting has the default the box shows: only Delete
  Immediately is ticked out of the box.  Rename, new folder and new file
  never ask and never show progress.  Cards:
  Q-A-0111.  Test: unit `rewrite/Tests/Core/t_OpsBasics.m`, `rewrite/Tests/Core/t_OpsRefusals.m`; contract `Confirm/t_Confirmations.m` (every box ticked).
- **S-OPS-009** The alerts write the typographic apostrophe.  The questions
  are whole sentences, each one a single
  localizable string with its placeholders, never assembled from fragments
  (word order and the place of paths differ between languages).  In
  English:
  - Delete one item: title "Are you sure you want to delete "name"?",
    text "This item will be deleted immediately. You can’t undo this
    action.", buttons Delete (default) and Cancel.  For several: "Are you
    sure you want to delete these N items?" with "These items will be
    deleted immediately. You can’t undo this action."
  - Empty Trash: "Are you sure you want to permanently erase the items in
    the Trash?" with "You can’t undo this action.", buttons Empty Trash
    (default) and Cancel.
  - Any other operation when its confirmation is turned on: one sentence
    naming the item, or the count, and the folder it goes to by name, with
    the operation as the default button and Cancel: "Are you sure you want
    to move "name" to "folder"?" or "... move these N items to
    "folder"?" (Move); the same with copy (Copy); "... make a link to
    "name" in "folder"?" or "... make links to these N items in
    "folder"?" (Make Link, Make Links); "... make an alias of "name"?" or
    "... make aliases of these N items?" (Make Alias, Make Aliases); "...
    duplicate "name"?" (Duplicate); "... move "name" to the Trash?"
    (Move to Trash); "... put back "name"?" (Put Back).
  Paths and names in the text are never used as a format string.  Every
  question and alert is the toolkit's alert panel, the one Help > Workspace
  Help shows, with the application's icon: the confirmations above, the
  refusals and errors (S-OPS-004 to S-OPS-007, S-OPS-113), the conflict
  question (S-OPS-101), the offer of an application's data (S-OPS-408), the
  "could not be ejected" alert and the other alerts of the application, so
  they all look and answer alike.  Escape presses the question's cancel
  choice, whatever it is called.  This holds for every message of the
  application and its extensions (the launcher's, S-SHELL-123, the low disk
  notice, S-DESK-049, Connect to Server, Open With, Rename, Rewind,
  Preferences, Git and Cloud): all run through one inline helper
  (`GWAlert.h`) that builds an NSAlert, and no source runs one any other
  way (no NSRunAlertPanel family, no message window of its own).  The theme
  shows an alert as a sheet of its window where it does so.  A question
  with more than three choices has them all as buttons of the alert; a
  single checkbox ("Apply to All", "Verify after writing") is the alert's
  suppression checkbox at the bottom left, and more checkboxes or a menu
  are the alert's accessory view below the text, in its text column
  (Gershwin's libs-gui patch alert-accessory-suppression gives NSAlert
  these).  Dialogs that take input (Go to Folder, Run, the server's name
  and password, Git's branch and commit message, Add Storage) and windows
  that are no dialogs (Progress, Info, Preferences, Connect to Server, Look
  Inside, the Cloud sign-in notice that closes by itself) stay windows of
  their own.  Every question panel is 500 wide with no title text, wider
  only where its buttons need it.  The alert panel is placed where the
  theme places Workspace Help's, centred just below the menu bar like the
  small dialogs; the conflict question is centred across the screen and
  lies wholly in its visible part.  The Progress window does not show
  behind a question while the operation waits for the answer (S-OPS-201).
  Cards: Q-A-0112, Q-A-0005.  Test: unit
  `rewrite/Tests/Workspace/t_OperationWords.m`,
  `rewrite/Tests/Workspace/t_QuestionRules.m`,
  `rewrite/Tests/Workspace/t_Alerts.m`, Misc/t_QuestionPlacement.m (width
  and place, no Progress window).
- **S-OPS-010** A caller that has already asked the user (the data-trash
  dialog of S-OPS-408, an external Trash request with its confirmed flag,
  Undo) passes that fact with the request and the operation does not ask
  again.  Cards: Q-B-0101.  Test: Shell/t_Services.m.
- **S-OPS-011** Starting an operation never blocks the caller.  A request
  returns once the operation is accepted; the answer to a confirmation can
  come at any later time.  Things that depend on the operation really
  happening (hiding icons for the Trash flight, the flight itself, undo
  records) act only after the user's answer, never on the return of the
  request, and nothing is left hidden or half-done when the user cancels.
  The checks of what is asked (the items and folders exist, their volumes,
  the rights) read the file system away from the main thread, so pasting
  into a hung volume holds up nothing; a refusal is told when it is found.
  Cards: Q-B-0101, Q-B-0102.  Test: unit `rewrite/Tests/Core/t_OpsRefusals.m`,
  `rewrite/Tests/Core/t_OpsSubmit.m`.
- **S-OPS-012** Administrator rights.  Before starting, the engine finds
  out whether the user may do all of it (add to the destination folder,
  remove the sources, or for a cross-volume move or a delete, remove every
  file in the trees, scanning to a bounded depth and count).  If something
  is not allowed and an administrator route exists, one alert says "You
  don’t have permission to change "name"." with "To go on, authenticate as
  an administrator." and the buttons Authenticate and Cancel.  The name is
  the folder that would get entries, or the item that may not be taken out
  of its folder or renamed.  The password window names "Workspace" as the
  one asking (the elevation is told so).  A drop on a folder the user may
  not change is taken all the same where an administrator could, and New
  Folder, Paste and Make Alias stay on offer there, so that the question
  can be asked; a Dock tile still refuses (S-DOCK-041).  A Move to Trash,
  move, delete or rename on a read-only volume is refused once, up front,
  with "You do not have write permission for "name".": nothing could be
  done item by item, and no progress row appears.  Authenticate
  runs the whole operation as the administrator through the system's
  password prompt for graphical applications; Cancel ends the operation
  with nothing done.  Where nobody could do it (a read-only volume, for
  the operations not refused above) or there is no administrator route, no
  question is asked: the operation runs as the user and reports what it
  cannot do item by item (S-OPS-013).  The elevation tool clears the
  environment, so the command it runs names, through env(1), the folders
  of the libraries the application itself was loaded from: the
  administrator side starts wherever the application could, whatever the
  loader configuration says.  After Authenticate the operation happens
  and every view of the folders involved shows the result.
  Cards: Q-A-0109, Q-A-0110.  Test: unit `rewrite/Tests/Core/t_OpsAdministrator.m`, `rewrite/Tests/Workspace/t_OperationWords.m`, `rewrite/Tests/Workspace/t_DropOperation.m`; contract `Items/t_Administrator.m` (the run after Authenticate needs an account that may elevate with the password prompt it has).
- **S-OPS-013** When the administrator run is refused (no password, or the
  wrong one three times: the elevation tool ends with status 1 before the
  side is ready) or the user stopped it at the password prompt, the
  operation ends silently, because the password prompt has already said
  so.  When the administrator side ends early for another reason, a side
  that could not start after the password was accepted included, the text it wrote is shown in the alert "The operation
  can’t be completed."; if it wrote nothing, the alert says "The operation
  as administrator ended unexpectedly."  Either way the progress row goes
  and the operation is reported finished (S-OPS-801).  Cards: Q-A-0109,
  Q-A-0338.  Test: unit `rewrite/Tests/Core/t_OpsAdministrator.m`.
- **S-OPS-014** The channel to the administrator side carries structured
  messages in a binary form (file names may hold control characters that
  text forms cannot write).  A message cut short waits for the rest; a
  message that is malformed is dropped and stops the reading; a missing or
  wrong argument yields nothing rather than a crash.  The administrator side
  refuses a conflict kind it does not know, since the choices offered must
  match the kind.  Cards: Q-A-0336, Q-A-0337, Q-A-0339.  Test: unit `rewrite/Tests/Core/t_OpsAdministrator.m`.

## 1.2 Conflicts and errors (1xx)

- **S-OPS-101** When a name is already taken at the destination, the
  engine asks per item.  The question knows the kind of clash: two
  non-folders, two folders, or a folder and a non-folder.  Choices, in the
  order shown with the default first:
  - Merge (two folders, for copy and move only, never for links or
    aliases): the items of the incoming folder go into the existing one,
    which keeps what the other does not have.
  - Keep Both: both stay; the incoming item gets a free name of its own
    (S-OPS-103).
  - Skip: go on without this item.
  - Replace: the incoming item takes the place of the existing one, which
    goes entirely.
  - Stop: end the whole operation.
  The default is Merge for two folders and Keep Both otherwise.  Replace is
  never the default and never sits next to the default button, because it
  deletes what is there.  The dialog has up to five choices and an "Apply
  to All" checkbox.  It is an NSAlert like every other (S-OPS-009): the
  choices are its buttons, the first rightmost, and "Apply to All" is its
  suppression checkbox at the bottom left, unchecked at first.  Cards:
  Q-A-0106, Q-A-0062.  Test: unit `rewrite/Tests/Core/t_OpsConflicts.m`,
  `rewrite/Tests/Workspace/t_Alerts.m`, Misc/t_ConflictAlert.m.
- **S-OPS-102** Wording, in English.  Two folders: "A folder named "name"
  already exists in this location. Do you want to merge it with the one
  you're moving?" (or "copying" for a copy), with the explanation "Merge
  keeps the items in the existing folder and adds the new ones. Replace
  deletes the existing folder and everything in it."  Otherwise: "An item
  named "name" already exists in this location. Do you want to replace it
  with the one you're moving?" (or "copying"), with "Keep Both keeps the
  existing item and gives the new one another name."; when either is a
  folder the explanation adds that Replace deletes the existing item and,
  if it is a folder, everything in it.  Cards: Q-A-0106.  Test: unit `rewrite/Tests/Workspace/t_OperationWords.m`.
- **S-OPS-103** The name given by Keep Both and by Duplicate is the
  original name with " copy" inserted before the extension ("report
  copy.txt"), then " copy 2", " copy 3" and so on, taking the first one that
  is free in the destination.  Cards: none.  Test: unit `rewrite/Tests/Core/t_OpsBasics.m`.
- **S-OPS-104** "Apply to All" makes the choice hold for every later clash
  of the same kind in the same operation, without asking again.  The kinds
  are remembered separately, so an Apply to All Replace for files never
  silently deletes a folder: a later folder clash is still asked.  Cards:
  Q-A-0107.  Test: unit `rewrite/Tests/Core/t_OpsConflicts.m`.
- **S-OPS-105** Merging.  Two folders with the same name merge without
  asking when a merge was chosen; the folders found inside both merge in
  turn without asking, and only the clashes between non-folders (or between
  a folder and a non-folder) inside are asked.  Items the destination has
  and the source has not stay.  A move that merged removes the emptied
  source folders at the end, and only once all their items arrived (and, for
  a removable device, were flushed).  Cards: Q-A-0108.  Test:
  Items/t_Gestures.m.  Note: the old application asks again about every
  subfolder present in both; the assertion is `WTP_PASS_FIXED`.
- **S-OPS-106** Replace sets the existing item aside under a temporary
  name, together with its `._` sidecar, puts the new item in place, and
  deletes the old one only when the new one is complete.  If putting the new
  item in place fails, the old one is put back and the error is handled as
  any item error.  The user never sees a moment with neither.  Cards:
  Q-A-0118.  Test: unit `rewrite/Tests/Core/t_OpsConflicts.m`.
- **S-OPS-107** A source and a destination that are the same item (also
  through a symbolic link in a parent folder) are never merged or
  replaced; it counts as an error for that item ("The item is already at its
  destination") and goes through S-OPS-109.  Cards: none.  Test: unit `rewrite/Tests/Core/t_OpsSpecPins.m`.
- **S-OPS-108** Stop in a question, or an answer that was not among the
  choices offered, ends the operation at once.  What was already done stays
  done and is on the undo list.  A stop pressed while a question is up is
  taken as Stop.  Cards: Q-A-0339.  Test: unit `rewrite/Tests/Core/t_OpsConflicts.m`.
- **S-OPS-109** An error with one item asks "The operation can’t be
  completed because of a problem with "name"." with the reason as a
  sentence (first letter capitalized, trailing exclamation marks dropped,
  a full stop added) and the buttons Skip (default), Skip All and Stop.
  Skip goes on without the item; Skip All also skips later errors of this
  operation without asking; Stop ends the operation.  Cards: none.  Test: unit `rewrite/Tests/Core/t_OpsConflicts.m`, `rewrite/Tests/Workspace/t_OperationWords.m`.
- **S-OPS-110** An item that lost any file to a skipped error, or whose
  metadata could not be carried over (S-OPS-302), is not removed from its
  source by a move across volumes: it then exists nowhere else.  Cards:
  none.  Test: unit `rewrite/Tests/Core/t_OpsConflicts.m`.
- **S-OPS-111** A failed or stopped copy of a file's data removes the
  partly written destination file.  Half a file looks like the real thing
  and is worse than none.  Cards: none.  Test: unit `rewrite/Tests/Core/t_OpsBasics.m`.
- **S-OPS-112** Informational results never open a modal panel.  Skipped
  items, partial results and warnings go to the progress row or a log.  The
  modal panels that remain are those that need an answer (S-OPS-009,
  S-OPS-012, S-OPS-101, S-OPS-109), refusals before an operation starts
  (S-OPS-004 to S-OPS-007), and the failure alerts of S-OPS-113.  Cards:
  Q-B-0100.  Test: unit `rewrite/Tests/Workspace/t_OperationAlerts.m`.
- **S-OPS-114** The folder New Folder makes is named "New Folder"; when that
  name is taken, "New Folder 2", then "New Folder 3", the first free number from
  2.  It is selected with its name open for editing.  Measured on the old
  application.  Test: unit `rewrite/Tests/Workspace/t_OperationWords.m`; contract
  `Items/t_FileAlerts.m`.
- **S-OPS-113** An error that is not about one item (the administrator route
  failed, the executor could not start) shows one alert titled "The
  operation can’t be completed." with the reason and an OK button, then ends
  the operation.  Cards: none.  Test: unit `rewrite/Tests/Workspace/t_OperationAlerts.m`.

## 1.3 Progress window and rows (2xx)

- **S-OPS-201** One shared window titled "Progress" holds one row for each
  running operation that shows progress.  The row exists at once; the
  window itself appears only if the operation is still running 0.5 s later
  (an operation waiting for an answer is not running; the window is put off
  until it is), so quick operations never flash a window.  The window is created at
  start-up of the first row, not deferred: its frame changes as rows come
  and go and a window not yet on screen is placed by the window manager on
  its own terms.  It goes away with its last row.  It is always used: there
  is no "show status window" preference, and the old `fopstatusnotshown`
  default is not read.  Cards: Q-A-0124.  Test: unit
  `rewrite/Tests/Workspace/t_ProgressWindow.m` (a row although the old
  default says not shown).
- **S-OPS-202** Placement.  The window opens where the user last left it
  (stored as its top-left point in `GWProgressPanelTopLeft`), provided it
  lies wholly on a screen; otherwise horizontally centred near the top of the
  screen, below the menu bar, like the Go To and Run panels.  Only moves of a
  visible window are stored; the layout done before the first show is not the
  user's move.  Cards: none.  Test: unit
  `rewrite/Tests/Workspace/t_WindowPlace.m` (the placement, and which moves
  are stored).
- **S-OPS-203** Geometry.  The window is 460 wide and as tall as its rows,
  at most four rows; a fifth row makes a vertical scroller appear.  When
  rows come and go the top edge stays where it is.  It is titled, closable
  and miniaturizable, does not float, stays visible when the application is
  deactivated and takes the key only if needed.  Rows are separated by a
  one-point line.  Cards: none.  Test: unit `rewrite/Tests/Workspace/t_ProgressWindow.m`, `rewrite/Tests/Workspace/t_WindowPlace.m` (the sizes, row frames and one-point lines as arithmetic).
- **S-OPS-204** A row shows, left to right, the icon (32) of what the
  operation works on, a title line, a progress bar, a status line and a Stop
  button (14 square, tooltip "Stop").  The icon is the item's own icon for
  one item, the stack-of-documents icon for several, and the Trash icon for
  Empty Trash.  Rows changed while the window is off screen are redrawn
  explicitly when it is shown, and the rows stand on an opaque ground so a
  changed line leaves nothing of the old one behind.  Cards: Q-A-0123.  Test: unit `rewrite/Tests/Workspace/t_ProgressWindow.m` (sizes and parts; the icon choice and the redraw are not).
- **S-OPS-205** Titles.  While the items are being counted the row says
  "Preparing to copy..." (move, duplicate, link, make aliases, delete, "to
  move to the Trash", "to empty the Trash").  After counting, when the
  operation has one item the title names it: "Copying "x" to "y"" (copy),
  "Moving "x" to "y"", "Moving "x" to the Trash", "Duplicating "x"", "Linking
  "x" into "y"", "Making an alias of "x"", "Deleting "x"", "Emptying the
  Trash".  A one-item request that turns out to be a folder of many items
  uses the counted form, counting the items inside the folder and not the
  folder itself, as the old application does (a folder of 20000 files is
  "of 20000 items").  Otherwise: "Copying 12 of 340 items to
  "Documents"" and the same pattern for the others ("Duplicating 3 of 9
  items", "Emptying the Trash: 5 of 20 items").  The count names the item
  being worked on, so the first item shows "1 of 3", never "0 of 3" and
  never more than the total.  Cards: none.  Test: unit `rewrite/Tests/Workspace/t_ProgressRules.m`.
- **S-OPS-206** Totals are counted before the work: the number of items
  (every folder entry) and, where the data is what takes the time (copy,
  duplicate, and a move that crosses volumes), the number of bytes of
  regular files.  Operations that do not move data (rename, same-volume
  move, link, alias, Trash move, delete) are measured in items alone.  The
  bar weighs bytes and a small constant per item together when there are
  bytes, and items alone otherwise.  Counting stops at once when Stop is
  pressed.  Cards: Q-A-0122.  Test: unit `rewrite/Tests/Core/t_OpsSpecPins.m`, `rewrite/Tests/Core/t_OpsBasics.m`.
- **S-OPS-207** The status line shows, for a byte-measured operation, "1.2
  GB of 4.5 GB - About 30 seconds" (sizes in the units of the list view's
  Size column), and for others only the time.  No time is shown during the
  first two seconds, and none while no rate is known.  The rate is sampled
  over at least half a second, so a burst into the page cache does not
  count, and smoothed (the newest sample weighs 0.3).  The wording steps:
  "About N seconds" in steps of five up to 55 seconds, "About a minute"
  up to 90 seconds, "About N minutes" up to 59.5 minutes, "About an hour"
  up to 90 minutes, then "About N hours".  A count that changes every
  second would promise a precision the estimate lacks.  Cards: Q-A-0121.
  Test: unit `rewrite/Tests/Workspace/t_ProgressRules.m`, `rewrite/Tests/Workspace/t_RemainingTime.m`.
- **S-OPS-208** The bar never moves backwards, not even when a retry after
  an error seems to restart a step, and never beyond its maximum.  Reports
  from the engine reach the row at most every 0.1 s, because each report
  waits for the main thread.  Cards: Q-A-0120.  Test: unit `rewrite/Tests/Core/t_OpsBasics.m`.
- **S-OPS-209** Stop.  The Stop button ends that one operation and no other:
  each operation has its own stop state, which the engine reads between items
  and between write windows.  After the press the button is disabled (a
  second press would only queue a second stop) and the status line says
  "Stopping...".  What was done stays done; the file being written is
  removed (S-OPS-111); a move leaves the sources it has not finished.  The
  row goes and the operation is reported finished promptly (S-OPS-801).
  Cards: none.  Test: unit `rewrite/Tests/Core/t_OpsSpecPins.m`, `rewrite/Tests/Core/t_OpsBasics.m`.
- **S-OPS-210** After the data of a copy to a removable device, the status
  line tells what happens next instead of the byte count: "Writing the
  copied data to the device...", then "Deleting name" for each original of
  a move.  The flush to the device cannot be cut short, and the sources of
  a move may go only after it, so Stop during it removes the row at once
  and the operation finishes behind it.  Failures at this stage are shown in
  one alert each: "The copied data could not be written to the device: reason"
  (with "The originals were kept." for a move), "name could not be deleted:
  reason" with "The originals not deleted yet were kept.", and "These
  originals changed after they were copied and were kept:" with the list.
  The alert for the originals that changed is one alert for all of them.
  Cards: Q-A-0113, Q-A-0114.  Test: unit `rewrite/Tests/Core/t_OpsDeviceEnd.m`
  (the device's flush is replaced by a block that can be slow or fail).

## 1.4 Copy, move and the other engines (3xx)

- **S-OPS-301** Folders, links, owners, permissions and dates are made by the
  system file manager; only the data of regular files goes through the
  engine's own copier.  Errors from the data copier have the same shape as
  the file manager's, so the handler cannot tell which of them reported.
  Cards: Q-A-0096, Q-A-0097.  Test: unit `rewrite/Tests/Core/t_OpsBasics.m`.
- **S-OPS-302** Everything kept beside the data travels with copies,
  duplicates and moves across volumes: every `user.` extended attribute
  under its own name (quarantine mark, tags, comments, attributes of other
  programs) and the item's `._` sidecar.  Where the destination has no
  extended attributes (OpenBSD), or where Finder reads the volume and sees
  only `._` files (FAT, exFAT, SMB, NTFS), all the attributes go into the
  sidecar laid out as Finder lays it out; the same when one attribute does
  not fit (the attributes already written are removed).  A move within a
  volume is a rename and everything travels with the item.  When the
  attributes cannot be carried, the copy still exists but the failure is
  asked like an item error (S-OPS-109) and the source of a move stays
  (S-OPS-110).  Symbolic links and special files have no metadata and are
  skipped.  Cards: Q-A-0119.  Test: unit `rewrite/Tests/Core/t_OpsSidecarExport.m`, `rewrite/Tests/Core/t_OpsBasics.m`.
- **S-OPS-303** A new destination file is created exclusively (never
  opening an existing file or following a link put there) and private to the
  copying user.  It receives its owner first and its permissions afterwards,
  so a set-user-ID file never exists while owned by someone else.  A copy
  ends with the source's permission bits and modification date, and with
  its owner when the copier may set one.  Cards: Q-A-0098.  Test:
  Items/t_FileOps.m (end state: modes 0600 and 0755 survive; the race itself
  is untestable).
- **S-OPS-304** A source examined as a regular file is opened without
  following a link that was put there since, and a FIFO or device is refused
  rather than opened (it would wait for a writer).  Reads never wait, and
  the data copy works on blocking descriptors.  A copy always starts at
  offset 0 of a destination it has just created (S-OPS-303); it never
  appends to or resumes a file that already exists.  Cards: Q-A-0099,
  Q-A-0094 (the old "may append" is not carried over).  Test: unit `rewrite/Tests/Core/t_OpsSpecPins.m`, `rewrite/Tests/Core/t_OpsBasics.m` (set "copier": "the destination is created exclusively, never overwritten").
- **S-OPS-305** Speed.  Where the kernel can copy between two files, it is
  asked to, and the plain read and write loop is used only when the kernel
  says it cannot copy between these two files at all; any other error is
  retried once the plain way.  Where there is no such call (the BSDs use
  theirs for sockets only) the plain loop is used.  So that a big copy does
  not push the user's other open programs out of memory, its pages are
  dropped from the page cache afterwards where they are clean: the copy's
  once write-through has put them on the device, the source's once it has
  been left alone for a minute (`GWSourceCacheMayBeDropped`).  Dirty pages
  are left to the kernel's own writeback: dropping them starts that
  writeback and makes the copy wait for it while freeing nothing until it
  ends.  Speed is measured on a monotonic clock.  Cards: Q-A-0086,
  Q-A-0087, Q-A-0089, Q-A-0093.  Tests: unit `rewrite/Tests/Core/t_InfoQuirks.m`,
  `rewrite/Tests/Core/t_Destination.m`; A/B scenario `copy_large`.
- **S-OPS-306** The destination is classified before the copy as local,
  removable or network.  Removable means: the kernel says the device is
  removable, or it hangs off a removable USB port or PCIe slot, or it is an
  SD card (many USB disks do not set the removable bit), or its file system
  is FAT or exFAT.  Network means a share; its flush costs a round trip.
  The mount holding a path is the one with the longest mount point, and the
  later of two mounts on one point.  A directory of unknown file system is
  local.  The judgement is made from what the kernel already knows, with no
  synchronisation and no automount, so a dead server is never contacted just
  to classify it.  Results are cached per device.  Network types are the
  NFS, SMB/CIFS, NCP, AFS, SSHFS, WebDAV, AFP, 9P, Ceph and GlusterFS
  families and the FUSE mounts of those, of rclone and of FTP; on Linux the
  removable facts are read from `/sys/dev/block/MAJOR:MINOR` (a partition
  asks its whole disk): the `removable` flag, a `usb` component in the
  device path, an SD card's `device/type`, or a slot that reports itself
  removable; on the BSDs the `da`, `mmcsd` and `sdda` disks.  Cards: Q-A-0331 to Q-A-0335, Q-A-0330.
  Test: white-box `rewrite/Tests/Core/t_Destination.m`.
- **S-OPS-307** Writing to removable and network destinations is done in
  windows that are waited for (written through to the device), because a
  plain write returns once the data is in memory and the copy would look
  finished long before it is.  The progress shown never runs more than one
  window ahead of what is on the device.  The window starts small, grows by
  at most a doubling per step, and is costed higher on a share.  A file
  smaller than one window is left to the one flush at the end of the
  operation (flushing each small file made copies of many small files
  crawl), while a file bigger than a window is flushed before it counts as
  copied.  The BSDs, which have no range sync, use a whole-file flush.  A
  late write failure reported on closing a file (as network file systems do)
  is an error of that item.  The window aims at a quarter of a second of
  writing (half a second on a share), between 256 KiB and 64 MiB, and is
  re-costed after every flush; the end-of-operation flush is a file-system
  sync of the destination.  Cards: Q-A-0090 to Q-A-0092, Q-A-0088,
  Q-A-0330.  Test: white-box `rewrite/Tests/Core/t_Destination.m`.
- **S-OPS-308** Move.  Within a volume a move is a rename of each item.
  Across volumes it copies, and removes each source only after its copy is
  complete and its metadata arrived; for a removable device only after the
  final flush (S-OPS-309).  An item renamed in place never falls back to a
  copy.  Cards: Q-A-0113, Q-A-0118.  Test: unit `rewrite/Tests/Core/t_OpsBasics.m`.
- **S-OPS-309** Deferred removal of sources.  After a move to a removable
  device nothing is deleted until all copied data is on the device.  Each
  source is then deleted only if it is still the file that was copied (the
  size and modification date taken when its copy started); a source written
  to since stays and is reported, and so does a source that was never copied
  (it appeared later or failed).  Deletion goes through the folders that hold
  the items, opened one inside the other without following links, so a
  folder owner cannot swap a link in and have deletion reach elsewhere; a
  name that cannot be decoded is left alone and so is its folder.  Files go
  first, then the folders that became empty; a failed delete stops the rest,
  which stays.  On Windows no snapshot is taken and sources are kept.  The
  `._` sidecar and the comment record of a source go with it.  Cards:
  Q-A-0114, Q-A-0115, Q-A-0116.  The snapshot keeps the modification time
  to the nanosecond; a removal that was stopped deletes nothing; a folder
  that is not empty stays without a report (it held something that was not
  moved).  A changed source is reported as an item error saying it changed
  after it was copied.  Test: white-box `rewrite/Tests/Core/t_Destination.m`.
- **S-OPS-310** Flush before asking: when data waits to be written to a
  removable device and a question is about to be shown, the data is written
  first, since the user may pull the device while the question is up.
  Cards: Q-A-0113.  Test: white-box `rewrite/Tests/Core/t_Destination.m`
  (a held conflict leaves nothing waiting).
- **S-OPS-311** Duplicate puts a copy next to each original under the name
  of S-OPS-103, without asking.  Link makes a symbolic link in the
  destination named like the source, whose target is the source's absolute
  path; a link is one item, never merged.  Make alias writes a Finder alias
  file next to or in the destination with a free name of its own, so
  nothing is ever in its way; it writes one small record per item and has no
  byte progress.  Cards: Q-A-0138.  Test: Items/t_Alias.m (alias records).
- **S-OPS-312** Delete (and the delete half of Empty Trash) removes each
  item and its `._` sidecar; it never moves anything to the Trash.  A folder
  is removed with its contents; the first error is asked (S-OPS-109).  Cards:
  none.  Test: unit `rewrite/Tests/Core/t_Trash.m`.
- **S-OPS-313** Rename is an atomic rename of the item plus its sidecar,
  made through the same engine, never a copy and delete.  New folder and new
  file create the named item in the destination, take no confirmation and
  show no progress.  Cards: Q-A-0118.  Test: Items/t_FileOps.m (rename
  keeps permissions).
- **S-OPS-314** After every change the affected views, windows and the Dock
  learn of it through the change notices of S-OPS-601; the engine does not
  poke views itself.  Cards: none.  Test: unit `rewrite/Tests/Core/t_OpsBasics.m`.
- **S-OPS-315** Hard links stay links: a file with several names among the
  items of one copy (or duplicate, or move across volumes) is copied once,
  and its other names become hard links to that copy.  A file whose other
  names stay behind is copied as a file of its own.  Where no link can be
  made (a link limit, a mount point inside the destination) the name is
  copied instead.  A symbolic link is copied as a link with the same text,
  never followed, whether or not it points anywhere, and keeps its own
  owner (where allowed) and dates (and its permissions where the system
  gives links any).  A FIFO is made anew with its permissions, owner and
  dates.  A character or block device is made anew with its device numbers,
  permissions, owner and dates when the copier is the superuser; for anyone
  else a device, like a socket, is an item error.  Behavior reference:
  cpdup.  Cards: none.  Test: unit `rewrite/Tests/Core/t_CopyLinks.m`.
- **S-OPS-316** A copy (and so a duplicate and a move across volumes)
  keeps every permission bit, set-user-ID, set-group-ID and sticky
  included, the owner and group where the copier may set them (any owner
  as the superuser, otherwise a group the user belongs to), and the access
  and modification dates to the nanosecond.  A folder is made private,
  filled, and only then given its permissions, owner and dates, so a
  read-only folder can be filled and its date is not moved by its own
  contents.  Behavior reference: the mirror copy of a system installation
  (cpdup).  Cards: none.  Test: unit `rewrite/Tests/Core/t_CopyFidelity.m`;
  contract `Items/t_CopyFidelity.m` (S-OPS-315 to S-OPS-319 as the user
  copies a folder: the old application loses hard links, FIFOs,
  nanoseconds, holes and flags).
- **S-OPS-317** A sparse file stays sparse: where the system can tell holes
  from data (Linux and FreeBSD; OpenBSD cannot), only the data is copied
  and the holes are made by seeking and by the file's size, so a 32 MiB
  file holding one block takes one block in the copy too.  A skipped hole
  counts as copied bytes for the progress.  Cards: none.  Test: unit
  `rewrite/Tests/Core/t_CopyFidelity.m`.
- **S-OPS-318** Access control lists travel with a copy, a folder's
  default list included: on Linux the POSIX lists, on FreeBSD the NFSv4 or
  POSIX lists of the volume (a list that only repeats the permission bits
  is left out, and a list the destination cannot keep is not converted).
  As the superuser a copy on Linux also keeps file capabilities (as ping
  carries them) and trusted attributes; other users cannot set them.  The
  lists are set after owner and permissions, which would change or drop
  them.  A destination without lists does without, as it does without
  permission bits it cannot hold.  OpenBSD has none.  This goes beyond
  cpdup, which keeps neither.  Cards: none.  Test: unit
  `rewrite/Tests/Core/t_CopyAccess.m`.
- **S-OPS-319** File flags travel with a copy and are set last, after
  data, owner, permissions, dates, attributes and lists, since an
  immutable or append-only item takes no further change; a folder is
  locked only after it was filled.  On FreeBSD and OpenBSD these are the
  chflags flags: the user flags (nodump, uchg, uappnd, ...) for everyone,
  the system flags (schg, sappnd, ...) only for the superuser, never the
  archive flag the file system sets by itself; links, FIFOs and devices
  get theirs too.  On Linux they are the inode flags of files and folders:
  nodump, noatime and the sync flags for every owner, immutable and
  append-only for the superuser.  Systems without flags skip them.  An
  item that its flags keep from being renamed or removed is unlocked where
  the user may when it is replaced (S-OPS-106), and so is anything inside a
  replaced folder; an item that comes back because its replacement failed
  is locked again.  A hard link to an immutable copy (S-OPS-315) is made
  the same way.  Behavior reference: cpdup.  Cards: none.  Test: unit
  `rewrite/Tests/Core/t_CopyFlags.m`.
- **S-OPS-320** A comment also travels as its record in the store
  (`.DS_Store`, code `cmmt`) of the folder the item lands in: other systems
  show a comment only when that store holds its record, so the attribute of
  S-OPS-302 alone is not enough.  Copies, duplicates, moves (within and
  across volumes), renames, Move to Trash and Put Back write it, also for
  every commented item inside a copied folder (one store write per folder,
  after its items, so the folder's own copied store is not in the way); a
  moved or renamed item leaves no record under its old name.  A store that
  cannot be read is left alone (S-INSP-204).  Behavior reference: the old
  application.  Cards: none.  Test: unit
  `rewrite/Tests/Core/t_OpsCommentRecord.m`, contract
  `Items/t_CommentRecord.m`.
- **S-OPS-321** A copy looks for what travels beside an item (its `._`
  sidecar, its classic helper files in `.rsrc` and `.finf`, its comment)
  only where there is any.  The folder it reads from and the folder it
  writes to are each listed once for sidecars and helper folders; an item
  of a folder that has none, and that has no extended attribute, is copied
  without a further question.  Nothing that S-OPS-302, S-OPS-320 and the
  classic rules carry is dropped: a folder that holds a sidecar or a helper
  for an item still has it copied, and a helper left in the destination
  under the name of a new item is still removed.  What the copy learned of
  an item when it looked for a conflict is not asked again, nor is what the
  copy of a file learned through its open files (whether the source has
  extended attributes, and which file the copy is), and the names
  of the items an operation makes busy are kept by folder, without a path
  per item.  Ten thousand small files are copied in about twice the time
  of the system's `cp -a` on one thread (they took four times).  Cards:
  none (performance finding PERF-25).  Test: unit
  `rewrite/Tests/Core/t_OpsCopyCompanions.m`.

## 1.5 Trash (4xx)

- **S-OPS-401** The Trash is the folder `.Trash` in the user's home
  directory.  A window showing it is titled "Trash".  Everywhere the user
  sees the word it is "Trash", not "Recycler" (decision: the old application
  mixes the two; section 4.2).  Cards: Q-C-0040.  Test: unit `rewrite/Tests/Core/t_Trash.m`.
- **S-OPS-402** Move to Trash (File menu, Command with Backspace or the forward
  Delete key, context menu,
  Dock drop, external request) moves the items into the Trash without
  asking.  An item whose name is already in the Trash keeps both: it gets
  the copy name of S-OPS-103, without a question.  Progress is shown as for
  any move ("Moving "x" to the Trash").  Cards: none.  Test:
  Items/t_FileOps.m, Keys/t_KeyCommands.m, unit
  `rewrite/Tests/Workspace/t_ItemCollection.m`.
- **S-OPS-403** Where an item came from is kept so that it can be put back,
  also after a restart: in the Trash folder's own `.DS_Store` store, for each
  trashed item, the records `ptbN` (the original name, a string) and `ptbL`
  (the original folder from the root without the leading slash and ending in
  a slash, an empty string for the root), keyed by the name the item has in
  the Trash.  When origins are written, records of items no longer in the
  Trash are removed.  A store that does not exist is created; one that
  exists but cannot be read is left untouched, and the items are trashed all
  the same.  Cards: Q-A-0125, Q-A-0126.  Test: Items/t_FileOps.m.
- **S-OPS-404** Put Back.  For items inside the Trash the Move to Trash
  command is titled "Put Back" (File menu and context menu).  It is enabled
  only when, for every selected item, the origin is known, the original
  folder still exists and is a folder, and nothing exists at the original
  path (a broken symbolic link counts); otherwise it is disabled for the
  whole selection and nothing is moved.  It moves the items back; items from
  one Trash folder go together as one operation, and an item that was
  renamed in the Trash to avoid a clash is renamed back as it goes.
  Dragging items out of the Trash, or cutting in it and pasting, moves them
  as a move out of the Trash and is not a Put Back.  Cards: Q-A-0125,
  Q-A-0146.  Test: unit `rewrite/Tests/Core/t_Trash.m`.
- **S-OPS-405** Delete Immediately (Command-Option-Delete) deletes the
  selected items without the Trash after the question of S-OPS-009.  It also
  applies to items inside the Trash.  It cannot be undone.  Cards: Q-A-0100.
  Test: unit `rewrite/Tests/Core/t_Trash.m`; contract `Items/t_FileAlerts.m`
  (Cancel keeps, Delete removes, for one item and for several).
- **S-OPS-406** Empty Trash (Finder menu, Dock Trash menu) is enabled only
  when the Trash holds something the user can see (the store file and other
  reserved entries do not count).  It asks (S-OPS-009), then erases every
  item.  Its row shows the Trash icon and "Emptying the Trash: N of M items".
  It cannot be undone.  The Trash icons update when the contents change,
  through any operation that touches the Trash folder.  Cards: Q-A-0100.
  Test: unit `rewrite/Tests/Core/t_Trash.m`.
- **S-OPS-407** Mounted volumes are not trashed.  Move to Trash on a
  volume's icon ejects it instead (S-PLAT-607); in a mixed selection the
  volumes are ejected and the rest trashed; the root file system is refused
  with an alert and the other items are left alone.  A request from another
  process skips mount points silently rather than guess.  Cards: Q-B-0107.
  Test: Shell/t_Desktop.m (root refused).
- **S-OPS-408** Trashing an application bundle offers its user data, once,
  through the one entry that all Trash paths share.  The dialog lists data
  that belongs to the bundle and lives in the standard places of the user
  only (found from the system's search paths, the user defaults folder and
  the user Library, matched on the bundle identifier and also on its last
  dot-separated part; nothing is found by scanning, and nothing is offered
  for a path that is not a bundle).  Each entry has a checkbox; preference
  files start unchecked, everything else checked; toggling a box does not
  close the dialog.  The dialog is an NSAlert (S-OPS-009) whose accessory
  view holds the list below the text, one checkbox per item, in the text
  column so the alert keeps its width; it beeps when shown.
  What is confirmed goes to the Trash with the bundle; a missing or failing
  item is skipped without stopping the others or the bundle; a name clash
  gets the copy name.  The user is then not asked a second time.  Cards:
  Q-B-0002 to Q-B-0008.  Test: Shell/t_AppData.m,
  `rewrite/Tests/Workspace/t_Alerts.m`.
- **S-OPS-409** Trash flight.  After a confirmed Move to Trash, when the
  Dock's Trash icon is on screen, the items' icons fly from where they are
  shown to the Trash icon.  Sources are taken from the key window's
  selection, then from other windows that are on screen (windows not on screen
  are skipped, their rectangles are stale), then the Desktop; each item flies
  from one window only, and each view is asked once for the whole set.  A
  folder that is not on screen is first shown with its items selected, so the
  flight starts where the user can see it (items already on the Desktop fly
  from there).  Icons are hidden only through the view that owns them, which
  also hides the shared name label; list rows and browser cells keep showing
  their item until the change notice removes it; everything hidden is shown
  again after the flight whatever the outcome.  The flight's position comes
  from elapsed time, never a frame count, counted from the first frame drawn
  once the overlay is on the screen (a slow start skips no part of the path:
  the icon leaves from its place); a late frame moves it on by four frames'
  time at most, so a run loop held mid-flight on a busy machine skips no
  part of it either, and the last frame shows the icons on the target before
  the overlay goes.  The flight follows a curve bowed upward that ends
  exactly on the target, and never waits on a cancelled operation.  No
  flight plays when there is nothing visible to animate from.  Cards:
  Q-B-0101 to Q-B-0103, Q-B-0248.  Test: unit `rewrite/Tests/Workspace/t_TrashFlightPath.m`, `rewrite/Tests/Workspace/t_TrashFlight.m`.  The overlay window is
  in S-PLAT-312.

## 1.6 Undo and redo (5xx)

- **S-OPS-501** Undo and Redo are application-wide, as in Finder, and their
  menu titles name the operation: "Undo Move of "x"", "Undo Copy of 3
  Items", "Undo Duplicate of "x"", "Undo Move of "x" to Trash", "Undo Make
  Alias of "x"", "Undo Rename of "x"", "Undo New Folder"; with nothing to
  undo the title is plain "Undo".  Redo likewise.  A put back and a move out
  of the Trash read as "Move of ...".  Cards: Q-B-0094.  Test: unit `rewrite/Tests/Workspace/t_OperationWords.m`.
- **S-OPS-502** Undoable: move, move out of the Trash, copy, duplicate,
  rename, move to Trash, make alias and new folder.  Not undoable: delete
  immediately and Empty Trash (nothing is left to restore, as in Finder).
  Creating a link is undoable like make alias (section 4.2).  Cards:
  Q-A-0100.  Test: unit `rewrite/Tests/Core/t_Undo.m`, `rewrite/Tests/Core/t_UndoQuirks.m`.
- **S-OPS-503** The history holds twenty operations (Finder keeps one; more
  costs nothing); the oldest goes beyond that.  A new action empties the
  redo list; undoing never records itself; redoing keeps the rest of the
  redo list.  The history is not persisted across a quit.  Cards: Q-A-0105.
  Test: unit `rewrite/Tests/Core/t_Undo.m`.
- **S-OPS-504** Undo reverses by performing ordinary operations: a move goes
  back, a trashed item is put back, a rename is renamed back, and a copy,
  duplicate, alias or new folder is moved to the Trash (never deleted).  One
  operation is made per pair of folders the items travelled between, so a
  merged move yields one per source folder.  Redo performs the original
  again.  Cards: Q-A-0103.  Test: unit `rewrite/Tests/Core/t_Undo.m`.
- **S-OPS-505** Before undoing, every item the operation produced must still
  be the very item (identified by the file system, not by its name) and every
  name it goes back to must be free.  If anything changed nothing is done,
  the record stays, and an alert says what changed: the item is gone, the
  name is taken, or the item was replaced.  Redo checks the same for the
  originals.  A merged folder is not itself checked; only the items that moved
  into or out of it must exist, the destination must still be there and the
  name free.  Cards: Q-A-0101, Q-A-0104.  Test: unit `rewrite/Tests/Core/t_Undo.m`.
- **S-OPS-506** Source folders a merged move removed are made again, with
  their permissions, parents first, before the undo operations run, since
  those run on their own and cannot wait for a folder to be made.  Cards:
  Q-A-0102.  Test: unit `rewrite/Tests/Core/t_Undo.m`.
- **S-OPS-507** Undo and Redo run through the same controller as any
  operation: they get progress, locks and change notices, and are refused if
  an operation is working on the same items.  An undo does not push a record
  and a redo does not clear the redo list.  Cards: Q-B-0094.  Test: unit `rewrite/Tests/Core/t_OpsSpecPins.m`, `rewrite/Tests/Core/t_Undo.m`.

## 1.7 Requests from other processes (6xx)

- **S-OPS-601** Change notices.  An operation announces itself before it
  changes anything and after it has, as a notice named
  `GWFileSystemWillChangeNotification` and
  `GWFileSystemDidChangeNotification`, posted in the process and as a
  distributed notification.  The payload has `operation` (the operation
  kind, with the public `NSWorkspace` names for move, copy, link, destroy,
  duplicate and recycle), `source`, `destination`, `files` (the names as
  they are after the operation) and `origfiles` (the names before).  The
  "did change" notice is posted when progress has produced results, and
  always at the end, also after an error or a Stop, if any item changed.
  Views, Info windows, the Dock and the file watcher's clients rely on
  them.  Cards: none.  Test: unit `rewrite/Tests/Core/t_OpsBasics.m`, `rewrite/Tests/Core/t_OpsSpecPins.m`.
- **S-OPS-602** The public `NSWorkspace` call `performFileOperation:source:
  destination:files:tag:` with its documented operation names (move, copy,
  link, destroy, duplicate, recycle) is served by the same engine, with the
  confirmation rules above; it returns once the request is accepted, not when
  the operation is done.  Cards: none.  Test: unit `rewrite/Tests/Core/t_OpsBasics.m`.
- **S-OPS-603** Trash request from another application, over Distributed
  Objects (S-PLAT-704): a one-way message with a list of paths and a flag
  "already confirmed".  The paths must be strings and absolute; anything else
  (numbers, relative paths, missing paths, mounted volumes' roots) is skipped
  without stopping the rest or raising.  The valid paths are grouped by
  parent folder in the caller's order and each group is shown first (a
  window is opened or raised and the items selected; items on the Desktop
  stay there), then trashed exactly as the menu does, with flight and, unless
  confirmed, the confirmation.  The call never waits: the caller must not
  block on Workspace, and the work is moved to the main thread.  The
  freedesktop bus interface has no trash method and none is added to it.
  Cards: Q-B-0104, Q-B-0105.  Test: Shell/t_Services.m.

## 1.8 Archives (7xx)

- **S-OPS-701** Compress is a file operation like a copy: it returns at
  once, shows a row in the progress window ("Preparing to compress...",
  then "Compressing "x"" or "Compressing 5 of 9 items") with
  Stop, and reports a failure through the operations' alert, titled "The
  archive "x.zip" could not be created." with the reason.  The
  archive is a zip made by `bsdtar` (libarchive), which Linux, FreeBSD and
  OpenBSD all offer; the names go to it on its standard input, NUL
  terminated, so spaces, accents and leading dashes are kept.  One item
  gives "name.zip" beside it, several give "Archive.zip"; a taken name is
  numbered ("Archive 2.zip", "a.b 2.zip"), never replaced.  The archive
  appears only when it is complete: it is written in the temporary folder
  when that is on the same file system, else under a hidden name in the
  destination, and moved into place with a hard link that cannot replace an
  item.  A stopped or failed compression removes what it wrote.  The work
  runs on the operation's thread; the tool is never waited for on the main
  thread.  No undo.  Cards: Q-B-0071, Q-B-0014.  Test: Shell/t_Archive.m,
  Shell/t_ArchiveOps.m, unit `rewrite/Tests/Core/t_OpsArchive.m`.

- **S-OPS-702** Extract.  An archive (a file named .7z, .ar, .cab, .cbz,
  .cpio, .iso, .rar, .tar, .tbz, .tbz2, .tgz, .tlz, .txz, .tzst, .xar, .zip,
  or .tar with .gz, .bz2, .xz, .lzma or .zst, in either case) and a
  compressed file (.gz, .bz2, .xz, .lzma, .zst) offer "Extract" in the File
  menu, enabled for one such file, and in its context menu in place of
  Compress.  A double click on one extracts it too (a disk image, S-PLAT-609,
  is attached instead).  Extract is a file operation with a progress row
  ("Preparing to extract...", then "Extracting 3 of 10 items from
  "a.zip""), Stop, and the operations' alert, titled
  ""a.zip" could not be extracted.".  The archive is listed first,
  which gives the totals and checks every member (S-OPS-704), then
  extracted by `bsdtar`; a compressed file goes through `gzip`, `bzip2`,
  `xz` or `zstd`.  A missing tool is named in the alert; no other tool is
  tried.  Nothing is in Extract's undo.  Test: Shell/t_SystemVolumes.m,
  Shell/t_ArchiveOps.m, unit `rewrite/Tests/Core/t_OpsArchive.m` and
  `rewrite/Tests/Core/t_Archiving.m`.

- **S-OPS-703** Where Extract puts things: beside the archive.  A lone top
  folder is the result under its own name; a lone file or several items go
  into a new folder named after the archive without its extensions
  ("a.tar.gz" gives "a"); a compressed file gives the file it holds
  ("notes.txt.gz" gives "notes.txt").  A taken name is numbered ("a 2",
  "notes 2.txt"), never replaced.  The result appears only when complete,
  as for Compress (S-OPS-701).

- **S-OPS-704** An archive with a member that would land outside the folder
  it is extracted to (an absolute name or a ".." part) is refused before
  anything is written: "It holds the item "../f.txt", which would
  be placed outside the folder it is extracted to."

- **S-OPS-705** A damaged archive, or one protected by a password, fails with
  one alert that names it and gives the reason ("The archive is protected by
  a password, which is not supported."); nothing is left behind.  The tool
  has no terminal, so it never waits for a password.

- **S-OPS-706** Progress is counted per member: an item counts when the tool
  reports it done, and its size is added then; the bar ends full.  Stop ends
  the tool and its shell together and removes the partial output; a stop is
  no failure and raises no alert (S-OPS-209).

- **S-OPS-707** Mount.  "Mount" in the File menu and in the context menu of
  one archive (not of a compressed file, which holds no folder) mounts it
  read-only with `archivemount` (FUSE) on a folder named after it under
  `gershwin-images`, as a disk image is (S-PLAT-609), on a background
  thread; a window opens on it once it is mounted.  The mount is a volume:
  it is on the desktop and in the sidebar, and ejects like a disk image.
  When `archivemount` is not installed one alert names it, offers its
  package with PackageManager (S-SHELL-129) and nothing else is tried; OpenBSD has no port of it.  Test: Shell/t_ArchiveOps.m
  (skipped without FUSE), unit `rewrite/Tests/Platform/t_DiskImages.m` and
  `rewrite/Tests/Platform/t_Volumes.m`.

- **S-OPS-709** Metadata travels in archives, both ways, in the layout the
  other desktop's Compress writes.  Compress gives every item that has a
  label or other FinderInfo, a resource fork (custom icons), a comment,
  tags, a quarantine or any other user attribute an AppleDouble companion
  "__MACOSX/<folder>/._<name>" in the zip (a top item's at
  "__MACOSX/._<name>"); the quarantine is stored with the "q/" prefix the
  other side needs, an all-zero FinderInfo and an empty fork count as
  nothing, and an item without metadata gets no companion.  A "._x"
  sidecar beside its item x (a volume without attributes) is no member:
  what it holds is in x's companion.  Extract moves each "__MACOSX"
  companion beside its item, takes "._x" members beside their items too
  (tar), and turns them into the item's attributes (the quarantine plain,
  also on a read-only item, a folder and the extracted top folder), then
  removes them and "__MACOSX".  A companion that is no AppleDouble is an
  ordinary file ("._x" without x is one as well); one the attributes cannot
  hold (a value over the volume's limit, a volume without attributes, or
  more than 32 MB) stays as the item's "._x" sidecar, where it is still
  read.  Test: Shell/t_ArchiveOps.m, unit
  `rewrite/Tests/Core/t_OpsArchiveMetadata.m` (round trip of every
  attribute, the other desktop's zips of evidence E29, a zip of the old
  application) and `rewrite/Tests/Core/t_Archiving.m`.

- **S-OPS-708** A tool run on a worker thread never ends with an error
  after the thread is gone.  GNUstep hands a task's end to the thread that
  launched it, from whichever thread's run loop collects the task first,
  and raises when that thread ended between its check and the hand-over.
  So no worker launches a tool itself: the operations (Compress, Extract),
  attaching and mounting images, mounting shares, unmounting volumes,
  writing an image to a disk, the preview and print helpers and the cloud
  sign-in launch theirs through `GWLaunchTask` (GWCoreServices), from one
  thread that runs as long as the process and takes the ends in its run
  loop.  Tools whose end is observed (the launcher, the font watcher,
  Git) are launched on the thread that observes it, which outlives them.
  Test: unit `rewrite/Tests/Core/t_OpsArchiveReaping.m` and
  `rewrite/Tests/Workspace/t_ToolReaping.m`, with the hooks of
  `rewrite/Tests/TaskReaping.h` (the worker is held until another thread
  collected its tool, which hands over only after the worker ended, ten
  times each).

## 1.9 Finishing promptly (8xx)

- **S-OPS-801** An operation is reported finished promptly.  Within one
  second of the engine having finished its last item (and, for a removable
  device, its flush), all of these hold, whatever else the main thread is
  waiting for: the row is gone, the lock is released, the undo record is
  stored, the "did change" notice has been posted, and the operations query
  of the test protocol lists the operation as done.  The end must not depend
  on another request arriving, on a timer of its own, or on the
  protocol request that is waiting for the operation.  Note: in the old
  application the end of an operation can reach the main thread 20 to 35 s
  late while a test protocol request is waiting; the hand-over from the
  executor to the main thread was served only in some run-loop modes.  The
  new engine delivers its end through a run-loop source in all common modes
  (and the modes a modal panel and a waiting protocol request use), never by
  a call that waits for the main thread's next turn.  Cards: none (found by
  the contract harness; see the 20 s waits in `Items/t_FileOps.m`).  Test: unit `rewrite/Tests/Core/t_OpsBasics.m`.
- **S-OPS-802** The end of an operation is reported exactly once, even though
  error handlers can end it early and the run ends it again afterwards; the
  undo history gets the first end that has something to undo, once.  After
  Stop the row goes and the controller hears of the end once.  Cards: none.
  Test: unit `rewrite/Tests/Core/t_OpsSpecPins.m`.
- **S-OPS-803** The test protocol's operations query lists each running
  operation with an id, its kind ("copy", "move", "link", "trash",
  "delete", ...), a state (running, waiting for an answer to a question,
  done, failed) and progress from 0 to 1.  An operation waiting for a
  question is "waiting", not "running".  Cards: none.  Test:
  Smoke/t_WTPSmoke.m.
- **S-OPS-804** The engine runs each operation on a thread of its own,
  never on libdispatch.  The last reference to the connection that carries
  its reports is dropped on the thread that created it, never on the
  executor.  Cards: Q-A-0060, Q-A-0061.  Test: unit `rewrite/Tests/Core/t_OpsThreads.m` (the worker thread and no libdispatch).

## 1.10 The FSFileOperation shape (9xx)

The engine is exposed to the rest of the application, and to tests, as a
reimplementation of the documented 10.5 `FSFileOperation` interface in
`GWCoreServices` (PLAN 7.2).  Only documented names and semantics are used;
the source of each is cited in the header comment as the documentation page.

- **S-OPS-901** A file operation is an opaque reference
  (`FSFileOperationRef`) created with `FSFileOperationCreate`, started with
  one of the asynchronous calls, scheduled on a run loop with
  `FSFileOperationScheduleWithRunLoop` and unscheduled with
  `FSFileOperationUnscheduleFromRunLoop`.  Status callbacks are delivered
  on the scheduled run loop, never on the engine's thread.  Built in GWCore
  (`rewrite/Core/FSFileOperation.h`; GWCore already links GWCoreServices, so
  the engine cannot sit below it).  A start needs a scheduled loop and an
  operation not yet started.  Cards: none.  Test: unit
  `rewrite/Tests/CoreServices/t_FileOperation.m`.
- **S-OPS-902** The start calls are the path-based forms
  `FSPathCopyObjectAsync`, `FSPathMoveObjectAsync` and
  `FSPathMoveObjectToTrashAsync`: source path, destination directory path
  (copy and move), an optional new name, option flags, a status callback, an
  interval and a client context.  The reference-based forms with `FSRef` are
  not offered (GNUstep has no `FSRef`; section 4.2).  Moving to the
  Trash uses the Trash of S-OPS-401 and records origins (S-OPS-403).  Cards:
  none.  Test: unit `rewrite/Tests/CoreServices/t_FileOperation.m` (copy,
  new name, missing source, move, and the Trash call with its origin).
- **S-OPS-903** `FSFileOperationCancel` stops the operation as the Stop
  button does (S-OPS-209); the callback then gets a final report with the
  complete stage and a user-cancelled error.  Cards: none.  Test: unit `rewrite/Tests/Core/t_OpsSpecPins.m` (the engine's Stop) and `rewrite/Tests/CoreServices/t_FileOperation.m` (`FSFileOperationCancel`).
- **S-OPS-904** The status callback receives the operation, the path of the
  item now being worked on, the stage (`kFSOperationStageUndefined`,
  `kFSOperationStagePreflighting` while the totals are counted,
  `kFSOperationStageRunning`, `kFSOperationStageComplete`), an error code
  (zero when none) and a status dictionary, at most once per interval, and
  once at the end.  The stages are the same as the "Preparing to ..." and
  progress phases of S-OPS-205.  Cards: none.  Test: unit `rewrite/Tests/Core/t_OpsStatusReport.m` (the engine's reports) and `rewrite/Tests/CoreServices/t_FileOperation.m` (the callback).
- **S-OPS-905** The status dictionary uses the documented keys:
  `kFSOperationTotalBytesKey`, `kFSOperationBytesCompleteKey`,
  `kFSOperationBytesRemainingKey`, `kFSOperationTotalObjectsKey`,
  `kFSOperationObjectsCompleteKey`, `kFSOperationObjectsRemainingKey`,
  `kFSOperationTotalUserVisibleObjectsKey` and its complete and remaining
  companions, and `kFSOperationThroughputKey` (bytes per second, smoothed as
  in S-OPS-207).  The progress row (S-OPS-204 to S-OPS-208) is a pure reader
  of this dictionary and of the item path; it knows nothing of the engine.
  `FSFileOperationCopyStatus` returns the same information at any time and
  is what the test protocol's operations query reads (the query is not yet
  wired to it).  Cards: none.  Test: unit
  `rewrite/Tests/CoreServices/t_FileOperation.m` (the counters in the final
  report).
- **S-OPS-906** Option flags follow the documented ones: default options,
  overwrite (the engine treats it as Replace with Apply to All for files
  only, never for folders), skip source permission errors (Skip All for
  permission errors), do not move across volumes (a cross-volume move fails
  with the documented error instead of copying), and skip preflight (no
  totals; the bar is indeterminate).  Without overwrite an existing target is
  a documented "exists" error (`dupFNErr`; the C calls map the engine's headless stop at a clash to it), which the Workspace layer turns into the
  conflict question of S-OPS-101.  Cards: none.  Test: unit `rewrite/Tests/Core/t_OpsConflicts.m`, `rewrite/Tests/Core/t_OpsBasics.m`, `rewrite/Tests/Core/t_OpsSpecPins.m`.
- **S-OPS-907** The engine itself asks nothing.  Conflicts, errors and the
  administrator question are put to an observer owned by the Workspace layer
  (private, `GW`-prefixed, not part of the documented shape); with no
  observer the headless policy is Skip for errors and Stop for conflicts, so
  tests and the bus can drive the engine without panels.  The observer's
  answers are the ones of S-OPS-101 and S-OPS-109.  Cards: Q-A-0062.  Test: unit `rewrite/Tests/Core/t_OpsConflicts.m`.
- **S-OPS-908** File > Print shows the toolkit's standard Print panel
  (printer, copies, pages, layout, PDF, Preview, Cancel, Print) for each
  selected file, as a sheet of the window it was chosen in, and the
  toolkit's print operation and printing system deliver the job; nothing
  else runs a print tool.  Text prints in the fixed-pitch font across as
  many pages as it takes (UTF-8, else Latin-1), rich text with its styles,
  a picture as large as it is or made smaller to fit one page.  The files
  are read off the main thread.  Cancel ends the job, later files
  included.  A file that does not print (zero bytes in its first 4096) or
  cannot be read is told with an alert naming the document.  A job the
  printing system cannot take is told by the toolkit's printing system
  with its own alert, and the application adds none, so it is told once,
  as in the old application; where no printer is set up the toolkit prints
  to its stand-in printer.  Cards: none.  Test: unit
  `rewrite/Tests/Workspace/t_Printing.m`, contract `Shell/t_PrintPanel.m`.

## 1.11 Operations design notes

These are for the implementer; they are not extra rules.

1. One request object describes any operation; the engine produces one list
   of completed items (from path, to path) that feeds the undo record, the
   Trash origins and the change notice.  The old code built these three
   from three places.
2. Treat "ask the user" as an interface with three methods (conflict, item
   error, administrator) and one headless implementation.  Everything
   in section 1.2 is then testable without panels.
3. The classifier, the copier and the deferred source removal are
   independent units with plain inputs; their rules (S-OPS-305 to S-OPS-309)
   are the unit-test list.
4. The administrator run re-executes the application's own binary under the
   system's askpass-aware elevation tool.  Keep it a small, separate target
   with a narrow protocol (S-OPS-014); it never needs the user interface.
5. Hand-over to the main thread is the one place the old code lost time
   (S-OPS-801).  Use a single completion mechanism for end, progress and
   questions, served in common modes, rather than a mix of performs, a
   Distributed Objects connection and notifications.
6. Quirk cards on pure OS differences (kernel copy calls, flush calls,
   mount tables) stay as isolated policy functions in the Platform layer with
   their card id.

---

# Part 2. Inspector and Get Info

Purpose.  Show everything the user may want to know about an item, and let
them change what Finder lets them change in its Get Info window: name,
permissions, label, comment, lock, icon.  The windows are plain utility
windows; they never block the application and keep working on the item while
the user browses on.

## 2.1 Windows (0xx)

- **S-INSP-001** File > Get Info (Command-I) and the context menu's Get
  Info open one Info window per selected item, up to ten.  With more than ten
  items one summary window with totals opens instead (S-INSP-401).  An item
  that already has an Info window gets that window brought forward and
  made key, not a second one.  Cards: none.  Test: unit `rewrite/Tests/Workspace/t_InfoWindowOpen.m`.
- **S-INSP-002** The window is titled "name Info" (the name as the item is
  shown, so a disk shows its label).  It is titled, closable and
  miniaturizable, not resizable, and is not a dialog: 300 wide, side margins of
  12, a header with a 32 icon beside the name in bold, the size at the right
  margin on the name's line and the modification date ("Modified: date", long
  format) below, disclosure sections with no separator lines, rows 19 high
  with captions right-aligned in a column that ends at 94 and values from 104.
  The first window's top left is 150 right of the middle of the screen and 24
  below the menu bar.  It grows and shrinks with its open
  sections and keeps its top edge fixed, so the window never slides under the
  menu bar and the header and triangles stay in reach.  Cards: Q-B-0021.  Test: unit `rewrite/Tests/Workspace/t_InfoWindowOpen.m` (title, style, width; header and growth are not).
- **S-INSP-003** Windows opened together cascade: each steps down and to the
  right (22 each way) from the last one, also after that one was closed; a window taller than the screen still steps on
  while its upper half shows; the steps start over at the top when one would
  not fit.  Cards: none.  Test: unit
  `rewrite/Tests/Workspace/t_WindowPlace.m` (the stepping; the one-window-per-item
  part is not covered).
- **S-INSP-004** A window comes up with nothing chosen in it: the icon is
  not highlighted and no field is being edited until the user clicks one;
  Tab still moves into the controls.  Cards: none.  Test: unit `rewrite/Tests/Workspace/t_InfoWindowOpen.m`.
- **S-INSP-005** Sections, in order: Comments, General, Name & Extension,
  Preview, Ownership & Permissions and, where the system has the facts,
  Unix.  There is no "Open with" section; the application choice lives in
  S-PREF-401's own place.  Each has a disclosure triangle (drawn by the application: the theme
  has none, pointing right when closed and down when open).  Which sections
  are open is remembered for all windows in `InfoWindowOpenSections`, stored
  with the English section titles whatever the language shown; the first
  time only General is open.  Cards: Q-A-0085.  Test: unit `rewrite/Tests/Workspace/t_InfoWindowSections.m`.
- **S-INSP-006** Escape leaves an Info window open (it is no dialog;
  Shell/t_PanelPlace.m).  Closing a window first writes a pending comment edit and
  cancels a running size calculation.  An item that vanishes or can no
  longer be read closes its window.  Cards: Q-A-0080.  Test: unit `rewrite/Tests/Core/t_ItemInfo.m` (the cancelled count only).

## 2.2 What each section shows (1xx)

- **S-INSP-101** The header shows the item's icon, its name, its size on
  disk and its modification date.  The size is a short count of units:
  kilobytes rounded to whole, megabytes and more with one decimal that
  vanishes when zero ("4 KB", "1.5 MB", "Zero bytes"), without decimals from
  100 on ("269 GB").  A disk shows what is used.  A folder shows "--" until
  its size is known.  An image's header icon is a thumbnail of the image.  Cards: none.  Test: unit `rewrite/Tests/Core/t_InspectorModel.m`.
- **S-INSP-102** General rows, in order: Kind (the item's kind; "Alias"
  for a Finder alias or a symbolic link, whatever it leads to; other kinds by
  name, as "Plain Text Document", "PNG Image", "Executable" for a file with
  an execute bit and "Document" for what is not known), Size, Where
  (the parent folder's path), Created (only where the date is known),
  Modified, Version (only for applications: the short version, else the
  release), Original (only for aliases and links: where they lead, as
  written for a link; empty when an alias's original is gone), then the
  Label pop-up, the Stationery Pad check box (everything but folders) and the Locked
  check box (only where locking is supported; dimmed for a link).  Cards: Q-A-0068, Q-A-0075,
  Q-A-0065.  Test: unit `rewrite/Tests/Core/t_InspectorModel.m`, `rewrite/Tests/Core/t_ItemInfo.m`.
- **S-INSP-103** For a disk (a volume root) General shows Kind, Format,
  Capacity, Available, Used, Where, dates and the label; the size row is
  replaced by these.  The Format is the name people know ("MS-DOS (FAT)" for
  vfat), not the system's type name; a disk whose format is unknown has no
  Format row at all.  File-system type names that differ by system are
  mapped to one set (vfat and msdosfs, iso9660 and cd9660).  Cards:
  Q-A-0071.  Test: unit `rewrite/Tests/Core/t_ItemInfo.m`.
- **S-INSP-104** Size.  A file shows its size in the readable unit, then
  "on disk" and the exact byte count: "1.2 MB on disk (1234567 bytes)", with no thousands separator.
  A folder shows "Calculating..." first and then "size for N items", where
  the total counts regular files only (links are not followed, so a link
  into another volume does not count that volume) and the items are
  everything below as a window lists it: names that are never shown
  (S-CORE-006: the store, `._` sidecars, `Icon\r`, `__MACOSX`) and what is
  below them are no items, while their bytes still count, as they are on
  the disk all the same; a dot file is an item.  The Summary Info counts
  the same way.  The walk runs in the background; the window is released
  on the main thread, never on the worker.  Closing the window stops it.
  Cards: Q-A-0080, Q-A-0081.  Test: unit `rewrite/Tests/Core/t_ItemInfo.m`,
  contract `Items/t_InfoCount.m`.
- **S-INSP-105** Name & Extension holds the Name field and the Hide extension
  check box.  The field shows the name exactly as it is on disk, extension
  included and untranslated; for a disk it shows the label.  The check box is
  only for files that have an extension (a folder's extension, as of a
  package, is part of what it is), and is enabled only when the extension is
  there and the item can be written.  Cards: Q-A-0083.  Test: unit `rewrite/Tests/Core/t_InspectorModel.m`, `rewrite/Tests/Core/t_InfoQuirks.m`.
- **S-INSP-106** The Comments box is a plain field until its text outgrows
  it; no empty scroller stands beside a short comment, and one appears when
  the text needs it.  It is editable only when the item's Finder information
  can be written.  Cards: none.  Test: unit `rewrite/Tests/Core/t_InspectorModel.m`.
- **S-INSP-107** Preview shows the item's contents through the same
  provider as the column view's preview column (S-VIEW 3.3), or the item's
  icon at 128 for what the provider cannot show.  The icon is drawn from the
  picture of the icon that fits 128 points best (the 128 pixel one of a
  folder icon whose points are 48, the 256 pixel one on a display of two
  pixels a point), pixel for pixel and on whole points, never a smaller
  picture stretched; an icon that only has a small picture keeps its own
  size and a large one is shrunk from its own pixels.  A text file shows a small
  white page with its first lines, and a link what it leads to.  The picture is rebuilt only
  when the item or its modification date changed, not on every refresh.
  Cards: Q-A-0084.  Test: unit `rewrite/Tests/Core/t_InfoQuirks.m`,
  `rewrite/Tests/Workspace/t_NativeImage.m` (the picture chosen and its pixels).
- **S-INSP-108** Ownership & Permissions shows "You can:" (Read & Write,
  Read only, Write only (Drop Box), No Access, for the current user), the
  owner and group names, and one pop-up each for Owner, Group and Others
  with the same four values.  The values are derived from the permission bits
  of the class.  Cards: Q-A-0072.  Test: unit `rewrite/Tests/Core/t_ItemInfo.m`, `rewrite/Tests/Core/t_InspectorModel.m`.
- **S-INSP-109** Where the system has Unix facts (not on Windows, S-PLAT-801),
  the same section also has the octal mode field (three digits, four with a special bit), the Execute
  check boxes for Owner, Group and Others (also for a folder) and the Special
  check boxes setuid, setgid and sticky.  The mode field stays a box, dimmed,
  when the mode may not be changed.  All follow
  the mode on disk.  Cards: Q-A-0070.  Test: unit `rewrite/Tests/Core/t_InfoWindowRules.m`.
- **S-INSP-110** The Unix section is a list of rows taken from `lstat`:
  inode, device, link count, size in bytes, size on disk ("N bytes in M
  blocks"), block size, the device as "major, minor", access,
  modification, change and birth times (short time style, no seconds), and
  "Link target:" for a symbolic link; sizes read "N bytes".  A row whose value the system does not know is
  not shown; nothing is guessed.  The birth time is shown only where the system
  records one (FreeBSD, and Linux where the file system keeps it); not on
  OpenBSD.  A link's target that fills the whole buffer is refused rather than
  shown truncated.  The facts of a symbolic link are those of the link, never
  of its target.  Cards: Q-A-0068, Q-A-0073, Q-A-0074, Q-A-0075.  Test: unit `rewrite/Tests/Core/t_InfoWindowRules.m` and `rewrite/Tests/Core/t_ItemInfo.m`.
- **S-INSP-111** There is no ACL section.  The old application has code for
  it compiled out; it is dropped, not rebuilt, until a rework is planned
  (decision).  Cards: Q-A-0069, Q-A-0076, Q-A-0077, Q-A-0079.  Test: none
  (dropped).

## 2.3 Editing (2xx)

- **S-INSP-201** Every control writes at once; there is no Apply or OK.  After
  each write the window reads the item again, so it shows what is really on
  disk (a mode the file system rounded, a refused change).  A change that
  fails shows one alert titled with the window's title and the reason, or
  "The change could not be made." when none is known; the controls then show
  the true state.  Cards: none.  Test: unit `rewrite/Tests/Core/t_ItemInfo.m`, `rewrite/Tests/Workspace/t_InfoWindowFollow.m`.
- **S-INSP-202** Name.  Pressing Return in the Name field renames the item
  through the same rename controller as renaming in a window, so it gets the
  same checks and questions (name taken, extension change, name too long) and
  the same operation (S-OPS-313) and so the same undo.  The window follows
  the item once the rename went through, and the field then shows the real
  name even if the rename was refused.  For a disk the field is enabled only
  where its label can be written (S-PLAT-611); Return then renames the disk
  through the helper and the field, the title and the header show its label
  (the desktop's name of it), not the mount folder's name.  Cards: Q-A-0083.
  Test: unit `rewrite/Tests/Workspace/t_InfoWindowOpen.m` (refusals through the rename checks; the rename itself and the disk label are not).
- **S-INSP-203** Label.  Choosing a label writes it through the one
  labelling writer used everywhere, so every open window showing the item
  refreshes at once; a failure shows the alert of S-INSP-201.  The pop-up
  lists the seven colours and "none" with their colour swatches and is
  disabled when the item's Finder information cannot be written.  Cards:
  Q-A-0082.  Test: unit `rewrite/Tests/Core/t_FinderInfo.m`.
- **S-INSP-204** Comment.  The comment is committed when editing ends (focus
  leaves the box, the window closes) and only if the text changed.  It is
  written twice: as the item's extended attribute and as its comment record
  in the parent folder's store; Finder shows a comment only when the store
  has the record, other tools read the attribute.  Cards: Q-A-0066.  Test:
  Items/t_NeedsWTP.m (skipped: needs a comment command).
- **S-INSP-205** Locked is the user-immutable flag, not Finder's name-lock
  bit.  On the BSDs it is set directly; on Linux setting it needs privilege,
  so the application re-runs its own binary through the system's
  askpass-aware elevation (the same password window as an administrator
  operation, started the same way: the command names the folders of the
  application's libraries, and its end follows S-OPS-013: a refused
  password is not told again, a helper that could not start is told with
  what it wrote, one that ran and failed with "The change could not be
  made."); Windows has neither and does not offer Locked at all.  The
  privileged helper acts only on an absolute path that is a regular file or a
  folder owned by the invoking user, never on a symbolic link, and opens the
  item once and changes the open descriptor, so a path swapped after the check
  cannot redirect it.  Cards: Q-A-0063, Q-A-0064.  Test: unit `rewrite/Tests/Core/t_ItemInfo.m`, `rewrite/Tests/Workspace/t_InfoWindowOpen.m`; contract `Items/t_Administrator.m` (needs an account that may elevate).
- **S-INSP-206** Writing metadata of a locked item (comment, label, icon,
  hide extension) first unlocks it for the write and locks it again after,
  because locked items refuse attribute writes.  The same rule serves the
  operations that carry attributes to a locked destination.  Cards:
  Q-A-0067.  Test: unit `rewrite/Tests/Core/t_ItemInfo.m`.
- **S-INSP-207** Stationery Pad and type and creator codes exist for files
  only.  A folder has no type, creator or stationery; its custom icon is kept
  in a file named "Icon" followed by a carriage return inside it, and its
  Finder window rectangle is kept where a file keeps type and creator.  A
  code field is valid when empty or exactly four printable characters.
  Cards: Q-A-0065.  Test: unit `rewrite/Tests/Core/t_InfoWindowRules.m` and `rewrite/Tests/Core/t_CustomIcon.m`.
- **S-INSP-208** Hide extension writes the item's hidden-extension flag; the
  displayed name in every window follows (Core spec).  Cards: none.  Test: unit `rewrite/Tests/Core/t_InfoWindowRules.m`.
- **S-INSP-209** The icon at the top is a well.  One click selects it; then
  Copy puts the item's custom icon on the pasteboard as an icon family (and a
  picture for other applications), Paste or a drop of an icon family, a
  picture or a single file (whose icon is taken) gives the item that icon,
  and Delete restores the item's own icon (Cut does the same after copying it
  to the pasteboard).  An unusable paste beeps.  The custom icon is kept as
  Finder keeps it: the has-custom-icon Finder flag (0x0400) and an icon
  family resource of type `icns` with id -16455 in the resource fork (stored
  as for aliases, S-ALIAS-002); a folder's resource fork belongs to its
  invisible file "Icon" plus carriage return (S-INSP-207).  The icon family
  written holds PNG images in its 128 (`ic07`) and 256 (`ic08`) elements;
  reading takes the largest element whose bytes are a PNG image, and a
  family with none shows the plain icon.  The pasteboard type of an icon
  family is `com.apple.icns`, with TIFF beside it.  An alias file keeps its
  record and refuses a custom icon.
  It is enabled only for an item that is not a disk, whose Finder
  information can be written and which the user can write.  After a change
  every window showing the item draws it anew.  Cards: none.  Test: unit `rewrite/Tests/Core/t_CustomIcon.m`.
- **S-INSP-210** Permission edits.  Changing a pop-up, an Execute or Special
  box or the octal field changes the mode at once.  The octal field takes
  three or four octal digits; anything else shows "The mode must be three or
  four octal digits, such as 755 or 4755."  A write-only folder (a drop box)
  keeps its ability to receive files after any edit through the pop-ups.
  All of these controls are disabled when the user may not change the
  permissions (not the owner and not root), and always for a symbolic link,
  because the change would follow the link and alter its target.  Cards:
  Q-A-0072, Q-A-0078.  Test: unit `rewrite/Tests/Core/t_ItemInfo.m`.

## 2.4 Live updates (3xx)

- **S-INSP-301** A visible Info window re-reads its item whenever it becomes
  key, whenever the file-system change notice of S-OPS-601 arrives, and when
  a disk is renamed.  A field the user is editing (name, comment, mode) is
  not overwritten while it is being edited.  Cards: none.  Test: unit `rewrite/Tests/Workspace/t_InfoWindowFollow.m` (the change notice only).
- **S-INSP-302** When the shown item is renamed (by anyone, also from a
  viewer), the window moves to the new path and keeps its place and open
  sections; its title and name field show the new name.  When the item is
  deleted or moved away the window closes.  Cards: none.  Test: unit `rewrite/Tests/Workspace/t_InfoWindowFollow.m`.
- **S-INSP-303** When items are shown in several windows (a viewer, the
  desktop, Info windows) a label, comment or icon change made in one shows in
  all, through the change notice and the custom-icon-changed notice, not by
  the windows asking each other.  Cards: Q-A-0082.  Test: unit `rewrite/Tests/Workspace/t_InfoWindowFollow.m` (the change notice only).
- **S-INSP-304** Another process can open Info windows: the bus method
  `ShowItemProperties` (S-PLAT-701) and the one-way Distributed Objects
  message to show an external selection (S-PLAT-704) both open the same
  windows as the menu, on the main thread.  Cards: Q-B-0026.  Test: unit `rewrite/Tests/Platform/t_Services.m`.

## 2.5 Summary window (4xx)

- **S-INSP-401** The summary window ("Summary Info") is one window, reused,
  titled "Summary Info", 360 wide, centred, with nothing focused.  It shows
  the multiple-selection icon and "N items", then Items (the number of items
  selected, not what folders hold), Size (the total in the
  readable unit with the size on disk and exact bytes), Kinds (one line per
  kind, "Folder: 1", sorted; links count as "symbolic link"), the Label pop-up and, where locking is
  supported, Locked ("Yes", "No", "Mixed").  The counting runs in the
  background: Size and the Label pop-up show "Calculating..." and the pop-up
  is disabled until the walk is done.  Cards: Q-A-0080.  Test: unit `rewrite/Tests/Workspace/t_InfoSummary.m` (the icon, kinds, Locked row).
- **S-INSP-402** Choosing a label applies it to every item through the one
  labelling writer; items that fail are counted and one alert says "The
  label could not be set on N items."  The pop-up shows the label the items
  have in common, or the mixed state.  Cards: Q-A-0082.  Test: unit `rewrite/Tests/Workspace/t_InfoSummary.m`.

## 2.6 Live Inspector (5xx)

- **S-INSP-501** The live Inspector is a setting, "Inspector follows the
  selection" in the Icons pane (`LiveInspector`, default off).  Off, as the
  old application has it (it has no live Inspector), File has no Show
  Inspector and Option-Command-I does nothing.  On, File > Show Inspector
  (Option-Command-I) follows Get Summary Info and opens the live Inspector,
  or closes it when it is open.  The setting applies at once: turning it off
  takes the command away and closes an open live Inspector.  Cards: none.
  Test: unit `rewrite/Tests/Workspace/t_InfoWindowOpen.m`,
  `rewrite/Tests/Core/t_SearchSpecPins.m`; contract
  `Shell/t_LiveInspector.m`.
- **S-INSP-502** The live Inspector is one window that shows what the
  commands act on: the selection of the front folder window or the desktop,
  or that window's folder when nothing is selected (as Get Info does).  One
  item is shown as its Info window (the same sections, editing and live
  updates as S-INSP-1xx to 3xx), several as the summary of S-INSP-401; when
  the selection changes between one and several the other presentation
  takes the place of the shown one, top left corner kept.  It is not one of
  the Get Info windows (Get Info still opens its own).  It comes up 150
  right of the middle of the screen and 24 below the menu bar, in front,
  but the keys stay with the window whose selection it shows.  A comment
  being typed is written to its item before another item is shown.  Closed
  by the user it stays closed until Show Inspector; an item that goes away
  only makes it show the selection again.  Cards: none.  Test: unit
  `rewrite/Tests/Workspace/t_InfoWindowOpen.m`; contract
  `Shell/t_LiveInspector.m`.

## 2.7 Inspector design notes

1. The old application has only Info windows; there is no live inspector that
   follows the selection.  The live Inspector (S-INSP-501) is a second
   presentation of the same Info window and summary code, offered behind a
   setting, not a second implementation.
2. One model per item reads everything once (attributes, Finder information,
   Unix facts) and offers typed values to the window; the window never calls
   the file system.  This is why S-INSP-102 to S-INSP-110 can each be tested
   as "model value" and "row shown".
3. Facts that depend on the system (birth time, file-system names, locking)
   live in the Platform metadata functions with their cards; the window asks
   "is this supported" and hides rows, never branches on the system.
4. Writing goes through the Metadata layer (labels, comments, locks, icons) so
   that a viewer, the desktop and an Info window see the same data and the
   same single labelling writer (S-INSP-203).
5. All sizes shown follow one formatter shared with the list view and the
   progress rows (S-OPS-207), so the same item never shows two different
   sizes.

---

# Part 3. Platform

Purpose.  Everything that talks to the window system, the kernel's mount
table and the other processes of the desktop lives in one layer, so that the
rest of the application is the same on Linux, FreeBSD, OpenBSD and Windows.
Each rule below that exists because of another component (the toolkit's X11
back end, the window manager, the menu server) is an isolated workaround
with its card id and a bug report draft in `Documentation/rewrite/upstream*.md`
(PLAN section 5).  The observable result is the rule; the workaround may go
when the component is fixed.

Section numbering: 0xx connection and error handling, 1xx window types and
properties, 2xx monitors, struts, frame extents, 3xx activation, full screen,
hiding, animations, 4xx pointer, 5xx client list and application windows,
6xx volumes, 7xx services, 8xx Windows.

## 3.1 X11 connection (0xx)

- **S-PLAT-001** Exactly one module includes the X11 headers and calls Xlib;
  every other part of the application asks it for results (windows of a
  process, activation, work area, struts, animation, pointer).  On backends
  without X11 the same interface answers "none", NO or empty (S-PLAT-801).
  Cards: Q-A-0149.  Test: unit `rewrite/Tests/Platform/t_X11Boundary.m`.
- **S-PLAT-002** Connections.  The module uses the display connection the
  toolkit's back end already holds for the main thread's work and never
  closes it.  A thread that queries windows opens its own connection and
  closes it before it ends, or the X server keeps one client per thread that
  ever ran.  Window queries made in a burst (the Dock refreshing all its
  icons) are served from one reading of the client list on the asking
  thread's connection.  One persistent connection serves the atom
  operations of the main thread.  Cards: Q-B-0162, Q-B-0251, Q-C-0155,
  Q-B-0198, Q-B-0250.  Test: unit `rewrite/Tests/Platform/t_WindowServer.m`.
- **S-PLAT-003** Errors.  A window that vanishes between discovery and use
  is normal: bad-window and bad-match errors from the application's own
  calls are logged and ignored, with the previous handler saved and restored
  around those calls only (the handler is process-wide, and a global one
  would hide errors of the toolkit's own connection).  A broken connection
  logs which connection broke and why before the process exits.  Cards:
  Q-B-0255, Q-C-0151.  Test: unit `rewrite/Tests/Platform/t_WindowServer.m`.
- **S-PLAT-004** Client messages follow the EWMH layout: one window, a
  message type, up to five 32-bit values, sent to the window or, for the
  root-directed ones, to the root window with the redirect masks, source
  indication "application".  Cards: Q-B-0256.  Test: unit `rewrite/Tests/Platform/t_WindowServer.m`.
- **S-PLAT-005** Events waiting in Xlib's queue are drained after each
  synchronisation and again when control is back in the run loop, never from
  inside code that is still changing a viewer, because a sync moves events
  into the queue where the socket no longer wakes the run loop.  Anything
  that watches the connection does so through the run loop on the socket, with
  no polling timer, and a request written to a property without an event
  (S-PLAT-307) is also read once after each selection.  Cards: Q-C-0153,
  Q-C-0154.  Test: unit `rewrite/Tests/Platform/t_WindowServer.m`.
- **S-PLAT-006** Compositing.  A non-opaque window is shaped when no
  compositing manager is running (the window-system back end has no
  background for it); a compositing manager is detected through the EWMH
  selection owner for the screen.  The window device is an X display only on
  the X11 back end.  Cards: Q-A-0149.  Test: unit `rewrite/Tests/Platform/t_WindowServer.m`.

## 3.2 Window types and properties (1xx)

- **S-PLAT-101** The Desktop window is of window type DESKTOP, state BELOW
  and STICKY, on all workspaces, at the desktop window level from the start
  (so the toolkit never gives it the scale of one of the monitors it spans),
  and carries its process id.  It covers the whole X root in device pixels,
  asked of the server, not taken from cached display size, because the cache
  is refreshed from the first event of a burst when a monitor is unplugged
  and the desktop would keep the old, wider size.  Its size in points is that
  size divided by the scale factor, so icons keep a constant physical size at
  any scale.  Cards: none.  Test: unit `rewrite/Tests/Platform/t_WindowServer.m`.
- **S-PLAT-102** The Dock window is of type DOCK; its state is SKIP_TASKBAR,
  SKIP_PAGER and STICKY, on all workspaces, and not ABOVE (the dock layer of
  a compliant window manager is right already, and ABOVE competes with menus
  and tooltips).  Its input shape is limited to the bar's rectangle, in
  pixels from the top left and rounded outwards, so the bar's edge pixels
  still take the pointer and the rest of the window passes events through.
  The shape is set again only when it changed.  Cards: Q-B-0198.  Test: unit `rewrite/Tests/Platform/t_WindowServer.m` and `rewrite/Tests/Platform/t_WindowShape.m`.
- **S-PLAT-103** Struts.  The Dock reserves its edge with both the older
  four-value strut and the twelve-value partial strut, measured from the
  edges of the root window in root coordinates with Y from the top.  Only the
  bar's own rectangle is reserved, not the room its magnified icons reach
  into, or windows would move out of the way of an effect that is gone as
  soon as the pointer is.  A Dock on a monitor that does not reach the root
  edge (a shorter one, one with another beside it, one below another)
  reserves from the root edge to its inner side with the start and end of its
  own extent, which the window manager applies to that monitor only.  Cards:
  Q-B-0198, Q-B-0210.  Test: unit `rewrite/Tests/Platform/t_Geometry.m` and `rewrite/Tests/Platform/t_WindowServer.m`.
- **S-PLAT-104** The struts follow the Dock: when it moves to another monitor,
  changes height, edge, size, or hides, the reserved edges are updated at
  once.  A stale strut leaves a gap or an overlap.  Cards: Q-B-0210.  Test: unit `rewrite/Tests/Platform/t_Geometry.m`.
- **S-PLAT-105** Windows the application asks to be of normal type (folder
  windows, Info windows, panels) are left to the toolkit.  Every window of
  the application carries the process id of the application, with the
  caveat of S-PLAT-505.  Cards: Q-B-0257.  Test: unit `rewrite/Tests/Platform/t_WindowServer.m`.

## 3.3 Monitors, work area and frame extents (2xx)

- **S-PLAT-201** The primary monitor, which the menu bar, the desktop icons
  and the Dock must all agree on, is chosen by these rules, in order: the
  RandR primary output when one is set and lit; else the lit monitor that
  contains the root origin; else the first lit monitor in output order; else,
  with no lit output or no RandR, the whole X screen.  The monitor list is
  asked of the server rather than taken from the toolkit's screen list, which
  can lag after a RandR change and whose first entry is the primary only while
  a primary is set.  Cards: none.  Test: unit `rewrite/Tests/Platform/t_Geometry.m` and `rewrite/Tests/Platform/t_WindowServer.m`.
- **S-PLAT-202** Coordinate conversion.  Root coordinates have the origin at
  the top left, Y down, in device pixels; the toolkit's screen coordinates
  (window frames, screen frames, the pointer's place) have it at the bottom
  left, Y up, also in device pixels, whatever the scale factor.  The
  conversion is its own inverse.  Rectangles handed to the window manager
  (struts, animation rectangles, icon geometry) are in root coordinates,
  converted from the toolkit's, and rounded to whole pixels; the conversion
  uses the server's current screen height, not a cached one.  Cards:
  Q-B-0249.  Test: unit `rewrite/Tests/Platform/t_Geometry.m` and `rewrite/Tests/Platform/t_WindowServer.m`.
- **S-PLAT-203** The work area is read from the window manager's published
  work area (the screen less the menu bar, the Dock and any other strut);
  when none is published the answer is "none", and callers must cope.  Cards:
  Q-B-0253.  Test: unit `rewrite/Tests/Platform/t_WindowServer.m`.
- **S-PLAT-204** Frame extents.  The window manager sets a window's frame
  extents (the sizes of its decorations) asynchronously after framing, and
  may first report zeros; a zero top means "not framed yet", and the reader
  retries up to a limit instead of accepting a frame without a title bar.
  When the window manager is slow the extents of the last framed window are
  reused, since they change only with the theme.  A restored window's frame is
  computed from the live extents, never from cached decoration offsets, which
  are unknown before the first window of a session is framed (the cached
  route was 22 pixels wrong on the first open only).  Cards: Q-C-0071,
  Q-C-0072, Q-C-0097, Q-C-0102.  Test: unit `rewrite/Tests/Platform/t_WindowServer.m`.
- **S-PLAT-205** Geometry that is saved.  Windows are saved and restored by
  their content rectangle (without title bar and border), measured from the
  client window's real X geometry, not from the toolkit's tracked frame, which
  can be a few pixels off and made the saved size grow on every open and close.
  Geometry is saved only for a window that is mapped (viewable) and framed
  (positive top extent); a ghost window that was never mapped or one caught
  mid-framing sits at a bogus place and would poison the store for every
  later open.  Cards: Q-C-0100, Q-C-0101, Q-B-0253.  Test: unit `rewrite/Tests/Platform/t_WindowServer.m`.
- **S-PLAT-206** When a scale factor is in force, window frames and the
  toolkit's screen are device pixels and only the contents of a window are
  points: a view's coordinates are its window's pixels divided by the scale.
  A layout in points meets the screen at one conversion, a rectangle of a
  view times the window's scale from the window's origin; a window laid
  along a screen edge takes its frame from its place, length and thickness
  in points times the scale, so it touches the edge in pixels exactly.  A
  content rectangle given to the toolkit has its place in pixels and its
  size in points.  Taking screen pixels for points made the desktop window a
  third too small at 1.5 and cut the Dock off at the right and the bottom.
  Cards: Q-C-0021, Q-C-0088.  Test: unit `rewrite/Tests/Platform/t_Geometry.m`, `rewrite/Tests/Workspace/t_DockController.m`; contract `Tests/Contract/Scale/t_ScaledShell.m`.

## 3.4 Activation, full screen, hiding, animations (3xx)

- **S-PLAT-301** Activating a window of another application, or of this one
  that another application's window covers, sends the activate-window
  request to the window manager (`_NET_ACTIVE_WINDOW`, source "application"),
  which also restores a minimized window.  Ordering front alone does not raise
  above another application's windows.  Cards: Q-C-0139, Q-B-0234.  Test: unit `rewrite/Tests/Platform/t_WindowServer.m`.
- **S-PLAT-302** Activating an application that has no window (or whose
  desktop was clicked) makes it the frontmost one without focusing a window,
  with a vendor activate-application message, so that the global menu bar
  shows its menu.  When the frontmost application exits and it had no window
  (nothing for focus to move from), the calling application becomes
  frontmost so the menu bar does not keep the menu of an application that is
  gone.  The menu server needs an active window or this message to show a
  menu at all.  Cards: Q-B-0252, Q-B-0206.  Test: unit `rewrite/Tests/Platform/t_WindowServer.m`.
- **S-PLAT-303** Activation falls back across mechanisms: first the
  Distributed Objects route to a GNUstep application (a missing proxy does
  nothing), then the activate-window request on the application's windows,
  then a raise by process id.  Hide and activation fall back to windows of
  processes the application started.  The window and pid steps are
  `activateApplicationWithPid:startedProcesses:` of the window server; the Dock
  tries the Distributed Objects route before it.  Cards: Q-B-0234.  Test: unit
  `rewrite/Tests/Platform/t_ActivationFallback.m`.
- **S-PLAT-304** Full screen (the viewer's View menu, the Look Inside panel)
  is requested of the window manager by adding or removing the
  `_NET_WM_STATE_FULLSCREEN` state with a client message; the application
  never moves or resizes the window itself, because that leaves the title
  bar, menu bar and Dock on top.  Whether a window is full screen is read
  from the window's state list.  Leaving restores the frame.  Cards: Q-C-0206.
  Test: unit `rewrite/Tests/Platform/t_WindowServer.m`.
- **S-PLAT-305** Hide, unhide and quit of X11 applications that do not
  announce them: Hide minimizes their windows (the hidden state, which they do
  not report, is recorded by Workspace), Unhide restores them, Hide Others and
  Show All do the same for all of them; GNUstep applications that hide
  themselves are not minimized by Workspace.  Hide Others and Show All of
  any GNUstep application, Workspace's own included, reach the others as
  the toolkit's workspace notices `GSHideOtherApplicationsNotification` and
  `GSUnhideAllApplicationsNotification`; the Dock answers them for every
  running tile whose program serves no application name (a plain X11
  program counts by its windows, as it need not publish its process).
  Show All maps the windows it put away again, the ICCCM way out of the
  iconic state, so the application that asked keeps the focus.  Quit sends the graceful close
  request (`WM_DELETE_WINDOW`, or the window manager's close-window request)
  to every window first and, after a five-second timeout, ends the process.  A
  process that is alive without windows keeps its running dot.  Cards:
  Q-B-0235, Q-B-0164.  The Dock menu does this for tiles whose program
  serves no GNUstep application name (`GWDockAppControl`); Hide Others and Show All
  do not exist in the Dock menu.  Test: unit `rewrite/Tests/Workspace/t_DockQuit.m`,
  `rewrite/Tests/Platform/t_WindowHide.m` and `rewrite/Tests/Platform/t_WindowServer.m`;
  contract Shell/t_HideOthersPrograms.m (xlogo under Hide Others and Show All).
- **S-PLAT-306** Icon geometry.  For each window of an application the
  window manager is told where its Dock icon is (`_NET_WM_ICON_GEOMETRY`, root
  coordinates), except for windows the window manager shows as live
  miniatures.  Cards: Q-B-0252.  Test: unit `rewrite/Tests/Platform/t_WindowServer.m`.
- **S-PLAT-307** Spatial path property.  The folder path of a viewer window is
  published on the window as a property so the window manager can show a path
  popup on a click on the title bar with its modifier; the property is set
  shortly after the window is mapped, because the window reference is not
  ready earlier.  The navigation request the window manager writes in answer
  is read from the connection in the run loop (a write sends no event to this
  application) and after each selection.  The Gershwin window manager names
  them `_GW_SPATIAL_PATH` (the path, UTF8_STRING) and `_GW_SPATIAL_NAVIGATE`
  (the folder asked for, UTF8_STRING, deleted once read).  Cards: Q-C-0076, Q-C-0152,
  Q-C-0153.  Test: unit `rewrite/Tests/Platform/t_WindowServer.m`.
- **S-PLAT-308** Animation support.  Birth and close animations are asked of
  the window manager only when it advertises the protocol in its supported
  list (`_WINDOW_BIRTH_ANIMATION` and `_WINDOW_CLOSE_ANIMATION`); without it
  the application plays its own plain fade and writes nothing.  The code is
  compiled on every X11 platform, not just Linux (a Linux-only guard once
  silently disabled the birth animation on the BSDs).  It is off on Windows.
  Cards: Q-C-0148, Q-C-0136, Q-C-0137, Q-B-0253.  Test: unit `rewrite/Tests/Platform/t_WindowServer.m`.
- **S-PLAT-309** Birth animation request.  A window that opens from an icon
  gets a property of nine values, written as the platform's long type (Xlib
  reads 32-bit data from long elements; a 32-bit array would corrupt the
  property on 64-bit systems): the source rectangle, the target rectangle
  (both x, y, width, height in root coordinates), and an animation type.  The
  source is at least 16 by 16 (a zero-height list row gives the window manager
  nothing to scale), and belongs to that one open request only.  The property
  is written and the connection synchronised before the window is mapped, so
  it is on the server before the separate connection's map request overtakes
  it.  Once mapped the window is drawn synchronously, because the window
  manager starts the zoom at once and scales the live drawable (reading
  pixels from an unmapped window fails).  A question shown as a sheet before
  the open delays the animation: the window manager holds a frozen picture of
  a window whose sheet was just dismissed for about half a second, so the
  animation plays only after the open is committed and not before.  Cards:
  Q-C-0133, Q-C-0134, Q-C-0149, Q-C-0150, Q-C-0157, Q-C-0158, Q-C-0103.  Test: unit `rewrite/Tests/Platform/t_Geometry.m` and `rewrite/Tests/Platform/t_WindowServer.m`.
- **S-PLAT-310** Close animation request.  A vendor client message
  (`_WINDOW_CLOSE_ANIMATION`, format 32) about the closing window (its
  `window` field), sent to the root with SubstructureRedirect and
  SubstructureNotify, carries five values: the type (0 shrinks into the
  rectangle, 2 is a plain fade) and the target rectangle x, y, width, height
  in root pixels (zero for a fade).  The type comes first; the window is the
  message's own window field, not a value.  It is sent while the window is
  still mapped, on a connection of its own, and the connection is
  synchronised before the window is unmapped (the old application unmaps
  within 10 ms).  The window may not change size (as detaching a toolbar
  does) between the request and the unmap, or it loses its animation.  It
  may be destroyed at once after the unmap: the window manager paints a
  snapshot taken at the request.  Cards: Q-C-0038, Q-C-0039, Q-B-0253.
  Test: unit `rewrite/Tests/Platform/t_WindowServer.m` and `t_Geometry.m`.
- **S-PLAT-311** Open-item animation.  The icon grows and fades in a
  transparent overlay over the whole window that shows it (its toolbar
  too), so it can never leave that window; its picture is fitted to its
  aspect ratio and never stretched.  As on the old application, measured on
  the screen at scale factors 1 and 1.5: it plays for 0.27 s at 60 frames a
  second, grows to 4.375 times the icon, fast at first and slowing to a stop
  (scale 1 + 3.375 (1 - (1 - p)^2) at progress p), and fades from fully
  opaque, slowly at both ends ((1 + cos(pi p)) / 2).  It is counted in
  its 16 frames, not read from the clock, so the open and the launch that
  keep the main thread busy just after it is asked for pause it rather than
  cut it short.  No
  animation plays without a window, for an empty rectangle, or when the user
  asked for reduced motion.  It starts exactly on the icon: the icon's
  rectangle is converted into the coordinates the overlay draws in, not its
  superview's, so a flipped content view (the Desktop's) and a scrolled
  folder window place it alike, at any scale factor and wherever the window
  is.  Every open of shown items plays it (a double click, File > Open,
  Command-Down, on the Desktop and in every view), and each item opened
  grows from its own icon, several at once when several are opened; an
  application or other package is opened like a document and plays it too.
  So do File > Open With (from the icon of each document it opens), the
  Open of Look Inside (from the icon of the item in the window that shows
  it, nothing when no window shows it), documents dropped on an
  application's icon in a view (from the application's icon) and an item
  chosen in a Dock stack's grid (from its icon in the stack, whose panel
  stays up until the icon has grown; a folder opens its window instead).
  Other... asks first and plays nothing.
  The pictures and rectangles are taken before the open, which can change
  what the window shows; the animation plays only once the open is
  committed.  Opening from a Dock tile bounces the tile instead,
  as the old application does.  Cards: Q-B-0044.  Test: unit
  `rewrite/Tests/Workspace/t_OpenAnimation.m`, `t_ItemCollection.m`;
  contract `Tests/Contract/Shell/t_OpenAnimation.m`,
  `Tests/Contract/Scale/t_ScaledOpenAnimation.m`.
- **S-PLAT-312** The Trash flight overlay (S-OPS-409) is a borderless window
  above all windows that is never a click target and is reshaped on every frame
  to the current icon rectangles, because the icons shrink; the shape is
  applied before the first display (an unshaped first display leaves the pixels
  of the whole window) and again on each change.  The window is left out of the
  window manager's care (override redirect, set before it is first shown), so
  the window manager casts no drop shadow around its rectangle, which would
  outline the whole flight path.  The icons' rectangles, the Trash tile and
  the window's frame are device pixels and so is the shape; only the view
  draws in points (S-PLAT-206): taking the pixels for points flew the icons
  scale times too large and far, partly off the screen, so with a scale
  factor no flight was seen.  Cards: Q-B-0247.  Test: unit
  `rewrite/Tests/Platform/t_WindowShape.m`, `rewrite/Tests/Workspace/t_TrashFlight.m`;
  contract `Tests/Contract/Shell/t_TrashFlightShadow.m`,
  `Tests/Contract/Shell/t_TrashFlight.m` (the flight maps, moves from the
  icon to the Trash tile and shows the icon, from each view, by the menu and
  the keyboard, and from the Desktop) and `Tests/Contract/Scale/t_ScaledTrashFlight.m`
  (the same with a scale factor).
- **S-PLAT-313** The name label of a Dock tile (S-DOCK-056) is drawn in a
  window with a clear border that the window manager leaves alone (override
  redirect, set when the window is made, before it is first shown, and kept
  while it is hidden and shown again or moved to the next tile).  A managed
  window there got a drop shadow around its whole rectangle on some maps,
  depending on when the window manager made the shadow.  Test: contract
  `Tests/Contract/Shell/t_DockLabelShadow.m` (on first show, on a move to the
  next tile and on a later show, grabbed at once and once settled).
- **S-PLAT-314** Whether the keyboard focus is in a window: the focus is the
  window, a window inside it, or a window around it below the root (the
  frame the window manager made: a request to activate a window addressed
  to its frame focuses the frame).  No focus and the pointer root are in no
  window.  Used by S-SHELL-340.  Test: unit
  `rewrite/Tests/Workspace/t_KeyFocus.m`.

## 3.5 Pointer (4xx)

- **S-PLAT-401** Whether the pointer is over a window of another application
  is answered by the module, because the toolkit's window-at-point calls
  answer "none" on the X11 back end and its window list knows only the
  application's own windows.  It asks the server for the pointer's window
  chain, walks the children from the bottom up, skips the application's own
  pointer-transparent windows by hand (the back end ignores the "ignores
  mouse" setting), and climbs back to whichever window claims an owner.  The
  answer is NO whenever it cannot tell, because a wrong YES cancels an icon
  move in the middle for no visible reason.  A window of unknown owner is not
  foreign.  Windows counted as on screen include mapped utility windows;
  activation counts only taskbar windows.  Cards: Q-B-0254, Q-B-0261,
  Q-B-0252.  Test: unit `rewrite/Tests/Platform/t_WindowServer.m`.
- **S-PLAT-402** The Dock has no pointer events while the pointer is outside
  its window, so its position is read from the X server (a round trip each).
  It is read every frame while the pointer is near the bar and rarely when it
  is far; "near" is decided by distance and by the pointer's speed (about
  1000 pixels per second is the measured bound; a higher one kept polling at
  twelve times a second at rest).  Cards: Q-B-0128, Q-B-0139.  Test: unit `rewrite/Tests/Platform/t_Geometry.m` and `rewrite/Tests/Platform/t_WindowServer.m`.
- **S-PLAT-403** Option is asked of the keyboard.  The global menu sends a
  choice with no modifier flags, so a command that depends on Option reads
  the key's state from the X server when it runs (a round trip).  Option is
  the right Alt key; when that is on no key, the Mode_switch key stands in.
  With no display the answer is no.  Cards: Q-B-0091, Q-B-0245.  Test:
  unit `rewrite/Tests/Platform/t_Stubs.m` (no display), contract
  `Tests/Contract/Shell/t_PlaceCounterpart.m` (with the key down).

- **S-PLAT-404** Key grabs.  A window server on a connection of its own
  grabs a key combination (a lower-case key name, tried as X spells it, for
  instance Page_Up or XF86AudioRaiseVolume, and the modifiers of
  S-SHELL-211) on the root window, so the key goes to the grabbing client
  wherever the focus is; no modifier is allowed here, the caller decides.
  Command is the X modifier Mod1, Super Mod4, Shift and Control as they
  are, Mod3 and Mod5 raw.  Option is the modifier of the right Alt key, or
  of Mode_switch or the third-level key where that is no modifier, else
  Mod1.  Caps Lock and Num Lock must not change which shortcut a key is,
  and the server matches the modifier state exactly, so the grab is made for
  each of the four states of the two lock bits (the Num Lock bit is the one
  the keyboard maps it to, Mod2 when it says nothing).  A combination that
  includes the Num Lock bit, an unknown key, or a window server that is not
  on a connection of its own (the toolkit's connection is never grabbed on)
  answers no.  Cards: Q-B-0032.  Test: live
  `rewrite/Tests/Platform/t_KeyGrabs.m`.
- **S-PLAT-405** Another client holds the key.  When the server refuses the
  grab for access, the combination is not grabbed in any lock state (a
  partial grab is taken back) and the answer is no.  Releasing all grabs
  frees every combination.  Cards: Q-B-0032.  Test: live
  `rewrite/Tests/Platform/t_KeyGrabs.m`.
- **S-PLAT-406** Key events.  A press of a grabbed combination is delivered
  to the key handler on the main run loop as the name of the key without
  Shift (the base symbol, in lower case) and the modifiers of the press
  with the lock bits removed.  When Option and Command share the modifier
  (both Alt keys on Mod1), the press counts as Option while the right Alt
  key is down on the keyboard at that moment, else as Command.  Cards:
  Q-B-0032.  Test: live `rewrite/Tests/Platform/t_KeyGrabs.m` (needs
  xdotool; skipped without).

## 3.6 Client list and application windows (5xx)

- **S-PLAT-501** The client list is the window manager's list of client
  windows.  A reading gives, for each window, its id, title, class and
  instance (from `WM_CLASS`), owning process (`_NET_WM_PID`), whether it is
  hidden (minimized) and whether it skips the taskbar.  A window that skips
  the taskbar (tooltips, splash screens, helpers, utility windows) never
  identifies an application and does not count as a window of it for
  "has windows"; the unfiltered, mapped list is available separately for
  decisions about on-screen windows.  Cards: Q-B-0151, Q-B-0252.  Test: unit `rewrite/Tests/Platform/t_WindowServer.m`.
- **S-PLAT-502** A window belongs to an application if its process is that
  process or one the application started (found through the process tree).
  When the process is unknown, its `WM_CLASS` instance or class must name the
  application (bundle name or a class the bundle declares), compared without
  case, spaces, hyphens and underscores.  A title alone never identifies a
  window.  A window whose class names another known bundle never belongs to
  this one.  A bundle may declare its window class for wrapper applications.
  The owner is the process owner, not the display variable in the
  environment, since one browser overwrites its environment.  Cards:
  Q-B-0124, Q-B-0252.  Test: unit `rewrite/Tests/Platform/t_AppWindows.m`.
- **S-PLAT-503** GNUstep windows carry a private property and a class hint
  that holds only the application name, so neither identifies one window; and
  GNUstep applications may not set the process property, so they are also told
  apart by their class hint (a viewer on a volume named like an application
  is not that application).  Cards: Q-B-0257.  Test: unit `rewrite/Tests/Platform/t_AppWindows.m`.
- **S-PLAT-504** At start-up applications already running are adopted for the
  Dock: the client windows of this user and display are read on a worker
  thread and applied on the main thread, matching a process to a bundle by its
  window class only when exactly one bundle fits (processes that fit none or
  several are left out; guessing would put the wrong icon).  The Dock appears
  after this step, since no registry knows these applications.  After Workspace
  restarts or runs again under another user's rights, a running X11
  application is found again by its window class once its recorded process is
  gone, since the process id changed; while it lives its windows and children
  are its own.  Cards: Q-B-0150, Q-B-0239, Q-B-0163.  Test: unit `rewrite/Tests/Workspace/t_DockAdoption.m` (the matching and the Dock's start-up scan wiring) and `rewrite/Tests/Workspace/t_DockLiveness.m` (the rediscovery by class once the recorded process is gone).
- **S-PLAT-505** Scanning is bounded.  The scan for a launched application's
  windows backs off, doubling to a cap of ten seconds, and gives up after
  twenty attempts for an application that never shows a window.  Liveness is
  checked on the main thread each tick with a zero signal; a worker thread is
  started only when a scan is due and stops by being cancelled.  The
  workspace's own launch notices are ignored by the scans (watching its own
  windows would keep the scan alive for the whole session), and a result still
  in flight from an earlier instance of the same name is dropped.  Cards:
  Q-B-0250, Q-B-0258, Q-B-0260.  Test: unit `rewrite/Tests/Platform/t_AppWindows.m` and `rewrite/Tests/Workspace/t_DockAdoption.m` (start-up rescans follow the schedule; stale results and redundant launch notices are dropped).
- **S-PLAT-506** Process exit is noticed by the kernel where it can tell (a
  process descriptor on Linux, exit notes on the BSDs) with a polling fallback;
  the handler runs once, on the main thread, never after being cancelled, and a
  second watch of one process replaces the first.  Cards: Q-B-0045.  Test: unit `rewrite/Tests/Platform/t_AppWindows.m`.
- **S-PLAT-507** The process table is read per system through one adapter:
  OpenBSD has no executable-path query (it is the first word of the
  arguments, whose vector is pointer-relocated); FreeBSD and OpenBSD order the
  name fields differently; environments are NUL-separated on Linux, FreeBSD
  and NetBSD; a missing process is success with no record; size retries stop at
  4 MB and early when the kernel asks for less than the buffer; Windows
  assumes one session.  Cards: Q-B-0053.  Test: unit `rewrite/Tests/Platform/t_AppWindows.m`.
- **S-PLAT-508** Non-GNUstep applications (which never make a bus connection)
  get their running dot from the process watch and the window scan, not
  from per-application fallback timers.  While a tile launched from the
  Dock waits for its launch notice and knows no process, each liveness pass
  (on the schedule of S-DOCK-030, until the launch timeout of S-DOCK-023)
  reads the client list once for all such tiles; the first window that does not skip the
  taskbar, publishes its process and whose class or instance names the
  bundle (its name, or a class its Info.plist declares under
  `GWWindowClass` or `GSX11WindowClass`, the key the wrapper maker writes,
  a string or a list, folded as in S-PLAT-502) gives the
  tile its process, which is then watched like any other (S-PLAT-506).
  Cards: Q-B-0109, Q-B-0231.  Test: white-box
  `rewrite/Tests/Workspace/t_DockWindowMatch.m`.

## 3.7 Volumes, mount and eject (6xx)

The model API is Disk Arbitration (10.4): a session, a disk object, a
description dictionary, mount, unmount and eject calls with completion
callbacks, and callbacks for disks appearing, disappearing and changing
(PLAN 7.2).  The same shape is implemented over the platform tools of each
system; consumers (desktop icons, sidebar, eject, Info) call only this
shape.

- **S-PLAT-601** What is mounted is read from the kernel's mount table and
  never found by examining mount points.  Reading is by `getmntent` on the
  live table `/proc/self/mounts` on Linux (the only one the watcher can wait
  on; `/etc/mtab` cannot) and by the system's mount-info call on the BSDs.  A
  hung network mount therefore cannot block a status call.  A mount point on
  the same device as its parent is an empty stub left by a disk that went away
  and is not a volume.  The desktop's own volume list is built from this
  table only, with the same exclusion list of pseudo file systems as the rest
  of the application, and tracks mounts itself, since some FUSE mounts
  (network volumes) are not in the workspace's list.  Cards: Q-B-0061,
  Q-B-0120, Q-B-0217, Q-B-0222, Q-C-0161, Q-C-0163, Q-C-0068, Q-A-0268.  Test: unit `rewrite/Tests/Platform/t_Volumes.m`.
- **S-PLAT-602** Where volumes live: removable and user-mounted volumes appear
  under `/media`, `/Volumes`, the per-user run media folder and the per-user
  media folder, in that priority.  A disk's kind is read from its device name
  (loop devices are images on Linux, md and software RAID are not; md, vnd
  and svnd are where images attach on the BSDs).  A disk image mounted by a
  FUSE program is a disc wherever it is mounted, also when it was mounted
  before the application started; network shares FUSE places under the volumes
  folder are not images.  A share is a mount of a network file system
  (nfs, cifs, smbfs, afpfs, davfs, 9p, ncpfs, ceph, afs, coda) or of a FUSE
  program that reaches a server (sshfs, rclone, curlftpfs, s3fs, smbnetfs,
  davfs2 and the like), on every system; any other FUSE mount (a document
  portal, a union of folders, a phone, exFAT on a device) is a disk when a
  device holds it and otherwise an other mount, which is on the desktop only
  inside a volume folder.  A disk image another part of the system mounted
  outside these folders (a loop device under `/mnt`) is a system mount and
  not a user-mounted volume.  A mount two levels under another user's media
  folder (`/media/<other>/x`) is that user's (S-VIEW-372).  Cards: Q-B-0108, Q-A-0267, Q-A-0284.  Test: unit `rewrite/Tests/Platform/t_Volumes.m`.
- **S-PLAT-603** The mount that owns a path is the deepest mount point that is
  a directory prefix of it, from one read of the table.  Type detection uses
  the system's own: a name on the BSDs, a number on Linux, and the Linux
  value for SMB/CIFS.  The identity under which a removable medium's saved
  layout is filed is taken from the file system itself (its volume identifier),
  not from the device-based id, which changes on every insert, otherwise the
  layout is never found again.  Cards: Q-C-0162, Q-C-0164, Q-C-0165,
  Q-C-0166.  Test: unit `rewrite/Tests/Platform/t_Volumes.m`.
- **S-PLAT-604** Mount watching.  The watcher blocks in the kernel for a
  change and never runs a status call per mount on a timer (one hung helper
  once froze every Workspace).  On Linux it waits on the mount table's poll
  event and stops when told the descriptor is invalid, to avoid a busy loop;
  the BSDs use their file-system change filter; where the Disk Arbitration
  helper is built in it reports one line per event ("appeared da0s1",
  "disappeared da0", "changed da0s1") and only signals a change; OpenBSD has
  no mount event and polls every five seconds (1.5 elsewhere when a platform
  falls back).  The watcher is stopped by closing a pipe it waits on, with a
  bounded wait.  Results are handed to the main thread in modes that include
  modal panels, so a disk plugged in while an alert is open still gets its
  icon.  The helper keeps its session across a restart of the arbitration
  daemon, or the application would silently stop hearing of disks.  Cards:
  Q-B-0214, Q-B-0215, Q-B-0216, Q-A-0327.  Test: unit `rewrite/Tests/Platform/t_Volumes.m`.
- **S-PLAT-605** The Disk Arbitration shape (names as documented):
  `DASessionCreate`, scheduling on a run loop (not on a dispatch queue,
  PLAN section 7), `DADiskCreateFromBSDName`, `DADiskCreateFromVolumePath`,
  `DADiskCopyDescription` with the documented description keys (volume name,
  volume path, volume kind, whether removable and ejectable, whether it is a
  whole disk, device model and internal flag), the callbacks
  `DARegisterDiskAppearedCallback`, `DARegisterDiskDisappearedCallback` and
  `DARegisterDiskDescriptionChangedCallback`, `DADiskMount`, `DADiskUnmount`
  with the documented options (default, force, whole disk), `DADiskEject`, the
  dissenter and its status codes, and the unmount and eject approval callbacks
  (an application may refuse a disk that it still uses).  Cards: Q-A-0327.
  Built in `rewrite/Platform/DADisk.[hm]` over the volume layer: disks are
  the mounted volumes (a whole disk with nothing mounted too); callbacks are
  delivered on the scheduled run loop only; scheduling announces the current
  disks and watches the table; unmount and eject ask the approval callbacks
  of every live session first, and a refusal gives a dissenter without
  touching anything.  Mounting is not offered (not permitted, busy when
  mounted).  Test: unit `rewrite/Tests/Platform/t_DiskArbitration.m`.
- **S-PLAT-606** Unmounting tries the least forceful route first.  A FUSE
  volume (sshfs, smbnetfs, fuseiso) is unmounted as the user who mounted it:
  with the FUSE tool where the system ships one (Linux) and with the plain
  unmount where users may unmount their own (the BSDs).  Where Disk
  Arbitration is built in, a volume the arbitration daemon manages is
  unmounted or ejected through it and nothing else.  Any other volume tries in
  turn: an eject through the workspace (only when ejecting), the plain
  `umount`, then `umount` through the elevation tool with its askpass
  prompt.  A pure unmount skips the eject step.  The helper's exit status says
  what happened: 0 done, 1 refused or failed (reason on its error output), 3
  not a volume it manages, 4 volume busy.  A busy volume is not forced:
  the call fails, the user is asked, and only after they agree is it forced,
  since forcing drops what open files still hold.  A lazy unmount is never
  used, since it hides a volume that is still in use while the medium could
  be pulled.  Cards: Q-B-0117, Q-B-0118.  Test: unit `rewrite/Tests/Platform/t_Volumes.m`.
- **S-PLAT-607** Eject unmounts every volume on the whole disk first (the
  medium is powered off as a whole), then ejects.  A disk that refuses the
  eject itself after all its volumes are unmounted (most USB sticks have no
  media to eject) is a success, only the reason is noted.  A disk with nothing
  mounted on it can still be ejected.  Ejecting the root file system is
  refused (S-OPS-407).  Cards: Q-B-0107, Q-B-0117.  Test: Shell/t_Desktop.m
  (root refused).
- **S-PLAT-608** What the application does around an unmount.  Watchers
  inside the path are removed before it is unmounted (listing a server that
  has gone would hang).  A user-initiated unmount is recorded, whichever tool
  did it, so no "disk was removed" alert follows it; the record covers exactly
  one removal and expires after thirty seconds, a new mount resets it, and a
  failed unmount does not silence a later real removal.  Ordinary volumes are
  never pre-announced, so losing one always alerts; network volumes are
  flagged as expected briefly.  A removal (or unmount) closes every viewer
  that shows the path or a folder inside it, not only a viewer whose base is
  the volume (browsing viewers start at the root and navigate), and rebuilds
  the sidebar through the change notice.  Cards: Q-B-0106, Q-B-0213,
  Q-B-0218, Q-B-0219, Q-B-0221, Q-C-0146.  Test: unit `rewrite/Tests/Platform/t_Volumes.m`.
- **S-PLAT-609** Disk images.  Attaching an image can take ten seconds, so it
  runs on a background thread and the result (mount point or none) is handed
  to the main thread after a half-second settle; a failure alert is shown
  before the hand-over, and the viewer opens only after a real mount.  The
  available image tools are tried in turn, a per-tool failure is quiet until
  all have failed, then one combined alert is shown; contents that appear
  after the retries count as success; a tracked mount that is no longer real
  is dropped by one shared check.  A FUSE image is unmounted by ending its
  serving process and waiting until the mount table no longer lists it; the
  mount directory is removed only if empty, and the desktop icon only after
  that.  The archive file-system helper claims archives and compressed files
  only (secure-shell paths go to their helper, disc images to theirs), and its
  daemon is not stopped on unmount since other applications use it.  Alerts and
  mount bookkeeping stay on the main thread, the record of finished mounts is
  one synchronised place, and cleanup works from a snapshot.  Cards:
  Q-B-0001, Q-B-0062, Q-B-0063, Q-B-0064, Q-B-0065, Q-B-0223 to Q-B-0227.
  In the rewrite an image is an `iso`, `img`, `dmg`, `squashfs` or `sqfs`
  file opened from a viewer or the desktop.  The tools, tried in this order
  where installed: `fuseiso` for ISO and IMG, `darling-dmg` then
  `apfs-fuse` for DMG, `squashfuse` for squashfs.  No GLib-based service
  (udisks) is used (PLAN section 7).  A FUSE tool mounts on a folder
  named after the image in `gershwin-images` under `$XDG_RUNTIME_DIR` (else
  `~/.cache`); the mount is waited for ten times 0.3 seconds.  Unmounting
  goes through the volume's Eject like any FUSE volume (S-PLAT-606).  The
  rewrite has no archive file-system helper; an archive is mounted only by
  Mount (S-OPS-707), and an `archivemount` mount is a volume like an
  image.  Test: white-box
  `rewrite/Tests/Platform/t_DiskImages.m`.
- **S-PLAT-610** Volume names come from the system's label directories (one
  entry per labelled file system, readable without privilege, its name
  escaping unusual bytes as `\x` and two hex digits); they are read again only
  when the mount table changes; OpenBSD has no label directory.  The
  application shows the label as the disk's name everywhere (desktop, sidebar,
  Info, path bar).  Cards: Q-B-0119.  Test: unit `rewrite/Tests/Platform/t_Volumes.m`.
- **S-PLAT-611** Renaming a disk writes the file system's own label, so
  every system that reads the disk, not only Workspace, shows the new name.
  One table (`rewrite/Platform/GWFileSystemTools.h`, shared by GWVolumes and
  the helper, and meant for every disk tool) names per file system and
  system the labelling program, its arguments, the longest label, how it is
  counted, the characters it takes, and whether the file system must be
  unmounted for it:

  | File system | System | Written by | Longest label | Mounted? |
  |---|---|---|---|---|
  | ext2, ext3, ext4 | Linux | `e2label DEV LABEL` | 16 bytes | stays mounted |
  | FAT (`vfat`) | Linux | `fatlabel DEV LABEL` (boot sector and root directory entry) | 11, ASCII capitals, none of `*?.,;:/\|+=<>[]"` | unmounted |
  | exFAT | Linux | `exfatlabel DEV LABEL` | 11 UTF-16 units | unmounted |
  | NTFS (`ntfs3`) | Linux | `ntfslabel DEV LABEL` | 32 UTF-16 units (the file system takes 128, other systems' tools 32) | unmounted |
  | F2FS | Linux | `f2fslabel DEV LABEL` | 255 bytes | unmounted |
  | btrfs, XFS | Linux | the kernel's label call on the mount point (xfs_admin and xfs_io split a label at its spaces) | 255 and 12 bytes | stays mounted |
  | FAT (`msdosfs`) | FreeBSD | `fatlabel DEV LABEL` | as on Linux | unmounted |
  | ext2fs | FreeBSD | `e2label DEV LABEL` | 16 bytes | unmounted |
  | UFS | FreeBSD | `tunefs -L LABEL DEV` | 31 bytes of letters, digits, `_ - .` | unmounted |

  Not renamed, and the Info window's name field stays disabled: ISO 9660
  and UDF and every volume mounted read-only, HFS+ (no system here has a
  program that writes its name), ZFS (a pool's name is how the system finds
  it, not a label: renaming means exporting and importing the pool and moves
  every dataset), FUSE file systems (FreeBSD's exFAT and NTFS), the startup
  disk, and everything on OpenBSD (FFS keeps no label) and NetBSD, where no
  label can be read back without privilege.  It is offered only where the
  label reads back without privilege (Linux label links, FreeBSD GEOM
  labels), the program is installed in the system's own directories, and
  the helper can run (as root, or through the elevation tool).  A disk image
  mounted read-write on a loop device is renamed like a disk.
  Before anything is written the typed name is shaped to the file system
  (GWVolumeLabelForName): control characters go, a leading hyphen becomes an
  underscore, a FAT name is put in capitals without accents, a character the
  file system refuses becomes an underscore, and the name is cut at the
  limit between whole characters, with spaces around it removed.  When that
  changes the name, an alert says what the disk will be called and why, and
  the user renames it or cancels.  The work is done by the helper
  `gwvolumelabel` in the application bundle, run as root through `sudo -A
  gwvolumelabel DEVICE LABEL [FOLDER]` with its password prompt, the name as
  one argument (never read by a shell), on a worker thread.  As root it
  refuses a device that is a symbolic link or not a disk device under the
  device directory (block devices on Linux, character devices on FreeBSD),
  one that is not mounted (the file system type is taken from the mount
  table by device number, never from the caller), the startup disk, and a
  label the file system would not take as it is; it runs programs with
  execve and a fixed UTF-8 environment, drops their output and says what
  failed in one sentence.  A file system written while mounted is told to
  udev afterwards (`udevadm trigger --action=change`, then `settle`), so the
  label links show the new name.  One that must be unmounted is unmounted
  (in use: "The disk is in use, so it could not be renamed." and it stays
  mounted), labelled and mounted again with the options it had; when its
  folder in a volume folder (`/media`, `/run/media`) was named after the old
  name (FOLDER given), it is mounted on a folder named after the new label
  next to it, with the old folder's owner and mode, and the old folder is
  removed; a folder of that name that is not empty keeps it where it was.
  On FreeBSD a file system mounted through a GEOM label device is mounted
  again from the provider under it (`glabel status -s`), and a FAT disk the
  user mounted is mounted for that user again.  The application announces
  the rename before (so the disk's brief absence is no removal alert and its
  windows stay open) and after it; the desktop and the sidebar show the new
  name at once, folder windows and Info windows inside the disk follow it to
  its new mount point, and when the disk could not be mounted again its
  windows close.  Cards: Q-B-0119, Q-A-0321 to Q-A-0326.  Test: unit
  `rewrite/Tests/Platform/t_VolumeLabels.m` (table, commands, shaping),
  `rewrite/Tests/Platform/t_Volumes.m` (offering, the helper's command line,
  the new mount point), `rewrite/Tests/Workspace/t_VolumeLabelHelper.m` and
  `t_VolumeLabelQuirks.m` (the helper's refusals); as root
  `rewrite/Tests/Platform/t_VolumeLabelDisks.m` makes each file system in an
  image on a loop device, renames it through GWVolumes and the helper and
  reads the label back with blkid and the file system's own reader, and
  takes a disk through unmount, label and mount under its new folder.
- **S-PLAT-613** A failed unmount or eject is told in one plain sentence (in
  use, the password was not accepted, or the system could not unmount it),
  never with the output of the tools.  Dismissing the password question says
  nothing: the user already knows.  Test: unit
  `rewrite/Tests/Platform/t_Volumes.m`.
- **S-PLAT-614** The question "is this path on a volume that can stall"
  (asked by the stall guard for every guarded call, so for every item of a
  listing) is answered from one read of the mount table.
  `GWStallingMountIndex` is made of the table's entries: when none of them
  can stall (no network or FUSE volume is mounted, the usual case) it
  answers at once without looking at the path; otherwise the table is
  walked once per folder and the answer kept for the files in it (at most
  4096 folders, then all are dropped), while a mount point itself and a
  path that names a folder are walked directly, since their answer is not
  their parent's.  The answers are those of the plain rule (the longest
  mount point that owns the path, S-PLAT-601), also for a local volume
  mounted inside a share.  Invalidation: the index is replaced whenever
  the system says the mount table changed (the table file's change mark on
  Linux), and where the system cannot tell it is at most a second old, so
  no answer outlives its table.  Cards: none.  Test: unit
  `rewrite/Tests/Platform/t_StallingMountIndex.m` (no walk when nothing
  can stall; the same answers as the plain rule; one walk for 1000 files
  of a folder; a new table gives new answers).
- **S-PLAT-612** Volume checks that may touch a hung mount run off the main
  thread; what they find is handed back to the main thread.  Cards:
  Q-B-0212.  Test: unit `rewrite/Tests/Platform/t_Volumes.m`.

## 3.7a Memory (65x)

- **S-PLAT-650** Freed memory goes back to the system when the application
  is idle.  On glibc the process keeps the memory of freed large objects
  (only the top of the heap is returned by itself, so a closed large folder
  leaves tens of megabytes resident); `GWHeapTrimNow` calls `malloc_trim(0)`
  there and does nothing on other systems (guarded by `__GLIBC__`).
  `GWIdleHeapTrim requestTrim` asks for one trim at the next idle point of
  the main run loop (a posting at idle in the notification queue, not a
  timer and not a poll): requests made before then are one trim, the trim
  never runs between the events of a burst of work, and with no request
  nothing runs.  A viewer window requests it when it closes.  Cards:
  Q-A-0221, Q-B-0081 (upstream U-B-OS: the rule stays in this layer).
  Test: unit `rewrite/Tests/Platform/t_IdleHeapTrim.m`.

- **S-PLAT-651** The trim is made on a thread of its own, never on the
  main thread.  It walks every heap of the process, the threads' too, and
  takes 0.2 seconds when the Git extension watches a large tree (the
  viewer of the startup disk shows `/Developer`); made on the main thread
  after a viewer closed, it held up a click on the Dock that came
  meanwhile (S-DOCK-031).  A trim asked for while one runs is that one.
  Cards: none.  Test: unit `rewrite/Tests/Platform/t_IdleHeapTrim.m` (the
  idle trim calls `malloc_trim` once, off the main thread).

- **S-PLAT-652** A closed window takes along the X windows it brought.
  GNUstep caches every picture it draws in an unmapped top-level X window
  that lives as long as the picture, so pictures kept past their window
  pile up as X windows that slow every query of the X server.  Opening and
  closing a folder window again and again leaves the application with as
  many top-level X windows as before.  The contract suites run the
  application without the zombie setting gnustep-tests gives the test
  tools, also when a test starts it again (`WTPRestartApp`): under it the
  runtime never frees what an object of the ARC-built application holds,
  and a full Shell suite ended with some 1,100 such X windows.  Cards:
  none.  Test: contract
  `Tests/Contract/Viewers/t_WorkspaceRestartWindowsFreed.m`.

- **S-PLAT-653** Browsing picture after picture leaves the application
  with a bounded number of top-level X windows and a bounded amount of
  memory.  A picture kept for an item (a label dot, a custom,
  classic or link icon) holds its pixels, made once by drawing, and is
  drawn from them, never from an X window of its own; a picture that is
  drawn into such a one is drawn from its pixels too.  The square a
  thumbnail is drawn as sits with others on a shared offscreen page, one X
  window for many squares (256 of 64 points; S-LOOK-406), and its place is
  free again when the square is dropped.  The caches of these
  pictures hold at most 1024 entries each, the thumbnails' squares also at
  most 64 MB of pixels and their full pictures 8 MB (a full picture is
  needed only until its squares are made), and drop the ones used longest
  ago first: GNUstep's
  own cache drops only objects that can discard their content, so a plain
  picture put into it stays whatever its limit.  A dropped thumbnail is
  read again from the store when it is shown.  A lookup, an insertion and
  dropping the oldest entry each take the same time however many entries a
  cache holds (the views look a picture up for every item they draw; unit
  `rewrite/Tests/Core/t_BoundedCache.m`).  Before, scrolling through a
  folder of 500 pictures left some 1,000 more X windows, which stayed
  after the window closed.  Cards: Q-A-0287.  Test: unit
  `rewrite/Tests/Workspace/t_ThumbnailCache.m` (bounds, no X window, the
  same pixels as drawn in a window), `t_IconCacheTheme.m` (the oldest entry
  goes); contract `Tests/Contract/Misc/t_ThumbnailWindowsBounded.m` (both
  applications).

- **S-PLAT-654** The threads of the application share two heaps.  glibc
  gives a thread that allocates beside others a heap of its own, up to
  eight per processor, and what is freed in one stays in the process until
  a trim; the application's threads wait for files and allocate little.
  `GWLimitHeapArenas` sets the limit (`M_ARENA_MAX` 2) first thing in
  `main`, before any thread is started, and does nothing on other systems
  (guarded by `__GLIBC__`).  The start itself ends with a request for an
  idle trim (S-PLAT-650).  Cards: none.  Test: unit
  `rewrite/Tests/Platform/t_HeapArenas.m` (six threads allocating at once
  use at most two heaps; seven without the limit).
## 3.8 Services (7xx)

- **S-PLAT-701** Bus service `org.freedesktop.FileManager1`, object path
  `/org/freedesktop/FileManager1`, interface `org.freedesktop.FileManager1`,
  registered on the session bus.  Methods, each taking an array of URI
  strings and a startup id string: `ShowFolders` opens each directory in a
  window; `ShowItems` opens the parent folder of each item and selects the
  items (grouped by parent folder; if no window can be made, the selection is
  at least made current); `ShowItemProperties` opens the Info windows.  A URI
  is `file:///path`, `file://host/path` where host is `localhost` or this
  machine's name (any other host is ignored), the older `file:/path`, or a bare
  absolute path.  Percent-decoding keeps the exact byte values, because names
  need not be UTF-8: the result is read as UTF-8 first and then in the default
  C encoding.  Items that do not exist are skipped, directories only for
  `ShowFolders`.  The reply (empty, success) is sent as soon as the request is
  accepted, before the windows have appeared; wrong arguments are answered
  with the standard invalid-arguments error and an unknown method with the
  standard unknown-method error.  The fixed names are what other applications
  depend on.  When another process holds the name (the earlier Workspace
  still running) the service is not registered and the application goes on
  without it.  Cards: Q-B-0025, Q-B-0026.  Test: Shell/t_Services.m, unit
  `rewrite/Tests/Platform/t_Services.m` (the name taken).
- **S-PLAT-702** The bus services (S-PLAT-701, S-PLAT-720) share one way of
  being served from the run loop: messages are read when
  the socket becomes readable, replies are flushed explicitly (nothing polls
  for them), and thread support of the bus library is turned on before the
  connection is used from more than one thread.  Calls the application does
  not handle are logged except calls on the standard properties interface.
  Window work happens on the main thread.  Cards: Q-B-0022, Q-B-0023,
  Q-B-0024.  Test: Shell/t_Services.m (replies arrive within 4 s).
- **S-PLAT-703** Startup notification.  The startup id passed to the three
  methods is accepted and ignored (section 4.2).  Cards: Q-B-0026.
  Test: unit `rewrite/Tests/Platform/t_Services.m`.
- **S-PLAT-704** Distributed Objects services of the application, under the
  connection name `Workspace`: opening files for other programs (the
  `wopen` command uses it), showing an external selection (S-INSP-304) and
  trashing external paths (S-OPS-603).  The calls other Gershwin processes
  use are one-way: a caller never waits on Workspace.  The root object
  answers the selectors of the documented NSWorkspace calls
  `openFile:withApplication:andDeactivate:`,
  `selectFile:inFileViewerRootedAtPath:` and
  `performFileOperation:source:destination:files:tag:` (S-OPS-602): each
  checks its arguments (strings, absolute paths that exist; file names
  without a slash) and answers YES once accepted, the work running on a
  later turn of the main run loop; and the one-way `showExternalSelection:`
  with a list of paths opens their Info windows (S-INSP-304); the
  Open in Workspace service arrives here as well (S-SHELL-160).  It also
  answers NSWorkspace's `launchedApplications` and `activeApplication`
  with the toolkit's descriptions (`NSApplicationName`,
  `NSApplicationPath`, `NSApplicationProcessIdentifier`) of the running
  GNUstep applications, itself included, and of the active one or nil,
  as the old app does (plain X11 programs are in neither).  The
  `application:openFile:` that `wopen` sends is `openFile:` without an
  application.  A folder named to `openFile:` without an application opens
  in its window.  The application is always the workspace application of
  its own NSWorkspace (`GSWorkspaceApplication` set to the name it serves
  its services on, in the argument domain, nothing written), also when
  another process holds `Workspace` (the earlier Workspace still running, a
  stale holder): an open or launch it makes is never sent back to itself
  nor handed to that process, and its list of running applications is its
  own.  Set before anything asks NSWorkspace and again once the toolkit has
  registered the service name.  The connection is served also while a modal
  panel is up.  Cards: Q-B-0105, Q-B-0084.  Test: Shell/t_Services.m,
  Handover/t_HandoverStart.m and Handover/t_HandoverDockClick.m (another
  process holds the name and answers with nothing useful),
  Shell/t_RunningApplications.m (the running and the active application).
- **S-PLAT-705** Dock service.  Under the Distributed Objects name `DockIcon`,
  clients (the window manager and applications) set a badge count, whether it
  is visible, a progress value, whether progress is visible, urgency, and
  clear all of them: six one-way calls, `setBadgeCount:` (a 64-bit count),
  `setCountVisible:`, `setProgressValue:`, `setProgressVisible:`, `setUrgent:`
  and `clearAll`, the selectors existing clients send (the protocol is
  `DockService` in `Workspace/Desktop/Dock/DockService.h`, listed in
  REUSE.txt).  They must be one-way, because the
  window manager reports its progress through this service and stopped
  drawing the screen while it waited for a reply.  The calling application is
  found by the peer's process id (socket credentials where the socket carries
  them, the port's name otherwise), and its name is never empty (the name of
  the launched application, else of the bundle, else of the process).  Progress
  and badge of a client that dies are cleared, so no stuck indicator stays on
  the Dock.  Connections are served in the modal modes too.  Cards: Q-B-0105,
  Q-B-0180, Q-B-0182, Q-B-0183, Q-B-0185, Q-B-0084.  Test: unit `rewrite/Tests/Platform/t_DockIcon.m`.
- **S-PLAT-706** The same Dock service is offered on the session bus as
  `com.canonical.Unity.LauncherEntry` at `/com/canonical/unity/launcherentry`,
  so applications that already speak that launcher interface show badges and
  progress; the application is named by its `application://name.desktop` uri.
  The transport on the Distributed Objects side differs by platform (sockets
  on Linux, message ports on the BSDs) and is chosen in this layer only.
  Cards: Q-B-0181.  Test: Tests/Contract/Shell/t_Dock.m (partly; badge needs a
  protocol key).
- **S-PLAT-707** The test protocol is opt-in: the application vends
  `WorkspaceTestProtocol` only when started with `-d`; connecting without it
  must fail.  Cards: Q-B-0228.  Test: Smoke/t_WTPSmoke.m.
- **S-PLAT-708** Helper programs the application starts (the file watcher,
  the database daemon, the disk and volume helpers) start in daemon mode so
  that they do not relaunch themselves, and quit when no client is left.
  The rewrite starts no resident helper of its own: file watching is
  in-process (CoreServices), and the volume, image and network tools run
  once per request and exit.  The search helper reads its query from a pipe
  and ends when the pipe closes, so it never outlives its client.  The one
  daemon is the Cloud extension's `rclone rcd`, which is shared on purpose:
  it holds the cloud mounts, so it is not stopped when Workspace quits, and
  a second start finds the running one through its address instead of
  starting another (S-EXT-204).  Cards: Q-B-0073.  Test: none (no helper to
  observe).
- **S-PLAT-710** File panel service.  Programs of other toolkits (GTK,
  Qt, Tk, Java, egui, the browsers built on them) show the desktop's open
  and save panels instead of their own dialogs: the toolkit modules of the
  global menu ask the application over Distributed Objects, under the name
  `io.github.gershwin-desktop.FilePanelServer` on the default port name
  server (the one the menu server uses); `GAD_FILEPANEL_SERVER_NAME` in the
  environment names another server, for tests.  The protocol is
  `GWFilePanelServer` in `rewrite/Platform/GWFilePanelProtocol.h`, of which
  the modules carry an identical copy: `runFilePanel:` takes a request
  dictionary and returns when the user closes the panel; the one-way
  `cancelFilePanel:` with a request id closes the panel of a program that
  gave up its dialog.  When another process holds the name the application
  leaves it there and goes on without the service; the name is given up on
  quit.  Nothing in the desktop depends on portals or the session bus for
  this.  Test: unit `rewrite/Tests/Platform/t_FilePanelServer.m`.
- **S-PLAT-711** The request: `RequestID` and `Mode` (`Open`, `Save`,
  `ChooseFolder`) are required, else the answer is Cancel without a panel.
  Optional: `Title`, `Prompt` (the accept button), `AllowsMultiple`,
  `CanChooseFolders` (Open: files and folders), `Filters` (each a `Name`,
  glob `Patterns` and `MIMETypes`), `CurrentFilter` (an index into
  `Filters`), `Folder`, `Name` (the proposed save name), `File` (an item to
  preselect), `ConfirmOverwrite` (Save, on unless turned off),
  `ParentWindow` (the X11 window id), `AppName`, `PID` and `Choices` (each
  an `ID`, `Label`, `Options` of `ID` and `Label`, a checkbox without
  options, and a `Default`).  A key of the wrong type, a relative path and a
  filter index out of range are left out; a filter or choice without its
  shape is dropped.  Test: unit `t_FilePanelServer.m`.
- **S-PLAT-712** The reply: `Result` `OK` with `Paths` (absolute paths,
  at least one), the `CurrentFilter` in effect and the `Choices` made (the
  option id, or `true`/`false`), or `Result` `Cancel` alone.  It always
  arrives as a copy, never as a proxy into the application.  Test: unit
  `t_FilePanelServer.m`.
- **S-PLAT-713** Requests never wait for each other: one panel per
  request, each program's panel open at the same time as another's, and a
  panel answered first returns to its program at once, whatever was opened
  after it.  One thread at a time listens for requests and hands listening
  on to a new thread before it waits for its panel; the main thread never
  waits for a caller.  At most 32 requests wait at a time; a request id
  already waiting is answered Cancel.  Test: unit `t_FilePanelServer.m`.
- **S-PLAT-714** `cancelFilePanel:` closes the panel and its caller gets
  Cancel, also when the cancel overtakes the request.  The panel of a
  program that ended (its `PID` is gone) closes by itself within a second
  or two.  Test: unit `t_FilePanelServer.m`.
- **S-PLAT-715** When the application quits, the panels close, every
  waiting caller gets Cancel before the connection goes, and the name is
  given up.  Test: unit `t_FilePanelServer.m`.
- **S-PLAT-716** Each request gets a panel of its own (the toolkit's
  shared panel shows one request at a time), of the class the theme picks:
  an open panel for `Open` (files, and folders with `CanChooseFolders`),
  one for `ChooseFolder` that takes folders only, a save panel for `Save`
  with `Name` in its name field; `File` opens its folder with it chosen,
  `Folder` otherwise, the home folder without either.  `Title` and
  `Prompt` replace the panel's own.  The filters are a "Show:" pop-up at
  the current filter; the panel lists the names one of its glob patterns
  matches (`*`, `?`, `[...]`, letter case ignored), folders always, and a
  filter without patterns lists everything.  A MIME type of a filter adds
  the patterns of its extensions from the system's `mime.types` (read once,
  off the main thread; `type/*` takes the whole family); an unknown type
  adds none.  An open panel also gets a filter of plain `*.ext` patterns as
  its file types; a save panel does not, so the name typed is never
  changed.  A save panel always asks before it replaces a file, whatever
  `ConfirmOverwrite` says (the toolkit's panel cannot leave the question
  out).  Test: unit `t_FilePanelServer.m` (filters), Shell/t_FilePanels.m.
- **S-PLAT-717** The panel opens centered on the program's window
  (`ParentWindow`), on the screen, and transient for it, so the window
  manager keeps it above that window.  The window's place is read from the
  X server, so this holds with no window manager running.  Without a
  parent, or with one the program has not shown yet, it opens centered on
  the screen.  The application comes to the front with it.  It does not
  block the application nor other panels: no modal loop runs for it.  The
  program's `Choices` are rows under the filter: a pop-up per choice with
  options, a checkbox per choice without, at their defaults; the reply
  carries what they show when the panel closes.  Escape and Cancel answer
  Cancel; the window's close button too.  Test: Shell/t_FilePanels.m (an X
  window as the parent, shown and not shown; the old application has no
  such service and dashes).
- **S-PLAT-720** The same panels for programs that ask only through the
  desktop portal: the application serves `org.freedesktop.portal.Desktop`,
  object `/org/freedesktop/portal/desktop`, interface
  `org.freedesktop.portal.FileChooser` on the session bus, using only what
  minibus's bus library implements.  It serves nothing else of the portal:
  no other interface and no introspection.  When the name has an owner
  already (a portal of another process), that owner keeps it and the
  application goes on without it; nothing in the environment of launched
  programs sends them to the portal (S-SHELL-103).  Test: unit
  `rewrite/Tests/Platform/t_FileChooserPortal.m` (against minibus where it
  is installed, else the system's bus daemon).
- **S-PLAT-721** `OpenFile`, `SaveFile` and `SaveFiles` (parent window,
  title, options) answer at once with the request's object path,
  `/org/freedesktop/portal/desktop/request/SENDER/TOKEN`, SENDER the
  caller's unique name without its colon and with dots as underscores,
  TOKEN its `handle_token` (one of its own when that is missing or not a
  valid path element).  The call becomes a file panel request (S-PLAT-711):
  `OpenFile` opens (`multiple`, `directory` chooses folders), `SaveFile`
  saves (`current_name`, `current_file`), `SaveFiles` chooses a folder for
  the named `files`; `current_folder`, `accept_label` as the prompt,
  `filters` (globs and MIME types) with `current_filter` (added when it is
  not in the list), `choices`, and `x11:HEX` as the parent window.  A call
  without its three arguments gets an error.
- **S-PLAT-722** The answer is the `Response` signal of
  `org.freedesktop.portal.Request` on that object, sent to the caller:
  0 with `uris` (file URIs, bytes escaped), `choices` and `current_filter`
  when chosen; 1 when cancelled; 2 when there is no panel to show.  `uris`
  is always there, empty when nothing was chosen, because toolkits read it
  without asking.  For `SaveFiles` the URIs are the named files in the
  chosen folder, names with a slash left out.
- **S-PLAT-723** `org.freedesktop.DBus.Properties` `Get` and `GetAll` answer
  the interface's `version`, 4, which toolkits read before using it.
- **S-PLAT-724** `Close` on a request's object closes its panel; no
  `Response` follows.  When the application quits, the open requests
  close the same way and the name is given up.
- **S-PLAT-725** The request is turned into a panel request off the main
  thread (a MIME type reads the system's table); the panel then opens as
  any other (S-PLAT-716, S-PLAT-717).  Verified by hand with GTK 3
  (`GtkFileChooserNative` with `GTK_USE_PORTAL=1`) and GTK 4
  (`GtkFileDialog` with `GDK_DEBUG=portals`): open, save and cancel.

The `wopen` command opens paths from a shell in the running application,
through the request of S-PLAT-704 (`application:openFile:` to the
Distributed Objects name `Workspace` of this host, which both applications
serve).  Observed of the shipping command: it opens only its first
argument, takes a relative path from the shell's folder (an empty one is
that folder), prints nothing in any case (no usage for `--help`, no word
for a missing path or when no application runs) and always exits 0.

- **S-PLAT-730** `wopen [--] path ...` opens every path named, in order, as
  a double click opens it (a folder in its window, a document in its
  application, an application started).  A relative path is taken from the
  shell's current folder and cleaned up (`.` and `..`); an empty argument
  is that folder.  An argument of the form `scheme://...` goes to the
  application as it is, which opens the address (S-NET-206).  Decision:
  every argument is opened, not only the first.  Cards: none.  Test: unit
  `rewrite/Tests/Tools/t_OpenCommand.m`, Shell/t_WopenCommand.m.
- **S-PLAT-731** `-h` and `--help` print the usage on the standard output
  and exit 0; without a path the usage goes to the error output and the
  status is 1; another word starting with `-` before `--` is an unknown
  option: it is named with the usage, nothing is opened, status 1.  The
  application is not looked for in any of these cases.  Decision: the
  shipping command has no usage and succeeds.  Cards: none.  Test: unit
  `rewrite/Tests/Tools/t_OpenCommand.m`.
- **S-PLAT-732** A path that does not exist is named on the error output
  (`wopen: <path>: No such file or directory`) and makes the status 1; the
  other paths are opened all the same.  A request the application refuses
  (`wopen: <path>: Workspace did not accept it`) makes the status 1 too.
  An application that does not answer within 20 seconds ends the command
  with `Workspace did not answer`, status 1, so a hung application never
  hangs the shell.  Decision: the shipping command says nothing.  Cards:
  none.  Test: unit `rewrite/Tests/Tools/t_OpenCommand.m`,
  Shell/t_WopenCommand.m (missing path; dashed on the old app).
- **S-PLAT-733** When no application serves the name, the command says
  `wopen: Workspace is not running` once and exits 1.  Cards: none.  Test:
  unit `rewrite/Tests/Tools/t_OpenCommand.m`.
- **S-PLAT-734** The command is built in `rewrite/Tools` and installed into
  the System tools folder as `wopen`, the shipping application's copy's
  path, as eject and umount are (S-DESK-043): the two copies send the same
  request to the same name, so either serves either application, and
  whichever was installed last is the one scripts run.  `dsutil`
  (S-VIEW-390) is installed the same way.  Cards: none.  Test: an install
  check.

## 3.9 Windows stubs (8xx)

- **S-PLAT-801** On Windows the same interfaces exist and answer as follows,
  and are never reached through a different code path in other parts of the
  application:
  - No X11: every window query, strut, animation, full screen, activation and
    pointer-ownership call answers "none", NO or empty; a window's spatial
    path object only keeps the path; the birth animation is off.
  - Global shortcuts are inert: key grabs answer no, so the manager does not
    start and reports that it is not running (S-SHELL-223, S-PLAT-404).
  - Process exit is found by polling process handles from a timer on the main
    thread; children and process names are not tracked.
  - Names use the wide-character system calls (the file-system name encoding
    is UTF-16); there are no symbolic links, permissions or elevation; Get
    Info hides the Unix facts and Locked is refused; deferred removal of move
    sources always keeps the sources; the kernel copy call and the data
    copier's special path are not used; the drag cursors carry their badges
    themselves, since a cursor cannot be read back to draw on.
  - Volume unmount of FUSE and image mounts reports "no such process".
  Cards: Q-B-0036, Q-B-0050, Q-B-0259, Q-C-0156, Q-C-0137, Q-A-0137,
  Q-A-0117, Q-A-0095, Q-A-0070, Q-A-0155.  Test: unit `rewrite/Tests/Platform/t_Stubs.m`.
- **S-PLAT-802** A stub never raises and never blocks.  The interface of a
  stub is identical to the real module's, so no caller is conditional on the
  system.  Cards: none.  Test: unit `rewrite/Tests/Platform/t_Stubs.m`.

## 3.10 Platform design notes

1. The module is one place: the X11 facts (atoms, messages, shape) are
   written once; the rest of the application sees typed requests ("make this
   window full screen", "reserve this edge", "animate this window into that
   rectangle").  The current `GWX11WindowManager` API is a good starting
   shape (PLAN 7, item 6), written afresh.
2. Every external-cause rule (S-PLAT-004 to S-PLAT-006, S-PLAT-101 to
   S-PLAT-105, S-PLAT-204, S-PLAT-301 to S-PLAT-310, S-PLAT-401, S-PLAT-503)
   keeps its card id in the name of its policy function and has a
   black-box test written against an Xvfb session with a minimal
   EWMH-speaking window manager, plus the real window manager when
   available.
3. Mount handling is a pipeline: table reader, differ (appeared,
   disappeared, changed), view model.  The old code had the polling, the diff
   and the display in the same class.  Keep the differ pure.
4. The volume layer talks to the platform tools through one interface (the
   Disk Arbitration shape).  Linux and the BSDs implement it over the mount
   table and the unmount routes of S-PLAT-606; the arbitration daemon's own
   helper is an implementation on the one system that has it.
5. One bus connection and one Distributed Objects registration, both
   served from the run loop in the common modes, each with its one-way entry
   points listed in 3.8.  Nothing is ever polled for.

---

# Part 4. Cards, decisions and test needs

## 4.1 Cards covered and left out

Covered here:

- Operations: Q-A-0060 to Q-A-0126 and Q-A-0330 to Q-A-0339.
- Inspector: Q-A-0063 to Q-A-0085, and Q-B-0021 (S-INSP-002).
- Platform: Q-A-0267, Q-A-0268, Q-A-0284, Q-A-0321 to Q-A-0327; Q-B-0001,
  Q-B-0022 to Q-B-0026, Q-B-0036, Q-B-0045, Q-B-0050, Q-B-0053,
  Q-B-0061 to Q-B-0065, Q-B-0105 to Q-B-0108, Q-B-0117 to Q-B-0120,
  Q-B-0124, Q-B-0128, Q-B-0139, Q-B-0150, Q-B-0151, Q-B-0162 to Q-B-0164,
  Q-B-0180 to Q-B-0185, Q-B-0198, Q-B-0210, Q-B-0212 to Q-B-0219,
  Q-B-0221 to Q-B-0227, Q-B-0231, Q-B-0234, Q-B-0235, Q-B-0239,
  Q-B-0247 to Q-B-0261; Q-C-0038 to Q-C-0040, Q-C-0066, Q-C-0068,
  Q-C-0071, Q-C-0072, Q-C-0076, Q-C-0097 to Q-C-0103, Q-C-0133 to
  Q-C-0137, Q-C-0146 to Q-C-0158, Q-C-0161 to Q-C-0166, Q-C-0206.

Left to other specs:

- Q-A-0004, Q-A-0005, Q-A-0040: the modal helper (Core and Shell).
- Q-A-0042 to Q-A-0059: services helpers.
- Q-A-0144 to Q-A-0158: drag details (Views).
- Q-A-0294: thumbnail store.
- Q-A-0309 to Q-A-0317: file watcher.
- Q-B-0043, Q-B-0103: animations of the views.
- Q-B-0092 to Q-B-0099: menu and command validation.
- Q-B-0112: About panel.
- Q-B-0128 to Q-B-0131: Dock magnification (Q-B-0128 is covered only for its
  window-property part).
- Q-C-0188 to Q-C-0197: writing disk images to devices.
- Q-C-0224 to Q-C-0233: network mounts.

## 4.2 Decided and open questions

Decided (2026-12-16, recorded in the rules):

- The Trash is called "Trash" everywhere.
- The ACL section of the Info window is dropped.
- The undo history keeps 20 levels, with identity checks before it acts,
  and does not survive a restart.
- Creating a link is undoable like make alias; the old application left it
  out (S-OPS-502).
- An Option-drag into the folder the items are in makes duplicates, as
  Finder does; the old application refused it (S-OPS-006).
- The startup id offered by `FileManager1` calls is ignored.
- The `FSRef` variants of the 10.5 calls are not offered; only the path
  variants are.

Open (genuine product decisions):

1. Whether each volume gets its own Trash (the freedesktop per-volume
   Trash folders) or everything goes to the home Trash.
2. Whether titles count every entry of a folder tree or only the items a
   user sees.
3. Put Back when the original folder is gone: disable the command, or
   alert, or recreate the folder.
4. Option-Get Info summary, applying permissions to enclosed items, and
   editing several items at once (the live Inspector is S-INSP-501).
5. The Disk Arbitration back end on Linux and Windows volumes.

## 4.3 Test needs

The protocol and fixtures that would turn the "Test: missing" rules into
contract tests:

- Answering a modal panel by button title, for conflict, error, confirm and
  authenticate panels.
- A root-owned fixture tree (a helper run with elevated rights).
- A device whose flush can be delayed, to measure S-OPS-801.
- Commands to set and read a comment and a lock flag.
- X11 fixtures: a scripted window manager or `xprop`/`xdotool` access to
  properties, strut values and the client list.
- A Windows build of the stubs.

---

# Part 5. Aliases

Status: draft 1, 2026-12-16 (task T-026).  Written clean room from the
cards Q-A-0127 to Q-A-0138, `Items/t_Alias.m` and the public descriptions
of the alias record, the resource fork and the Finder information.

Purpose.  An alias is a small file that leads to another item and still
finds it after the item was moved.  The aliases written here are the ones
Finder writes and resolves, and the ones Finder writes are read here; a
symbolic link counts as an alias wherever the user meets one (Kind, Show
Original, the badge).  Rule ids are S-ALIAS-NNN: 0xx the file, 1xx
resolution, 2xx the commands.

## 5.1 The alias file (0xx)

- **S-ALIAS-001** A file is an alias only when its Finder information says
  so (the alias flag, from the extended attribute or the `._` sidecar) and
  it is a regular file.  A data fork that looks like a record does not make
  a file an alias.  Cards: Q-A-0135.  Test: unit `rewrite/Tests/Core/t_Alias.m`.
- **S-ALIAS-002** An alias is written as metadata: an empty data fork, the
  Finder information as the extended attribute `com.apple.FinderInfo` and
  the resource fork as `com.apple.ResourceFork` (under `user.` on Linux, in
  the user namespace on FreeBSD).  Where the system or the file system
  refuses either attribute, both go into a `._` sidecar in AppleDouble form
  (entry 9 the Finder information, entry 2 the fork) and no attribute is
  left behind.  Cards: Q-A-0132.  Test: Items/t_Alias.m.
- **S-ALIAS-003** The Finder information is 32 bytes: type `alis` (`fdrp`
  for an alias of a folder, as the Finder writes it), creator `MACS`, flags 0x8400 (alias and custom icon), everything else zero, so
  the has-been-inited bit stays clear and Finder looks at the file itself.
  Cards: Q-A-0131.  Test: Items/t_Alias.m (type).
- **S-ALIAS-004** The resource fork holds exactly one resource, type
  `alis`, id 0, without a name: the record.  The fork has the standard
  layout: a 16-byte header (data at 256, map behind the data), the
  resource as a 4-byte length and its bytes, and a map with one type and
  one reference.  A reader takes the `alis` resource with id 0, else the
  first `alis` resource.  Cards: Q-A-0130.  Test: Items/t_Alias.m (first
  resource).
- **S-ALIAS-005** The record is a version 2 alias record: creator 0, its
  own length, version 2, kind (0 file, 1 folder), the volume name (at most
  27 bytes), volume date 0, file system `H+`, drive type 0, the parent's
  id, the target's name (at most 63 bytes), the target's id, creation date
  0, type and creator 0, both folder levels 0xFFFF, then 10 reserved bytes
  and from offset 150 the tags, each a 2-byte tag, a 2-byte length and the
  bytes padded to even, ended by 0xFFFF and length 0.  The tags are written
  in the order 0 (parent name), 1 (id path), 2 (colon path, volume name
  first), 14 (target name in UTF-16), 15 (volume name in UTF-16), 18 (path)
  and 19 (mount point).  Short names are in the Finder encoding, with a
  colon in a name written as a slash.  A reader takes version 2 records
  only, and any tag order.  Cards: Q-A-0127.  Test: Items/t_Alias.m
  (length, version, tags).
- **S-ALIAS-006** Tag 18 holds the path relative to the mount point of
  the volume the target is on: on the startup volume (mount point `/`)
  without a leading slash, on any other volume with one.  Tag 19 holds the
  mount point, the topmost folder above the target on the same device.  The
  absolute path is the mount point joined with tag 18.  The volume name is
  "System Disk" for `/`, else the mount point's last component.  Cards:
  Q-A-0128.  Test: Items/t_Alias.m.
- **S-ALIAS-007** On an HFS or HFS Plus volume the ids of the target and
  of its folder are the low 32 bits of their inode numbers, which there are
  the catalog ids; on any other volume, and when the item cannot be
  examined, they are zero, since another system resolves by them as
  catalog ids and an inode number means nothing there (user decision,
  2026-12-20).  Tag 1 holds the folder's id and the target's id, both
  big-endian.  Cards: Q-A-0129, Q-A-0134.  Test: Core/t_Alias.m (record).
- **S-ALIAS-008** An alias is named after its original: "name alias" in
  front of the extension of a file ("report alias.txt"), after the whole
  name of a folder ("Projects alias"); a name starting with a dot has no
  extension.  When the name is taken: "name alias 2", "name alias 3" and
  so on.  Cards: none.  Test: Items/t_Alias.m (the alias next to the
  original).

## 5.2 Resolution (1xx)

- **S-ALIAS-101** Path first: whatever is at the absolute path of
  S-ALIAS-006 is the original.  Only when nothing is there and the record
  holds a target id, the original is searched for: below each surviving
  folder above the old path, innermost first, at most three levels deep
  each, never below `/`, never across a mount point, and at most 10000
  entries in all; a match has the same id and the same kind (folder or
  not).  Without an id nothing is guessed and the alias is unresolved.
  Cards: Q-A-0133, Q-A-0134.  Test: unit `rewrite/Tests/Core/t_Alias.m` and `rewrite/Tests/Core/t_AliasSearch.m`.
- **S-ALIAS-102** The original of a symbolic link is its target, a
  relative target taken from the link's folder.  For aliases and links
  alike the original exists or there is none.  Cards: Q-A-0136.  Test: unit `rewrite/Tests/Core/t_Alias.m`.

## 5.3 Commands (2xx)

- **S-ALIAS-201** File > Make Alias (Command-L), also in the context menu
  of items, makes one alias per selected item next to the original (named
  per S-ALIAS-008).  It is enabled with a selection in a folder that can be
  written.  The aliases are made by the operation engine as one operation
  of kind "make alias" per folder (S-OPS-311): one item each, no byte
  progress, titles "Preparing to make aliases...", "Making an alias of
  "x"", "Making aliases of 2 of 5 items".  An item that fails asks the
  ordinary error question (S-OPS-109).  When the operation has ended, the
  new aliases are selected in the window the command came from (a viewer
  showing their folder, or the desktop for the Desktop folder) as soon as
  that window lists them, for at most two seconds.  Cards: Q-A-0138.  Test:
  Items/t_Alias.m.
- **S-ALIAS-202** Make Alias is undoable: "Undo Make Alias of "x"" moves
  the aliases to the Trash (S-OPS-504) and Redo makes them again under the
  same names when those are free.  Cards: Q-A-0138.  Test: unit `rewrite/Tests/Core/t_Alias.m`.
- **S-ALIAS-203** A drop with Command and Option makes aliases of the
  dragged items in the destination folder, through the same operation;
  Command alone keeps making symbolic links (S-CORE-088).  Cards: none.
  Test: unit `rewrite/Tests/Workspace/t_ItemCollection.m`.
- **S-ALIAS-204** Opening an alias opens its original: a folder as a
  folder (in place in a browsing window, in a window of its own from a
  spatial one), anything else as the item itself would be opened.  An
  alias without an original shows the alert "The alias "x" could not be
  opened, because the original item cannot be found." and nothing else
  happens.  Cards: none.  Test: unit `rewrite/Tests/Workspace/t_AliasCommands.m`.
- **S-ALIAS-205** File > Show Original (Command-R), also in the context
  menu, is enabled for exactly one selected alias or symbolic link, also
  when its original is gone, so the command can say so.  It shows the
  original selected in a window of its folder (the folder's own window, or
  the browsing window itself; an original in the Desktop folder is selected
  on the desktop); without an original it shows the alert "The
  original of "x" could not be found.".  Cards: Q-A-0136.  Test: unit `rewrite/Tests/Workspace/t_AliasCommands.m` and `rewrite/Tests/Core/t_Alias.m`.
- **S-ALIAS-206** The icon of an alias or a symbolic link is the icon its
  name and kind would have, with a small curved arrow on its lower left
  corner.  The Info window shows Kind "Alias" and the Original row
  (S-INSP-102): the resolved path of an alias, empty when it has none.
  Cards: none.  Test: unit `rewrite/Tests/Core/t_Alias.m`.

## 5.4 Cards covered and left out

Covered: Q-A-0128 to Q-A-0136, Q-A-0138.  Q-A-0127 is covered only for
the classic record: the 10.6 bookmark form is read (FSNAlias, the one
reader) but never written (GWAlias, the one writer).  Left out: Q-A-0137 (Windows calls; the
rewrite has no Windows build yet) and the alias icon resource (the custom
icon flag of S-ALIAS-003 is set as Finder expects, but no icon is stored,
so Finder shows its generic alias icon).
