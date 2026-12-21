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
