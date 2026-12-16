# Workspace rewrite plan (BSD-2-Clause, under half the code)

Status: decisions taken 2026-12-16 (section 10); ready for P1.  The
licensing steps below are an engineering process that makes a clean origin
easy to show.  No separate legal review is planned (decision 5).

## 1. Short answer

Yes, a functional equivalent in less than 50% of today's code looks
reachable, with a target of about 47% (80.5k of 172.7k lines, GWMetadata
left out of scope by decision 1).  The margin is thin, so it has to be
planned for.  The savings are not spread evenly:

- **Inherited core (item views, viewer windows, desktop, app shell):** about
  3x smaller.  Today the icon, list and column views each carry their own
  copy of selection, drag and drop, rename, type-ahead and the
  container-protocol plumbing.  About 35 identical container methods are
  implemented three times over (section 2.3).
- **Our recent subsystems (.DS_Store, ISO write, network, cloud, Look
  Inside):** already lean.  They are reused almost 1:1 and shrink only where
  they glue onto the old architecture.
- **Scope:** GWMetadata (21.5k lines) stays as it is, outside the rewrite,
  and DBKit is replaced by SQLite (section 10).

## 2. Baseline (measured at 30a73c76)

### 2.1 Size

The counts below are product code in `.m`, `.h` and `.c` files, excluding
`Tests/`.

| Subproject | Lines |
|---|---:|
| Workspace (app) | 93,534 |
| FSNode | 42,882 |
| GWMetadata | 21,515 |
| Operation | 9,755 |
| Tools | 9,673 |
| Inspector | 4,265 |
| DBKit | 3,849 |
| DSStore | 3,652 |
| Cloud/Git context menus | 5,030 |
| **Total** | **~194,000** |
| Tests (ObjC) | 54,126 |

The Workspace app breaks down as follows:

| Area | Lines |
|---|---:|
| top level (app delegate, menus, opening, volumes, services, X11, DBus) | 30.7k |
| FileViewer | 21.9k |
| Desktop + Dock | 16.3k |
| Finder (search) | 5.8k |
| Network | 5.0k |
| Preferences | 3.2k |
| Look Inside | 3.1k |
| ISO write | 3.0k |
| Dialogs | 1.7k |
| View options | 1.7k |
| Thumbnailer + History | 1.1k |

### 2.2 Provenance

The classification goes by file header:

| Class | Files | Lines |
|---|---:|---:|
| SPDX / Simon Peter header ("ours") | 445 | 90,156 |
| FSF / Sersale / GPL header ("inherited") | 212 | 93,294 |
| no header | 24 | 10,705 |

Within the inherited files, `git blame -w` attributes **61,466 lines to the
root import commits** and **31,829 to later commits**.  Two caveats:

- The root import (`3835051e`, `c816afdd`, `2113dea3`) also contains
  Gershwin's own pre-repository work, such as DSStore, AppImage icons and
  ISO write.  "From the root commit" therefore does not mean "GPL".  The
  header and the origin file decide.
- Lines added later inside an inherited file are ours in authorship, but
  they are entangled with GPL code.  They are reused as **ideas and
  specifications**, not copied, unless they form a self-contained function.

**Moved code (upper bound).** Up to about 2,480 lines inside SPDX-headed
files trace back, by `git blame -C -C -M`, to FSF-headed files.  These are
mostly splits out of `Workspace.m` and `Dock.m`:

- `WorkspaceMenus.m`: 458 lines
- `Dock+Dragging.m`: 423
- `WorkspaceVolumes.m`: 228
- `Dock+Miniatures.m`: 161
- `fswatcher-descriptor.m`: 95
- and others

These files are **not** reusable as-is despite their header.  The full
lists are in `provenance-moved-lines.tsv` and
`provenance-inherited-files.tsv`, next to this file.

**Other contributors.** Besides probonopd there are other committers:
mrtonik, Joe Maloney, wainohito, pkgdemon/pkdemon, Nick Ermakov.  Joe
Maloney's lines may be reused as they are.  The lines of the others are
rewritten clean-room (decision 4).

**Resources.** 410 resource files (`.tiff`, `.png`, `.gorm`, `.strings`,
`.plist`), including 10 Gorm files, need the same audit.  Inherited
translations and icons are GPL too.

### 2.3 Duplication in the inherited core

`FSNIconsView`, `FSNListView` and `FSNBrowser` each implement the same 35
selectors.  Examples:

- rep lookup: `repOfSubnode:`, `repOfSubnodePath:`
- adding and removing reps: `addRepForSubnode:`, `removeRepOfSubnode:`
- selection: `selectReps:`, `selectRepsOfPaths:`, `unselectOtherReps:`
- file system changes: `nodeContentsWillChange:` / `nodeContentsDidChange:`,
  `watchedPathChanged:`
- file operations: `involvedByFileOperation:`
- paste: `validatePasteOfFilenames:`
- rename: `nameEditorForRenamingRep:`, `controlTextDidEndEditing:`
- events: `keyDown:`, `mouseDown:`
- show type: `setShowType:`, `setExtendedShowType:`
- loading: `reloadFromNode:`, `unloadFromNode:`
- and more

77 selectors appear in two or more of the item-view classes (adding the
browser column and matrix, the desktop view and the Dock).  Other
duplication:

- `GWViewer` and `GWSpatialViewer` duplicate most window behaviour on top of
  `GWViewerBase`.
- The X11 window id lookup (`windowDevice:`) is open-coded about 10 times.
- Menu validation in `Workspace.m` is one long if-chain.

### 2.4 Tests

| Layer | Count |
|---|---|
| ObjC test files (`t_*.m`) | 401 |
| PASS assertions | 5,327 |
| `.uitest` GUI scripts | 20 |
| Python GUI tests (`Tools/uitest/tests`) | 36 |

**Most ObjC tests are white-box.** 113 files `#include` a `.m` under test,
and 132 include, subclass or poke into internals.  Most of the rest link the
frameworks and call internal classes by name (`FSNIconsView`, `GWViewer`,
and so on).  **They cannot run against a rewrite.**  The exceptions are the
file-format and interop tests (DSStore, aliases, AppleDouble, Finder 10.6
fixtures) and the tests of pure-logic files we wrote (geometry, placement,
key maps).  Those move with their code.

**Consequence:** the safety net for the rewrite must be built first, as
**black-box contract tests** that drive a running app through a protocol.
See section 4.

**Specification material that already exists:**

- `Documentation/FEATURES.md`: Finder feature matrix with verification level
- `Documentation/interop/*.md`: assertion lists, evidence, referee run
  against a real Finder 10.6.8
- `INTEROP_*.md`

## 3. Licensing guardrails (clean room)

1. **Two roles, kept apart.**
   - *Spec writers* may read GPL code.  They write behaviour specs and quirk
     cards in prose: what, when, why.  They never write code or pseudo-code
     copied from it.
   - *Implementers* (most subagents) get only: the spec, files cleared as
     ours, public GNUstep/AppKit/EWMH/freedesktop documentation and headers,
     and our tests.  They are never given inherited files.  The task card
     says so, and the agent prompt lists the allowed paths.
2. **The reuse whitelist** (`rewrite/REUSE.txt`) is generated by the
   provenance audit (phase P1).  A file is on it only if all of these hold:
   - it has an SPDX header;
   - fewer than 5 lines trace to FSF-headed origins by `blame -C -C -M`
     (those lines are rewritten);
   - no lines by mrtonik, wainohito, pkgdemon/pkdemon or Nick Ermakov
     remain (those are rewritten first); lines by probonopd and Joe Maloney
     are fine.
   CI fails if `rewrite/` includes, copies or `#import`s anything outside
   `rewrite/` and the whitelist.
3. **APIs and formats are free to match.** That covers the documented
   AppKit/GNUstep API, the EWMH and freedesktop specs, the .DS_Store,
   AppleDouble and alias formats, the DO and DBus interface names, and the
   defaults keys.  None of the inherited implementation, comments,
   identifiers or structure is copied.
4. **A similarity check runs in CI.** A token-based clone check (for
   example `jscpd`, or a small winnowing script) compares `rewrite/` with
   the inherited files and fails above a small threshold.  This is evidence,
   not proof.  It catches accidents.
5. **Header for every new file:** `SPDX-License-Identifier: BSD-2-Clause`,
   `Copyright (c) 2026 Simon Peter`.  The rewrite tree is BSD-2-Clause only.
   Reused files carry their dual header, which permits BSD-2-Clause.
6. **Linking:** GNUstep base, gui and back are LGPL, which a BSD
   application can link.  Optional dependencies (poppler-utils,
   libarchive, sqlite) have their licences checked in P0.
7. **Public 10.4-10.6 API shapes may be reimplemented** (section 7.2): class,
   function and constant names, signatures and documented semantics, taken
   from the public reference documentation only.  No vendor code is
   copied: no sample code, SDK header bodies or open-source releases,
   unless the licence explicitly permits it and is compatible with
   distributing the tree as BSD-2-Clause.  The source used for each
   reimplemented API is cited in the header comment: the name of the
   documentation page, never a copied text block.

## 4. Safety net before the rewrite (requirement a)

### 4.1 Quirk inventory

**Output:** `Documentation/rewrite/quirks.md`, one card per quirk.  The
cards come from a systematic, comment-by-comment pass over all product code
(inherited and ours).  It looks for comments that encode a lesson.  Today
these match "used to" about 35 times, "otherwise" 111, "instead of" 120,
"because" 65, "never" 334 and "must" 217, plus "workaround", "flicker",
"race", "crash" and the names libs-gui, libs-back, WindowManager, Menu and
Eau.

Each card holds:

| Field | Content |
|---|---|
| ID | Q-0001 ... |
| Area | FolderModel / IconView / Desktop / Dock / X11 / Finder-interop / ... |
| Location | file:line in the old code (for spec writers only) |
| Behaviour | the observable rule, in one or two sentences |
| Cause | `ours` (our bug) / `gnustep` (base, gui, back) / `wm` / `menu` / `eau` / `x11` / `finder-spec` (Finder 10.6.8's real behaviour) / `os` (Linux, FreeBSD, OpenBSD differences) |
| Root fix | where the real fix belongs; see 5 |
| Test | the contract test ID that pins it, or "missing" |
| Decision | carry / fix-at-root / drop (with reason) |

Recent examples, all from this repository:

- the scroller autohide fit slack at fractional scale factors;
- Inter Medium plate metrics and the default-theme colours (white on
  white);
- the name-plate descender margin;
- one cut observer per icon making window close O(n²);
- full screen asked of the WindowManager instead of resizing the window;
- `windowNumberAtPoint` being a stub in the X11 backend;
- the restack ping-pong between Dock and Menu;
- the `.` records in the parent store (`finder-spec`).

### 4.2 Workspace Test Protocol (WTP)

The existing `WorkspaceUITesting` DO protocol (16 methods, enabled with
`-d`) is extended into a **stable, versioned, implementation-neutral
protocol** that both apps implement.  It is defined as a header in
`Tests/Contract/WTP.h`, BSD-licensed and written fresh.

| Kind | Examples |
|---|---|
| Queries | windows (kind, folder, frame, view type, full screen); items in a window (name, frame, label, selected, dimmed, plate rect); scroller visibility; menu items (title, enabled, state, key equivalent); Dock tiles; desktop icons and their positions; open operations and their progress |
| Commands | open folder; select items; perform a menu command by its English path; type keys; drag item A to target B; resize a window; set a view type; cut, copy, paste; rename; and **wait-for-idle** (the run loop and operations settled), so tests never sleep |
| Fixtures | point the app at a scratch HOME and a scratch volume; freeze time; fixed fonts and theme |

Contract tests are ObjectTesting tools in `Tests/Contract/<Area>/`.  They
run against a binary chosen by `WTP_APP=old|new` and are written against
the **old app first**, so they are green before an area is rewritten.

### 4.3 Other black-box layers

- **File effects:** the same scenario on both apps, then a byte-compare of
  the `.DS_Store`, AppleDouble and xattrs written.  The existing Finder
  10.6 fixtures stay the oracle.
- **Pixel goldens:** Xvfb at 800x600, Inter, GSScaleFactor 1.0 and 1.2,
  default theme and Eau.  Screenshots per scenario are compared by a
  perceptual diff with a tolerance mask.  This follows the
  `.claude/skills/pixel-tests` approach, extended to whole windows.
- **Performance:** see 6.3.
- **Edge cases:** a corpus in `Tests/Fixtures/corpus/`:
  - 10k and 100k entries;
  - names that are not UTF-8, very long, RTL or with combining marks;
  - symlink loops, unreadable folders, files vanishing mid-listing;
  - full disk, FUSE that hangs, removable media pulled mid-copy;
  - read-only mounts, sparse files, 0-byte files.

### 4.4 Gate

A rewrite area may start only when all of these are true:

- every quirk card in the area has a test, or an explicit "drop" decision;
- the contract tests of the area pass on the old app 3 times in a row on
  CI, so they are not flaky;
- perf baselines for the area are recorded.

Coverage is tracked in `Documentation/rewrite/coverage.md`, area by area.

## 5. Root causes before workarounds (requirement b)

The rule is that **no workaround enters `rewrite/` without a quirk ID** and
a recorded answer to "why not at the root?".  For each card, try in order:

1. **Design it away in the new architecture.** This is the most common
   case, because many quirks exist only because of the old structure.
   - Per-icon observers: the shared FolderModel posts once, and the view
     redraws.
   - Validation drift between the three views: one selection and command
     model.
   - Spatial vs browsing double paths: one window class with a policy.
   - Polling timers: events from fswatcher, the run loop and DBus.
   - Implicit states: explicit state machines; several exist already and
     are reusable, such as `FSNRenameController` and the global shortcuts
     lifecycle.
2. **Isolate it when the cause lies outside Workspace** (libs-back,
   libs-gui, WindowManager, Menu, Eau).  By decision 3 the rewrite changes
   only this repository, so these stay workarounds, but never inline:
   - each lives in the Platform layer, or one named policy function, with
     its quirk ID in a comment (`/* Q-0123: libs-back findWindowAt is a
     stub */`) and a test that pins the behaviour;
   - the card carries a short bug report draft (symptom, reproduction,
     suspected root, proposed fix) in `Documentation/rewrite/upstream.md`,
     for you to hand to whoever maintains that component;
   - a CI check lists all open external workarounds, so they stay visible
     and can be deleted once the component is fixed.

   Candidates already known:
   - `windowNumberAtPoint` / `findWindowAt` stubs in libs-back;
   - the scroller autohide slack in libs-gui;
   - the control glyph shown as "^" in Menu;
   - the restack and threading issues.
3. **Keep it, isolated, when it is the spec.** Finder format behaviour,
   EWMH reality across window managers, OS differences.  It lives in a
   small, named policy function with its test, not inline.
4. **Never inherit a bug of the old app.**  A test states the correct
   behaviour, never the buggy one.  Where the old app gets it wrong, the
   assertion is `WTP_PASS_FIXED` (`Tests/Contract/WTPExpect.h`): an expected
   failure against the old app, a hard failure against the new one.  So the
   bug is caught, documented by its quirk ID, and the rewrite cannot pass
   while it still has it.

## 6. Running both versions side by side (requirement c)

### 6.0 Branches

All rewrite work lives on the `rewrite` branch: this plan and its audits,
the quirk cards, `Tools/ab`, `Tests/Contract`, the test protocol server in
the old app and later `rewrite/` itself.  `dev` carries only the shipping
app.  A bug the contract tests find in the old app is fixed on `dev` with
its own test, and `dev` is merged into `rewrite` regularly.  The commit
that moved the work off `dev` (99159f5e) is merged here with the `ours`
strategy, so later merges of `dev` keep these files.

### 6.1 Layout

```
./Workspace/            old app (unchanged, keeps shipping)
./FSNode/ ./Operation/ ...   old frameworks
./rewrite/
    Core/               BSD: FolderModel, Selection, Commands, Settings, Platform/X11
    Metadata/           reused DSStore + alias + AppleDouble + labels (whitelisted)
    Operations/         file operations engine + progress UI
    Workspace/          the new app (Workspace.app built as WorkspaceNext.app during A/B)
    Tools/              fswatcher, helpers (reused or rewritten)
    Tests/              unit tests of new code
./Tests/Contract/       black-box suites, run against both
./Tools/ab/             A/B runner, perf harness, pixel diff
```

- **Build:** the root `make` builds `rewrite/` only with
  `./configure --enable-rewrite`, as a separate SUBPROJECTS list.  It
  installs to SYSTEM as `WorkspaceNext.app`, with its own framework names
  (`GWCore.framework`, ...), so nothing collides with FSNode, Operation and
  the rest.
- **Single ownership:** both apps claim the desktop window, the Dock, the
  DO names and `org.freedesktop.FileManager1`, so **only one runs per X
  session**.  The A/B runner starts each in its own Xvfb, session bus and
  scratch HOME.  On a real machine a login-session preference picks
  which one runs; the default stays old.
- **Same user data on purpose:** both read and write the same defaults
  domain and on-disk metadata.  That is part of the test: a folder arranged
  in one must look the same in the other.  The runner works on copies for
  automated tests.

### 6.2 A/B runner (`Tools/ab/run`)

`ab run <suite> [--app old|new|both] [--scale 1.0,1.2] [--theme default,Eau]`

1. Runs the contract suites.
2. Diffs file effects.
3. Diffs pixel goldens.
4. Prints a parity table per area: pass/fail and pixel delta.

CI runs `--app old` (required green) and `--app new` (allowed to fail per
area until that area is marked "parity" in `coverage.md`; after that,
required).

### 6.3 Performance harness (`ab perf`)

The harness measures the same scenarios on both apps.  It takes the median
of 5 runs and records CPU time, wall time and peak RSS from
`/proc/<pid>/status` or `kvm`.  Scenarios:

- cold start to desktop icons drawn;
- open a 10k-item folder in each view;
- scroll it end to end;
- live resize 800 to 690 to 800 (scroller and relayout counts);
- Select All plus a Cut-dim redraw;
- close the window (the 10k-icon close test);
- copy 1k small files and 1 GB in 4 files;
- Get Info on 10k items;
- search across the corpus.

Results go to `Documentation/rewrite/perf.md`.  The rewrite must be no
worse than the old app by more than 5% in any scenario before parity.

## 7. Target architecture (how under 50% is reached)

No dependency on GNOME, GLib or GTK, at build or at run time: no gvfs or
`gio`, no libsecret or GNOME Keyring, no GIO-based helpers.  Where a
desktop service is needed, a plain tool (FUSE file systems such as sshfs
and smbnetfs) or a freedesktop D-Bus interface is used instead.

The principles: one model, many thin presentations; declarative commands;
one platform layer; reuse our proven pieces.

1. **FolderModel** (Core): one per folder path, shared by every window,
   view and the desktop showing it.
   - Owns the directory snapshot, sort, filter, hidden-file policy and
     metadata decoration (labels, badges, cut state).
   - Subscribes to fswatcher once and publishes diffs (inserted, removed,
     changed index sets).
   - Replaces `FSNodeRep` caches, per-view watchers and per-icon observers.
2. **SelectionModel and ItemCollectionController:** selection, type-ahead,
   keyboard navigation, rename session, drag source and drop target
   negotiation, spring-loading, Cut dimming.  Written **once**.
3. **Presentations** are layout and drawing only, each about 1-1.5k lines
   versus about 5k today: `IconLayout` (grid, free placement, arrange
   logically), `ListLayout` (columns, disclosure), `ColumnLayout` (browser
   columns), `DesktopLayout` (icon layout plus desktop rules), and Dock
   tiles.  Shared cell drawing (icon plus name plate) reuses
   `FSNNamePlate*` and `FSNTextCell` drawing where whitelisted.
4. **Commands through the responder chain** (see 7.2): each controller
   implements the actions it owns and validates them with
   `-validateUserInterfaceItem:`, as the 10.4-10.6 API intends.  A small
   static table only describes the menus (title, alternate title, key
   equivalent, action selector) for the menu bar, context menus, the
   toolbar and WTP.  This replaces the central `validateMenuItem:` if-chain
   and per-window `validateItem:`.
5. **ViewerWindowController:** one class.  The spatial or browsing policy
   is an object (sidebar, toolbar, path bar, navigation history, window
   per folder).  It persists window state through the Metadata layer
   (`bwsp`, `icvp`, `lsvp`, `vstl`).
6. **Platform/X11:** one module for EWMH: full screen, activation, frame
   extents, struts, icon geometry, close animation, pointer window, and
   the client list for the Dock.  It is the only file that includes Xlib.
   The current `GWX11WindowManager` has a clean, mostly-ours API that
   starts the design (subject to the whitelist).
7. **Metadata** (reuse): DSStore, aliases, AppleDouble, xattrs, labels,
   tags, comments.  Already ours, tested against Finder bytes.
8. **Operations** (mostly reuse): the engine and progress UI.  The new
   progress layout is already ours.  Replace the 4 inherited files.
9. **Services:** the FileManager1 DBus service and the DO services
   (`DockService`, `FileManagerDBusInterface`: reuse if whitelisted), the
   NSWorkspace bits, and WTP.
10. **Settings:** one typed settings object over NSUserDefaults with the
    same 216 keys.  It posts specific change notifications, so views don't
    re-read everything on `NSUserDefaultsDidChangeNotification`.

### 7.1 Size budget

| Area | Old (lines) | Target (lines) | How |
|---|---:|---:|---|
| Core model, selection, item controller, 3 layouts (FSNode views + model) | 42.9k | 14.0k | written once, not three times |
| Viewer windows (FileViewer) | 21.9k | 8.0k | one controller plus a policy |
| Desktop + Dock | 16.3k | 8.0k | Desktop = icon layout; Dock tiles share cell drawing |
| App shell, menus, opening, volumes, X11, DBus (Workspace top level) | 30.7k | 12.0k | CommandRegistry, one platform layer |
| Search (Finder modules) | 5.8k | 2.5k | data-driven criteria rows |
| Inspector | 4.3k | 3.0k | ours, trimmed |
| Preferences + View options + Dialogs | 6.6k | 3.5k | generated from Settings descriptions |
| Look Inside | 3.1k | 2.5k | ours, trimmed |
| Network | 5.0k | 4.0k | ours, reuse |
| ISO write | 3.0k | 2.5k | ours, reuse |
| Thumbnailer + History | 1.1k | 0.8k | |
| Operation | 9.8k | 6.0k | reuse ours, rewrite the inherited part |
| DSStore | 3.7k | 3.7k | reuse 1:1 |
| Tools (fswatcher, ddbd, helpers) | 9.7k | 5.0k | rewrite fswatcher; reuse helpers |
| DBKit | 3.8k | 1.0k | SQLite (decision 2) |
| Cloud/Git context menus | 5.0k | 4.0k | ours, reuse |
| **Total** | **~172.7k** | **~80.5k (47%)** | |

GWMetadata (21.5k) is outside the rewrite (decision 1).  The rewritten app
keeps talking to it through the same interfaces it uses today, and the
optional build stays as it is.  The limit stays tight because ours is about
half of the remaining code.  The Windows build stays (decision 7); its
stubs live only in the Platform layer.  Dropped features (decision 6) are
not rebuilt.  The budget is tracked per area in CI with `cloc`,
and an area over budget needs a review before it merges.

### 7.2 Following the 10.4-10.6 public API where it helps

The rewrite follows the structure and documented public API of the
2005-2009 desktop (10.4 to 10.6) **where that makes the code smaller,
clearer or more familiar**, never for its own sake.  Finder itself has no
public architecture, so only its observable behaviour is the spec; what
can be followed is the public API underneath it.

Two kinds of reuse:

- **Use the real class** where GNUstep already provides it and the perf
  harness shows it holds up with 10k items.
- **Reimplement the API shape inside this repository** where GNUstep has
  nothing (it has no Core Services layer: no FSEvents, file operations,
  UTIs, Disk Arbitration or Quick Look).  Same concepts, signatures and
  semantics as the public documentation, in our own framework, so the code
  reads like the familiar API and its documented behaviour is the test
  oracle.

| Area | Model API (10.4-10.6) | Use | Expected benefit | Risk / check |
|---|---|---|---|---|
| Window structure | `NSWindowController`, `NSViewController` (10.5) | real class | standard ownership and lifetimes for viewer windows, sidebar, path bar, status bar | low |
| Command validation | responder chain, `NSUserInterfaceValidations` | real mechanism | no central if-chain; each controller owns its commands; the same path for menus, toolbar and keys | low |
| List view | `NSOutlineView` with a data source | real class | disclosure, column sort, resize and keyboard handling come free; replaces most of `FSNListView` (5.5k lines) | GNUstep speed with 10k rows; Finder-like row look.  Spike in P6 |
| Column view | `NSBrowser` with the 10.6 item-based delegate | real class | replaces the custom `FSNBrowser`, column and matrix classes (about 3.5k lines) | item-based delegate support in libs-gui; spike in P6 |
| Icon view | `NSCollectionView` / `NSCollectionViewItem` ideas (10.5) | concepts only | items as lightweight controllers over a represented object; one layout object | GNUstep's class is too generic for free placement and name plates, so the icon layout stays ours, shaped after it |
| Directory model | `NSFileManager` 10.5 API (`contentsOfDirectoryAtPath:error:`, `attributesOfItemAtPath:error:`, `moveItemAtPath:toPath:error:` with its delegate) | real class | less custom file-system code in FolderModel and Operations | check the error and delegate paths in GNUstep base |
| Change events | `FSEvents` (10.5): stream, latency, coalescing, event ids, "must scan subdirs" flag | reimplemented shape (over inotify, kqueue and Win32 change notification) | one clean, documented contract replaces the fswatcher protocol; FolderModel subscribes once | event-id persistence is optional; start without it |
| File operations | `FSFileOperation` (10.5): async copy and move, status dictionary (total and completed bytes and objects, throughput), stages, cancel | reimplemented shape (Objective-C) over our engine | the Operations engine gets a small documented interface; the progress UI only reads status dictionaries | low; the engine is mostly ours already |
| Types | Uniform Type Identifiers (10.4): `UTTypeConformsTo`, tag conversion (extension, MIME), declarations in bundle Info.plists | reimplemented shape | one type system for kinds, icons, "open with" and Finder metadata; replaces scattered extension tables | needs a declaration set for common types (our own data) |
| Application binding | Launch Services concepts: default handler per type and URL scheme, role, register application | reimplemented shape over the existing registry | `GWApplicationRegistry` and URL schemes fit one documented model | keep the freedesktop `.desktop` and mimeapps bridge |
| Volumes | Disk Arbitration (10.4): session, disk description dictionary, mount, unmount and eject callbacks, approval callbacks | reimplemented shape over `gw-diskarb` | volume handling (desktop icons, sidebar, eject) talks to one documented interface | the BSDs and Windows back ends differ; the contract tests per OS decide |
| Previews and thumbnails | Quick Look (10.5/10.6): `QLPreviewPanel` data source and delegate; generator plug-ins per UTI | reimplemented shape | Look Inside and the thumbnailer bundles share one plug-in model keyed by UTI | low |
| Search | `NSMetadataQuery` (10.4) | real class if GNUstep base's is usable, otherwise its shape | the search UI and saved searches are independent of the index (GWMetadata stays as is) | GWMetadata stays outside the rewrite, so this is only the client side |
| Aliases and bookmarks | Alias Manager records, 10.6 bookmark data | already ours (`FSNAlias`), keep | | |
| Workspace services | `NSWorkspace` (`openFile:`, `selectFile:inFileViewerRootedAtPath:`, mount notifications) | real class, served by this app as GNUstep's workspace delegate | unchanged for other applications | low |

**Naming of reimplemented APIs (decision 8).** Reimplemented Core Services
shapes keep the documented names and signatures, in a separate framework,
`GWCoreServices`.  Familiar names make the documentation the spec, and the
framework could later move into libs-corebase.  To keep that safe:

- only names from the public documentation of 10.4-10.6 are defined, with
  their documented types, so a later libs-corebase implementation can
  replace ours without source changes;
- the framework exports nothing else under those prefixes; helpers of our
  own are `GW`-prefixed and private;
- a link check in CI fails if any other library on the system already
  exports one of these symbols, so a clash shows up at build time, not at
  run time;
- each function is covered by tests written from its documented behaviour,
  which double as the conformance suite.

**Expected effect on the budget.** Using `NSOutlineView` and `NSBrowser`
for real could take the core from 14k to about 10-11k lines.  The budget
in 7.1 is not lowered until the P6 spikes prove the GNUstep classes at 10k
items.  If they don't, the custom layouts of 7 stay.

**Spike verdicts (T-013, `spikes.md`).** At 10k items every measured
interaction stays under 25 ms and memory under 10 MB.  The list view uses
`NSOutlineView` as it is.  The column view uses `NSBrowser` with one named
workaround: the browser hands the delegate a cell's object value instead
of the item for columns past the first, so the item itself is the object
value and its description is the name (report drafted in `upstream.md`).

## 8. Phases and exit criteria

| Phase | Work | Exit criterion |
|---|---|---|
| **P0 Decisions** | Answer section 10; name the clean-room roles; licence check of dependencies | decisions recorded in this file |
| **P1 Provenance audit** | per-file and per-line provenance; contributor consent list; resource audit; generate `REUSE.txt`; the CI include-guard and clone check | `REUSE.txt` reviewed; CI guard live |
| **P2 Specs and quirk inventory** | quirk cards (4.1); one behaviour spec per area (prose, by spec writers); `FEATURES.md` extended to non-Finder features (Dock, desktop, network, cloud, ISO) | every area has a spec; every quirk has a card |
| **P3 Harness** | WTP in the old app; `Tools/ab` runner; pixel diff; perf harness; corpus | `ab run smoke --app old` green in CI |
| **P4 Contract tests** | tests for every card and every spec rule, against the old app | 4.4 gate met per area |
| **P5 External quirks** | every quirk caused outside Workspace gets its isolated workaround design, its test and its bug report draft in `upstream.md` (in parallel with P4 and P6) | no external quirk without an ID, a test and a report draft |
| **P6 Skeleton** | `rewrite/` build; Core (FolderModel, Selection, Commands, Settings, Platform); `GWCoreServices` shapes (events, file operations, UTIs) needed by the first areas; reused Metadata; WTP in the new app; spikes of `NSOutlineView` and `NSBrowser` at 10k items | contract smoke tests green on new; spike verdicts recorded in 7.2 |
| **P7 Areas, in this order** | FolderModel/fswatcher, icon layout, list, columns, viewer window (browsing, then spatial), desktop, Dock, operations UI, Inspector and Get Info, search, Look Inside, network, cloud, ISO, preferences, services (FileManager1, DO) | each area at parity in `coverage.md`, within its perf and size budget |
| **P8 Parity and soak** | the new app becomes the opt-in session default; dogfood for at least 4 weeks; fix the gaps | zero open parity failures; perf no worse |
| **P9 Switch** | `rewrite/Workspace` becomes `Workspace/`; the old tree moves to `legacy/` for one release, then is removed | legacy removed; the licence of the whole repo is BSD-2-Clause |

P1 to P4 are the bulk of the risk reduction and run before any rewrite code
exists.  P5 runs alongside.

CI runs the rewrite on Linux, FreeBSD, OpenBSD and Windows, as the old app
does today (decision 7).

## 9. Work breakdown for subagents

**Model tiers.** Inexpensive models do the mechanical and well-specified
work; the planning model does architecture, root-cause investigation and
review:

| Tier | Work |
|---|---|
| inexpensive (haiku) | scans, inventories, provenance tables, transcribing comments into card drafts, cloc and budget reports, golden capture, lint fixes |
| standard (sonnet) | writing contract tests from specs, implementing well-specified Core and presentation modules, porting whitelisted files, WTP endpoints, perf scenarios |
| planner (this session) | architecture and interfaces (headers first), spec review, root-cause investigations (read-only outside this repository), reviewing every merge, parity calls |

**Task card format** (`Documentation/rewrite/tasks/T-xxx.md`):

- goal;
- role (spec writer or implementer);
- **allowed inputs** (exact paths; for implementers never the inherited
  files);
- outputs;
- tests to make pass;
- size budget;
- done criteria;
- reviewer.

One card is one atomic commit to `dev`.  The commit is pushed only after
the build has zero warnings and the suites are green, and only after the
planner has reviewed it.

**First batch** (P1 to P3, can start right away):

1. T-001 (haiku): per-line provenance for every file (blame with `-C -C -M`,
   origin header and author), producing `provenance.tsv` and a list of
   non-probonopd lines per author.
2. T-002 (haiku): resource audit (icons, `.strings`, Gorm, plists) by origin.
3. T-003 (haiku): comment harvest into draft quirk cards, one card file per
   area.
4. T-004 (planner): triage the cards (cause, root-fix candidate, decision).
5. T-005 (sonnet): WTP header and the old-app implementation, extending
   `Workspace+UITesting.m`.
6. T-006 (sonnet): `Tools/ab` runner, perf harness and pixel diff.
7. T-007 (sonnet, per area): contract tests from the specs and cards.
8. T-008 (planner): `upstream.md`, the bug report drafts for quirks caused
   outside Workspace.

Spec writers and implementers are different agent runs with different
allowed paths.  Spec writers never produce code.

## 10. Decisions (2026-12-16)

1. **GWMetadata:** later, as a separate project.  It stays outside the
   rewrite, unchanged, as an optional build.
2. **DBKit replacement:** SQLite.
3. **Other Gershwin repositories:** not changed.  Workspace only; causes
   outside it get isolated, tested workarounds plus bug report drafts
   (section 5).
4. **Other contributors:** Joe Maloney's lines may be reused as they are.
   The lines of mrtonik, wainohito, pkgdemon/pkdemon and Nick Ermakov are
   rewritten clean-room.
5. **Legal review:** not needed.  The clean-room guardrails of section 3
   still apply.
6. **Dropped:** StepTalk scripting, the old equal-cell icon-strip mode of
   the path bar (`GWViewerIconsPath` itself is the path bar and stays, in
   its compact mode only), and preferences no UI path reads (the audit
   lists them first).  **Kept:** Item Flow (optional build).
7. **Platforms:** Linux, FreeBSD, OpenBSD **and Windows**.
8. **Follow the 10.4-10.6 public API where helpful** (section 7.2, guardrail
   3.7).  Reimplemented Core Services shapes keep their **documented names
   and signatures** (for example `FSEventStreamCreate`, `UTTypeConformsTo`),
   in the `GWCoreServices` framework.

## 11. Risks

| Risk | Mitigation |
|---|---|
| Contract tests miss behaviour that the white-box tests covered | the quirk harvest is comment by comment; P8 soak; A/B pixel goldens |
| Second-system effect: the rewrite grows features | the size budget is enforced per area; parity first, improvements after P9 |
| Old and new diverge while both ship | bug fixes land in the old app with a contract test, so the new one inherits the test |
| External bugs never get fixed, so workarounds stay forever | each is isolated in one place with an ID, a test and a bug report draft; a CI list keeps them visible |
| Licence contamination by agents | allowed-path lists in every card; the CI include guard; the clone check; spec writers never write code |
| The perf harness is flaky on CI | medians of 5 runs; nightly rather than per commit; thresholds with history |
