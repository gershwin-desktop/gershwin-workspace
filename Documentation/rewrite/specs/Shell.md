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
  scale setting would open at 1:1.  Every launch therefore adds three
  variables derived from the scale factor of the Settings object: the Qt
  variable `QT_SCALE_FACTOR` and the winit variable
  `WINIT_X11_SCALE_FACTOR` (PhotoCraft and its siblings) with the factor as
  written in shortest form (1.5, 2), and the GTK variable `GDK_SCALE` with the factor rounded to a
  whole number, at least 1.  A factor that is not above zero adds nothing.
  Card: Q-B-0055.  Decision: the card says "the scale variable" without
  naming it; each toolkit reads its own, and GTK takes whole numbers only.  Test:
  Platform/t_LaunchEnvironment.m ("scale variables").
- **S-SHELL-102** Composition.  The environment is the caller's own
  environment, kept as it is (display, session bus and everything else
  pass through), with the scale variables (S-SHELL-101) and then the
  variables of the table (S-SHELL-103) added.  What is set already is never
  lost: a single value stays as it is, and a colon-separated list keeps its
  items behind the added ones.  Cards: Q-B-0055, Q-B-0083.  Test: Platform/t_LaunchEnvironment.m
  ("environment").  Each launch also sets `GW_LAUNCH_ID` to a value of its
  own, which the processes a wrapper forks inherit, so the Dock knows them
  as that launch's (S-DOCK-070); the did-start notice (S-SHELL-104) carries
  it as `GWLaunchID`.  Test: unit `rewrite/Tests/Workspace/t_Launcher.m`.
- **S-SHELL-103** Toolkit table.  The variables that make other toolkits
  load their GNUstep menu modules, or a header-bar preload, come from one
  table in the application's own resources, `ToolkitEnvironment.plist`.
  Nothing outside Workspace holds or reads it.  The file is an array of
  groups.  A group is a dictionary with the optional keys `Requires` (an
  array of absolute paths), `Lists` and `Variables` (names and values, all
  text).  A group applies only when every required path exists, so an absent
  optional component changes nothing; a relative or missing path means "not
  met".  A value of `Lists` goes in front of the colon-separated list the
  variable holds unless it is in it, so several groups can each add to
  `LD_PRELOAD`; one of `Variables` is set when the name is not set.  Entries
  of any other shape are ignored.  The table is read once per run; when it
  cannot be read (an incomplete install) one line in the log says so, since
  every program then shows its menus in its window.  The
  groups name the menu modules of Menu (GTK, GIO, Qt) and four preloads,
  each applied only when installed: egui (PhotoCraft, VectorCraft,
  WordCraft, GridCraft), Tk, Java and the GTK header-bar library.  As in
  the old app (seen running, Dec 25) the preloads stand in front of the
  application's own `LD_PRELOAD` in the order header bar, Java, Tk, egui;
  `QT_QPA_PLATFORMTHEME` gets `gad` in front of the user's theme.  No
  group sends file dialogs to a portal (`GTK_USE_PORTAL`,
  `GDK_DEBUG=portals`, Mozilla's portal preference): the same modules hand
  the toolkit's own open and save dialogs to the file panel service
  (S-PLAT-710), and nothing depends on a portal.  Cards:
  Q-B-0082.  Test: Platform/t_LaunchEnvironment.m ("environment", "the table
  of the application", "the menu modules on a given system"), Contract
  Shell/t_LaunchEnvironment.m (each launch
  path, both applications; the expected values are worked out from the
  files the system has, so a system without the modules checks that
  nothing is preloaded).
- **S-SHELL-104** Launch paths.  These end in the launcher and nowhere
  else: opening a file or an application bundle from a viewer, the desktop,
  the Dock (its tiles and its stacks), Look Inside's Open button, Open
  With (the menu, the bound application, Other...), Run (programs and
  applications), Open in Terminal (the Terminal application and the
  configured terminal program) and the request services of other
  processes.  Opening a URL stays with the system's handling until the
  URL opener of the Shell spec is written; it will end in the launcher
  too.  The launcher announces each new process of an application on the
  default notification centre before and after it starts it, which the
  Dock bounces the tile on (S-DOCK-022).  Card: Q-B-0055.  Test:
  Workspace/t_Launcher.m.
- **S-SHELL-105** Applications.  For an application that runs, nothing is
  started: a plain launch brings it to the front and a file is handed to
  it through NSWorkspace, as before.  For one that does not run, the
  launcher posts the will-launch notice, starts the executable of the
  bundle itself (with the environment above) and passes the arguments the
  system's own launch would pass: `-GSFilePath <file>` for a file.  The
  did-launch notice is sent by the application itself, so the Dock and the
  application list see the same notices as before.  While a process the
  launcher started runs and has not announced itself, a second launch
  request for it is accepted without starting a copy and brings it
  forward, and files wait for it as S-SHELL-150 to S-SHELL-155 say.  Reason
  for not using the system's launch: it builds its own task and leaves no
  place for an environment, a stderr log or a watch.  Card: Q-B-0055.
  Test: Workspace/t_Launcher.m ("applications").
- **S-SHELL-106** A launch that has no program (no executable, not
  executable) fails.  For an application bundle that exists (a damaged or
  half-copied application, opened, launched from the Dock or asked for by
  another program) the user is told in the launcher's alert, title
  "Application Failed to Launch", message 'The application "<name>" could
  not be launched.', as the old application says (observed; it adds the
  error of its task in the system's terms, which is left out).  A program
  path that does not exist fails without an alert; the caller decides what
  to show (the Dock drops the tile's running state, Run beeps and keeps the
  dialog).  Test: Workspace/t_Launcher.m, Contract Shell/t_ProgramBit.m.

- **S-SHELL-107** Applications opened as files.  Opening an application
  bundle (double click, Open) starts it through this launcher, with its
  watch and alert.  Test: Workspace/t_Launcher.m.
- **S-SHELL-108** Programs.  Opening a file that is an ELF program
  (S-SHELL-115) and has its executable bit runs it (a foreign one is
  refused, S-SHELL-111).  One without the bit is S-SHELL-117; a library,
  object file or core dump is never run (S-SHELL-118).  Test:
  Workspace/t_Launcher.m, Contract Shell/t_Opening.m.
- **S-SHELL-109** Scripts.  A file starting with "#!" is never run by
  opening it: the application that claims it opens it, else the text
  editor, whether or not it is executable (classic convention; Run or a
  terminal runs it).  A `.desktop` file that is no launcher (S-SHELL-140)
  opens the same way.  Test: Workspace/t_Launcher.m, Contract
  Shell/t_Opening.m.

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

## 1.2.1 ELF files and the executable bit (115 to 119)

- **S-SHELL-115** Roles.  An ELF file is known by its header, never by its
  name or permissions, as one of: a program, a shared library, an object
  file or a core dump.  The header's type decides: a fixed-address
  executable is a program, a relocatable file an object file, a core file
  a core dump.  A shared object is a program when its dynamic section
  flags it a position-independent executable (static ones included), or
  when it asks for an interpreter and does not name itself (no SONAME);
  any other shared object is a library, so a library that can also run
  (the C library, which has an interpreter and a name) is a library.
  Any other type, a damaged class or byte order, a short or unreadable
  file is no ELF file.  Only the header, the program headers (at most
  256) and the dynamic section (at most 64 KiB) are read.  Test:
  Core/t_ExecutableRole.m ("roles by header", "not ELF or damaged").
- **S-SHELL-116** Kind and picture.  A file whose name gives no kind is
  read for its role (with the decoration, S-CORE-027; not on a share that
  can stall).  Its kind is "Executable", "Shared Library", "Object File" or
  "Core Dump"; any other file keeps the kind of S-CORE-018's descriptions
  (a script with a bit is "Executable", a plain file "Document").  A
  program wears the program picture of the theme whether or not it has its
  bit, and the picture cache keeps programs apart from documents of the
  same extension (an empty one included).  Decision (differs from the old
  application, which shows every ELF file as a document): the user asked
  for programs to be recognized by their header.  Test:
  Core/t_ExecutableRole.m ("files and kinds"), Workspace/t_ProgramIcon.m,
  Contract Shell/t_ProgramBit.m.
- **S-SHELL-117** Opening a program without its bit, in a window, on the
  Desktop or in a Dock stack, never runs it as it is and never
  offers it to an application or the text editor.  What happens is
  decided from the role, whether it is foreign, whether the system lets
  the user run it, whether the user owns it (the administrator counts as
  owner), its bits and whether its volume is read-only:
  1. Foreign (S-SHELL-110): refused with the alert of S-SHELL-114, with
     or without bits; no mark is offered, as it could not run anyway.
  2. The system lets the user run it: it runs (S-SHELL-108).
  3. Owned, without the owner's bit, on a writable volume: a modal alert
     titled "<name> could not be opened" says "\"<name>\" is a program, but
     it cannot be opened because it is not marked as executable." and asks
     "Do you want to mark it as executable for its owner and open it? Only
     open programs that come from a source you trust."  Buttons: "Cancel"
     (the default, Return) and "Mark as Executable and Open".
     Cancel changes nothing.
  4. Owned, without the bit, on a read-only volume: the same first
     sentence ending ", and the volume it is on is read-only."
  5. Not owned and without any bit: ending ", and only its owner can change
     that."
  6. Carrying a bit the system does not let the user use (another user's
     bit, a volume mounted without programs): "\"<name>\" is a program,
     but you are not allowed to run it, or the volume it is on does not
     allow programs to run."
  Cases 4 to 6 use the alert of S-SHELL-123 with the message of case 3
  and one OK button.  Decision (differs from the old application, which asked "Trust
  This Application?" for every ELF file, libraries, core dumps and
  foreign programs included, and gave every user the bit): the user asked
  for the classic handling.  Test: Core/t_ExecutableRole.m ("what opening
  does", "texts"), Workspace/t_Launcher.m ("programs without the
  executable bit"), Contract Shell/t_ProgramBit.m.
- **S-SHELL-118** Not programs.  A shared library, an object file or a core
  dump is never run and never offered a mark, whatever its bits.  When an
  application claims it, it opens there; otherwise the alert of S-SHELL-123 says
  "\"<name>\" is a shared library, not a program, and cannot be opened."
  (or "an object file", "a core dump").  They are not "programs" for the
  Dock either (S-DOCK-070).  Test: as S-SHELL-117.
- **S-SHELL-119** Marking.  After the user agreed, the file is read again;
  when it is still a program, the owner's executable bit is added to the
  mode it has then, and nothing else changes (no group or other bit).  When
  that fails the alert of S-SHELL-123 says "\"<name>\" could not be marked as
  executable: <reason>." and nothing runs.  Then it is run as any program
  (S-SHELL-100), foreign check included.  The bit is never set without the
  question.  Test: Core/t_ExecutableRole.m ("facts and marking"),
  Workspace/t_Launcher.m, Contract Shell/t_ProgramBit.m.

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
- **S-SHELL-123** Alert text (shown as the toolkit's alert, S-SHELL-124).  The bold message is "Application Error"
  ("Programmfehler" in German), the text below it the message here.
  The message says 'The application "<name>" exited with status N.' or 'The
  application "<name>" was ended by signal N.', then a blank line and
  the tail of the stderr: the last 20 lines, at most 4000 bytes, starting
  at a line start (or at the end of one very long line), never inside a
  UTF-8 sequence, without trailing blank lines; "It printed no error
  message." when nothing is left.  Decision (differs from the card, which
  shows all of the stderr): the user asked for the tail; the log has the
  rest.  A program that was never started (S-SHELL-114) is titled "<name>
  could not be opened".  Test: Platform/t_LaunchEnvironment.m ("stderr tail",
  "alert texts"), Contract Shell/t_Opening.m.
- **S-SHELL-124** The alert is scheduled from a timer in the default mode
  on the main thread, not sent as a performer.  Card: Q-B-0067.  It is the
  toolkit's alert (NSAlert, GWAlert.h), as every message of the application
  is (Operations.md, S-OPS-009): application-modal, under the system's
  caution sign, with one OK button that Return presses; a long stderr tail scrolls inside the alert and can be
  copied.  Several failures are told one after another.  Decision (the user
  asked for the standard alert; the old application, run Dec 26, shows the
  same modal alert headed "Application Error"): it replaces the non-modal
  panel of its own used before.  Test: Workspace/t_Launcher.m (the text
  seam), Workspace/t_Alerts.m (an NSAlert, no window of its own), Contract
  Shell/t_Opening.m, Shell/t_ProgramBit.m, German/t_GermanAlerts.m.
- **S-SHELL-125** Preloads and the program.  A program with the
  set-user-ID or set-group-ID bit gets none of the table's variables of the
  `LD_` family (its loader ignores them, and desktop libraries have no
  business in a program with other rights); the module variables it still
  gets.  Decision (differs from the old app, which hands them over, seen
  Dec 25; the effect is the same, since the loader drops them).  In
  `LD_PRELOAD` spaces separate libraries as well as colons, as the loaders
  read it, so a library the caller named either way is not added again; the
  caller's list is kept as written.  A program of another word size or
  system is refused before it starts (S-SHELL-111), so no library of the
  wrong kind is ever preloaded.  On Windows the table is not used.  Test:
  Platform/t_LaunchEnvironment.m ("the menu modules on a given system",
  "set-ID programs").

- **S-SHELL-126** Missing libraries.  When a program that failed inside
  the watch (S-SHELL-122, not by a signal) left the loader's message that a
  library was not found in its stderr, there is no crash alert
  (S-SHELL-123): the program never ran.  The messages are those of glibc
  ("error while loading shared libraries: X: cannot open shared object
  file"), musl ("Error loading shared library X: No such file or
  directory"), the FreeBSD loader ('Shared object "X" not found') and the
  OpenBSD loader ("can't load library 'X'"); every library named is taken,
  each once.  A library that is there but cannot be used (wrong class, a
  missing symbol) is no missing library and keeps the crash alert.  The
  exit status is not used, since the loaders differ in it.  Instead an
  alert (the toolkit's NSAlert, from a timer as in S-SHELL-124) says
  '"<name>" cannot be opened because software it needs is missing.' and
  'It needs <libraries>, which cannot be found on this computer.', then
  'PackageManager can install <packages>.' with Install (the default) and
  Cancel, or, when no package is known, 'No package that provides it is
  known.' with OK.  This holds for every launch (Dock, viewers, Open With,
  documents, Run), since all of them start programs here.  Decision
  (differs from the old app, seen Dec 26: it shows its crash alert with the
  loader's message and offers nothing).  Test: Platform/t_MissingLibraries.m
  ("loader messages"), Workspace/t_Launcher.m ("missing libraries"),
  Contract Shell/t_MissingLibrary.m.
- **S-SHELL-127** The packages.  An application bundle's
  `Resources/Dependencies.plist`, the file PackageManager reads when an
  application starts, names them; the application cannot start to read it
  itself, so the launcher does.  Without one, the system's file search is
  asked on a worker thread, at most 60 seconds a library: `apt-file search
  -l -x '/X$'` on Debian and its descendants, `pacman -Fq X` on Arch,
  `pkg provides '/X$'` on FreeBSD, `pkg_locate /X-with-its-major-version.`
  on OpenBSD (any minor version serves).  Names only, without version or
  repository, each once.  A system without the tool knows no package.
  Test: Platform/t_MissingLibraries.m ("the providing package").
- **S-SHELL-128** The hand-off.  Install writes a request in the shape of a
  Dependencies.plist (the bundle's own file with its per-system entries,
  plus the packages found) to `<temporary folder>/WorkspacePackageRequests/
  <name>.plist` and starts PackageManager's installer, the application
  OnDemand, with the file as its argument; OnDemand installs what a .plist
  argument lists and names the install after the file.  When OnDemand
  cannot be started, an alert says 'PackageManager cannot be found.'
  Test: Platform/t_MissingLibraries.m ("the request PackageManager gets"),
  Workspace/t_Launcher.m, Contract Shell/t_MissingLibrary.m (a stand-in
  OnDemand in ~/Applications records the request).
- **S-SHELL-129** Missing helper programs.  A helper program the
  application runs that is not installed (smbnetfs and sshfs for network
  mounts, fuseiso, squashfuse and archivemount for disk images and
  archives, bsdtar for Compress and Extract, sudo for writing images) gets
  the offer of S-SHELL-126 to S-SHELL-128 through the same code: the alert
  keeps its own title and text, and adds 'PackageManager can install
  <packages>.' with Install and Cancel, or 'No package that provides it is
  known.' with OK.  The package is found by the file search for an
  executable of that name in a bin or sbin folder (`apt-file search -l -x
  '/s?bin/X$'`, `pacman -Fq /usr/bin/X`, `pkg provides '/s?bin/X$'`,
  `pkg_locate /bin/X`), and the request is named after the program.  The
  text that says a program is missing is made in one place
  (GWMissingProgramMessage in GWCoreServices), which remembers the last 32
  such texts with their programs, so the alert that shows one (operations,
  disk images, Connect to Server, image writing) knows it again, also
  inside a longer sentence, without the layers between carrying the name.
  A disk image kind that only one program serves names that program.  The
  cloud extension's rclone is not covered (an extension links nothing of the
  application).  Decision (the old app names the install command of
  smbnetfs, dev 55148a1f; here PackageManager installs it, as for
  libraries).  Test: CoreServices/t_MissingProgram.m,
  Platform/t_MissingLibraries.m, Workspace/t_Launcher.m, Contract
  Shell/t_MissingLibrary.m ("a helper program that is missing").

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

## 1.5 Desktop entries (14x)

- **S-SHELL-140** A `.desktop` file that has the executable bit, is of Type
  Application and whose program exists (S-SHELL-310, TryExec included) is a
  launcher.  It is shown under its Name
  with its Icon (an absolute path, or the name in the hicolor theme or
  pixmaps).  Opening it runs its Exec with every file and address field code
  expanded to nothing, in its Path folder, in the terminal program of the
  preferences when Terminal=true.  A file that fails these checks is an
  ordinary text file: it keeps its file name and picture, and opens in the
  text editor unless an application claims it.  Reason for the executable
  bit (user decision): a downloaded file must not run under a name and
  picture of its own choosing.  Test: Platform/t_URLOpener.m, Workspace/t_Launcher.m,
  Contract Shell/t_Opening.m.
- **S-SHELL-141** Location files.  Opening a file named as a location file
  (`.webloc`, `.inetloc`, `.ftploc`, `.afploc`, `.mailloc`, `.newsloc`,
  `.fileloc`, `.url`, any case) without choosing an application opens the
  link it holds through the URL opener (S-SHELL-300): an sftp link shows
  Connect to Server filled in (S-NET-206), a web link goes to the browser.
  The link is the URL key of a property list (XML, binary or text), the URL
  line of the InternetShortcut group of a `.url` file, or, in an empty file,
  the url resource (id 256) of the classic fork.  A file that holds no
  absolute link, or is larger than 64 KB, opens as any document.  Only files
  so named are read.  Observed in the old application: srv.webloc and
  srv2.url with sftp links open Connect to Server filled in.  Test:
  Core/t_LocationFile.m, Workspace/t_Launcher.m, Contract
  Shell/t_LocationLinks.m.

## 1.6 Files for an application that is starting (15x)

Opening several documents at once (a selection, Open With, a request of
another process) hands them to the launcher one at a time.  The first one
starts the application with its launch argument; the others come a moment
later, while its process lives but cannot be asked yet: a GNUstep
application answers only once it has registered its connection, which a
slow one (a Windows program under Wine, say) does seconds after its start.
Taking that silence for "an X11 program that cannot be asked" loses every
file but the first without a word, a defect of the old application.

- **S-SHELL-150** One process.  While the process the launcher started for
  an application runs and the application is not listed as running, no
  second copy of it is started: a launch request is accepted and brings it
  forward (S-SHELL-154), a file waits for it (S-SHELL-151).  This holds for
  as long as the process runs, not only for a while after its start, so a
  program that never announces itself is never started twice.  An
  application listed as running gets the file at once.  Test:
  Workspace/t_OpenQueue.m ("launcher"), Contract Shell/t_OpenQueue.m.
- **S-SHELL-151** Order.  Files that wait are kept in one queue for each
  application, in the order they came, and are handed over in that order
  once it is listed as running; the first one, which went with the launch
  arguments, reaches it before them.  A file that comes while others wait
  for the same application joins the end of the queue, even when the
  application could be asked by then, so it never overtakes them.  A file
  that comes while a queue is being handed over waits for the next round,
  so none is lost or handed over twice.  Test: Workspace/t_OpenQueue.m
  ("order"), Contract Shell/t_OpenQueue.m (three documents opened at once
  arrive in order; the old application loses two of them).
- **S-SHELL-152** Rounds.  The queues are looked at about every 0.2 s from
  a timer on the main run loop, in the default and the modal panel modes,
  and the timer stops when no file waits.  Nothing blocks or sleeps while
  waiting and no thread is used: the application list is read once a
  round.  Test: Workspace/t_OpenQueue.m.
- **S-SHELL-153** Giving up.  The files of an application are given up when
  its process ends before it is listed as running, or when it has not been
  listed within 30 s of its start.  Each time one line goes to the log,
  "Launch: <name> was not given "<file>", ...: <reason>", with every file
  in order and the reason (it ended before it could be asked, or it did
  not answer within 30 s of its start).  The start's own alert
  (S-SHELL-122) says why a process failed.  Test: Workspace/t_OpenQueue.m
  ("log line", "launcher").
- **S-SHELL-154** Programs that never answer.  A file or launch request
  for an application whose process runs but is not listed brings that
  process's windows forward at once (a window of the process is activated,
  else the application is raised by process id), whatever the waiting.  So
  a plain X11 program in a bundle comes forward each time it is opened,
  as before, and is never started a second time; a file for it that it can
  never be asked to open is given up once 30 s have passed since its start
  (S-SHELL-153).  Test: Contract Shell/t_OpenQueue.m (opened again within
  and after 30 s, it comes forward and no second copy starts).
- **S-SHELL-155** Temporary files and addresses.  A temporary file waits,
  is ordered and is given up in the same way; a new process gets
  `-GSTempPath <file>` and a running one gets it as a temporary file.  An
  address for a GNUstep application that declares its scheme (S-SHELL-302)
  does the same with `-GSOpenURL <address>`.  The NSWorkspace call
  `openTempFile:` of another process is accepted under the name Workspace
  like `openFile:` (S-PLAT-704) and ends here.  Test:
  Workspace/t_OpenQueue.m ("launcher").
- **S-SHELL-156** Launch requests.  The NSWorkspace call
  `launchApplication:` of another process (the search of the menu bar,
  AppGarden, `gopen`) is accepted under the name Workspace like `openFile:`
  (S-PLAT-704) and ends in the launcher, so the application gets the
  environment (S-SHELL-102) and the watch of one the user opens here.
  Without an answer NSWorkspace starts it in the asking process, with
  neither.  A name no application has is refused.  Test: Contract
  Shell/t_LaunchRequest.m.
- **S-SHELL-160** Open in Workspace.  The Info plist declares the service
  Open in Workspace, with the titles the earlier application gives it in
  other languages, for a selected text or selected files,
  sent as `openInWorkspace:userData:error:` to the name `Workspace` of
  S-PLAT-704, so the Services menu of any GNUstep application lists it.
  The earlier application declares the same entry under the same name, so
  the entry works whichever of the two the services cache took (both share
  one bundle identifier, and the cache builder reads the first bundle it
  finds for both).  Each line of the text is a path: blanks and line ends
  around it are left out, `~` is the home folder, and a file URL names its
  path as for FileManager1 (S-PLAT-701); each path is named once.  Selected
  files are taken as they are.  Every item opens as `openFile:` opens it: a
  folder in its window, anything else as a double click opens it.  When
  nothing opens, the asking application reports "<text> does not exist."
  (the earlier application opens only one plain path and is silent
  otherwise).  Test: Platform/t_Services.m, Workspace/t_InfoDeclarations.m,
  Contract Shell/t_OpenInService.m.
- **S-SHELL-161** Declarations shared with the earlier application.  Both
  applications carry the bundle identifier `org.gnustep.Workspace`, and the
  services cache builder (`make_services`) then reads the first of the two
  bundles it finds for both, so whatever the other one declares is lost.
  The Info plist therefore declares every type and service the earlier
  application's installed plist declares, with the same extensions, picture
  names, menu titles, message and port: saved searches (`savedSearch`,
  SmartFolder.tiff), web location files (`webloc`, FileIcon_WebLink.tiff,
  which opens the link it holds, S-SHELL-141) and Open in Workspace
  (S-SHELL-160); its own additions (sftp links, selected files for the
  service) come on top.  This bundle ships no FileIcon_WebLink.tiff, so in
  it such files keep the plain document picture; the name is declared for
  the earlier bundle's sake.  Test: Workspace/t_InfoDeclarations.m (against
  a snapshot of the earlier declarations in
  Workspace/Support/EarlierAppDeclarations.plist), Contract
  Shell/t_OpenInService.m (the cache built with the application under test
  found first lists both bundles for both types).

## Cards covered and left out

Covered: Q-B-0041, Q-B-0042, Q-B-0055, Q-B-0066, Q-B-0067, Q-B-0082,
Q-B-0083.  Not covered here: Q-B-0059 (tools are never taken from relative
PATH entries) is kept by the existing tool lookup in the Workspace sources
and belongs to a later part.

## Open questions

1. The cards do not name the scale and toolkit variables.  `QT_SCALE_FACTOR`,
   `WINIT_X11_SCALE_FACTOR` and `GDK_SCALE` are chosen here.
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
    The user domain is read through a fresh defaults object (Q-B-0034),
    synchronized before it is asked: a new defaults object holds no
    persistent domain until then, so without it no line the user recorded
    was ever grabbed.  The table is read at the start and on the change
    notice; a line written without a notice waits for the next start.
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
  directly, and the user's domain written by another process); contract
  Shell/t_GlobalShortcutLine.m (a recorded line runs on the real keyboard).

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

# Part 4: URL opener (30x)

Decision of 2026-12-21 (user): the rewrite gets its own URL opener
(Q-B-0114, Q-B-0115, Q-B-0116).  It reads the freedesktop text files
itself: the MIME Applications Associations specification
(`mimeapps.list`, `mimeinfo.cache`), the Desktop Entry specification
(`.desktop` files) and the XDG Base Directory specification, all public
freedesktop.org specifications.  No GNOME, GLib, GTK or gio library and no
`xdg-open`: the card says why (Q-B-0114: xdg-open is not on every system).
This part replaces the sentence of S-SHELL-104 that leaves URLs with the
system's handling: an address now ends in the launcher too.  Written clean
room from the cards and the specifications.

- **S-SHELL-300** Purpose.  Opening an address (a link of Help, a web page
  of Cloud Storage's sign-in, a line of Run that is an address) starts the
  program the user has chosen for its scheme.  Every `openURL:` of the
  application goes through `GWLauncher openURL:`; none uses
  `NSWorkspace openURL:` any more.  Cards: Q-B-0114.  Tests:
  Workspace/t_Launcher.m ("addresses"), Platform/t_URLOpener.m.
- **S-SHELL-301** Folders (XDG Base Directory specification).  Config
  folders: `XDG_CONFIG_HOME` (default `$HOME/.config`) followed by
  `XDG_CONFIG_DIRS` (default `/etc/xdg`).  Data folders: `XDG_DATA_HOME`
  (default `$HOME/.local/share`) followed by `XDG_DATA_DIRS` (default
  `/usr/local/share:/usr/share`).  A variable that is empty or has only
  relative entries takes its default; a relative entry in a list is
  ignored, as the specification says.  Duplicates are dropped.  Test:
  Platform/t_URLOpener.m ("folders").
- **S-SHELL-302** Routing and the GNUstep applications.  A file address is
  opened as a file (the existing file path).  For any other address the
  order is: (1) a GNUstep application that declares the scheme in the
  `CFBundleURLTypes` of its bundle, as `NSWorkspace
  getBestAppInRole:forScheme:` answers, wins over every desktop entry
  (Q-B-0115).  It is asked through the workspace when it runs
  (`NSWorkspace openURL:`, which hands it the address by distributed
  objects), is started by the launcher with `-GSOpenURL <address>` when it
  does not, and an address for one that is still starting waits for it like
  a file does (S-SHELL-105).  (2) Else the freedesktop handler
  (S-SHELL-304 to S-SHELL-308).  (3) Else S-SHELL-318.  The workspace's own
  list of GNUstep applications is its cache, refreshed by the system; the
  freedesktop files are read again on every open, so a handler installed
  while Workspace runs counts at once (Q-B-0114).  Cards: Q-B-0114,
  Q-B-0115.  Test: Workspace/t_Launcher.m only for the freedesktop side (the
  GNUstep side needs an installed application list).
- **S-SHELL-303** Reading an association list.  `mimeapps.list` and
  `mimeinfo.cache` are read leniently: blank lines and `#` comments are
  skipped, `[Group]` lines start a group, `key=value` lines add a key
  (blanks around the key and the equal sign are ignored, the first of two
  equal keys wins), and anything else, such as a stray line, a broken
  group line or a line before the first group, is lost alone.  A value is a
  list split at semicolons; `\;` is a semicolon inside an item and empty
  items are dropped.  A file that cannot be read, or is not UTF-8, counts as
  absent.  Card: Q-B-0116.  Test: Platform/t_URLOpener.m ("association
  list").
- **S-SHELL-304** Order of the lists (MIME Applications Associations
  specification, "File locations").  For the type `x-scheme-handler/<scheme>`
  (the scheme in lower case; a scheme that is not letter, then letters,
  digits, `+`, `-`, `.` has no handler) the files are read in this order:
  `XDG_CONFIG_HOME`, then each of `XDG_CONFIG_DIRS`, then the
  `applications` folder of `XDG_DATA_HOME`, then of each of
  `XDG_DATA_DIRS`.  Within a folder the list named for each desktop of
  `XDG_CURRENT_DESKTOP` (a colon separated list, lower case, as
  `<desktop>-mimeapps.list`) comes before `mimeapps.list`, and in each
  `applications` folder `mimeinfo.cache` (group `MIME Cache`) comes after
  its lists: "each directory's own list, then its cache" (Q-B-0115).  The
  candidates are: first every `Default Applications` entry of every list in
  that order, then the `Added Associations` entries and the cache entries in
  the order of their files; duplicates keep their first place.  Card:
  Q-B-0115.  Test: Platform/t_URLOpener.m ("precedence").
- **S-SHELL-305** Removals.  A `Removed Associations` entry hides the
  same desktop file id only in lists of lower precedence than its own file
  (later in the order of S-SHELL-304); it hides nothing the same file adds
  or names as default.  It applies to the defaults, the added entries and
  the caches below it.  Card: Q-B-0115.  Test: Platform/t_URLOpener.m
  ("precedence").
- **S-SHELL-306** String escapes.  In the values of a desktop entry the
  escapes `\s` (space), `\n`, `\t`, `\r` and `\\` are resolved; any other
  backslash sequence, and a backslash at the end, stays as written, since
  Exec lines in the wild depend on that (Q-B-0116).  Test:
  Platform/t_URLOpener.m ("escapes").
- **S-SHELL-307** Desktop file ids.  An id names a file below the
  `applications` folder of a data folder; the folders are searched in the
  order of S-SHELL-301.  An id must end in `.desktop` and have no slash or
  leading dot.  A dash may stand for a subfolder (`a-b.desktop` is
  `a-b.desktop` or `a/b.desktop`, the Desktop Entry specification's file
  id rule).  A file that is refused by S-SHELL-310 does not hide a valid
  file of the same id in a later folder (the choice made here; the
  specification only says the first file is used).  Test:
  Platform/t_URLOpener.m ("lookup by id").
- **S-SHELL-308** The handler.  The first candidate (S-SHELL-304) that is
  a valid entry (S-SHELL-310), is not `Terminal=true` (nothing here can
  run a terminal program), can take this address (S-SHELL-314) and whose
  program exists (S-SHELL-316) is the handler; the others are skipped
  without a word.  `NoDisplay=true` does not disqualify an entry: it only
  keeps it out of menus (Desktop Entry specification), and scheme handlers
  often have it.  `OnlyShowIn` and `NotShowIn` are for menus too and are
  not read.  `MimeType` is not checked for an id the user's own lists name.
  Cards: Q-B-0114, Q-B-0115.  Test: Platform/t_URLOpener.m ("handler for a
  URL").
- **S-SHELL-310** Strict reading.  A desktop entry is read strictly,
  because a handler launched from a misread line would run the wrong
  command (Q-B-0116).  The file is refused when: it is not valid UTF-8;
  its first group (leaving blank lines and comments aside) is not
  `[Desktop Entry]`; a group line is not `[name]`, has `[` or `]` inside
  the name, or a group occurs twice; a line is not a comment, blank, group
  or `key=value`, or comes before the first group; a key name has other
  characters than letters, digits and `-` (plus an optional `[locale]`
  suffix) or occurs twice in its group.  Then the entry is refused when
  `Type` is not `Application`, `Name` or `Exec` is missing or empty,
  `Hidden` or `Terminal` is present and not exactly `true` or `false`,
  `Hidden` is `true` (the entry was deleted), or `TryExec` names a program
  that does not exist or cannot run (searched on the absolute `PATH`
  entries of the process).  Keys of other groups (`[Desktop Action ...]`)
  are checked for form only and then ignored.  Test: Platform/t_URLOpener.m
  ("strict desktop entry").
- **S-SHELL-311** Keys used.  `Name`, `Exec`, `TryExec`, `Icon`, `Path`
  (the working directory, used when it is an existing folder) and
  `Terminal`.  Localized keys (`Name[de]`) are ignored: the name is used
  only for the `%c` code and in the log.  `DBusActivatable` is not used.
- **S-SHELL-312** Exec words (Desktop Entry specification, "The Exec
  key").  The value, after S-SHELL-306, is split at spaces.  A word may be
  quoted in double quotes; inside quotes a backslash before `"`, `` ` ``,
  `$` or `\` yields that character and a backslash before anything else is
  kept with its character.  Outside quotes the reserved characters (space,
  tab, newline, `"`, `'`, `\`, `>`, `<`, `~`, `|`, `&`, `;`, `$`, `*`, `?`,
  `#`, `(`, `)`, `` ` ``) are refused: a command line that needs a shell
  is refused, never run through one (so single quotes, `sh -c '...'` and
  pipes make the entry unusable; open question 1).  An unclosed quote is
  refused.  An empty quoted word stays an empty argument.  No shell and no
  variable expansion is involved.  Test: Platform/t_URLOpener.m ("Exec
  words").
- **S-SHELL-313** Field codes.  `%%` is a percent sign.  `%u` and `%U` are
  the address as one word (this opener opens one address at a time), `%f`
  and `%F` the path of a file address, `%c` the `Name`, `%k` the path of the
  desktop file, `%i` the two words `--icon <Icon>` (nothing when there is no
  icon; it must be a word of its own).  The deprecated `%d %D %n %N %v %m`
  expand to nothing, and a word that is only such a code disappears.  A code
  may stand inside a word (`--url=%u`).  A code inside quotes (other than
  `%%`), an unknown code, a lone `%` at the end, or a first word that holds
  a code refuses the line (the specification says field codes do not belong
  inside quotes; unknown codes are reserved, so a strict reader refuses
  them).  Test: Platform/t_URLOpener.m ("Exec words").
- **S-SHELL-314** What can take an address.  An entry whose Exec has no
  `%u`, `%U`, `%f` or `%F` cannot receive the address and is not a handler
  for any address.  `%f` and `%F` take only file addresses, so an entry with
  only those is no handler for a web address.  Test: Platform/t_URLOpener.m
  ("Exec words", "handler for a URL").
- **S-SHELL-315** One address, one run.  Each call opens one address; no
  second address is gathered into `%U`.
- **S-SHELL-316** Program.  The first word is the program.  An absolute
  path is used as it is; a word with a slash that is not absolute is
  refused; any other name is searched in the absolute entries of `PATH` (a
  relative entry is never searched, as with every tool lookup of the
  application, Q-B-0059).  It must be an executable file.  Test:
  Platform/t_URLOpener.m ("handler for a URL").
- **S-SHELL-317** Start.  The program is started by `GWLauncher` like any
  program the user asked for: the launch environment (S-SHELL-101 to
  S-SHELL-103, so a Qt browser opens at the desktop scale), the foreign
  binary check (S-SHELL-110), the out-of-memory reset and the ten second
  watch with its alert (S-SHELL-120 to S-SHELL-124).  `YES` is returned
  when the process started.  A failure of the program after that shows the
  launcher's alert, not a second one.  Cards: Q-B-0114.  Test:
  Workspace/t_Launcher.m ("addresses").
- **S-SHELL-318** Nothing handles the address.  When no GNUstep application
  and no valid freedesktop handler is found, nothing is started and the
  non-blocking launcher alert says "No application opens <scheme> links."
  with the address and a hint, as S-SHELL-123 does for a failed launch.
  The call returns `NO`.  A handler that is registered but whose program is
  gone does not alert on its own: it is skipped (S-SHELL-308), so the
  next candidate or this alert follows; no error panel is raised for a
  missing handler (Q-B-0114).  Cards: Q-B-0114.  Test:
  Workspace/t_Launcher.m ("addresses"); Platform/t_URLOpener.m
  ("handler for a URL").

## Cards covered and open questions (part 4)

Covered: Q-B-0114, Q-B-0115, Q-B-0116.

1. Quoting is stricter than some desktops: an Exec line with single quotes,
   a shell pipe or an unquoted `$` makes the entry unusable (S-SHELL-312),
   as Q-B-0116 asks, with the consequence that some handlers in the wild are
   skipped.  Say if single quotes should be understood.
2. Q-B-0114 says Workspace "asks the user" when nothing is registered.
   S-SHELL-318 shows a non-blocking alert and offers no chooser.  A chooser
   (list of applications that claim any `x-scheme-handler`) would be new
   work.
3. `Terminal=true` entries are skipped (S-SHELL-308); a terminal could be
   run through the configured terminal program of Open in Terminal.
4. The GNUstep side (S-SHELL-302) uses the workspace's cached application
   list; it is not re-read per open.
5. `NSWorkspace`'s `Open URL` service fallback is not used.

---

# Part 5: ending on a signal (33x)

Decision of 2026-12-21 (user): quit cleanly on SIGTERM and SIGINT
(Q-B-0058) instead of dying.

- **S-SHELL-330** SIGTERM and SIGINT end the application the way the Quit
  command does, so the state of the windows is saved.  The signal handler
  does no work: it writes the signal number to a pipe (a non-blocking pipe
  with close-on-exec ends, so a full pipe drops a signal and never blocks the
  handler), and the main run loop reads the pipe and runs the action, which
  is the normal terminate.  Quitting from inside a handler that interrupted
  a window system call can deadlock on the display lock.  The listener stays
  armed after an action, so when the quit is refused (a dialog, a running
  operation) the next signal still ends the application.  At the end of
  termination both signals get their default back, so a second signal while
  the application is stuck ending takes it down.  The quit writes "Quitting
  on signal N" to the log first, so an end a signal asked for is told from a
  crash, which leaves no line of its own.  The listener is installed
  once the toolkit has started, so that it replaces the toolkit's own
  handler.  Cards: Q-B-0058 (isolate-external: the toolkit's backend quits
  from its handler).  Test: unit `rewrite/Tests/Workspace/t_TerminationSignal.m`
  (the action runs on the run loop and not in the handler, both signals,
  armed again, default restored on stop).

# Part 6: the key window follows the window manager's focus (34x)

- **S-SHELL-340** A window of the application that the window manager gives
  the keyboard becomes the key window (and the main window where it can be
  one), and the application becomes active, without a click: on a request
  to activate the window, on a request addressed to the frame the window
  manager put around it (a pager, or a search by name, finds the frame
  first), and when the focus is set on the window without a request to
  take it.  The toolkit's X11 back end makes a window key only on the
  window manager's WM_TAKE_FOCUS, and drops the first one after a window
  was shown again while another window is key; the window then held the
  keyboard but was not key, so File > Open did nothing after the window
  manager brought a viewer forward (seen on Debian).  So the application
  watches the window manager's active window (_NET_ACTIVE_WINDOW on the
  root) on a connection of its own, and when it names a window of the
  application that holds the keyboard (S-PLAT-314), is visible, not
  minimized, can become key and is not key, makes it key as the toolkit does
  on a request it acts on.  A window named active without the keyboard is
  left alone (the window manager has not focused it, or the application
  has made another window key since), so are a window that is never key
  (the Dock) and, while a modal panel is
  up, every window that does not work when modal.  A hidden application is
  left alone, and so is a window other than the taker during a key
  handover (S-VIEW-337).  The old application has the same back end and so the same
  bug.  Test: unit `rewrite/Tests/Workspace/t_KeyFocus.m` (playing the
  window manager on a private X server: focus and active window, a frame
  focused, active without the keyboard, a window that is never key);
  contract `Tests/Contract/Shell/t_KeyFocus.m` (an X11 clock has the focus,
  then the viewer is activated on request, through its frame and by a
  plain focus, and is key each time).

# Part 6b: the main thread stall watch (35x)

- **S-SHELL-350** With the default `GWStallWatch` set (the contract
  suites set it), a main thread that has not turned its run loop for a
  second is written to the log with its stack, again with a new stack at
  three and five seconds while it lasts (one call that does not return
  shows the same stack, a run of slow ones different ones), and once more
  with the whole length of the stall when it turns at last.  A timer on the main
  run loop, in the default, modal panel and event tracking modes the
  application's own loops run in, counts the turns; a thread of its own
  looks at the count four times a second.  The stack is taken by the main
  thread itself: the watcher sends it SIGPROF, whose handler only walks
  its stack with the unwinder and writes a byte to a pipe; the watcher
  names the frames (library, offset in it, and the nearest exported
  function or method).  No stack is taken on Windows.  The contract
  runner prints the stalls of a suite that failed, so a test that waited
  in vain on a stuck application shows where it was stuck.  Test: unit
  `rewrite/Tests/Workspace/t_StallWatch.m` (no report while the main
  thread turns, also in a modal loop; a report with the stack naming the
  method that holds it; three stacks for a long stall; the end of the
  stall with its length; nothing once stopped).

- **S-SHELL-360** The desktop is on the screen before anything it does not
  need.  At the start the application makes the desktop's window, shows it
  and sends the drawing to the window server; only then does it ask for
  the drag pasteboard (which waits for the pasteboard server, and for its
  start when it is not running), make its 128-pixel icon, build the menus
  and start the Dock, still before the first event is handled, so a drag
  cannot begin without the pasteboard (S-CORE-117).  The full-size picture
  the icon is made of is let go once the icon exists.  Nothing is made for
  validating a menu item: the Look Inside panel, whose window exists from
  its creation on (S-LOOK-012), is made when it is first opened, not when
  the File menu first asks whether the item is on offer.  Measured with
  the helper servers running: the desktop showed 0.84 s after the start
  before and shows after 0.3 to 0.45 s now, of which 0.15 to 0.3 s and 90
  ms of processor time pass before the toolkit hands over to the
  application.  Cards: none.  Test: unit
  `rewrite/Tests/Workspace/t_LookInsideSelection.m` (the menu asks the
  class, no panel is made).

- **S-SHELL-361** What the first picture on the screen is made of is kept
  between starts.  The desktop picture is a file several times the size of
  a monitor that has to be decoded and scaled, the application's icon a
  500-pixel picture scaled to 128; both come out the same at every start.
  The pixels of a monitor's rendering and of the icon are kept in the
  user's caches (`Library/Caches/WorkspaceNext/Renderings`, at most twelve
  files, the oldest go).  A kept rendering is taken only when what it was
  made from is what it is now: its name is made of the picture's path, the
  style, the color under it, the monitor's size and the scale factor, and
  it records the size and the modification time of the picture file; any
  difference, a file cut short or of another layout, and the rendering is
  made anew and kept again.  The file is written on another thread, whole
  or not at all.  With the icon kept, it is set before the desktop window
  is made, so the toolkit does not decode the bundle's picture for the
  window either.  Measured: a start with files cached showed the desktop
  after 368 ms before and after 298 ms now, with 190 ms of processor time
  until idle; about 100 ms of what remains is the toolkit waiting for the
  notification server, which the measuring harness removes before every
  start and a running session keeps, and 40 to 50 ms pass in the loader
  and the runtime before `main`.  Cards: none (performance).  Test: unit
  `rewrite/Tests/Workspace/t_RenderingCache.m` (kept pixel for pixel; not
  taken for another key, a changed, older or missing file, a damaged
  file; only twelve kept), `rewrite/Tests/Workspace/t_DesktopPictureLoad.m`
  (the next start reads no picture and shows the same pixels; another
  style, color, monitor or picture file is read again).
# Part 7: localization (40x)

- **S-SHELL-400** Every string the user reads (menus, windows, alerts,
  sheets, toolbars, the Info window, preferences, operations, the Dock's
  menus, Connect to Server and its questions, search, Look Inside, column
  titles) goes through `GWLocalized(@"English text", @"comment")` of
  `rewrite/Localization/GWLocalization.h`, which looks it up by its English
  text in `Localizable.strings` of the bundle the code is built into: the
  application, GWCore, GWPlatform or an extension (a framework or an
  extension names one of its classes in `GW_LOCALIZATION_CLASS` from its
  GNUmakefile).  A literal of a table that is looked up later is marked
  with `GWLocalizedNoop` where it is written and translated with
  `GWLocalizedKey` where it is shown.  Key and comment are each one
  literal; a message with values is one format with placeholders, never
  put together from translated pieces.  The language is the first of the
  user's `NSLanguages` the bundle has, as everywhere in GNUstep; with
  none, English.  Each part ships `English.lproj` and `German.lproj`,
  installed by its GNUmakefile (`<name>_LANGUAGES`,
  `<name>_LOCALIZED_RESOURCE_FILES`).  `make update-strings` in rewrite/
  runs GNUstep's make_strings over every part (with the two macro names
  renamed to the toolkit's, which make_strings knows) and keeps the
  translations.  Test: unit `rewrite/Tests/Workspace/t_LocalizationKeys.m`.
- **S-SHELL-401** The strings files hold exactly the keys the sources
  name: no key is missing in English or German, no file holds a key no
  source names, every German string is translated (make_strings flags a
  new key untranslated), and a translation keeps the placeholders of its
  key, in any order ("%2$@ ... %1$@").  Test: unit
  `rewrite/Tests/Workspace/t_LocalizationKeys.m`.
- **S-SHELL-402** The menus are built from the one command table with
  English titles and paths, and show each title and menu name in the
  user's language.  The test protocol keeps naming menu items by English
  paths (WTP.h): a path is looked up by the translation of each of its
  names (an item the table does not know, such as a folder of Recent
  Folders, by its own title), and a listing reports the English path of
  each item and its title as shown.  The title of File > Compress for a
  selection is one format per case ("Compress %C%@%C", "Compress %lu
  Items").  The old application reports its paths in the user's language.
  Test: unit `rewrite/Tests/Workspace/t_GermanStrings.m`; contract
  `Tests/Contract/German/t_GermanMenus.m`.
- **S-SHELL-403** The questions, alerts, progress and refusals of file
  operations, the Edit menu's Undo and Redo titles (one format per action,
  "Undo Copy of %@", with the item or "%lu Items" in it) and the reasons
  of GWCore are localized; a reason is translated before it is made a
  sentence.  The names an operation gives follow the language too: a new
  folder is "Neuer Ordner" and a copy "a Kopie.txt" in German (the old
  application keeps the English names in any language).  Test: unit
  `rewrite/Tests/Workspace/t_GermanStrings.m`; contract
  `Tests/Contract/German/t_GermanAlerts.m`.
- **S-SHELL-404** Connect to Server, its password, share and consent
  questions, the server header and the failure reasons of GWPlatform
  (the plain words for what ssh said, the address refusals, the missing
  programs) are localized.  The consent question (S-NET-404) is one whole
  sentence per kind of algorithm and number ("the older cipher %@, which
  is less secure ... using it?"), and one for several kinds with the list
  of their parts, so a language words and inflects each its own way.
  Test: unit `rewrite/Tests/Workspace/t_GermanStrings.m` (the question in
  German); contract `Tests/Contract/German/t_GermanAlerts.m`.
- **S-SHELL-405** Viewer windows are localized: toolbar labels and
  segments (as reported to WTP too), the search field, the status bar
  ("%lu of %lu selected", ", %@ available"), the Trash bar, the sidebar
  section titles and its Trash and System Disk rows, list column titles
  and label names, the facts of the preview column, View Options, and the
  rename questions about dots and extensions.  Folder names on disk stay
  as they are.  GWCore words sizes, item counts and Today/Yesterday in
  the user's language and writes the decimal separator of the current
  locale, as the dates use its formats.  Test: unit
  `rewrite/Tests/Workspace/t_GermanStrings.m`; contract
  `Tests/Contract/German/t_GermanMenus.m` (toolbar labels).
- **S-SHELL-406** The Info window and Summary Info are localized: the
  window title ("Informationen zu %@"), the section titles (stored in
  English in InfoWindowOpenSections), captions, checkboxes, access
  names, label names and messages.  GWItemInfo keeps its row captions as
  English keys, so rules that compare them hold in every language;
  GWCoreLocalizedString shows them from GWCore's table.  Byte counts
  group digits with the separator of the current locale.  Test: unit
  `rewrite/Tests/Workspace/t_GermanStrings.m`; contract
  `Tests/Contract/German/t_GermanAlerts.m`.
- **S-SHELL-407** The Preferences window is localized.  A label is
  looked up whole (S-PREF-201): first in the pane's own Preferences
  table, then in the application's strings, then in GWCore's, which names
  the panes, settings, choices, notes and groups (a group's caption with
  its colon is one key).  Panes and settings stay stored by their English
  names.  Test: unit `rewrite/Tests/Workspace/t_GermanStrings.m`,
  `rewrite/Tests/Workspace/t_PreferencesWindow.m`; contract
  `Tests/Contract/German/t_GermanAlerts.m`.
- **S-SHELL-408** The Dock's menus (tile, folder stack and divider
  menus), the label of the Trash tile, the stack's Open in Workspace row
  and the desktop's menu and volume alerts are localized.  A window's or
  an application's own name is never looked up.  The stack choices are
  matched by their translated group title, so the right setting changes
  in any language.  Test: unit `rewrite/Tests/Workspace/t_GermanStrings.m`.
- **S-SHELL-409** Search is localized: the search bar's label, scope
  and match segments, criteria, operators, choices and spans, its
  buttons, the window title, the built-in sidebar searches and the saved
  search messages.  GWCore names the criteria and the saved search
  refusals; the bar shows them through GWCoreLocalizedString, and the
  sidebar keeps a built-in search's English name to find its query.
  Test: unit `rewrite/Tests/Workspace/t_GermanStrings.m`.
- **S-SHELL-410** Look Inside (its strip buttons, facts and player
  buttons), Open With (menu, chooser, Info window notes and its
  questions), the start-up folder alert, the Network window title and the
  help texts are localized.  Look Inside names its facts by English keys
  (GWFactTitles) and shows them translated.  Test: unit
  `rewrite/Tests/Workspace/t_GermanStrings.m`.
- **S-SHELL-411** The remaining panels and messages are localized:
  writing an image to a disk, Rewind and its schedule, Go to Folder,
  Run, History, opening disk images and aliases, renaming disks, Open in
  Terminal, and the launcher's questions and crash reports.  GWPlatform
  words why a disk cannot take an image or be ejected, launch failures
  and the kind of a foreign program; a message never ends in a fragment
  added to it ("erased%@"), each case is a whole sentence.  Test: unit
  `rewrite/Tests/Workspace/t_GermanStrings.m`.
