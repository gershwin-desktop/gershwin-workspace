<!-- SPDX-License-Identifier: BSD-2-Clause -->
<!-- Copyright (c) 2026 Simon Peter -->

# Behaviour spec: extensions, and the Git and Cloud extensions

Status: draft 1 for review by the planner, 2026-12-16 (task T-031).
Written clean room (PLAN section 3) from the card, the reused rclone
client (listed in REUSE.txt), and public documentation: git(1),
git-status(1) (the porcelain v1 format), git-config(1) and git(1)
ENVIRONMENT, rclone's rc and rcd documentation (remote control, `--rc-addr`,
`--rc-user`, `--rc-pass`, the `RCLONE_` environment form of every option,
`config/*`, `mount/*`, `operations/list`).  Prose only.

Scope:

1. The extension mechanism of WorkspaceNext: where bundles are found, the
   order they load in, how a failing bundle is kept from harming the
   application, and the calls for menus and badges.
2. The Git extension.
3. The Cloud extension.

The Dock's tiles of minimized windows are S-DOCK-060, S-DOCK-061 and
S-DOCK-064 in Desktop.md.

Conventions.  Rule ids are S-EXT-NNN; the hundreds digit names the part
(0 mechanism, 1 Git, 2 Cloud).  Each rule ends with its cards and its
test.  Tests are paths below `Tests/Contract/`, or white-box paths below
`rewrite/Tests/` where named; "Test: missing" means neither exists.
"Decision" marks a choice taken here that departs from the old
application.  "Gap" marks what the rewrite does not do yet.

---

## 1. The mechanism (0xx)

Purpose.  Features that are not every user's (git, cloud storage) live in
bundles of their own.  The application knows nothing of any one of them:
it finds the bundles, starts each once, and hands them the selection.

### 1.1 Finding and loading

- **S-EXT-001** Extensions load once, at start-up, before the desktop is
  shown, so the first icons already wear their badges.  There is no unload
  and no reload: a changed bundle takes effect at the next start.  Cards:
  none.  Test: Shell/t_Extensions.m (the installed extensions answer).
- **S-EXT-002** An extension is a bundle whose name ends in `.gwext`, in
  the folder `WorkspaceNext/Extensions` of each domain's Library folder:
  the user's, then the local, network and system domains, and then in the
  `Bundles` folder of each domain's Library folder in the same order, where
  extensions written for the shipping application are (S-EXT-030).  The
  extensions of this tree install into
  `/System/Library/WorkspaceNext/Extensions`, so the shipping application
  never loads them.  The default `GWExtensionFolders` (an array of
  folders) replaces the list, for tests.
  Cards: none.  Test: white-box `rewrite/Tests/Workspace/t_Extensions.m`.
- **S-EXT-003** A name loads once: the first folder in the list that has
  it wins, so a user's copy replaces the system's.  Names listed in the
  default `GWDisabledExtensions` do not load.  Bundles load sorted by name
  (code point order), whatever folder they come from, so the order of
  their menu items does not depend on where they were installed.  An entry
  that is a file and not a folder is skipped.  Cards: none.  Test:
  Shell/t_Extensions.m (Cloud before Git); white-box
  `rewrite/Tests/Workspace/t_Extensions.m`.
- **S-EXT-004** The bundle's principal class must adopt the
  `GWWorkspaceExtension` protocol (`rewrite/Workspace/GWExtension.h`).  It
  is made once with `-init` and kept for the life of the process; the
  optional `-extensionDidLoadWithHost:` then hands it the host, through
  which it reaches the application: open a folder in a window, copy paths
  into a folder with the application's own Copy (progress, conflicts and
  errors included), show an error, and say that its badges changed.
  Cards: none.  Test: white-box `rewrite/Tests/Workspace/t_Extensions.m`
  (the class check).

### 1.2 Failure isolation

- **S-EXT-010** A bundle that does not load, names no class adopting the
  protocol, or raises while it starts is left out and logged; the other
  bundles load all the same.  Cards: none.  Test: unit `rewrite/Tests/Workspace/t_ExtensionsManager.m` (a bundle that does not load; the other branches need a built bundle).
- **S-EXT-011** Every call into an extension is made on the main thread
  and wrapped so that an exception stays inside it.  An extension adds its
  menu items to a menu of its own; they reach the context menu only when
  the whole call returned, so an extension that raises halfway leaves no
  half of its items behind.  A badge call that raises draws no badge.
  Cards: none.  Test: white-box `rewrite/Tests/Workspace/t_Extensions.m`.
- **S-EXT-012** An extension that raised three times is not called again
  until the next start, and this is logged once.  Cards: none.  Test: unit `rewrite/Tests/Workspace/t_ExtensionsManager.m`.
- **S-EXT-013** What isolation cannot catch is the extension's duty: it
  never blocks the main thread (tools, files beyond a few attributes and
  servers are used on a thread or a task of its own, with their output
  read as it comes), never touches the user interface off the main thread,
  and never waits for a prompt.  The two extensions of this tree keep to
  it (S-EXT-103, S-EXT-203).  Cards: none.  Test: unit
  `rewrite/Tests/Extensions/t_CloudExtension.m` (the Remove Storage action:
  daemon calls off the main thread, errors shown on it; the Git extension and
  the other Cloud actions are not covered).

### 1.3 Menus and badges

- **S-EXT-020** The context menu of a selection, in a folder window (all
  views) and on the desktop, offers the extensions' items after the
  application's own, after one separator, in load order.  Each extension
  is given the selected paths, absolute and in selection order; on the
  desktop only the selected files and folders, never the disks.  An
  extension that implements `-extensionCanHandlePaths:` and answers NO
  adds nothing.  The menu of empty space has no extension items.  An
  item validates with its own target, as menus do.  Cards: none.  Test:
  Shell/t_Extensions.m (the Git and Cloud submenus come last).
- **S-EXT-025** A badge is an emblem, a picture, a count or any of them,
  asked of each extension in load order; the first emblem, the first
  picture and the first count above zero are drawn.  An extension is asked on the main thread while an
  icon is drawn, so it answers from what it already knows; what needs the disk is read
  off the main thread and the icons are drawn again, so a disk that stopped
  answering leaves the window usable.  The answers for a path are kept and
  drawn again without asking (icons are drawn on every step of a scroll)
  until an extension says its badges changed (S-EXT-027), and for two
  seconds at most, since an extension may also learn of a change only by
  being asked: an extension whose answer changes tells its host.  The Git
  extension forgets what it learned of paths that are no tree's top once it
  holds more than 4096 and the answer is too old to use.  Cards: none.  Test: white-box
  `rewrite/Tests/Workspace/t_Extensions.m`, unit
  `rewrite/Tests/Extensions/t_GitBadge.m`, `rewrite/Tests/Workspace/t_ExtensionBadges.m`
  (twenty more drawings ask nothing; asked again after a change and after the lifetime).
- **S-EXT-026** The picture is drawn over the lower right of the icon at
  four tenths of its side (at least 10 points), where the alias arrow
  (lower left) leaves room.  The count is a pure red pill with a white
  bold number inside the top right corner, as the shipping application
  draws it: a third of the icon's side high, two points below the icon's
  top and two inside its right edge, as wide as the number plus three
  quarters of its height (at 48 points 16 high and 18, 22 and 33 wide for
  7, 12 and "99+"), the number at six tenths of the pill's height, "99+"
  above 99.  Icons smaller than 48 points show no count, so the list's
  and column view's icons show none.  Badges are drawn in the
  icon, list and column views, on the desktop and on the icons of the
  path bar (as the old bar shows a working tree's emblem), all through
  `-drawBadgesForPath:inIconRect:flipped:` of the extension manager, over the
  icon's own rectangle (the list's 16-point icon gets the 10-point picture minimum).  Cards:
  none.  Test: unit `rewrite/Tests/Workspace/t_ExtensionBadges.m` (the sizes and
  places in a bitmap) and `rewrite/Tests/Workspace/t_ListColumnLayout.m` (the list and
  column views ask for each row's badges, and are drawn again when an extension
  says they changed, S-EXT-027) and `rewrite/Tests/Workspace/t_SidebarLook.m`
  (the path bar does the same).  Contract: Shell/t_GitBadgeLook.m (the
  pill's place, size and color on screen, and none in the list view).
- **S-EXT-027** When an extension says its badges changed, every icon view
  is drawn again once, however many changes came in one pass.  Cards:
  none.  Test: unit `rewrite/Tests/Workspace/t_ExtensionsManager.m`.
- **S-EXT-028** The protocol header is installed with the extensions as
  `<WorkspaceNext/GWExtension.h>` in the System headers, so an extension
  can be built outside this tree; in the tree it is built against
  `rewrite/Workspace/GWExtension.h`.  Extensions written for the shipping
  application's protocol load as S-EXT-030 says.  Cards: none.  Test:
  missing (an install check).
- **S-EXT-029** An emblem (`-extensionEmblemForPath:side:`) is a mark drawn
  as part of the icon itself, over the middle of a folder's body: a
  square of 0.48 of the icon's side, its center 0.52 of the side across
  and 0.6 down, less half a point each way, as the shipping application
  places its Git emblem (at 48 points 23 at 14, 17; at 16 points 8 at 5,
  5).  The extension is asked for it at that side, so it is drawn for
  exactly that size, and it is drawn on every icon size, the list's and
  column view's 16 point icons included.  Cards: none.  Test: unit
  `rewrite/Tests/Workspace/t_ExtensionBadges.m`.
- **S-EXT-030** Extensions written for the shipping application load.  Its
  documented protocol: the principal class of a `.gwext` bundle in a
  `Library/Bundles` folder adopts a protocol named `GWorkspaceExtension`
  (declared by the extension's own copy of the header), with the optional
  `-extensionCanHandleNodes:`, `-extensionAppendToContextMenu:forNodes:`
  and `-badgeImageForNode:`, which are handed node objects of the shipping
  application's framework.  Such a class (it or a class above it adopts a
  protocol of that name) is wrapped so that it is an extension like any
  other: it is asked with a node for each path, in selection order, and
  its answers count as the answers for the paths (menu items, a badge
  picture; S-EXT-020, S-EXT-025, the isolation of 1.2).  A node answers
  `path`, `name`, `lastPathComponent`, `parentPath`, `parentName`,
  `parent`, `isDirectory`, `isPlain`, `isLink`, `isPackage`,
  `isApplication`, `isMountPoint`, `isValid`, `isReadable`, `isWritable`,
  `isExecutable`, `fileSize`, `modificationDate` and `creationDate` from
  the file system; another call raises inside the extension and counts as
  its failure (S-EXT-012).  The shipping application's own extensions,
  `GitContextMenu` and `CloudContextMenu`, are never loaded: Git and Cloud
  of this tree replace them.  An extension built with the documented
  recipe links the shipping application's node framework, which then
  loads into WorkspaceNext; the runtime logs that a few reused classes
  exist twice and keeps the application's.  Cards: none.  Test: unit
  `rewrite/Tests/Workspace/t_ExtensionsManager.m` (the class check, the
  nodes, the answers), Shell/t_LegacyExtension.m (a sample built with the
  documented recipe loads from the user's `Library/Bundles`, its item is
  in the menu of the items it handles and choosing it runs it).

---

## 2. Git (1xx)

Purpose.  A folder kept with git shows how much changed, and the common
commands are a right click away.  Everything runs the installed `git`; no
part of git is built in.

- **S-EXT-101** The Git submenu is offered when every selected item lies in
  the same git working tree and `git` is found on the search path.  The
  tree is the nearest folder upwards, the item itself included, that holds
  a `.git` entry (a folder, or the file of a linked tree or submodule).
  Items inside a `.git` folder are in no tree.  Finding the tree runs no
  git.  The shipping application offers its Git submenu on any folder, so a
  single folder in no tree gets the two commands that make a tree
  (S-EXT-110) instead of commands that could only fail.  Cards:
  none.  Test: Shell/t_Extensions.m; white-box
  `rewrite/Tests/Extensions/t_Git.m`.
- **S-EXT-102** The submenu holds, in five groups as the old application's
  Git menu does: Status, Diff, Diff Staged, Log; Stage All, Unstage All,
  Commit...; Pull, Push, Fetch; Branch (a submenu of Switch to Branch...,
  New Branch... and Delete Branch...), Stash, Pop Stash; Remotes..., Open
  Remote, Open Terminal Here.  A selection that holds a file adds a sixth
  group, Add and Discard Changes..., which act on the selected items (the
  old menu is offered on folders only and has no such commands).  Status,
  Diff, Diff Staged, Log, Add and Discard Changes act on the selected items
  (given to git relative to the tree, the tree's top as "."); everything
  else acts on the whole tree.  Log shows the last 200 commits, one line
  each with the branches drawn beside them (`--oneline --graph
  --decorate`).  Stage All is `git add -A`, Unstage All `git reset -q`.
  Commit commits what is staged, after staging everything when its panel
  says so; Add stages the selection.  Pull only fast-forwards, so it never
  makes a merge commit on its own.  Switch to Branch... asks for one of the
  local branches in a pop-up, New Branch... for a name to create and check
  out, Delete Branch... for the name of a merged branch to delete (a name
  that git would read as an option is refused).  Open Remote opens the web
  page of the origin: a web address without its `.git`, an address of the
  `user@host:path` or `ssh://` form as the same host and path on https;
  without an origin or with a local path an alert says so.  Open Terminal
  Here opens a terminal in the tree's top as Open in Terminal does.  Where
  the old menu differs, on purpose: the full menu is offered only inside a
  working tree (S-EXT-101, S-EXT-110).  Cards: none.  Test: Shell/t_Extensions.m (Status);
  white-box `rewrite/Tests/Extensions/t_Git.m`.
- **S-EXT-110** A single folder that is in no working tree (a disk of the
  Desktop included) has a Git submenu of two items: Initialize Repository
  Here, which runs `git init` in the folder, and Clone..., which asks for
  the address in a panel titled "Clone Repository" ("Repository URL to clone
  into this folder:", OK and Cancel) and runs `git clone -- <address>` in the
  folder, so the copy lands in a new folder named as git names it (measured
  on the old application: `plain/src` for the address `/x/src`).  Their
  output windows are titled "Git Init" and "Git Clone <address>", without the
  tree's name, and show git's text as it is (both streams).  An address that
  is empty or starts with a dash runs nothing.  A file, an empty space or a
  selection of several items has no such submenu; a folder inside a tree
  keeps the tree's menu (S-EXT-101), where the old application offers
  Initialize and Clone again, which would nest a second tree.  The old
  application also offers its full menu for a selection of several folders
  of which one is a tree; here several items need one common tree.  Like the
  rest of the Git menu it needs `git` on the search path.  Cards: none.
  Test: Shell/t_Extensions.m (the submenu is there, Initialize runs; the old
  test server cannot choose a submenu item); white-box
  `rewrite/Tests/Extensions/t_Git.m`.
- **S-EXT-103** Every command is a task of its own whose output (both
  streams) is read in the background as it comes, so neither git nor the
  application can block on a full pipe.  Git never waits for input: its
  standard input is empty, `GIT_TERMINAL_PROMPT` is 0, the ask-pass
  programs are empty, ssh runs in batch mode, the editor is `true` and the
  pager `cat`; output comes in the C locale and without colour codes.  A
  local command that runs longer than 60 seconds, Pull or Push longer than
  300, is stopped and says so.  Cards: none.  Test: Shell/t_Extensions.m
  (the output window); white-box `rewrite/Tests/Extensions/t_Git.m`.
- **S-EXT-104** Discard Changes asks first, with Cancel as the default
  button, since the changes are lost.  Commit asks for the message in a
  small panel titled "Commit Changes" ("Enter a commit message.", a check
  box "Stage all changes first (git add -A)", on, Cancel and Commit); an
  empty or blank message commits nothing.  Cards: none.
  Test: white-box `rewrite/Tests/Extensions/t_Git.m` (the empty message).
- **S-EXT-105** Every command but Add, Discard Changes, Open Remote and
  the lists the branch panels read shows its output in a window of its own
  titled "Git <command> - <tree name>" (the command without its ellipsis,
  "Switch Branch" for Switch to Branch...), in a fixed-width font, ending
  with git's exit status when it is not zero; a command that prints nothing
  shows "(no output)", as the old windows do.  Add and Discard Changes show
  a window only when git fails.  Cards: none.
  Test: Shell/t_Extensions.m.
- **S-EXT-106** The top folder of a working tree wears the Git emblem
  (S-EXT-029) as the shipping application draws it, whether or not git is
  installed: a black disc at 0.14 alpha at its top to 0.18 at its bottom,
  so the folder shows through a little darker, with a branch cut out of
  it, measured as fractions of the disc's side from its center: a line
  0.09 wide from beyond the upper left edge down at 45 degrees to a dot
  0.19 across at 0.18 right of the center, and from where it crosses a
  line straight down at 0.07 left of the center to a like dot 0.25 below
  the center.  It has no picture in the lower right corner.  With git,
  it also wears the number of changed entries (`git status
  --porcelain=v1 -z`, renamed entries counted once).  The number is read
  in the background, at most once in 10 seconds per tree and only while
  the folder's icon is drawn, at most four trees at a time; after a
  command of the menu on a tree it is read again.  Cards: none.  Test:
  white-box `rewrite/Tests/Extensions/t_Git.m` (the status format), unit
  `rewrite/Tests/Extensions/t_GitBadge.m` (the emblem's pixels), contract
  Shell/t_GitBadgeLook.m (the folder is shaded on screen as by the old
  application).
- **S-EXT-107** The count follows changes made outside Workspace: each
  counted tree (at most 16, the least recently counted dropped first) is
  watched recursively through the file-event stream with a latency of one
  second; a change in the tree marks its count stale and the badges are
  drawn again, which counts it anew.  A change inside `.git` while a count
  runs or within 3 seconds after it is git's own index refresh and is
  ignored, or every count would start the next.  Making the watch visits
  every folder of the tree, seconds in a large one (a Gershwin system's
  `/Developer`, shown in the viewer of the startup disk), so the watches
  are made, run and stopped on a thread of their own and what they see is
  handed to the main thread; made on the main thread, they held up every
  click meanwhile, the Dock's too (S-DOCK-031).  Cards: none.  Test:
  white-box `rewrite/Tests/Extensions/t_Git.m` (which changes count) and
  `rewrite/Tests/Extensions/t_GitWatch.m` (the watch starts off the main
  thread and reports on it), contract Shell/t_DockClickBusy.m.
- **S-EXT-108** No command needs a network in a test: the contract test
  makes a local repository with `git init` and runs Status only.  Cards:
  none.  Test: Shell/t_Extensions.m.
- **S-EXT-109** The count is read as git writes it, not after the whole
  output is held: the status is counted in pieces of any size, keeping only
  the unfinished field, and when 100 entries are counted (one more than the
  badge shows, "99+") git is stopped and the count is 100.  A tree with
  millions of untracked files is never listed in full or held in memory.
  A count that fails or times out before the limit is 0, as before.  Cards:
  Q-A-0049.  Test: white-box `rewrite/Tests/Extensions/t_Git.m` (the
  counter: any split of the output counts what the parser reads, it stops
  at the limit after about two chunks, a field without its end is not
  counted); the stop of the real git run needs a display and is not tested.
- **S-EXT-111** The main thread never waits for git.  Every git run, the
  count's and the menu's, is started on a thread of the extension that
  runs for as long as the application (not the watch thread, which may be
  busy making a watch), and its output is read and counted there; only the
  end of the run goes to the main thread, which then draws the badge or
  shows the output.  The viewer of the startup disk shows a tree on a
  Gershwin system, so its count must not hold up a click on the Dock
  (S-DOCK-031).  A count that a change of the tree (S-EXT-107) or a command
  of the menu overtook while git ran shows its number but is not taken as
  current: the tree is counted again at once.  A git that cannot be
  started reports so as before ("git could not be started.").  Cards:
  none.  Test: unit `rewrite/Tests/Extensions/t_GitCount.m` (git is
  started and its output counted off the main thread, the badges change
  on it, a count overtaken by a change is counted again once), contract
  Shell/t_DockClickBusy.m.

---

## 3. Cloud (2xx)

Purpose.  Files go to a cloud storage, and a storage opens as a folder.
The work is done by rclone's remote control daemon, which the Cloud tab of
the system's Sharing preferences sets up; the extension is its client.

- **S-EXT-201** Cloud Storage is on while the settings file
  `~/.config/rclone/gershwin-rc.plist` exists with the daemon's address
  (`URL`), user (`User`) and password (`Password`); the Sharing preferences
  write it and remove it.  While it is off there is no Cloud submenu.
  Cards: none.  Test: Shell/t_Extensions.m; white-box
  `rewrite/Tests/Extensions/t_Cloud.m`.
- **S-EXT-202** The Cloud submenu of a selection holds: Copy to (one entry
  per storage), Open (one entry per storage, an open one checked),
  Disconnect (only the open storages, left out when none is open), a
  separator, Add Storage..., and Remove Storage (one entry per storage).
  Without storages, Copy to, Open and Remove Storage are shown disabled.
  Storages are listed sorted by name, ignoring case.  Cards:
  none.  Test: Shell/t_Extensions.m; white-box
  `rewrite/Tests/Extensions/t_Cloud.m`.
- **S-EXT-203** The menu never waits for the daemon.  The storages and
  the open ones are read in the background when the extension starts,
  when Cloud Storage is turned on (S-EXT-209), each time the menu is built
  and after every change; the menu shows what
  was read last.  Every call to the daemon runs on a thread of its own,
  and its result comes back on the main thread, also while a modal panel
  runs.  The shared cookie store of URL connections is made on the main
  thread when the extension starts, because making it on a worker thread
  makes that thread take in the application's other Distributed Objects
  requests.  Cards: none.  Test: Shell/t_Extensions.m (the menu is
  answered while the daemon does not answer).
- **S-EXT-204** When the daemon does not answer, the extension starts it:
  `rclone rcd --rc-addr <host>:<port>` with the user and password in
  `RCLONE_RC_USER` and `RCLONE_RC_PASS`, never on the command line, where
  every user of the computer could read them.  The port is the address's,
  else rclone's default 5572.  It is started only for an address on this
  computer (127.0.0.1, localhost, ::1), only with a user, at most once in
  30 seconds, and only when rclone is found on the search path.  It writes
  its log to `~/.cache/rclone/gershwin-rcd.log` (`--log-file`, the folder
  made first, as rclone does not make it), the log the system's Sharing
  preferences give theirs and point the user to when it does not start.
  Cards: none.  Test: Shell/t_CloudSharing.m (the first menu after a login
  starts it, with that log); white-box `rewrite/Tests/Extensions/t_Cloud.m`.
- **S-EXT-205** Open mounts the storage, unless it is mounted, on
  `~/Cloud/<storage name>` (made when missing) and opens that folder.
  Copy to mounts it the same way and copies the selection into it with
  the application's own Copy, whose progress, conflict and error panels
  show the upload.  Disconnect unmounts it.  The mount uses rclone's write
  cache, so programs that write a file in place work.  Cards: none.  Test:
  missing (needs a storage).
- **S-EXT-206** Add Storage... asks the daemon for the kinds the installed
  rclone supports and then shows a panel
  with the name, the kind and the fields that kind takes, labelled as the
  kind names them (Server, Region, Bucket, Email, Access Key...).  A name
  has letters, digits, spaces and `_ . + @ -`, does not start with a space
  or a hyphen, does not end with a space and is not taken; the server field is checked as the kind
  needs (a share after a Windows server, a bucket after an account).  For
  a kind the user signs in to in the web browser, the browser opens the
  service's page and a panel waits, whose Stop ends the sign-in.  The new
  storage is then listed once in the background; when it cannot be
  reached, the user chooses whether to keep it (Remove is the default).
  Cards: none.  Test: white-box `rewrite/Tests/Extensions/t_Cloud.m` (the
  name rule).
- **S-EXT-207** Remove Storage asks first, says that the files stay in the
  cloud, unmounts the storage when it is open and forgets its settings.
  Cards: none.  Test: unit `rewrite/Tests/Extensions/t_CloudExtension.m`.
- **S-EXT-208** An error of the daemon is shown in the application's alert
  with the daemon's own message.  Cards: none.  Test: unit
  `rewrite/Tests/Extensions/t_CloudExtension.m` (Remove Storage only).
- **S-EXT-209** Cloud Storage is turned on and off in the system's Sharing
  preferences, which write the settings file of S-EXT-201 (and start the
  daemon) and on turning off stop the daemon and remove the file.  Workspace's
  own preferences have no Sharing pane (S-PREF-111).  Workspace follows the
  file while it runs, without a restart: whether the Cloud submenu is shown
  is decided by the file each time a menu is built, and file events on the
  file's folder (on its nearest existing ancestor while the folder is
  missing, one level only, moving down as folders appear; nothing is asked
  on a timer) tell the extension at once.  Turned on, it reads the storages
  right away and once more two seconds later, without starting a daemon,
  since the Sharing preferences start theirs; turned off, it forgets the
  storages read last.  Note: the old application reads the storages only
  when a menu is built.  Cards: none.  Test: Shell/t_Extensions.m (the
  submenu goes and comes back), Shell/t_CloudSharing.m (the daemon is asked
  before any menu); white-box `rewrite/Tests/Extensions/t_CloudSettingsWatch.m`,
  `rewrite/Tests/Extensions/t_Cloud.m` (the watched folder),
  `rewrite/Tests/Core/t_PreferencesDescriptions.m` (no such pane).
- **S-EXT-210** Each extension carries its own English.lproj and
  German.lproj and reads them through GWLocalized: the Git menu, its
  window titles, panels and questions, and the Cloud menu, the Add
  Storage panel, the kinds of storage and their field labels, and the
  daemon's refusals.  The kind table names its titles and labels by
  English keys and shows them translated.  A refusal is one whole
  sentence per case (the bucket and the library each have their own),
  never a word put into a shared sentence; the empty field is named by
  its label ("Fill in the field \"Server\".").  A trailing ellipsis is
  cut from a translated title with the space before it.  Cards: none.
  Test: unit `rewrite/Tests/Workspace/t_GermanStrings.m`,
  `rewrite/Tests/Workspace/t_LocalizationKeys.m`.
