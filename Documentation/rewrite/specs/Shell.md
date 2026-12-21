<!-- SPDX-License-Identifier: BSD-2-Clause -->
<!-- Copyright (c) 2026 Simon Peter -->

# Behaviour spec: shell (starting programs)

Status: part 1 (launching) written 2026-12-21 after the user's decisions of
that day.  Other Shell topics named by the Search spec (global shortcuts,
Q-B-0032 to 0037, the font watcher, the URL opener) are written as parts
2 and following with ids from S-SHELL-2xx (part 2: global shortcuts).  Written clean room (PLAN section 3): prose only, no code.

Scope: every way the application starts a program for the user: opening a
file or folder bundle, double click, the Dock, Open With, Run, Open in
Terminal, a request from another process.  Helper tools the application
runs for its own work (rebuilding the application list, mounting, the
image tools) are not launches in this sense and keep their own plain tasks.

Decisions of 2026-12-21 (user): the launch environment (Q-B-0055, 0082,
0083) is ported, with the change that a foreign binary is refused with an
alert instead of being started with a smaller environment; the launch watch
(Q-B-0066) is ported, with the change that the alert shows the tail of the
stderr and not all of it; the out-of-memory reset (Q-B-0041, 0042) is ported.

## 1.1 One launcher (10x)

- **S-SHELL-100** Purpose.  One launcher starts every program the user asks
  for.  Whatever the way (menu, double click, Dock, Open With, Run, Open in
  Terminal, a request from another process), a new process gets the same
  environment (S-SHELL-102), the same binary check (S-SHELL-110), the same
  out-of-memory score (S-SHELL-130) and the same watch (S-SHELL-120).  An
  application that already runs is not started again.  Cards: Q-B-0042
  (a single choke point is the only way to cover every launch).  Test:
  Workspace/t_Launcher.m.
- **S-SHELL-101** Scale variables.  Toolkits that do not know the GNUstep
  scale setting would open at 1:1.  Every launch therefore adds two
  variables derived from the scale factor of the Settings object: the Qt
  variable `QT_SCALE_FACTOR` with the factor as written in shortest form
  (1.5, 2), and the GTK variable `GDK_SCALE` with the factor rounded to a
  whole number, at least 1.  A factor that is not above zero adds nothing.
  Card: Q-B-0055.  Decision: the card says "the scale variable" without
  naming it; two are used because GTK takes whole numbers only.  Test:
  Platform/t_LaunchEnvironment.m ("scale variables").
- **S-SHELL-102** Composition.  The environment is the caller's own
  environment, kept as it is (display, session bus and everything else
  pass through), with the scale variables (S-SHELL-101) and then the
  variables of the table (S-SHELL-103) added.  A name that is set already
  is never replaced, so a user who sets a variable for Workspace has the
  last word.  Cards: Q-B-0055, Q-B-0083.  Test: Platform/t_LaunchEnvironment.m
  ("environment").
- **S-SHELL-103** Toolkit table.  The variables that make other toolkits
  load their GNUstep menu modules, or a header-bar preload, come from one
  table the system package installs: the first file
  `Workspace/ToolkitEnvironment.plist` found in the Library folders of the
  user, the local and the system domain (in that order).  The file is an
  array of groups.  A group is a dictionary with the optional key
  `Requires` (an array of absolute paths) and the key `Variables` (names
  and values, all text).  A group applies only when every required path
  exists, so an absent optional component changes nothing; a relative or
  missing path means "not met".  Entries of any other shape are ignored.
  No file means an empty table.  The table is read once per run.  Cards:
  Q-B-0082.  Test: Platform/t_LaunchEnvironment.m ("environment").
- **S-SHELL-104** Launch paths.  These end in the launcher and nowhere
  else: opening a file or an application bundle from a viewer, the desktop,
  the Dock (its tiles and its stacks), Look Inside's Open button, Open
  With (the menu, the bound application, Other...), Run (programs and
  applications), Open in Terminal (the Terminal application and the
  configured terminal program) and the request services of other
  processes.  Opening a URL stays with the system's handling until the
  URL opener of the Shell spec is written; it will end in the launcher
  too.  Card: Q-B-0055.  Test: Workspace/t_Launcher.m.
- **S-SHELL-105** Applications.  For an application that runs, nothing is
  started: a plain launch brings it to the front and a file is handed to
  it through NSWorkspace, as before.  For one that does not run, the
  launcher posts the will-launch notice, starts the executable of the
  bundle itself (with the environment above) and passes the arguments the
  system's own launch would pass: `-GSFilePath <file>` for a file.  The
  did-launch notice is sent by the application itself, so the Dock and the
  application list see the same notices as before.  While a process the
  launcher started has not announced itself (for up to 30 s), a second
  launch request for it is accepted without starting a copy, and files
  wait for it and are handed over once it is listed as running.  Reason
  for not using the system's launch: it builds its own task and leaves no
  place for an environment, a stderr log or a watch.  Card: Q-B-0055.
  Test: Workspace/t_Launcher.m ("applications").
- **S-SHELL-106** A launch that has no program (no executable, not
  executable) fails without an alert; the caller decides what to show (the
  Dock drops the tile's running state, Run beeps and keeps the dialog).

## 1.2 Binaries (11x)

- **S-SHELL-110** Classification.  A file whose first bytes are an ELF
  header is classified from its class (32 or 64 bit), byte order, machine
  and OS ABI.  It is foreign when the class, the byte order or the machine
  differs from the system's, or when its OS ABI is another system's: GNU
  ("Linux") is native only on Linux, the FreeBSD and OpenBSD values only on
  those systems, an unknown value is foreign.  A program with the generic
  ABI value is native, except where the host is not Linux and its ABI tag
  note (a note named "GNU" of type 1 whose system word is 0) says Linux:
  that is a Linux program run through a compatibility layer.  Everything
  else (scripts, bundle programs, unreadable or short files, a damaged
  ELF class or order byte) is not classified and counts as native for the
  purpose of S-SHELL-111.  Cards: Q-B-0083.  Test:
  Platform/t_LaunchEnvironment.m ("binary classification").
- **S-SHELL-111** Foreign binaries are refused.  A foreign binary is not
  started.  An alert tells what it is.  The caller gets "refused" and
  shows nothing more.  Decision (differs from the old application, which
  started it with an environment without the toolkit variables): the user
  asked for the refusal because the start fails without a word otherwise.
  Test: Workspace/t_Launcher.m ("foreign binary").
- **S-SHELL-112** The check reads the first 8 KiB of the file once, before
  the start.
- **S-SHELL-113** The check is made for the executable that is started: for
  an application it is the bundle's executable, not the bundle folder.
- **S-SHELL-114** The alert of a refusal is titled "<name> could not be
  opened" and says "<name> is <what> and cannot run on this system."
  where what is one of: "a Linux program", "a FreeBSD program", "an OpenBSD
  program", "a 32-bit program", "a 64-bit program", "a big-endian program",
  "a little-endian program", "a program for the <processor> processor" (x86,
  x86-64, ARM, AArch64, RISC-V, PowerPC, 64-bit PowerPC, MIPS, S/390,
  LoongArch, else "type <number>"), or "a program for another operating
  system (ABI <number>)".  The wording is English; localisation belongs to
  the resources spec.  Test: Platform/t_LaunchEnvironment.m ("alert
  texts").

## 1.3 Watching a launch (12x)

- **S-SHELL-120** Watch.  A program the launcher starts is watched for ten
  seconds.  Its end is learned from the task-termination notice, so no
  thread waits on it.  The watch is released when the program ends or
  after the ten seconds, whichever comes first.  Cards: Q-B-0066.  Test:
  Platform/t_LaunchEnvironment.m ("early exit decision").
- **S-SHELL-121** Stderr.  The stderr of the program goes to a log file in
  append mode, `Library/Logs/Workspace/<name>.log` of the user, never to a
  pipe: a child that cannot drain a pipe stalls its own interface.  The
  file keeps everything the program writes; a log that is empty when the
  watch ends is removed.  Output of earlier runs in the same file is not
  part of the alert of this run.  Card: Q-B-0066.  Test:
  Workspace/t_Launcher.m ("early failure alert").
- **S-SHELL-122** Decision.  When the program ends within the ten seconds
  with a status other than 0, or is killed by a crash signal (SEGV, BUS,
  ILL, FPE, ABRT, TRAP, SYS), an alert is shown.  An exit with status 0,
  any end after the ten seconds, and an end by any other signal (KILL, TERM,
  INT, HUP, QUIT and the rest) is not an alert: those are somebody stopping
  the program on purpose (the user, a script, the session), not a failed
  launch.  QUIT is counted as deliberate because a user can send it from a
  terminal.  Card: Q-B-0066.  Test: Platform/t_LaunchEnvironment.m, Workspace
  /t_Launcher.m.
- **S-SHELL-123** Alert text (shown as a non-modal panel, S-SHELL-124).  The title is "<name> could not be opened".
  The message says "It quit with status N right after it started." or "It
  was stopped by signal N right after it started.", then a blank line and
  the tail of the stderr: the last 20 lines, at most 4000 bytes, starting
  at a line start (or at the end of one very long line), never inside a
  UTF-8 sequence, without trailing blank lines; "It printed no error
  message." when nothing is left.  Decision (differs from the card, which
  shows all of the stderr): the user asked for the tail; the log has the
  rest.  Test: Platform/t_LaunchEnvironment.m ("stderr tail", "alert
  texts").
- **S-SHELL-124** The alert is scheduled from a timer in the default mode
  on the main thread, not sent as a performer.  Card: Q-B-0067.  Decision
  (differs from the card): the alert is not modal.  It is an ordinary panel
  with a scrolling, selectable text and an OK button that only closes the
  panel; the application stays usable while it is open, several can be open
  at once, and no modal session is started (the system's alert panel is
  not used, since its buttons only end a modal session).  Test:
  Workspace/t_Launcher.m (the text seam); the panel itself by the Shell
  contract suite.

## 1.4 Out-of-memory score (13x)

- **S-SHELL-130** On Linux, a program the launcher starts has its
  `oom_score_adj` set to 0 (the default), so that it is not protected like
  the session (the session gives Workspace a lowered score, which children
  inherit).  Under memory pressure the largest ordinary application is
  killed, not a helper.  Cards: Q-B-0041.  Test:
  Workspace/t_Launcher.m ("out-of-memory score"; Linux only), Platform
  /t_LaunchEnvironment.m.
- **S-SHELL-131** The score is written to `/proc/<pid>/oom_score_adj` right
  after the start, because the task class has no hook between fork and
  exec.  The child holds the inherited score for a few milliseconds, which
  is harmless.  A process that has ended meanwhile counts as released; a
  write that fails for another reason is ignored (the program still runs).
  Card: Q-B-0042.
- **S-SHELL-132** On systems other than Linux nothing is written.  Card:
  Q-B-0041.

## Cards covered and left out

Covered: Q-B-0041, Q-B-0042, Q-B-0055, Q-B-0066, Q-B-0067, Q-B-0082,
Q-B-0083.  Not covered here: Q-B-0059 (tools are never taken from relative
PATH entries) is kept by the existing tool lookup in the Workspace sources
and belongs to a later part.

## Open questions

1. The cards do not name the scale and toolkit variables.  `QT_SCALE_FACTOR`
   and `GDK_SCALE` are chosen here; the toolkit table is empty until the
   system package installs `Workspace/ToolkitEnvironment.plist`.  Which
   groups it should hold (GTK menu module, Qt platform theme, header-bar
   preload) is for the packaging side.
2. A terminal or editor that quits with a failure within ten seconds of
   its start (for instance a shell the user leaves with `exit 1`) shows the
   alert as well.  Say if launched terminals should be excluded.
3. Opening a URL does not go through the launcher yet (see S-SHELL-104).

# Part 2: global shortcuts (21x)

Decision of 2026-12-21 (user): the global shortcut manager is ported into
the new Workspace.  Written clean room from the cards.  A shortcut is a key
combination that works whatever program has the focus and runs a command
of the user.

- **S-SHELL-210** Purpose.  The user keeps a table of key combinations and
  command lines.  While the manager runs, pressing a combination anywhere
  on the screen starts its command and the key does not reach the program
  that has the focus.  Cards: Q-B-0032, Q-B-0074.  Test: unit
  `rewrite/Tests/Workspace/t_GlobalShortcutsManager.m`.
- **S-SHELL-211** Spelling.  The spelling is the one the Global Shortcuts
  preferences pane writes and reads.  A combination is words joined by a
  plus sign, in any case, with blanks allowed around the words (an older
  spelling joins them with a minus sign when there is no plus sign; a
  separator at the end is the key itself, so `cmd++` is Command and the
  plus key).  The words are modifiers and exactly one key.  The modifiers:
  `shift`; `ctrl` or `control`; `cmd`, `command` or `mod1`, the Command key,
  which on this desktop is the Alt key at the left of the space bar (the X
  modifier Mod1; the pane records it as `cmd`, Q-B-0032); `alt` or
  `option`, the Option key, which is the right Alt key (the pane records the
  toolkit's Alternate modifier as `alt`; S-PLAT-403); `super`, `win` or
  `mod4`, the Super key (Mod4); `mod2`, `mod3` and `mod5`, the raw X
  modifiers.  `mod2` is Num Lock on every usual keyboard, so a combination
  with it cannot be grabbed (S-PLAT-404).  The key is a name as the window
  system spells keys (`space`, `w`, `f1`, `page_up`, `backspace`, `left`,
  `kp_enter`), read in any case, plus these names of the pane: `volume_up`,
  `volume_down`, `volume_mute`, `mic_mute`, `play`, `media_pause`,
  `media_stop`, `media_next`, `media_prev`, `brightness_up`,
  `brightness_down` (the X names XF86AudioRaiseVolume and the like), `esc`,
  `enter`, and the characters `+ - , . / \ ; ' = [ ] \``, which are read
  as `plus`, `minus`, `comma`, `period`, `slash`, `backslash`, `semicolon`,
  `apostrophe`, `equal`, `bracketleft`, `bracketright` and `grave`.  Without
  a modifier only the multimedia keys (the X names that begin with xf86) and
  Print are valid, because any other bare key would be taken from every
  program.  A combination without a key or with two keys is not valid.  Two
  texts that name the same modifiers and key are the same combination, whose
  one spelling is the modifiers in the order ctrl, shift, option, cmd,
  super, mod2, mod3, mod5 and then the key, joined by plus signs.  Cards:
  Q-B-0032.  Test: unit `rewrite/Tests/Platform/t_GlobalShortcuts.m`.
- **S-SHELL-212** Table.  The table is a dictionary from combination text to
  command line.  Its lines are taken in the order of the combination
  texts; a line is refused when the combination is not valid (reason
  invalid), when its command is empty or blank (empty command), or when an
  earlier line has the same combination (duplicate).  Of two spellings of
  one combination the first in that order is kept, and the refused line is
  reported, not dropped silently.  The refused lines are available to a
  preferences window as a list of the text and the reason.  A table that
  is not a dictionary has no lines.  Cards: Q-B-0034.  Test: unit
  `rewrite/Tests/Platform/t_GlobalShortcuts.m`.
- **S-SHELL-213** Change.  Two lists of lines are different when a pair of
  combination and command is in one and not in the other; the spelling of a
  combination does not matter.  Cards: Q-B-0033.  Test: unit
  `rewrite/Tests/Platform/t_GlobalShortcuts.m`.
- **S-SHELL-214** State.  The manager is in one of three states.  Stopped:
  no connection to the window system and no grabs.  Running: the
  combinations are grabbed and handled.  Suspended: the grabs are
  released, the connection is kept.  Start leads from Stopped to Running,
  stop from every state to Stopped, suspend from Running to Suspended and
  resume from Suspended to Running; any other change is refused and
  changes nothing.  Reconfiguring in Stopped does nothing; in Running or
  Suspended it grabs the new combinations and the state is Running.  The
  state is one value, so a start that fails halfway cannot leave a
  connection open or a combination grabbed with the state still Stopped.
  Cards: Q-B-0033.  Test: unit
  `rewrite/Tests/Platform/t_GlobalShortcuts.m`.
- **S-SHELL-215** Command line.  The command line is cut into words at
  blanks.  Single quotes keep everything up to the closing quote; double
  quotes keep blanks; a backslash outside single quotes takes the next
  character literally; an empty quoted word is a word.  No shell runs, so
  variables, backquotes and redirections are plain characters.  A line
  with no word, an unclosed quote or a backslash at its end cannot be run
  and the key does nothing, with a line in the log.  Cards: Q-B-0074.
  Test: unit `rewrite/Tests/Platform/t_GlobalShortcuts.m`.
- **S-SHELL-216** Program.  The first word is the program.  An absolute
  path is used as it is; a leading tilde is the home folder; a name without
  a slash is searched in the folders of the PATH of the application and the
  first executable regular file is used.  A relative path with a slash is
  not used.  When there is no program, the key does nothing, with a line
  in the log.  Cards: Q-B-0074.  Test: unit
  `rewrite/Tests/Platform/t_GlobalShortcuts.m`.
- **S-SHELL-217** Start and stop.  Starting reads the table (S-SHELL-224), connects to
  the window system with a connection of its own (S-PLAT-404) and grabs
  every combination.  When the window system cannot grab keys (S-PLAT-801)
  the start fails and the state stays Stopped.  A combination that
  another program has grabbed is not grabbed, is reported (reason in use)
  and does not keep the others from being grabbed.  Stopping releases
  every grab and the key handler.  Cards: Q-B-0033.  Test: unit
  `rewrite/Tests/Workspace/t_GlobalShortcutsManager.m`.
- **S-SHELL-218** Suspend and resume.  The manager is suspended while the
  preferences pane records a combination (so the pressed keys reach the
  recording field; S-SHELL-224).  Suspending releases the
  grabs and keeps the connection; resuming grabs the table again.  A key
  pressed in the meantime does nothing.  Cards: Q-B-0033.  Test: unit
  `rewrite/Tests/Workspace/t_GlobalShortcutsManager.m`.
- **S-SHELL-219** Reload.  When the preferences change (S-SHELL-224), the
  table is the one the change notice carries or else is read again, from a
  fresh read of the defaults and not from a copy held in memory.  Only when a pair changed (S-SHELL-213) are the grabs released
  and made again; a Suspended manager grabs the new table and runs,
  because the user has just recorded it.  A Stopped manager ignores the
  change.  Cards: Q-B-0033, Q-B-0034.  Test: unit
  `rewrite/Tests/Workspace/t_GlobalShortcutsManager.m`.
- **S-SHELL-220** Pressed key.  A pressed key that is the combination of a
  grabbed line runs its command (S-SHELL-221) on the main run loop; the
  modifiers must be exactly those of the line, the lock keys not counted
  (S-PLAT-406).  In Suspended or Stopped nothing runs.  Cards: Q-B-0032.
  Test: unit `rewrite/Tests/Workspace/t_GlobalShortcutsManager.m`.
- **S-SHELL-221** Command.  The command is started through the launcher
  (S-SHELL-100) with the home folder as its folder, so it gets the launch
  environment, the foreign binary check, the out-of-memory reset and the
  watch for an early failure with its alert (user decision of 2026-12-21),
  and holds nothing of the application open: it is a separate process
  that stays when the application quits.  The application starts the
  manager when it has launched, whatever the table holds, and stops it when
  it quits.  There is no switch of its own: the pane has none, and an empty
  table grabs nothing.  Cards: Q-B-0074.  Test: unit
  `rewrite/Tests/Workspace/t_GlobalShortcutsManager.m` (the command line
  and the program), none for the start of a real program (see S-SHELL-100).
- **S-SHELL-222** Events on the run loop.  The key events of the grabbing
  connection are read when its descriptor is readable, in the default,
  modal and tracking modes of the main run loop; there is no timer.  No
  work of the manager runs on another thread.  Cards: Q-B-0027, Q-B-0028,
  Q-B-0035.  Test: unit `rewrite/Tests/Platform/t_KeyGrabs.m`.
- **S-SHELL-223** Windows.  Without grabs the manager does not start and
  reports that it is not running (S-PLAT-801).  Cards: Q-B-0036.  Test:
  unit `rewrite/Tests/Platform/t_WindowServer.m` (no display: grabs answer no).

- **S-SHELL-224** The Global Shortcuts preferences pane (gershwin-components,
  `GlobalShortcuts`) is the one place the user edits the table, and the
  manager follows its storage and notices exactly.
  - Table: the effective table is the plist
    `/System/Library/Preferences/GlobalShortcuts.plist` (the system ships
    Screenshot on cmd+shift+3, cmd+shift+4 and cmd+shift+5), laid over by
    `/Library/Preferences/GlobalShortcuts.plist`, laid over by the user's
    persistent defaults domain named `GlobalShortcuts`, whose dictionary is
    the table itself (combination text to command line).  A later line with
    the same text replaces an earlier one; a missing file is an empty table.
    The user domain is read through a fresh defaults object (Q-B-0034).
  - Notices, on the distributed notification center with the object
    `GlobalShortcuts`: `GSGlobalShortcutsConfigurationChanged` after the
    pane saved; its user info holds `shortcuts`, an array of dictionaries
    with `key` (the combination text) and `command` of the merged table
    (also `modifiers`, `keyStr` and `shortcutCount`, unused).  The manager
    uses that table, or reads the files again when the user info has none or
    is not such an array.  `GSGlobalShortcutsTemporaryDisable` while the
    pane records a combination suspends the manager (S-SHELL-218);
    `GSGlobalShortcutsReEnable` resumes it.  The pane sends the re-enable
    when the key was recorded, before it saves, so the change notice then
    finds the manager Running.  A notice in Stopped does nothing.  The
    manager listens from its start until its stop.
  - The pane sends no notice for a shortcut that is no longer valid, and
    the manager does not edit the table; lines it cannot use are reported
    (S-SHELL-212) in the log.
  Cards: Q-B-0033, Q-B-0034.  Test: unit
  `rewrite/Tests/Platform/t_GlobalShortcuts.m` (merge, payload) and
  `rewrite/Tests/Workspace/t_GlobalShortcutsManager.m` (the notices, called
  directly).

## Cards covered and open questions (part 2)

Covered: Q-B-0027, Q-B-0028, Q-B-0032, Q-B-0033, Q-B-0034, Q-B-0035,
Q-B-0036, Q-B-0074 (as far as the rewrite has no descriptors to close: the
launcher's task closes what it does not hand on).  Not covered: Q-B-0030
(the combination also grabbed on the main display and on each window, which
the triage marks as suspected and needing confirmation).

Decisions of 2026-12-21 (user): no pane in Workspace; storage and defaults
are those of the existing pane and system plist; a failing command shows the
launcher's alert.

1. The pane's own list shows `mod1` and `alt` as Option and `cmd`, `super`
   and `mod4` as Command, but the cards make Command the Alt key, which X
   calls Mod1.  The manager follows what the pane records for the physical
   keys (`cmd` for Command, `alt` for Option) and the X meaning for the raw
   names (`mod1` is Command, `mod4` is Super).  A hand-written `super+x`
   therefore needs the Super key.
2. Where the keyboard puts both Alt keys on one modifier (the usual layout),
   an Option combination is grabbed on that modifier and the press is told
   apart by asking the keyboard which Alt key is down when the event is
   handled.  A press that was released before the manager looked is taken
   for Command.
3. The pane refuses a combination without a modifier and refuses Tab; the
   manager accepts the multimedia keys and Print without a modifier (the
   pane's README names `volume_up`) and any key the window system knows, so
   hand-written lines work.
4. The launcher keeps the standard error of a started program in a log; the
   old command ran with the null device on all three standard streams.
5. No notice tells the application that a modal session began, so the
   manager is suspended only by the pane's recording notice.  A grabbed
   combination still works above a modal panel.

# Part 3: font watcher (28x)

Decision of 2026-12-21 (user): the font watcher (Q-B-0077, Q-B-0078) is
added.  Written clean room from the cards.

- **S-SHELL-280** Purpose.  A font put into or taken out of a font folder
  shows up in running applications without a log out.  The folders are the
  Fonts folder of each Library domain (user, local, network, system),
  whether it exists yet or not.  Cards: Q-B-0077.
- **S-SHELL-281** The watch starts when the application has launched and
  ends when it quits.  It uses the same change events as the folder views,
  with no polling of its own.  A Fonts folder that does not exist yet is
  waited for: the nearest existing ancestor is watched for its own entries
  only (not its tree), so the case of a user installing a first font, which
  creates the folder, is covered whether or not the Library folder exists.
  Each change of the ancestor looks again: when the folder appears it is
  watched from then on and scanned once at once (a font may be in it
  already); when only a nearer ancestor appears the watch moves there.  A
  watch that cannot be set up is not an error: fonts then refresh at the
  next start only.
- **S-SHELL-282** Debounce.  A run starts two seconds after the last change
  seen.  Each further change in any watched folder starts the two seconds
  over.  Dropping a folder of fonts is a burst of changes and makes one run.
  Card: Q-B-0077.
- **S-SHELL-283** One run at a time.  A change seen while the tool runs
  does not start a second one; it makes exactly one more run after the
  first ended, once its own two seconds have passed.  Card: Q-B-0077.
- **S-SHELL-284** The run is the font cache tool of fontconfig (`fc-cache`)
  found on the search path, started as a plain helper process (not through
  the launcher of part 1: it is not a program the user asked for), with the
  changed watched folders as arguments, sorted, so only these are scanned.
  Its output is discarded.  Card: Q-B-0077.
- **S-SHELL-285** The end of the run is observed through the termination
  notice of that process only.  Nothing waits for it.
- **S-SHELL-286** When the tool ends with status 0, the font-list notice is
  sent to all GNUstep applications, as the distributed notification
  `GSFontManagerAvailableFontsDidChangeNotification`, which each
  application's font manager observes (libs-gui NSFontManager observes it
  on the distributed notification center in its init and refreshes its
  available fonts).  After a failure nothing is sent.
  Card: Q-B-0077.
- **S-SHELL-287** When the tool is not installed, no run starts, nothing is
  sent, and one line is logged for the whole session.  A tool that cannot be
  started ends the run as a failure.
- **S-SHELL-288** Environment of the tool: that of the application, with
  HOME set to the home folder of the running user and FONTCONFIG_PATH set to
  the Preferences folder of the system Library domain, which holds the
  font configuration.  The user's fonts are found through HOME.  Card:
  Q-B-0078.
- **S-SHELL-289** After the watch ended (quit), a run still in progress is
  left to finish and sends no notice.

## Cards covered and open questions (part 3)

Covered: Q-B-0077, Q-B-0078.

1. The cards do not name the tool.  fontconfig's `fc-cache` is used, as
   the base system's font configuration is fontconfig's.
