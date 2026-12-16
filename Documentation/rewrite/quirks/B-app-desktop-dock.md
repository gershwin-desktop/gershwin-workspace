# Quirk cards: Workspace app, Desktop and Dock (B)

This file holds the quirk cards for the Workspace application and the Desktop and Dock code under Workspace/ (top-level product sources and Workspace/Desktop/). It covers what the current code does that is unusual, the reason it does so, and where to look. Per the clean-room rule, the cards are prose only: they paraphrase behaviour and rationale, contain no copied code, pseudo-code or comment text, and give file and line locations only.

### Q-B-0001: AVFS claims only archive formats
- Area: Volumes
- Location: Workspace/AVFSMount.h:113-117, Workspace/AVFSMount.m:249-250, Workspace/VolumeManager.h:124-127
- Behaviour: The AVFS helper is offered only for archives and compressed files. SSH/SFTP paths go to the sshfs helper and ISO images to the fuseiso helper, so AVFS must not claim them.
- Why: Each FUSE helper handles its own formats better, and two helpers on one file would conflict.
- Cause: ours
- Test: missing

### Q-B-0002: Related user data is looked up only in standard user locations
- Area: AppShell
- Location: Workspace/AppDataTrash.h:18-20, Workspace/AppDataTrash.m:457-462, Workspace/AppDataTrash.m:474-476
- Behaviour: Data paths belonging to an application bundle are derived from the running system's user directories (search paths, the defaults root, the user Library) and matched against the bundle identifier. Nothing is found by scanning the filesystem, and nothing is offered for a path that is not a bundle.
- Why: A broad search could offer unrelated files for trashing.
- Cause: ours
- Test: missing

### Q-B-0003: Reverse-DNS identifiers also match on their last segment
- Area: AppShell
- Location: Workspace/AppDataTrash.m:536-538
- Behaviour: Candidate names for an application include the last dot-separated part of its identifier, because the standard last-path-component call does not split on dots.
- Why: Many applications store their data under just the final name component.
- Cause: ours
- Test: missing

### Q-B-0004: Trashing user data skips failures and renames on collision
- Area: AppShell
- Location: Workspace/AppDataTrash.h:31-33, Workspace/AppDataTrash.m:607-610
- Behaviour: Each path goes to the user's Trash. Missing or failing items are skipped without stopping the others or the application bundle. A name clash gets a numbered copy suffix.
- Why: One failed item must never block trashing the bundle.
- Cause: ours
- Test: missing

### Q-B-0005: Preference files start unticked in the data-trash dialog
- Area: AppShell
- Location: Workspace/AppDataTrash.m:121-122
- Behaviour: In the confirmation list, preference plists are unchecked by default, so they move only when the user explicitly picks them.
- Why: A user's settings are the most expensive thing to lose by accident.
- Cause: ours
- Test: missing

### Q-B-0006: Data-trash dialog is a hand-built window with reflowing text
- Area: Toolkit
- Location: Workspace/AppDataTrash.m:17-20, Workspace/AppDataTrash.m:49-50, Workspace/AppDataTrash.m:178-180, Workspace/AppDataTrash.m:264-266
- Behaviour: The dialog is a custom window because the toolkit alert has no accessory view for the per-item checkboxes. The message height is computed from the wrapped text before the window is laid out, and buttons are sized to their titles, so translated text reflows and never clips.
- Why: Alerts lacked accessory views, and clipped translations were a failure mode.
- Cause: gnustep
- Test: missing

### Q-B-0007: Custom dialog beeps explicitly
- Area: Toolkit
- Location: Workspace/AppDataTrash.m:416-418
- Behaviour: Because the custom window is not an alert panel, it beeps when shown, to give the same audible cue an alert gets under the theme.
- Why: The theme beeps only for its own alert panels.
- Cause: eau
- Test: missing

### Q-B-0008: Checkbox toggles in the data-trash dialog do not close it
- Area: Toolkit
- Location: Workspace/AppDataTrash.m:335-336
- Behaviour: A click on a row checkbox updates that row's state in the table delegate callback and leaves the dialog open.
- Why: The table reports cell edits through its delegate, and the dialog must not treat them as a button press.
- Cause: gnustep
- Test: missing

### Q-B-0009: AppImage symlink chains are bounded
- Area: Other
- Location: Workspace/AppImageIconProvider.m:44-47, Workspace/AppImageIconProvider.m:646-650
- Behaviour: Following a chain of symbolic links to the icon stops after eight hops and fails cleanly. A looping or hostile AppImage therefore cannot overflow the stack just by being listed.
- Why: A corrupt image with a self-referencing link once made listing a folder recurse until the stack overflowed.
- Cause: ours
- Test: Tests/Workspace/t_AppImageDirIconCycle.m

### Q-B-0010: AppImage probe verdicts are cached by file identity
- Area: Performance
- Location: Workspace/AppImageIconProvider.m:50-52, Workspace/AppImageIconProvider.m:1017-1027, Workspace/AppImageIconProvider.m:1066-1068, Workspace/AppImageIconProvider.m:1136-1139
- Behaviour: Whether a file is an AppImage is remembered per path and re-checked only when its modification time or size changes. The cache holds at most 512 entries and is emptied entirely when full. A stored thumbnail entry for the same file stands in for the probe.
- Why: Icon views ask on every redraw (scroll, expose, refresh), and without the cache every AppImage-named file was opened and read on each redraw.
- Cause: ours
- Test: Tests/Workspace/t_AppImageProbeCache.m

### Q-B-0011: Ordinary files are rejected without touching the disk
- Area: Performance
- Location: Workspace/AppImageIconProvider.m:1081-1089
- Behaviour: A regular file whose name does not end in the AppImage suffix and that is not a symbolic link is ruled out at once, with no link resolution and no filesystem access. Only other names go on to the cache and the probe.
- Why: Nearly every file in a real folder is ordinary, and drawing must stay cheap.
- Cause: ours
- Test: missing

### Q-B-0012: Only regular files are probed, and the probe never blocks
- Area: Volumes
- Location: Workspace/AppImageIconProvider.m:196-205
- Behaviour: Device nodes and FIFOs are never opened as AppImages, and the open is non-blocking. Listing a directory such as the device directory therefore cannot hang.
- Why: Opening a terminal or a pipe with no writer blocks indefinitely.
- Cause: os
- Test: missing

### Q-B-0013: AppImage icon loads use a small fixed thread pool
- Area: Performance
- Location: Workspace/AppImageIconProvider.m:66-69, Workspace/AppImageIconProvider.m:1296-1300
- Behaviour: Icons with no disk entry are loaded by a fixed pool of four GNUstep threads, created and used on the main thread only. A folder of many AppImages does not start one thread per icon.
- Why: Reads are small, and one thread per icon would multiply stacks and contention.
- Cause: ours
- Test: missing

### Q-B-0014: No libdispatch worker runs Objective-C
- Area: Startup
- Location: Workspace/AppImageIconProvider.m:1296-1300, Workspace/GWArchiveOperation.m:140-142
- Behaviour: Work that can load classes or bundles runs on GNUstep threads, never on libdispatch workers. A libdispatch worker running Objective-C raced the main thread's class loading in +load and crashed the application.
- Why: The race crashed Workspace during window placement; the project rule is to avoid libdispatch.
- Cause: gnustep
- Test: missing

### Q-B-0015: AppImage squashfs is read in place
- Area: Performance
- Location: Workspace/AppImageIconProvider.m:820-823, Workspace/AppImageIconProvider.m:959-961
- Behaviour: The image is opened through a file object that starts at the squashfs offset, so only the superblock, the tables and the icon's blocks are read. No temporary copy is made.
- Why: The old path copied the whole image, hundreds of megabytes per icon, to a temporary file.
- Cause: ours
- Test: Tests/Workspace/t_AppImageLoadCost.m

### Q-B-0016: Stored AppImage icon is decoded for the first paint
- Area: Performance
- Location: Workspace/AppImageIconProvider.m:972-976, Workspace/AppImageIconProvider.m:1272-1283
- Behaviour: After a restart, an AppImage whose icon is in the thumbnail store paints its real icon immediately. A path with no entry costs one dictionary lookup and shows the generic icon without a later swap. Failed AppImages are recorded, so a broken one is not reopened on every start.
- Why: Placeholders that change on screen after the first paint looked like a bug.
- Cause: ours
- Test: Tests/Workspace/t_AppImageIconDiskCache.m

### Q-B-0017: Refresh after icon loads is coalesced
- Area: Performance
- Location: Workspace/AppImageIconProvider.m:1327-1336
- Behaviour: A burst of finished icon loads schedules one refresh of the windows, and a pending flag stops a second refresh from being queued. Each refresh reloads each file view's folder once.
- Why: Reloading a folder per loaded icon would repeat the same work for the whole burst.
- Cause: ours
- Test: missing

### Q-B-0018: Icon views and list views pick up new icons differently
- Area: Other
- Location: Workspace/AppImageIconProvider.m:1349-1352
- Behaviour: Icon views take a new icon at their next redraw, but list views keep the icon in their rows, so after an icon arrives every view in the hierarchy that supports a reload is reloaded and then redrawn.
- Why: Without the reload, list rows would show the generic icon for the rest of the session. The redraw hook is a method swap, which is a workaround; the root fix is a shared model that publishes icon changes (see section 5 of PLAN.md).
- Cause: ours
- Test: missing

### Q-B-0019: Method swap uses the runtime, not a class message in load
- Area: Startup
- Location: Workspace/AppImageIconProvider.m:1370-1375
- Behaviour: The swap of two instance methods is done through the runtime alone. Sending a message to the class from +load would run its initializer before main, and that initializer builds the shared icon-representation object, about 50 ms of work ahead of the desktop.
- Why: Start-up time to the first desktop paint matters.
- Cause: ours
- Test: missing

### Q-B-0020: All layout numbers come from one metrics header
- Area: Toolkit
- Location: Workspace/AppearanceMetrics.h:1-8, Workspace/AppearanceMetrics.h:106-136, Workspace/AppearanceMetrics.h:155-157, Workspace/AppearanceMetrics.h:172
- Behaviour: Dialog and window geometry come from named constants: spacing in multiples of 2 px, 24 px from window edges to controls, 20 px from the bottom edge, 16 px between control groups, 8 px between a control and its label, the system font sizes, and no horizontal rules in dialogs or alerts. Layout code must not hard-code these values; new ones are added to the header.
- Why: One place keeps the look consistent across dialogs and makes HIG compliance reviewable.
- Cause: ours
- Test: missing

### Q-B-0021: Info window geometry is narrower than a dialog
- Area: Windows
- Location: Workspace/AppearanceMetrics.h:191-200
- Behaviour: The Info window uses 12 px side margins, a 32 px icon header with the name and size, disclosure sections without separator lines, and 17 px rows. It grows and shrinks with its open sections and keeps its top edge fixed.
- Why: The info window is a utility window, not a dialog.
- Cause: ours
- Test: missing

### Q-B-0022: Bus traffic is served from the run loop, not by polling
- Area: Services/DBus
- Location: Workspace/DBusConnection.h:32-33, Workspace/DBusConnection.m:240-241
- Behaviour: Incoming bus messages are read when the bus socket becomes readable, on the main run loop. Queued outgoing replies are flushed explicitly, because nothing polls for them.
- Why: Replies would otherwise wait until the next incoming message.
- Cause: ours
- Test: missing

### Q-B-0023: Bus library thread support is enabled before shared use
- Area: Services/DBus
- Location: Workspace/DBusConnection.m:101
- Behaviour: The bus library's thread support is initialised before the connection is used from more than one thread.
- Why: The library is not thread safe unless this is enabled first.
- Cause: os
- Test: missing

### Q-B-0024: Unhandled bus calls are logged, except properties calls
- Area: Services/DBus
- Location: Workspace/DBusConnection.m:371-373
- Behaviour: Calls on the standard properties interface are answered without a log line; other unhandled calls are logged for debugging.
- Why: Property reads are routine and would flood the log.
- Cause: ours
- Test: missing

### Q-B-0025: File-manager URIs are decoded byte for byte
- Area: Services/DBus
- Location: Workspace/FileManagerDBusInterface.m:133-136, Workspace/FileManagerDBusInterface.m:192-219
- Behaviour: A file URI has an optional host part. Percent-decoding keeps the exact byte values, because file names need not be UTF-8. The path string is built as UTF-8 first and falls back to the default encoding.
- Why: Converting through a fixed encoding would change or lose names that are not valid UTF-8.
- Cause: ours
- Test: missing

### Q-B-0026: File-manager bus interface uses fixed freedesktop names
- Area: Services/DBus
- Location: Workspace/FileManagerDBusInterface.h:13-22, Workspace/FileManagerDBusInterface.h:47-58, Workspace/FileManagerDBusInterface.m:114, Workspace/FileManagerDBusInterface.m:362
- Behaviour: The interface is registered on the session bus under the freedesktop file-manager service, object path and interface names. ShowFolders and ShowItems take URI lists and a startup id. Info windows requested over the bus are opened on the main thread.
- Why: Other applications depend on exactly these names.
- Cause: ours
- Test: missing

### Q-B-0027: Global shortcut connection is driven by the run loop
- Area: Platform/X11
- Location: Workspace/GSGlobalShortcutsManager.h:18-19, Workspace/GSGlobalShortcutsManager.h:38-39, Workspace/GSGlobalShortcutsManager.m:526-529, Workspace/GSGlobalShortcutsManager.m:540-546
- Behaviour: The shortcut X connection's socket is watched on the run loop and drained only when readable. Nothing polls it.
- Why: A fixed 20 Hz timer polled the server forever, even with no shortcuts registered.
- Cause: x11
- Test: missing

### Q-B-0028: Shortcut connection deliberately has no per-pass hook
- Area: Platform/X11
- Location: Workspace/GSGlobalShortcutsManager.m:540-546
- Behaviour: The shortcut connection does not implement the per-loop-pass query that the main connection uses. Its drain runs whenever the socket is readable.
- Why: A per-pass query would run at whatever rate the application's other timers drive the loop, bringing back the polling floor that the socket watch removed.
- Cause: gnustep
- Test: missing

### Q-B-0029: Key grabs are flushed explicitly
- Area: Platform/X11
- Location: Workspace/GSGlobalShortcutsManager.m:401-405
- Behaviour: After grabbing a key the shortcut connection is flushed. Grab requests are only queued in the client library until flushed.
- Why: The old timer flushed as a side effect of polling; without polling the grab would silently never take effect.
- Cause: x11
- Test: missing

### Q-B-0030: Shortcut grabs go to the main display and each window
- Area: Platform/X11
- Location: Workspace/GSGlobalShortcutsManager.m:872-904, Workspace/GSGlobalShortcutsManager.m:401-402, Workspace/GSGlobalShortcutsManager.m:503
- Behaviour: Alt+W (close window) is grabbed on the application's own display connection and set on each application window with owner-event delivery. Presses then reach the normal menu key-equivalent path and override the window manager's root grab. The Alt-Space shortcut is never ungrabbed once registered.
- Why: Events from a separate connection bypassed the menu system; the window manager otherwise took Alt+W first.
- Cause: x11
- Test: missing

### Q-B-0031: Grab refusals are absorbed
- Area: Platform/X11
- Location: Workspace/GSGlobalShortcutsManager.m:826-827
- Behaviour: A server error from a refused grab (access error) is handled by a temporary error handler that reports it as handled, so the application does not abort.
- Why: Another client may already hold the key.
- Cause: x11
- Test: missing

### Q-B-0032: Desktop Command key is Alt; lock keys are ignored
- Area: Platform/X11
- Location: Workspace/GSGlobalShortcutsManager.m:72-74, Workspace/GSGlobalShortcutsManager.m:519
- Behaviour: The modifier named cmd maps to the Alt modifier, since the Command key on the desktop is Alt. Caps Lock and Num Lock states do not change which shortcut a key is.
- Why: The preferences pane records Command, and lock keys would otherwise break matching.
- Cause: x11
- Test: missing

### Q-B-0033: Shortcut manager has one explicit state machine
- Area: Other
- Location: Workspace/GSGlobalShortcutsState.h:11-30, Workspace/GSGlobalShortcutsManager.m:743-762
- Behaviour: The manager is Stopped (no connection, no grabs), Running (grabbed and handled) or Suspended (grabs released while the preferences record a new key combination, connection kept). Reconfiguration in Suspended grabs the new shortcuts. Configuration changes are detected by comparing each key-command pair.
- Why: With separate flags, a start that failed halfway left a connection open and Alt+W grabbed, and later shortcuts were never grabbed.
- Cause: ours
- Test: Tests/Workspace/t_GSGlobalShortcutsState.m

### Q-B-0034: First Alt-Space combo is kept and the leak avoided
- Area: Other
- Location: Workspace/GSGlobalShortcutsManager.m:114-116, Workspace/GSGlobalShortcutsManager.m:307
- Behaviour: When two spellings of the same combo are bound, only the first is kept. Reloading uses a fresh defaults instance to avoid stale cached values.
- Why: Retaining every match leaked all but the last.
- Cause: ours
- Test: missing

### Q-B-0035: Shortcut alerts run on the main thread
- Area: Toolkit
- Location: Workspace/GSGlobalShortcutsManager.m:941-942
- Behaviour: An alert raised from shortcut handling is run on the main thread, because X event processing may happen on a background thread.
- Why: Modal loops must run on the main thread.
- Cause: ours
- Test: missing

### Q-B-0036: Global shortcuts are inert on Windows
- Area: Platform/X11
- Location: Workspace/GSGlobalShortcutsManager.m:967-968
- Behaviour: On Windows there are no X11 grabs, so the manager is a no-op and every call reports that it is not running.
- Why: There is no X server to grab keys from.
- Cause: os
- Test: missing

### Q-B-0037: Option is a configurable key, read from the keyboard when needed
- Area: Platform/X11
- Location: Workspace/GWModifierState.h:14-22, Workspace/GWModifierState.m:17, Workspace/GWModifierState.m:86-87
- Behaviour: Option is a configured list of keysyms that defaults to the same key the X backend uses for the right Alt. If the first keysym is on no key, the Mode_switch key counts as Option. When a menu choice arrives over the bus it carries no modifiers, so the keyboard itself is asked for Option. Without an X connection the answer is no.
- Why: The global menu sends choices without modifier state, and the last event may be stale.
- Cause: x11
- Test: Tests/Workspace/t_GWMenuCommands.m

### Q-B-0038: Option counterparts swap places and match exactly
- Area: Menus
- Location: Workspace/GWMenuCommands.h:22-42, Workspace/Workspace.h:657-660, Workspace/Workspace.m:2102-2103
- Behaviour: Option turns a Go item into its counterpart: Home and Computer swap, and the system and user Applications folders swap. Sidebar places and Go items agree on this. A Go shortcut typed with Option is performed through a dedicated entry point, because the menu matcher compares modifiers exactly and the Option form would match nothing.
- Why: The menu toolkit matches modifiers exactly, so the Option form needs its own path.
- Cause: gnustep
- Test: Tests/Workspace/t_GWMenuCommands.m

### Q-B-0039: Terminal folder and typed application names
- Area: AppShell
- Location: Workspace/GWMenuCommands.h:16-19, Workspace/GWMenuCommands.h:45-48
- Behaviour: A terminal starts in the folder of the first selected item (its parent if it is a file), or in the shown folder if nothing is selected, and the request is refused when that folder does not exist. A typed application name must be an existing path (absolute or with ~) or resolve through the workspace lookup, with ".app" optional.
- Why: Starting a shell in an unrelated directory is worse than refusing.
- Cause: ours
- Test: Tests/Workspace/t_GWMenuCommands.m

### Q-B-0040: Only text commands are enabled in modal dialogs
- Area: Toolkit
- Location: Workspace/GWModalEditMenu.h:12-15, Workspace/GWModalEditMenu.m:22-23
- Behaviour: While a dialog runs modally, only Cut, Copy, Paste, Select All, Undo and Redo are enabled, and only when the dialog's first responder can perform them now. Select All goes to the text without requiring a prior selection.
- Why: Application commands must not act behind a modal dialog.
- Cause: ours
- Test: Tests/Workspace/t_GWModalEditMenu.m

### Q-B-0041: Workspace children get the normal out-of-memory score
- Area: Startup
- Location: Workspace/GWOOMProtection.h:6-15, Workspace/GWOOMProtection.h:19-27, Workspace/GWOOMProtection.m:84-85
- Behaviour: The session gives Workspace a lowered kernel OOM score. Workspace resets its own children to the normal score, so under memory pressure the largest ordinary application is killed rather than a helper. Processes that no longer exist count as released. On other systems nothing happens.
- Why: Children otherwise inherit protection they should not have.
- Cause: os
- Test: Tests/Workspace/t_GWOOMProtection.m

### Q-B-0042: Every launched task is released at once
- Area: Startup
- Location: Workspace/GWOOMProtection.h:35-38
- Behaviour: Every task the process launches is released from one place, immediately. This is needed because the launch mechanism on Linux gives no hook between fork and exec, and tasks are started from many places.
- Why: A single choke point is the only way to cover every launch.
- Cause: os
- Test: Tests/Workspace/t_GWOOMProtection.m

### Q-B-0043: Open animation plays only once the open is committed
- Area: Windows
- Location: Workspace/GWOpenAnimationGate.h:7-12
- Behaviour: The icon for the open animation is taken when the user acts, but the animation plays only when the open is committed. Cancelled questions, and opens that find no application, disarm it.
- Why: An animation for an open that never happens misleads the user.
- Cause: ours
- Test: Tests/Workspace/t_GWOpenAnimationGate.m

### Q-B-0044: Open animation stays inside its source window
- Area: Windows
- Location: Workspace/GWOpenItemAnimation.h:7-14, Workspace/GWOpenItemAnimation.h:33-34, Workspace/GWOpenItemAnimation.h:49-50, Workspace/GWOpenItemAnimation.h:59-62, Workspace/GWOpenItemAnimation.m:147-148
- Behaviour: The icon grows and fades in a transparent overlay on the window that shows it, so it can never leave that window. The picture is fitted to its aspect ratio and never stretched. No animation runs without a window, for an empty rectangle, or with reduced motion.
- Why: The overlay has no window of its own, so its reach is limited to the source window.
- Cause: ours
- Test: Tests/Workspace/t_GWOpenItemAnimation.m

### Q-B-0045: Process exit is detected by the kernel
- Area: Performance
- Location: Workspace/GWProcessMonitor.h:12-23, Workspace/GWProcessMonitor.h:81-85
- Behaviour: Exit of a watched process is noticed by a kernel mechanism (pidfd on Linux, exit notes on BSD), with a polling fallback. The handler runs on the main thread at most once and never after cancel. A second watch of the same process replaces the first, so only one handler is told.
- Why: Application notices cover only applications launched cleanly, and polling kill(0) races with pid reuse.
- Cause: os
- Test: Tests/Dock/t_GWProcessWatch.m

### Q-B-0046: Exit registrations have explicit states
- Area: Other
- Location: Workspace/GWProcessMonitor.h:34-52
- Behaviour: A registration is Watching, Exited (handler ran) or Cancelled (never runs). Whether a late exit reaches the handler depends on the registration's state, not on the monitor's table.
- Why: The exit is found on the monitor thread and delivered on the main thread a moment later, so a cancelled registration could otherwise still be told.
- Cause: ours
- Test: Tests/Dock/t_GWProcessWatch.m

### Q-B-0047: Monitor thread cannot hang on its own pipe
- Area: Performance
- Location: Workspace/GWProcessMonitor.m:291-297, Workspace/GWProcessMonitor.m:512-513, Workspace/GWProcessMonitor.m:538-540
- Behaviour: The wakeup pipe's read end is non-blocking, since its write end stays open and a blocking read would never see end of file. Without kernel handles the fallback sleeps half a second instead of busy-waiting. An entry whose kernel handle could not be opened is still probed, so the wait never blocks forever.
- Why: A wakeup racing a scan of the device directory hung the monitor and the application.
- Cause: os
- Test: missing

### Q-B-0048: Zombies and live children count for process-based launches
- Area: Dock
- Location: Workspace/GWProcessMonitor.m:110, Workspace/GWProcessMonitor.m:640-642, Workspace/GWProcessMonitor.m:690, Workspace/GWProcessMonitor.m:696-698, Workspace/GWProcessMonitor.m:709-710
- Behaviour: A live direct child of a watched process keeps a launch alive, because launchers and sudo re-exec chains run the application as a child. Zombies do not keep anything alive. A name match uses only the 15 characters the kernel keeps, and only processes of the same user count (FreeBSD filters by uid in the kernel).
- Why: Launchers exit after starting the program, and the same name can belong to another user or display.
- Cause: os
- Test: Tests/Dock/t_DockBounceLiveness.m

### Q-B-0049: BSD child lookup enumerates the process table
- Area: Performance
- Location: Workspace/GWProcessMonitor.m:124-127
- Behaviour: On the BSDs the children of a process are found by enumerating the whole process table, because the process query cannot filter by parent.
- Why: The query filters by pid, group, session, terminal or uid, but not by parent.
- Cause: os
- Test: missing

### Q-B-0050: Windows exit detection by polling
- Area: Other
- Location: Workspace/GWProcessMonitor.m:772-774, Workspace/GWProcessMonitor.m:927, Workspace/GWProcessMonitor.m:933, Workspace/GWWin32Process.h:1-8
- Behaviour: On Windows, exit is detected by polling process handles from a timer on the main thread. Children and process names are not tracked, and liveness and termination use the Win32 calls.
- Why: There are no pidfd, kqueue or kill calls on Windows.
- Cause: os
- Test: missing

### Q-B-0051: A process belongs to this session by user and display
- Area: Platform/X11
- Location: Workspace/GWProcessOwnership.h:13-26, Workspace/GWProcessOwnership.h:59-61, Workspace/GWProcessOwnership.m:30-32, Workspace/GWProcessOwnership.m:62-63
- Behaviour: A process counts as this session's only if it runs as the current user and on the same X display and screen. Notices from the per-user bus are checked against the launch display, and a notice with neither a pid nor a display is not ours. Display names ":N" and "unix:N" are local. A "localhost" name is treated as a different server, because it is usually a forwarded TCP connection.
- Why: The per-user notification centre and the window list are shared by sessions on other displays.
- Cause: x11
- Test: Tests/Workspace/t_GWProcessOwnership.m

### Q-B-0052: Launched-by relation includes wrapper chains
- Area: Dock
- Location: Workspace/GWProcessOwnership.h:44-51, Workspace/GWProcessOwnership.m:404-406
- Behaviour: A process counts as launched by another when it is a direct child, or a descendant through any number of intermediate processes. Wrapper scripts and launchers put windows two or more levels below the launched pid. The walk is capped at 64 steps and ends at init.
- Why: A process can exit and its pid be reused during the walk, which could close a cycle.
- Cause: ours
- Test: Tests/Workspace/t_GWProcessOwnership.m

### Q-B-0053: Platform process-table differences
- Area: Other
- Location: Workspace/GWProcessOwnership.m:165, Workspace/GWProcessOwnership.m:226-227, Workspace/GWProcessOwnership.m:244-247, Workspace/GWProcessOwnership.m:272-273, Workspace/GWProcessOwnership.m:342, Workspace/GWProcessOwnership.m:258-260
- Behaviour: OpenBSD has no executable-path query, so the path is taken from the first word of the arguments; OpenBSD's argument vector is pointer-relocated. FreeBSD and OpenBSD order the name fields differently. Environments are NUL-separated on Linux, FreeBSD and NetBSD. A missing pid is success with no record. Size retries stop at 4 MB, and stop early when the kernel asks for less than the buffer. On Windows one session is assumed.
- Why: Each kernel reports the same facts in a different layout.
- Cause: os
- Test: Tests/Workspace/t_GWProcessOwnership.m

### Q-B-0054: Scale factor default and text form
- Area: Toolkit
- Location: Workspace/GWScaleFactor.h:12-18, Workspace/GWScaleFactor.h:21-24, Workspace/GWScaleFactor.m:14-16, Workspace/GWScaleFactor.m:31-34
- Behaviour: The desktop scale factor is 1.0 when unset or not a positive number. Its text form uses a dot and the compact C format, so a comma-decimal locale does not produce a value the toolkit's number parser stops at.
- Why: A zero or negative value must never shrink a window to nothing, and the parser of some toolkits stops at a comma.
- Cause: ours
- Test: Tests/Workspace/t_GWScaleFactor.m

### Q-B-0055: Every application launch passes the scale factor on
- Area: Opening
- Location: Workspace/GWScaleFactor.h:27-34, Workspace/GWDetachedCommand.m:73, Workspace/GWApplicationLauncher.m:80-92
- Behaviour: All launch paths (open, double click, Dock, Open With, Run External, URL opener) end in one task builder, which sets the scale variable for toolkits that do not know GNUstep's own scale setting. Only that variable is added; display and session-bus variables pass through unchanged, and a caller's own environment is kept. Toolkit menu modules are added only for native programs, scripts and bundles, never for Linux programs.
- Why: Toolkits not written for GNUstep would otherwise open at 1:1 scale, and the foreign linker would only report the native libraries as invalid.
- Cause: ours
- Test: Tests/Workspace/t_GWScaleFactor.m

### Q-B-0056: One Workspace per X display
- Area: Platform/X11
- Location: Workspace/GWSingleInstance.h:18-26, Workspace/GWSingleInstance.m:65-66, Workspace/GWSingleInstance.m:7-8
- Behaviour: A starting Workspace replaces only the Workspace of its own display, found as the owner of the selection on that display, and claims the selection on every screen. A hung instance is asked to end, then killed two seconds later. On Windows there is no display to claim.
- Why: Two users or displays must not replace each other's Workspace.
- Cause: x11
- Test: Tests/Workspace/t_GWSingleInstance.m

### Q-B-0057: Stationery pads open as copies
- Area: Opening
- Location: Workspace/GWStationery.h:9-19, Workspace/GWStationery.m:62
- Behaviour: Opening a stationery pad (the stationery flag) creates a copy that keeps the pad's type, creator, label and comment but not the stationery flag. The pad itself is untouched, and the metadata cache for the new path is cleared first.
- Why: Stale cache entries from before the copy existed would be served.
- Cause: finder-spec
- Test: Tests/Workspace/t_GWStationery.m

### Q-B-0058: Termination signals are handled on the run loop
- Area: Platform/X11
- Location: Workspace/GWTerminationSignal.h:10-22, Workspace/GWTerminationSignal.m:68-69
- Behaviour: SIGTERM and SIGINT are turned into a quit from the main run loop: the signal handler only writes to a pipe. The listener is re-armed after a refused quit, so the next signal still works.
- Why: Calling quit from inside a signal handler that interrupts Xlib deadlocks on the display lock.
- Cause: x11
- Test: Tests/Workspace/t_GWTerminationSignal.m

### Q-B-0059: Tools are never taken from relative PATH entries
- Area: Other
- Location: Workspace/GWToolPath.m:10-11, Workspace/GWToolPath.m:42-43
- Behaviour: Only absolute PATH entries are searched, so an empty entry (the current directory) never supplies a tool run on the user's behalf. On Windows the separator is a semicolon and programs carry an .exe suffix.
- Why: Running a program from an untrusted working directory is a security hole.
- Cause: ours
- Test: Tests/Workspace/t_GWToolPath.m

### Q-B-0060: Rebuilding tools run once at a time, and once more when needed
- Area: Performance
- Location: Workspace/GWToolRun.h:9-20
- Behaviour: A tool that rebuilds something from disk (the application list, the font cache) runs one copy at a time. If a change arrived while it ran, it runs once more after it ends, however many changes came in meanwhile. States are Idle, Running and Running-then-again.
- Why: A change seen during a run may come after the part of the disk the run already read.
- Cause: ours
- Test: missing

### Q-B-0061: Active mount points come from the kernel mount table
- Area: Volumes
- Location: Workspace/VolumeManager.h:19-32, Workspace/GWVolumeNaming.h:23-24, Workspace/GWVolumeNaming.m:220-221
- Behaviour: Whether a path is an active mount point is answered from the kernel's mount table, never by statting the path. A stale mount directory is correctly not active, and a wedged network mount cannot block the check.
- Why: A stat on a path can answer "yes" for an unmounted directory and can block forever on a hung mount.
- Cause: os
- Test: Tests/Workspace/t_VolumeManagerMountDetection.m

### Q-B-0062: Disk images attach on a background thread
- Area: Volumes
- Location: Workspace/VolumeManager.h:96-106, Workspace/VolumeManager.m:604-633, Workspace/WorkspaceOpening.m:365-370, Workspace/WorkspaceOpening.m:513-518
- Behaviour: Attaching a disk image can take about ten seconds, so it runs on a background thread. The result (mount point or nil) is delivered to the main thread by selector name, after a half-second settle delay. A failure alert is shown before the delivery; the viewer opens only after a real mount.
- Why: A double click on the main thread must not freeze the desktop while the helper attaches the image.
- Cause: ours
- Test: Tests/Network/t_NetworkMountOnMainThread.m

### Q-B-0063: Mount bookkeeping stays on the main thread
- Area: Volumes
- Location: Workspace/VolumeManager.m:79-81, Workspace/VolumeManager.m:176-179, Workspace/VolumeManager.m:312-315, Workspace/VolumeManager.m:343-346, Workspace/VolumeManager.m:360-362, Workspace/VolumeManager.m:683-685
- Behaviour: Alerts, desktop and viewer updates, and the notice to observers run on the main thread even when a mount finished on a worker. Completed mounts are recorded in one synchronised place, and cleanup works from a snapshot, because a mount can finish while another is still in flight.
- Why: The desktop and a forwarding proxy may only be used from the main thread.
- Cause: ours
- Test: Tests/Workspace/t_VolumeManagerMountNotice.m

### Q-B-0064: Disk image tools are tried in turn
- Area: Volumes
- Location: Workspace/VolumeManager.m:369-372, Workspace/VolumeManager.m:464-466, Workspace/VolumeManager.m:152-156, Workspace/VolumeManager.m:242-246
- Behaviour: Available DMG tools are tried in turn. A per-tool failure is kept quiet until every candidate has failed, then one combined alert is shown. A tracked mount that is no longer real is evicted by one shared check. Contents that appear late, after the retries, count as success.
- Why: The first tool may not handle the image's file system, and a retry can win the race.
- Cause: ours
- Test: missing

### Q-B-0065: Image unmount, empty mount directories, AVFS daemon
- Area: Volumes
- Location: Workspace/VolumeManager.m:700-702, Workspace/VolumeManager.m:731-735, Workspace/VolumeManager.m:839-840
- Behaviour: A FUSE image is unmounted by ending its serving process and waiting until the mount table no longer lists it. The mount directory is removed only if it is empty, and the desktop icon only after that succeeds. The AVFS daemon is not stopped on unmount, because other applications may use it.
- Why: Listing a live mount could hang, and other applications share the AVFS daemon.
- Cause: ours
- Test: missing

### Q-B-0066: Application launch: stderr log and error alert
- Area: Opening
- Location: Workspace/GWApplicationLauncher.h:35-42, Workspace/GWApplicationLauncher.m:48-52, Workspace/GWApplicationLauncher.m:99-107, Workspace/GWApplicationLauncher.m:226-227, Workspace/GWApplicationLauncher.m:251
- Behaviour: A launched task is watched for ten seconds, and a non-zero exit in that window shows an error alert with the complete stderr (never truncated) or a placeholder if there was none. Child stderr goes to an append-mode, non-blocking log file, not to a pipe, so no back-pressure can freeze the child's interface. Exit is detected by the task-termination notice, so no thread waits in the process table.
- Why: A pipe the child cannot drain blocks the child's main thread; a waiting thread is extra cost.
- Cause: ours
- Test: Tests/Workspace/t_GWApplicationLauncher.m

### Q-B-0067: Launch error alert is scheduled outside the run-loop performer
- Area: Toolkit
- Location: Workspace/GWApplicationLauncher.m:185-191
- Behaviour: The error alert is scheduled from a timer in the default mode, not sent to the main thread as a performer. A modal loop started inside a performer blocks the other performers of that pass, including window redraws, so windows would not repaint until the alert closed.
- Why: The text of the alert did not scroll and its buttons did not react visibly.
- Cause: gnustep
- Test: Tests/Workspace/t_GWApplicationLauncher.m

### Q-B-0068: Application registry rebuilds only when needed
- Area: Opening
- Location: Workspace/GWApplicationRegistry.h:11-20, Workspace/GWApplicationRegistry.m:104, Workspace/GWApplicationRegistry.m:138-139
- Behaviour: The application list is kept current without watching folders. An application shown or launched by the file manager is registered when it is unknown or its Info.plist changed. The list is rebuilt once, and running applications are told to re-read it. An application deleted since is dropped before a menu opens. The list is re-read only when the rebuild tool rewrote it, and a missing application causes one rebuild, not one per menu.
- Why: Rebuilding reads every installed bundle, which is expensive.
- Cause: ours
- Test: Tests/Workspace/t_GWApplicationRegistry.m

### Q-B-0069: Application list change notice is the libs-gui contract
- Area: Opening
- Location: Workspace/GWApplicationRegistry.m:14-16
- Behaviour: Applications read the list after a notice with a fixed name and object, which libs-gui's workspace class listens for. Workspace sends it after the rebuild.
- Why: The contract between the rebuild and the running applications is that notice.
- Cause: gnustep
- Test: Tests/Workspace/t_GWApplicationRegistry.m

### Q-B-0070: Failed rebuild entries are remembered
- Area: Opening
- Location: Workspace/GWApplicationRegistry.m:169-170
- Behaviour: An application that the rebuild tool cannot take (no executable, broken Info.plist) keeps its date in the registry, so later lookups do not trigger another rebuild.
- Why: A permanently broken entry would otherwise rebuild the list on every look.
- Cause: ours
- Test: Tests/Workspace/t_GWApplicationRegistry.m

### Q-B-0071: Archive output appears only when complete
- Area: Volumes
- Location: Workspace/GWArchiveOperation.h:25, Workspace/GWArchiveOperation.h:30-32, Workspace/GWArchiveOperation.m:56
- Behaviour: Compressing returns at once, and the archive appears only when the work is done. A stopped or failed operation removes what it had written, so the output path and destination must not exist beforehand. A dot file's base name is its extension.
- Why: A partial archive looks like a finished one.
- Cause: ours
- Test: Tests/Workspace/t_GWArchiveOperationStop.m

### Q-B-0072: Context-menu commands name their window
- Area: Menus
- Location: Workspace/GWCommandWindow.h:12-15
- Behaviour: A command from a window's context menu names that window as the menu item's represented object, because no window is key while a context menu runs. Other commands act on the window the menu bar is for.
- Why: The key window is not reliable while a menu is up.
- Cause: gnustep
- Test: Tests/Workspace/t_GWCommandWindow.m

### Q-B-0073: Helper daemons start in daemon mode and quit when idle
- Area: Services/DBus
- Location: Workspace/WorkspaceServices.m:5-8, Workspace/WorkspaceServices.m:16-17
- Behaviour: Helpers start with a flag that stops them relaunching themselves and a flag that makes them stop once no client is left.
- Why: Helpers must not outlive their clients, and must not multiply.
- Cause: ours
- Test: missing

### Q-B-0074: User shell commands run detached from Workspace
- Area: AppShell
- Location: Workspace/GWDetachedCommand.h:12-21, Workspace/GWDetachedCommand.h:28-35, Workspace/GWDetachedCommand.m:156-157, Workspace/GWDetachedCommand.m:178-179, Workspace/GWDetachedCommand.m:185-186
- Behaviour: A user's command (from a global shortcut) runs in its own session, reparented to init, with only the null device on standard input and output and standard error. Descriptors inherited from Workspace (its X connection, its bus sockets to the notification centre, Menu, the window manager and its own distributed-object listeners) are closed, so they do not stay open after Workspace quits. The program runs from an absolute path with its argument list and no shell. A directory that cannot be entered is reported as a failure, and the intermediate child exits at once so no zombie is left.
- Why: Long-lived programs started from a shortcut otherwise hold the peers' sockets open.
- Cause: ours
- Test: Tests/Workspace/t_GWDetachedCommand.m

### Q-B-0075: Detached command preparation before fork
- Area: Startup
- Location: Workspace/GWDetachedCommand.m:88-89, Workspace/GWDetachedCommand.m:53-54, Workspace/GWDetachedCommand.m:178-179
- Behaviour: After fork only async-signal-safe calls are used, so everything the child needs is prepared before forking, because Workspace is multithreaded. On Windows there is no fork, and the command is started detached and not waited for. Descriptors are closed by a plain loop, since a closefrom call is not available everywhere.
- Why: A multithreaded parent's child can deadlock on locks held by other threads.
- Cause: os
- Test: Tests/Workspace/t_GWDetachedCommand.m

### Q-B-0076: Extensions cannot crash Workspace
- Area: Other
- Location: Workspace/GWExtensionsManager.m:109-110, Workspace/GWorkspaceExtension.h:7-12, Workspace/GWorkspaceExtension.h:26-42, Workspace/GWExtensionsManager.h:12-15
- Behaviour: Extension bundles from the library's bundle folder add context-menu items and count badges. Every call into an extension is guarded so that an exception in one cannot abort Workspace. The core contains no application-specific logic.
- Why: A misbehaving third-party bundle must not take down the desktop.
- Cause: ours
- Test: missing

### Q-B-0077: Font changes rebuild the font cache, debounced
- Area: Other
- Location: Workspace/GWFontWatcher.h:31-45, Workspace/GWFontWatcher.h:85-96, Workspace/GWFontWatcher.m:32-39, Workspace/GWFontWatcher.m:129-131, Workspace/GWFontWatcher.m:187, Workspace/GWFontWatcher.m:197
- Behaviour: A change in a font folder starts a debounce of two seconds that restarts with each event. Then one cache-tool run starts, scanning only the changed folders, and only one run is active at a time. When it succeeds, all GNUstep applications get the font-list notice.
- Why: Dropping a folder of fonts makes a burst of events, and a running application only sees new fonts after the notice.
- Cause: gnustep
- Test: Tests/Workspace/t_GWFontCacheUpdate.m

### Q-B-0078: Font cache tool environment
- Area: Other
- Location: Workspace/GWFontWatcher.m:62-64, Workspace/GWFontWatcher.m:182-183
- Behaviour: The font-cache tool gets the font configuration directory from the system preferences area, and finds the user's fonts through the home directory. The user font folder is resolved from the home directory of the running GNUstep system, which on Gershwin lies under the local user area.
- Why: The tool must see both the user's fonts and the system configuration.
- Cause: os
- Test: Tests/Workspace/t_GWFontCacheUpdate.m

### Q-B-0079: Icon position writes go through one store, debounced
- Area: Desktop
- Location: Workspace/GWIconPositionStore.h:1-11, Workspace/GWIconPositionStore.m:12-15, Workspace/GWIconPositionStore.m:51-52, Workspace/GWIconPositionStore.m:139-142
- Behaviour: Every icon-position write (drag, clean up, single file) goes through one store, which writes the folder's store or the per-volume cache, plus the per-file extended attribute. Writes are debounced by 0.35 s, and a later position for one file replaces an earlier one, so a multi-icon drag produces one coherent write.
- Why: Dozens of small writes per operation are slow and can leave the two stores out of step.
- Cause: finder-spec
- Test: missing

### Q-B-0080: Icon position writes happen in three phases
- Area: Performance
- Location: Workspace/GWIconPositionStore.m:78-126, Workspace/GWIconPositionStore.m:176-177
- Behaviour: A folder's batch is written in three phases: read everything first, change positions in memory, then write everything. Reads come from the folder store, then the per-volume cache, then empty defaults.
- Why: Interleaved reads and writes invalidated cached metadata objects that were still in use (a use-after-free).
- Cause: ours
- Test: missing

### Q-B-0081: Idle memory trim after a quiet period
- Area: Performance
- Location: Workspace/GWIdleHeapTrim.h:6-14, Workspace/GWIdleHeapTrim.h:30-31
- Behaviour: After a viewer closes, the freed memory is handed back to the system only once Workspace has been quiet for a while. Each handled event postpones the trim. The observer is stopped (and a pending trim dropped) before the last release.
- Why: Trimming after every close costs time while the user works, and the trimmer must not be freed while a trim is pending.
- Cause: os
- Test: Tests/Workspace/t_GWIdleHeapTrim.m

### Q-B-0082: Toolkit integration variables are table-driven
- Area: Opening
- Location: Workspace/GWLaunchEnvironment.h:12-17, Workspace/GWLaunchEnvironment.m:7-9
- Behaviour: The variables that load GTK and Qt menu modules and the header-bar preload come from a table installed by the system package. A group applies only when its required path exists, so an absent optional component changes nothing.
- Why: The integration is optional per installed toolkit.
- Cause: ours
- Test: Tests/Workspace/t_GWDetachedCommand.m

### Q-B-0083: Foreign-OS binaries get a different environment
- Area: Opening
- Location: Workspace/GWLaunchEnvironment.h:21-27, Workspace/GWLaunchEnvironment.h:30-35, Workspace/GWLaunchEnvironment.m:18-21, Workspace/GWLaunchEnvironment.m:117-120
- Behaviour: An ELF binary is treated as foreign when it does not carry this system's OS ABI or ABI-tag note (a Linux program run through the Linux compatibility layer), or when its class or byte order differs. Scripts, unreadable files and everything on a Linux host count as native. Native programs get the toolkit variables appended unless already set. Foreign programs get no toolkit variables and no preload or library-path variables, since native libraries cannot load into them and their linker only complains.
- Why: Native libraries injected into a Linux program make it fail to start.
- Cause: os
- Test: Tests/Workspace/t_GWDetachedCommand.m

### Q-B-0084: Services listener serves modal panels too
- Area: Services/DBus
- Location: Workspace/GWListenerModes.h:10-23
- Behaviour: The listener through which other processes reach the workspace application also accepts requests while a modal panel runs. It must be called again after every change of the services provider, because that replaces the listener connection; connections accepted later inherit the listener's modes.
- Why: Clients gave up after five seconds and started a second Workspace, which replaced the first.
- Cause: gnustep
- Test: Tests/Workspace/t_GWListenerModes.m

### Q-B-0085: Menu validation and commands for the Go and Open With items
- Area: Menus
- Location: Workspace/GWMenuCommands.h:7-9
- Behaviour: The decisions behind Open in Terminal, the Option counterparts of the Go menu, and Open With > Other are kept in plain functions with no toolkit dependency, so they can be tested headless.
- Why: Testability of menu decisions without a window server.
- Cause: ours
- Test: Tests/Workspace/t_GWMenuCommands.m

### Q-B-0086: Shortcut keys chosen to avoid clashes
- Area: Menus
- Location: Workspace/WorkspaceMenus.m:110-116
- Behaviour: Open as Folder takes Command-Control-O, because Command-Shift-O belongs to Go > Documents. Open in Terminal takes Shift-Command-T, which nothing else in the menu bar uses.
- Why: Keys must not collide with the Go menu or other menu bar items.
- Cause: ours
- Test: missing

### Q-B-0087: Menus are built with change messages off
- Area: Toolkit
- Location: Workspace/WorkspaceMenus.m:17-19, Workspace/WorkspaceMenus.m:28-30
- Behaviour: Menus are built with their change messages switched off and validated once when complete. The change messages are switched on again afterwards.
- Why: Each change to an item would otherwise re-validate and re-layout the whole menu.
- Cause: gnustep
- Test: missing

### Q-B-0088: Container items must not grey out their menu
- Area: Menus
- Location: Workspace/WorkspaceMenus.m:463-467, Workspace/WorkspaceMenus.m:486
- Behaviour: Submenu container items (menu titles such as View or Tools) are given a real no-op action handled by Workspace. Without it the automatic enabling greys out the whole title, while the items inside are still validated.
- Why: A menu title with no action resolves to no target and is disabled.
- Cause: gnustep
- Test: missing

### Q-B-0089: Shared submenus for window and menu bar
- Area: Menus
- Location: Workspace/WorkspaceMenus.m:491-493, Workspace/WorkspaceMenus.m:516-522
- Behaviour: Clean-up and label submenus are built for both the window context menu (whose items name the window) and the menu bar (whose items name nothing).
- Why: One definition keeps both menus identical.
- Cause: ours
- Test: missing

### Q-B-0090: Option-free Open With and Hide Options
- Area: Menus
- Location: Workspace/Workspace.m:3642-3645
- Behaviour: A context menu for several items shows one plain totals item, not an Option-alternate item, since alternates do not work reliably in GNUstep pop-up menus.
- Why: The Finder shows the alternate only while Option is held, which the pop-up toolkit cannot do reliably.
- Cause: gnustep
- Test: missing

### Q-B-0091: Modifier-free menu items read Option from the keyboard
- Area: Menus
- Location: Workspace/Workspace.m:2102-2103, Workspace/Workspace.m:2085-2087
- Behaviour: Go To Computer reads Option from the keyboard because the global menu sends no modifiers. Go To Folder opens the folder in a browsing window in front if there is one, else in its own window.
- Why: The global menu sends choices without modifier state.
- Cause: x11
- Test: Tests/Workspace/t_GWMenuCommands.m

### Q-B-0092: Menu items are validated for the target window at validation time
- Area: Menus
- Location: Workspace/Workspace.m:1131, Workspace/Workspace.m:1142, Workspace/Workspace.m:1163-1164, Workspace/Workspace.m:1188-1189, Workspace/Workspace.m:1220, Workspace/Workspace.m:3005-3007
- Behaviour: Submenu titles are never disabled. Trash only enables when its contents can go back where they came from. Cut, copy and paste act on text being edited or an Info icon in front, otherwise on the selection. Go To items are always enabled. Menus are re-validated after each event, and the folder in front may change while a menu stays the same, so validation resolves its target at the moment it is asked.
- Why: The menu state would otherwise act on a folder or selection that no longer exists.
- Cause: menu
- Test: Tests/Workspace/t_ExecuteControllerCommand.m

### Q-B-0093: Menu commands find their target when the menu bar is detached
- Area: Menus
- Location: Workspace/Workspace.m:1267-1268, Workspace/Workspace.m:1300-1301, Workspace/Workspace.m:1308-1311, Workspace/Workspace.m:1385-1404, Workspace/Workspace.m:4205-4208, Workspace/Workspace.m:4243-4247, Workspace/Workspace.m:4259-4263, Workspace/Workspace.m:2818-2820
- Behaviour: With the global menu bar in another process (Menu), no window of Workspace is key while the menu is validated, and choosing an item activates that process. Targets are therefore resolved from the key window, then the main window, then the first live viewer. Sorting only where the user may write, clean-up only for icon views, and arranging only for folder windows follow the same resolution. Items are validated again after the application loses its key and main windows.
- Why: Without this fallback, menu commands sometimes did nothing at all.
- Cause: menu
- Test: Tests/Workspace/t_ExecuteControllerCommand.m

### Q-B-0094: Undo and Redo are application-wide
- Area: AppShell
- Location: Workspace/Workspace.m:1317-1318, Workspace/Workspace.m:612-614
- Behaviour: File operations are undone application-wide, as in the Finder, and the menu title names the operation. Undo and redo use the same controller as every other file operation, so they get its progress window, locking and change notices.
- Why: One controller keeps undo consistent with the real operations.
- Cause: ours
- Test: Tests/Undo/t_UndoStack.m

### Q-B-0095: Path bar and view-type settings apply to all windows
- Area: Menus
- Location: Workspace/Workspace.m:1367-1368, Workspace/Workspace.m:4359-4359, Workspace/Workspace.m:4349-4351, Workspace/Workspace.m:4372-4374
- Behaviour: The path bar applies to every open window, as in the Finder, and is checked while shown. The check mark of a toggle is updated at once rather than at the next validation, so that an in-process toggle and the UI tests see the new title.
- Why: UI tests resolve menu items by their current title.
- Cause: ours
- Test: Tests/window_context_menus.uitest

### Q-B-0096: Recent folder and rewind submenus are cheap
- Area: Performance
- Location: Workspace/Workspace.m:2145-2155, Workspace/Workspace.m:2169-2170, Workspace/Workspace.m:2203-2215
- Behaviour: A submenu is rebuilt when it opens, so deleted folders are not offered, and a flag stops the rebuild from re-entering itself. The recent-folders list is rebuilt only when the folders change, since each added item is also sent to the menu server. Rewind items are tagged and added only where snapshots exist.
- Why: Changing items triggers the menu update again, and the menu server receives every item.
- Cause: menu
- Test: Tests/FileViewer/t_GWRewind.m

### Q-B-0097: Context menus are built per view
- Area: Menus
- Location: Workspace/Workspace.m:3441-3443, Workspace/Workspace.m:3483, Workspace/Workspace.m:3503, Workspace/Workspace.m:3688, Workspace/Workspace.m:3741-3743
- Behaviour: Every view builds its context menu through one place. Open as Folder appears only for bundles. Open With appears only for files with the same extension. Duplicate is hidden when all items are on mount points. Loaded extensions may append items and decide for themselves whether they apply.
- Why: One definition avoids divergent menus between the viewer, the desktop and the Dock.
- Cause: ours
- Test: Tests/window_context_menus.uitest

### Q-B-0098: Desktop sorts the root and volumes first
- Area: Desktop
- Location: Workspace/Workspace.m:4028-4029
- Behaviour: On the desktop the root and mounted volumes come first, then everything else in the requested sort order.
- Why: Volumes are the main reason to look at the desktop.
- Cause: ours
- Test: missing

### Q-B-0099: Toolbar and view-setting commands land on the front window only
- Area: Windows
- Location: Workspace/Workspace.m:4305-4313
- Behaviour: A toolbar command applies only to the folder window the user is looking at, never another window behind it.
- Why: Other windows must not change when the user acts on the front window.
- Cause: ours
- Test: missing

### Q-B-0100: Informational notices do not open modal panels
- Area: Other
- Location: Workspace/Workspace.m:4397-4401
- Behaviour: A confirmation that needs only information is logged, not shown as a modal alert.
- Why: Dismissing a modal alert with an X11 click crashed the application under the UI tests, and a headless session would hang with the panel up.
- Cause: ours
- Test: missing

### Q-B-0101: Recycle waits for the real confirmation
- Area: Opening
- Location: Workspace/Workspace.m:160-163, Workspace/Workspace.m:197-213, Workspace/Workspace.m:256-259, Workspace/Workspace.m:4904-4916, Workspace/WorkspaceApplication.m:73-77
- Behaviour: The Trash flight plays only once the recycle is confirmed. The file operation returns before the user answers the confirmation, so a watcher waits for the notice that matches this recycle's operation and source, and it owns itself until then. A cancelled attempt never fires and leaves one small object behind. A caller that has already asked the user (external app, data-trash dialog) passes a confirmed flag, so the question is not asked twice.
- Why: The confirmation is shown without blocking, so the result cannot be taken from the return value; guessing with a timer was rejected.
- Cause: eau
- Test: Tests/Workspace/t_GWTrashFlightWindow.m

### Q-B-0102: Recycle hides nothing until it is confirmed
- Area: Windows
- Location: Workspace/Workspace.m:4868-4877, Workspace/Workspace.m:4999-5007
- Behaviour: The icons that a flight animates are hidden only through the view that owns them, which also hides the shared name label. List rows and browser cells keep showing their item until the file-change notice removes it. Hidden views are always shown again after the flight, whatever the result, because the representation may be gone by then.
- Why: A label left at the icon's old place lingers for the length of the flight.
- Cause: ours
- Test: Tests/FSNodeIcons/t_FSNIconsViewHiddenLabel.m

### Q-B-0103: Flight sources come from the windows that show the items
- Area: Windows
- Location: Workspace/Workspace.m:4642-4654, Workspace/Workspace.m:4702-4727, Workspace/Workspace.m:4759-4760, Workspace/Workspace.m:4795-4803, Workspace/Workspace.m:4832-4834
- Behaviour: A trash flight starts from the key window's selection, then from other windows on screen. Windows not on screen are skipped, since their rectangles are stale. A folder not on screen is shown first (with its items selected), so the flight is visible. Each item flies from one window only, and each view is asked once for the whole set of paths.
- Why: Animating from a place the user cannot see is worse than not animating.
- Cause: ours
- Test: Tests/FSNodeIcons/t_FSNDragImageWindow.m

### Q-B-0104: External trash requests run on the main thread
- Area: Services/DBus
- Location: Workspace/Workspace.h:373-384, Workspace/Workspace.m:4523-4541, Workspace/Workspace.m:4550-4554, Workspace/Workspace.m:4601, Workspace/Workspace.m:4619-4620
- Behaviour: Trashing paths requested by another application is an extension of the Workspace bus protocol, not part of the freedesktop file-manager interface. Paths are validated, grouped by parent folder, and each group is trashed in the order the caller gave, by the same path as the menu action. The request is moved to the main thread with its flag inside the argument, since a one-way call arrives on the connection's own thread. Remote arguments are never assumed to be strings.
- Why: Recycling, the confirmation panel and the flight all need the main thread; the same flow keeps trash behaviour identical for remote callers.
- Cause: ours
- Test: Tests/Workspace/t_GWUnmountForce.m

### Q-B-0105: Workspace bus protocol is one-way
- Area: Services/DBus
- Location: Workspace/Workspace.h:365-370
- Behaviour: The two entry points other Gershwin processes use are one-way: a caller never waits on Workspace.
- Why: Waiting on a busy Workspace would freeze the caller.
- Cause: gnustep
- Test: Tests/Contract/WTP.h

### Q-B-0106: Workspace removes its own watchers before unmount
- Area: Volumes
- Location: Workspace/Workspace.h:638-640, Workspace/Workspace.h:610-616, Workspace/WorkspaceVolumes.m:25-26, Workspace/WorkspaceVolumes.m:194-195
- Behaviour: Watchers inside a path are removed before it is unmounted, because listing a server that has gone would hang. The desktop keeps the list of user-initiated unmounts, so it does not report them as removed unexpectedly, whichever tool performed them. A volume in use is forced only once the person agrees.
- Why: A removal alert for the user's own unmount is wrong, and a hung server blocks listing.
- Cause: os
- Test: Tests/Workspace/t_GWUnmountForce.m

### Q-B-0107: Ejecting the root file system is refused
- Area: Volumes
- Location: Workspace/Workspace.h:589-591
- Behaviour: Ejecting volumes among a selection refuses the root file system with an alert and leaves other items alone.
- Why: The root cannot be ejected.
- Cause: ours
- Test: missing

### Q-B-0108: Removable volume mount roots
- Area: Volumes
- Location: Workspace/Workspace.h:599-601
- Behaviour: Removable and user-mounted volumes appear under /media, /Volumes, the per-user run media folder and the per-user media folder, in that priority order.
- Why: Different systems use different roots for the same volumes.
- Cause: os
- Test: Tests/FSNode/t_FSNMountTable.m

### Q-B-0109: Non-GNUstep application entries use timers
- Area: Dock
- Location: Workspace/Workspace.h:131-132, Workspace/Workspace.h:518-521, Workspace/Workspace.m:410, Workspace/WorkspaceApplication.m:511, Workspace/WorkspaceApplication.m:889-922
- Behaviour: The running dot for a non-GNUstep application is drawn after a fallback timer, keyed by path and name. Duplicate timers are not created, and the timers are invalidated at shutdown.
- Why: A GNUstep bus connection is never made for these applications, so the dot needs another signal.
- Cause: ours
- Test: missing

### Q-B-0110: Startup order: Dock after desktop, menu after desktop
- Area: Startup
- Location: Workspace/Workspace.m:562-572, Workspace/Workspace.m:606-607, Workspace/Workspace.m:571-572
- Behaviour: The Dock appears once the running applications are known; the window scan runs while the menu is built. The menu is built after the desktop is on screen, since that is what the user waits for at login. Icon information modules are read only when present. No viewer windows open at start-up; only the desktop shows.
- Why: Start-up ordering decides what the user sees first.
- Cause: ours
- Test: missing

### Q-B-0111: Shared constants and set-up at start-up
- Area: Startup
- Location: Workspace/Workspace.m:453-459, Workspace/Workspace.m:539, Workspace/Workspace.m:2131, Workspace/Workspace.m:146-147, Workspace/Workspace.h:52
- Behaviour: The file-system representation receives its metadata provider and decoration delegate by injection, so it never depends on the metadata code. Standard user directories are created at start-up when missing. Forward declarations for runtime-resolved methods avoid compiler warnings. The Workspace header has no link dependency on the database library, only on its daemon protocols.
- Why: Keeps the layers separate and the build warning-free.
- Cause: ours
- Test: missing

### Q-B-0112: Information panel is built once
- Area: Toolkit
- Location: Workspace/Workspace.m:2007-2009
- Behaviour: The information panel is created only once per process.
- Why: The panel's initialiser caches a localised dictionary without retaining it, so a second panel reads freed memory and crashes.
- Cause: gnustep
- Test: missing

### Q-B-0113: SIGPIPE stays ignored
- Area: AppShell
- Location: Workspace/Workspace.m:664-668, Workspace/main.m:66-71
- Behaviour: Writes to a dead peer raise SIGPIPE, whose default action would kill Workspace. The ignore is re-asserted after everything is loaded and at the very start of main, because a library can reset it to the default later.
- Why: A library reset under load terminated Workspace mid-operation.
- Cause: os
- Test: missing

### Q-B-0114: Open URLs through the desktop's own opener
- Area: Opening
- Location: Workspace/Workspace.m:2061-2064, Workspace/Workspace.h:684-685, Workspace/GWURLOpener.h:13-22, Workspace/GWURLOpener.m:52-53, Workspace/GWURLOpener.m:66-68
- Behaviour: A link is opened through the desktop's URL opener, which picks the application the user chose among GNUstep applications and desktop entries, and starts a Qt browser at the desktop's scale. The scheme registry is read again on every open, so a handler installed while running counts at once. Workspace asks the user only when nothing is registered. Applications are asked via the workspace; a missing handler gives no error.
- Why: xdg-open is not on every system.
- Cause: gnustep
- Test: Tests/Workspace/t_GWURLSchemeRegistry.m

### Q-B-0115: URL scheme precedence
- Area: Opening
- Location: Workspace/GWURLSchemeRegistry.h:15-19, Workspace/GWURLSchemeRegistry.h:42-47, Workspace/GWURLSchemeRegistry.m:495-497
- Behaviour: A GNUstep application that declares the scheme in its bundle wins. Otherwise the freedesktop association decides, in the order the mime-apps specification gives: each directory's own list, then its cache. A removal hides only associations of lower precedence.
- Why: The specification defines this order.
- Cause: os
- Test: Tests/Workspace/t_GWURLSchemeRegistry.m

### Q-B-0116: Desktop entries are read strictly
- Area: Opening
- Location: Workspace/GWURLSchemeRegistry.m:59-60, Workspace/GWURLSchemeRegistry.m:79-81, Workspace/GWURLSchemeRegistry.m:138-141
- Behaviour: Desktop entries are parsed strictly, because a handler launched from a misread line would run the wrong command. Association lists are parsed leniently, so one stray line only loses that line. Unknown escapes are kept as written, since Exec lines in the wild depend on that.
- Why: A wrong command is worse than a missing association, and the common desktop libraries pass escapes through.
- Cause: os
- Test: Tests/Workspace/t_GWURLSchemeRegistry.m

### Q-B-0117: Unmount tries the least forceful route first
- Area: Volumes
- Location: Workspace/GWUnmountHelper.h:14-16, Workspace/GWUnmountHelper.h:48-51, Workspace/GWUnmountHelper.h:54-68, Workspace/GWUnmountHelper.m:133, Workspace/GWUnmountHelper.m:143-144
- Behaviour: A FUSE volume is unmounted as the user who mounted it, with the FUSE tool on Linux and with umount on the BSDs. Other volumes: where the disk-arbitration helper is built in, it is the only route. Elsewhere the routes are, in order, eject through the workspace (if ejecting), plain umount, then umount through sudo. A pure unmount skips the eject step. Windows has no POSIX signals, so kill only reports that no such process exists.
- Why: The unprivileged route works for the user's own mounts and is safest.
- Cause: os
- Test: Tests/Workspace/t_GWUnmountForce.m

### Q-B-0118: Busy volumes are not forced by default
- Area: Volumes
- Location: Workspace/GWUnmountHelper.h:91-95, Workspace/GWUnmountHelper.m:159-161
- Behaviour: A busy volume is forced only on request, and only after the person agreed, since forcing drops what open files still hold. A lazy unmount is never used, since it hides a volume that stays in use while the medium could be pulled.
- Why: Data loss and silent hiding are both worse than a refusal.
- Cause: ours
- Test: Tests/Workspace/t_GWUnmountForce.m

### Q-B-0119: Volume names from the system label directories
- Area: Volumes
- Location: Workspace/GWVolumeNaming.h:36-37, Workspace/GWVolumeNaming.h:44-45, Workspace/GWVolumeNaming.h:50-52, Workspace/GWVolumeNaming.m:31-33, Workspace/GWVolumeNaming.m:186-188, Workspace/GWVolumeNaming.m:205-207
- Behaviour: Volume labels are read from the system's label directory, one entry per labelled file system, which needs no privilege. The entry name escapes unusual bytes as backslash-x hex pairs. Labels are read again only when the mount table changes. A rename runs the privileged helper with the administrator password prompt through the askpass mechanism, passing the name as a single argument so no shell reads it. The new name shows at once and is replaced only when the mount table changes. OpenBSD has no label directory.
- Why: Reading a label from the device needs privileges and may block; a shell would misread the name.
- Cause: os
- Test: Tests/Workspace/t_GWVolumeNaming.m

### Q-B-0120: Desktop volume list read from the mount table only
- Area: Volumes
- Location: Workspace/Desktop/GWDesktopManager.m:1562-1573, Workspace/Desktop/GWDesktopManager.m:1585-1587, Workspace/Desktop/GWDesktopManager.m:1608-1610
- Behaviour: The list of volumes shown on the desktop is built from the mount table, not from the workspace's removable and local-volume queries, because those check every mount point with a file-system status call that a wedged network share can hang. The pseudo file-system exclusion list is kept in line with the workspace's own. A device's partition number is stripped by a heuristic, and the device's type is read from the system device tree, not by a status call on the mount point.
- Why: One hung mount froze every window on every 1.5 s tick.
- Cause: gnustep
- Test: Tests/Desktop/t_GWVolumeIDMountTable.m

### Q-B-0121: Low disk warning skips read-only and overlay roots
- Area: Volumes
- Location: Workspace/LowDiskWarn.m:33-36, Workspace/LowDiskWarn.m:103, Workspace/LowDiskWarn.m:110-112
- Behaviour: Read-only volumes are skipped (live and install media). An overlay root is writable, but its lower layers are read-only (squashfs or ISO), so it is recognised from the file system type of the root mount and skipped too.
- Why: Free-space warnings are meaningless on those roots.
- Cause: os
- Test: Tests/Workspace/t_LowDiskOverlayRoot.m

### Q-B-0122: Low disk panel is built through the toolkit's own path
- Area: Toolkit
- Location: Workspace/LowDiskWarn.m:148-149
- Behaviour: The warning panel is built by calling a private setup method on the alert, because running the panel modally is the only public way to get the theme to build it with its warning icon.
- Why: The theme builds the panel only in that path.
- Cause: gnustep
- Test: missing

### Q-B-0123: Window geometry in X root coordinates
- Area: Windows
- Location: Workspace/GWWindowAnimationGeometry.h:7-9, Workspace/GWWindowAnimationGeometry.h:16-20
- Behaviour: The rectangle the window manager animates a folder window from or into is in X root coordinates (top-left origin), converted from the workspace's bottom-left screen coordinates and rounded to whole pixels.
- Why: The window manager works in root coordinates.
- Cause: x11
- Test: Tests/Workspace/t_GWWindowAnimationGeometry.m

### Q-B-0124: Window ownership: process first, WM_CLASS second, never title
- Area: Windows
- Location: Workspace/GWWindowOwnership.h:1-32, Workspace/GWWindowOwnership.h:52, Workspace/GWWindowOwnership.h:83-92, Workspace/GWWindowOwnership.m:161-163, Workspace/GWWindowOwnership.m:210-211, Workspace/GWWindowOwnership.m:259-260
- Behaviour: A window belongs to an application if its process is that process or one it started. Without a known process, the window's WM_CLASS (instance or class) must name the application (its bundle name or a class it declares) compared without case, spaces, hyphens or underscores. A title alone never identifies a window. A window whose WM_CLASS names another known bundle never belongs to this one. A bundle may declare its window class for wrapper applications. The title test only explains a refusal.
- Why: A browser showing a page titled after an application once made the icon raise the browser.
- Cause: x11
- Test: Tests/Workspace/t_GWWindowOwnership.m

### Q-B-0125: Bundle property lists are read directly
- Area: Startup
- Location: Workspace/GWWindowOwnership.m:67-71
- Behaviour: Installed bundles' property lists are read from disk directly, not through the bundle class, which keeps every bundle it ever opened for the life of the process.
- Why: A rescan of every installed application would pin them all in memory.
- Cause: gnustep
- Test: Tests/Workspace/t_GWWindowOwnership.m

### Q-B-0126: Deterministic duplicate resolution
- Area: Other
- Location: Workspace/GWWindowOwnership.m:93-94
- Behaviour: Applications are sorted by name, so when two bundles claim the same class the winner does not depend on hash order.
- Why: Results must be reproducible.
- Cause: ours
- Test: Tests/Workspace/t_GWWindowOwnership.m

### Q-B-0127: Ancestry answered once per process
- Area: Performance
- Location: Workspace/GWWindowOwnership.m:301-302
- Behaviour: Whether a process descends from a launched one is asked once per process, not once per window, since each answer walks the process table.
- Why: An application often has many windows.
- Cause: ours
- Test: Tests/Workspace/t_GWWindowOwnership.m

### Q-B-0128: Dock pointer polling is distance-based
- Area: Dock
- Location: Workspace/Desktop/Dock/Dock.h:38-53, Workspace/Desktop/Dock/Dock.m:1676-1688
- Behaviour: The pointer is polled every frame near the Dock and much less often farther away. The speed bound that decides this (about 1000 px per second) came from measurement: a higher bound kept polling near twelve times a second even at rest.
- Why: Polling costs a display round trip each time, and most of the time the pointer is far from the bar.
- Cause: ours
- Test: Tests/Dock/t_DockMagnification.m

### Q-B-0129: Bounce liveness answer is cached briefly
- Area: Dock
- Location: Workspace/Desktop/Dock/Dock.h:92-100
- Behaviour: Whether a bouncing icon's application is still alive is cached for half a second, since each answer walks the process table.
- Why: Many icons bounce at once and each check is expensive.
- Cause: ours
- Test: Tests/Dock/t_DockLaunchState.m

### Q-B-0130: Unknown Dock style falls back to Classic
- Area: Dock
- Location: Workspace/Desktop/Dock/Dock.h:162-164
- Behaviour: A stored style value this version does not know is shown as Classic rather than unstyled.
- Why: Values written by a newer version must not leave the Dock without a style.
- Cause: ours
- Test: Tests/Dock/t_DockStyle.m

### Q-B-0131: Launch scan timer runs only while an icon bounces
- Area: Performance
- Location: Workspace/Desktop/Dock/Dock.h:162-164, Workspace/Desktop/Dock/Dock.m:2134-2136
- Behaviour: The half-second launch scan runs only while some icon is bouncing and stops itself when none is.
- Why: An always-on timer wakes the Dock needlessly.
- Cause: ours
- Test: Tests/Dock/t_DockLaunchRefreshThread.m

### Q-B-0132: One persistent launch-refresh thread per Dock
- Area: Performance
- Location: Workspace/Desktop/Dock/Dock.h:167-176, Workspace/Desktop/Dock/Dock.m:2065-2085
- Behaviour: A single long-lived thread refreshes launch state for all icons, and each thread caches its own display connection. Earlier versions started about ten threads a second.
- Why: Thread creation at that rate was a measurable cost.
- Cause: ours
- Test: Tests/Dock/t_DockLaunchRefreshThread.m

### Q-B-0133: Dock worker threads need a run-loop source
- Area: Toolkit
- Location: Workspace/Desktop/Dock/Dock.m:2090-2095
- Behaviour: A thread that waits in its run loop needs a dummy port source, otherwise hand-offs sent with perform-on-thread are not noticed while it waits.
- Why: The run loop sleeps without any input source.
- Cause: gnustep
- Test: Tests/Dock/t_DockLaunchRefreshThread.m

### Q-B-0134: Stopping a Dock worker cancels only that thread
- Area: Platform/X11
- Location: Workspace/Desktop/Dock/Dock.m:2109-2115, Workspace/Desktop/Dock/Dock.h:371-378
- Behaviour: Stopping a worker sets a flag private to that thread, because a shared flag would resurrect the other workers. The thread is not joined at teardown, and the owner must invalidate the timers because they retain the Dock.
- Why: Shared stop state revived threads that had been asked to finish.
- Cause: ours
- Test: Tests/Dock/t_DockTeardown.m

### Q-B-0135: Magnification room is reserved before it is seen
- Area: Dock
- Location: Workspace/Desktop/Dock/Dock.h:195-201, Workspace/Desktop/Dock/Dock.m:1707-1712, Workspace/Desktop/Dock/Dock.m:1242-1248
- Behaviour: Room for enlarged icons is taken before the effect appears and given back after the pointer leaves. The window keeps that room all the time, because resizing per pointer movement flickered: the window manager moved the window after Workspace had drawn.
- Why: Window resizing lags the drawing, so changing size with the pointer shows flicker.
- Cause: wm
- Test: Tests/Dock/t_DockMagnification.m

### Q-B-0136: Dock window is sized to the screen rectangle
- Area: Dock
- Location: Workspace/Desktop/Dock/Dock.m:1287-1292
- Behaviour: The Dock window is resized to the screen rectangle, not to the frame of its view.
- Why: The view frame can differ from what is on screen during magnification.
- Cause: ours
- Test: Tests/Dock/t_DockMagnification.m

### Q-B-0137: Magnification settings are not written back at quit
- Area: Dock
- Location: Workspace/Desktop/Dock/Dock.m:1472-1474
- Behaviour: Magnification preferences are not written back when the Dock shuts down.
- Why: A quit-time write would undo a change another tool had just made.
- Cause: ours
- Test: missing

### Q-B-0138: Magnify timer runs in every run-loop mode
- Area: Toolkit
- Location: Workspace/Desktop/Dock/Dock.m:1591-1593
- Behaviour: The magnify timer also runs during menus, drags and modal alerts.
- Why: Otherwise the bar stops responding while the user is in a menu or drag.
- Cause: gnustep
- Test: Tests/Dock/t_DockMagnification.m

### Q-B-0139: Pointer position is read from the X pointer
- Area: Platform/X11
- Location: Workspace/Desktop/Dock/Dock.m:1623-1628, Workspace/Desktop/Dock/Dock.m:1687-1688
- Behaviour: No event reports the pointer to the Dock, so its position is read once per frame from the X server, each read being a round trip.
- Why: The Dock has no pointer events while the pointer is outside its window.
- Cause: x11
- Test: Tests/Dock/t_DockMagnification.m

### Q-B-0140: Input shape limits the Dock at rest
- Area: Platform/X11
- Location: Workspace/Desktop/Dock/Dock.m:1769-1771, Workspace/Desktop/Dock/GWDockWindow.m:195
- Behaviour: At rest only the bar takes pointer input, while the whole magnification room does when armed. The X input shape is updated only when it changes.
- Why: The enlarged area must not swallow clicks meant for windows beneath.
- Cause: x11
- Test: Tests/Dock/t_DockStyleGeometry.m

### Q-B-0141: Dock background is drawn opaque-safe
- Area: Toolkit
- Location: Workspace/Desktop/Dock/Dock.m:1798-1799, Workspace/Desktop/Dock/Dock.m:1756-1758, Workspace/Desktop/Dock/Dock.m:2032-2033
- Behaviour: Fills copy the alpha of the colour into the window, so lines over the glass are drawn in a blended way. The Classic style is not opaque while it holds room; only the bar is drawn.
- Why: A fill with alpha would otherwise leave a solid rectangle on the screen.
- Cause: gnustep
- Test: Tests/Dock/t_DockStyle.m

### Q-B-0142: Dock context menu sits beside the bar
- Area: Toolkit
- Location: Workspace/Desktop/Dock/Dock.m:830-835
- Behaviour: The Dock's context menu is placed beside the bar rather than at the pointer.
- Why: At a screen edge a menu pushed over the pointer meant a short click picked an item by accident.
- Cause: gnustep
- Test: Tests/Dock/t_DockSeparatorMenu.m

### Q-B-0143: Dock order is saved at once after a drag
- Area: Dock
- Location: Workspace/Desktop/Dock/Dock.m:669-670
- Behaviour: After a drag reorders icons the new order is saved immediately, so it survives the Dock being killed.
- Why: Losing a rearrangement on a crash is worse than an extra write.
- Cause: ours
- Test: Tests/Dock/t_DockDragRemoval.m

### Q-B-0144: Dock style is applied before layout
- Area: Dock
- Location: Workspace/Desktop/Dock/Dock.m:1038-1039
- Behaviour: The style is assigned before the layout call so that layout sees the new style.
- Why: Layout computed with the old style produced a wrong bar.
- Cause: ours
- Test: Tests/Dock/t_DockStyleGeometry.m

### Q-B-0145: Magnified icons are drawn at their enlarged size
- Area: Dock
- Location: Workspace/Desktop/Dock/Dock.m:1145-1146, Workspace/Desktop/Dock/Dock.m:1161-1163, Workspace/Desktop/Dock/Dock.m:1310-1311
- Behaviour: A growing icon is drawn at its magnified cell size and is not clipped. The bar spans from the start of the first tile to the end of the last. Icons are never scaled above 48 points; only the pointer's neighbourhood magnifies.
- Why: Clipping or a mismatched bar edge is visible at once.
- Cause: ours
- Test: Tests/Dock/t_DockStyleGeometry.m

### Q-B-0146: Dock stays on the primary monitor
- Area: Dock
- Location: Workspace/Desktop/Dock/Dock.m:1178-1179, Workspace/Desktop/Dock/Dock.m:1190
- Behaviour: The Dock stays on the primary monitor and follows when the primary monitor changes. A divider is drawn only when icons lie on both sides of it.
- Why: One Dock per session, and an empty divider looks wrong.
- Cause: ours
- Test: Tests/Desktop/t_PrimaryMonitor.m

### Q-B-0147: Magnification curve comes from an expired patent
- Area: Dock
- Location: Workspace/Desktop/Dock/Dock.m:1224-1226, Workspace/Desktop/Dock/DockMagnification.h:1-29, Workspace/Desktop/Dock/DockMagnification.h:66-70
- Behaviour: The magnification geometry is based on a US patent that has expired and is cited in the source. The rewrite should carry the formulas as design constants and note the legal basis.
- Why: The source cites the patent; a rewrite must confirm its own clean-room basis.
- Cause: ours
- Test: Tests/Dock/t_DockMagnification.m

### Q-B-0148: Magnification narrows its region before shrinking icons
- Area: Dock
- Location: Workspace/Desktop/Dock/DockMagnification.h:66-70
- Behaviour: The effect region is narrowed first so the pointer's icon keeps its size. Icons shrink only when the bar would pass the screen edge.
- Why: Keeping the pointed icon at full size is the expected feel.
- Cause: ours
- Test: Tests/Dock/t_DockMagnification.m

### Q-B-0149: Applications saved with name and path
- Area: Dock
- Location: Workspace/Desktop/Dock/Dock.m:1393-1406
- Behaviour: Each kept application is saved by its place with its name and path, so non-GNUstep applications restore correctly. A kept folder is never treated as an application.
- Why: A bare identifier does not find non-GNUstep applications after restart.
- Cause: ours
- Test: Tests/Dock/t_DockStartup.m

### Q-B-0150: Adopting running X11 applications at start-up
- Area: Dock
- Location: Workspace/Desktop/Dock/DockAdoption.h:1-16, Workspace/Desktop/Dock/DockAdoption.h:36-42, Workspace/Desktop/Dock/DockAdoption.m:20-21, Workspace/Desktop/Dock/DockAdoption.m:77-78
- Behaviour: Applications already running at start-up are adopted: X11 processes are matched to a bundle by their window class only if the match is unambiguous, and processes that fit no bundle or several are left out. GNUstep applications come from the launched registry.
- Why: Guessing between bundles would attach the wrong icon.
- Cause: x11
- Test: Tests/Dock/t_DockAdoption.m

### Q-B-0151: Skip-taskbar windows never identify an application
- Area: Platform/X11
- Location: Workspace/Desktop/Dock/DockAdoption.m:81-82
- Behaviour: Windows marked skip-taskbar (tooltips, splash screens, helpers) never count as the application.
- Why: Helper windows would otherwise make the wrong application look running.
- Cause: x11
- Test: Tests/Dock/t_DockAdoption.m

### Q-B-0152: Dock adoption header is dual-licensed
- Area: Other
- Location: Workspace/Desktop/Dock/DockAdoption.h:52-54
- Behaviour: The adoption header is licensed under BSD-2-Clause or GPL-2.0-or-later.
- Why: Licence note for the rewrite.
- Cause: ours
- Test: missing

### Q-B-0153: Libs-gui dock tile is declared locally
- Area: Toolkit
- Location: Workspace/Desktop/Dock/DockIcon.m:54
- Behaviour: The dock-tile method of the GUI library is not in its header, so the icon declares it locally.
- Why: The header is missing the declaration.
- Cause: gnustep
- Test: missing

### Q-B-0154: Reflections come from pixels, not drawing
- Area: Performance
- Location: Workspace/Desktop/Dock/DockIcon.m:347-353, Workspace/Desktop/Dock/DockIcon.m:412-413, Workspace/Desktop/Dock/DockIcon.m:444-447
- Behaviour: The reflection under each icon is built from the bitmap's pixels, weighting transparent edges by their opacity. The largest reflection is kept and scaled down, since magnification changes size every frame.
- Why: Drawing a reflection needs an off-screen window per image on GNUstep, which is too costly.
- Cause: gnustep
- Test: missing

### Q-B-0155: Icon art box is cached per image
- Area: Performance
- Location: Workspace/Desktop/Dock/DockIcon.m:463-465
- Behaviour: The bounding box of an icon's art is cached per image, keyed on the last size asked.
- Why: The box is recomputed every frame otherwise.
- Cause: ours
- Test: missing

### Q-B-0156: Soft patch drawn with a gradient
- Area: Toolkit
- Location: Workspace/Desktop/Dock/DockIcon.m:480-483
- Behaviour: The soft highlight patch is drawn with a gradient rather than by stretching a bitmap.
- Why: Stretching converts the bitmap on every draw, which is slower.
- Cause: gnustep
- Test: missing

### Q-B-0157: Spring-flash owns the highlight during a drag
- Area: Dock
- Location: Workspace/Desktop/Dock/DockIcon.m:680-681
- Behaviour: While the spring-flash runs the flash owns the highlight, and drag updates are suspended.
- Why: Two sources of highlight would fight.
- Cause: ours
- Test: missing

### Q-B-0158: Drag loop needs an explicit display flush
- Area: Toolkit
- Location: Workspace/Desktop/Dock/DockIcon.m:702
- Behaviour: The drag loop never returns to the run loop, so the display is flushed explicitly.
- Why: Pending drawing would otherwise wait until the drag ends.
- Cause: gnustep
- Test: missing

### Q-B-0159: Application exit is taken from the kernel process monitor
- Area: Other
- Location: Workspace/Desktop/Dock/DockIcon.m:793-796
- Behaviour: An icon learns that its process has exited from the kernel process monitor, not by polling the process or waiting for workspace notices. The handler does not retain the icon, and the watch is cancelled before the icon goes.
- Why: Polling is slow and wasteful, and a retained icon could outlive its view.
- Cause: os
- Test: Tests/Dock/t_GWProcessWatch.m

### Q-B-0160: Pinned icon survives its application quitting
- Area: Dock
- Location: Workspace/Desktop/Dock/DockIcon.m:819-826
- Behaviour: A pinned icon stays when its application quits. A shell-wrapper application never gets a termination notice, so a guard handles that case.
- Why: Pinned items should not disappear when the user quits.
- Cause: ours
- Test: Tests/Dock/t_DockLaunchState.m

### Q-B-0161: Bouncing icon tolerates launchers and failed starts
- Area: Dock
- Location: Workspace/Desktop/Dock/DockIcon.m:831-833, Workspace/Desktop/Dock/DockIcon.m:1246-1251, Workspace/Desktop/Dock/DockIcon.m:1276-1281
- Behaviour: A bouncing icon's process may be a launcher rather than the application, so liveness is checked by walking the process table. A failed launch leaves no process, so after a grace period the application's name is checked instead.
- Why: The process started first is often not the one that shows windows.
- Cause: ours
- Test: Tests/Dock/t_DockBounceLiveness.m

### Q-B-0162: X11 scans use a connection per thread
- Area: Platform/X11
- Location: Workspace/Desktop/Dock/DockIcon.m:885-946
- Behaviour: Window scans for an icon run on a thread that owns its display connection, and the connection is closed before the thread ends.
- Why: Connections left open by finished threads pile up on the X server.
- Cause: x11
- Test: Tests/Dock/t_DockIconScan.m

### Q-B-0163: X11 application found after restart or sudo
- Area: Dock
- Location: Workspace/Desktop/Dock/DockIcon.m:984-987, Workspace/Desktop/Dock/DockIcon.m:1025-1027
- Behaviour: After Workspace restarts or re-executes under sudo, a running X11 application is found by its window class once its recorded process is gone. While alive, its windows and children are its own.
- Why: The process identifier changes across a restart.
- Cause: x11
- Test: Tests/Dock/t_DockIconScan.m

### Q-B-0164: Running dot persists without windows
- Area: Dock
- Location: Workspace/Desktop/Dock/DockIcon.m:1039-1041
- Behaviour: An application with no windows that is still running keeps its running dot.
- Why: The dot shows the process is alive, not that it has a window.
- Cause: ours
- Test: Tests/Dock/t_DockLaunchState.m

### Q-B-0165: Bounce ends at the first visible window
- Area: Dock
- Location: Workspace/Desktop/Dock/DockIcon.m:1059-1096
- Behaviour: A bouncing icon stops when the first on-screen window of its application appears, including utility windows and panels, not when a late launch notice arrives.
- Why: Notices can be late or never sent, while a window is a clear sign of launch.
- Cause: ours
- Test: Tests/Dock/t_DockBounceLiveness.m

### Q-B-0166: Launch pid learned only when missing
- Area: Dock
- Location: Workspace/Desktop/Dock/DockIcon.m:1076-1077
- Behaviour: The process identifier of a launch is recorded only when none is known; a known one is kept.
- Why: A later notice may name a different process.
- Cause: ours
- Test: Tests/Dock/t_DockLaunchState.m

### Q-B-0167: Dead launches leave or remove icons by kind
- Area: Dock
- Location: Workspace/Desktop/Dock/DockIcon.m:1265-1266, Workspace/Desktop/Dock/DockIcon.m:1405-1439
- Behaviour: When a launch dies, an unpinned icon is removed, while a docked icon stays in the not-running state. Before relaunching, the Dock checks that the application is not still running (after a sudo re-exec); a dead pinned icon relaunches on click.
- Why: Pinned items are the user's, and a re-exec must not start a second copy.
- Cause: ours
- Test: Tests/Dock/t_DockLaunchState.m

### Q-B-0168: Folder stack opens on the first click
- Area: Dock
- Location: Workspace/Desktop/Dock/DockIcon.m:1388-1389
- Behaviour: A folder's stack opens at the first click of a double click, and the second click is ignored.
- Why: Waiting for the double click would make the stack feel late.
- Cause: ours
- Test: missing

### Q-B-0169: Count badge is capped and uses the dock-tile API
- Area: Dock
- Location: Workspace/Desktop/Dock/DockIcon.m:1947-1951
- Behaviour: A count badge is drawn as a pill capped at 99 and plus, driven by the dock-tile API, so applications need no custom service.
- Why: Applications already set badges through that API.
- Cause: gnustep
- Test: missing

### Q-B-0170: Insertion animation keeps the bar centred
- Area: Dock
- Location: Workspace/Desktop/Dock/DockInsertion.h:1-11, Workspace/Desktop/Dock/DockInsertion.h:40-44
- Behaviour: A new icon's cell opens from nothing while neighbours slide apart, and a start offset keeps the bar centred during the change.
- Why: An abrupt jump would be visible on every drop.
- Cause: ours
- Test: Tests/Dock/t_DockInsertion.m

### Q-B-0171: Icon name labels replace tooltips
- Area: Toolkit
- Location: Workspace/Desktop/Dock/DockLabel.h:1-12, Workspace/Desktop/Dock/DockLabel.m:14-15, Workspace/Desktop/Dock/DockLabel.m:240-241
- Behaviour: The name of an icon is shown in a label window instead of a native tooltip. The label appears after a delay of 0.35 seconds, so sweeping the pointer does not flash labels, and its poll also runs during tracking so it goes away when a drag or menu starts.
- Why: Tooltips are small, stay at the pointer, and cannot follow a magnified icon.
- Cause: gnustep
- Test: Tests/Dock/t_DockLabelPlacement.m

### Q-B-0172: Label window has a clear border and no key status
- Area: Windows
- Location: Workspace/Desktop/Dock/DockLabel.m:29-31, Workspace/Desktop/Dock/DockLabel.m:34-35, Workspace/Desktop/Dock/DockLabel.m:400
- Behaviour: The label has a four-pixel clear border because the window manager draws no shadow for transparent edges. The label window is never key or main, and its frame is in pixels.
- Why: Keeps focus with the application and avoids clipped shadows.
- Cause: wm
- Test: Tests/Dock/t_DockLabelPlacement.m

### Q-B-0173: Label moves with the magnified icon
- Area: Dock
- Location: Workspace/Desktop/Dock/DockLabel.m:153-154, Workspace/Desktop/Dock/DockLabel.m:315-317
- Behaviour: The label moves at once to the next icon, and follows a magnified icon even while the pointer stands still. It retains its icon so an icon removed in the meantime cannot leave it dangling.
- Why: The label would otherwise lag behind the icon or refer to a freed object.
- Cause: ours
- Test: Tests/Dock/t_DockLabelPlacement.m

### Q-B-0174: Launch state is one value, not two flags
- Area: Dock
- Location: Workspace/Desktop/Dock/DockLaunchState.h:13-29
- Behaviour: An icon's launch state is one of idle, launching or running, with transitions requested, launched, window seen and ended. Launching and running together cannot occur.
- Why: Two independent flags allowed contradictory states.
- Cause: ours
- Test: Tests/Dock/t_DockLaunchState.m

### Q-B-0175: Dock miniatures answered through the window manager protocol
- Area: Windows
- Location: Workspace/Desktop/Dock/DockMiniatureWatcher.h:1-11, Workspace/Desktop/Dock/DockMiniatures.h:1-13, Workspace/Desktop/Dock/DockMiniatureWatcher.m:31-32, Workspace/Desktop/Dock/DockMiniatureWatcher.m:168-169
- Behaviour: For listed windows that are minimising or shown, the Dock answers the window manager's protocol, and the window manager paints the live content. The rectangle is written only when it changes, and the answer goes out after the rectangle so the manager never sees a window answered while holding the application icon's rectangle.
- Why: The window manager owns the painting and needs a valid rectangle first.
- Cause: wm
- Test: Tests/Dock/t_DockMiniatures.m

### Q-B-0176: Miniature watcher has its own X connection
- Area: Platform/X11
- Location: Workspace/Desktop/Dock/DockMiniatureWatcher.m:46-47
- Behaviour: The watcher holds a separate display connection, because the backend reads all events on its own and root property changes need a separate display.
- Why: Events for the watcher would otherwise be consumed elsewhere.
- Cause: x11
- Test: Tests/Dock/t_DockMiniatures.m

### Q-B-0177: Miniature watcher wakes on the X socket
- Area: Performance
- Location: Workspace/Desktop/Dock/DockMiniatureWatcher.m:63-64
- Behaviour: The run loop wakes when the X connection has data; there is no polling timer.
- Why: Polling would wake the process without any event.
- Cause: x11
- Test: Tests/Dock/t_DockPoll.m

### Q-B-0178: Miniature limit of eight windows
- Area: Windows
- Location: Workspace/Desktop/Dock/DockMiniatures.h:20-24
- Behaviour: A window beyond eight tiles gets no tile and minimises into the application icon. It stays out while it is listed, because a late tile would show nothing.
- Why: Too many tiles crowd the bar.
- Cause: wm
- Test: Tests/Dock/t_DockMiniatures.m

### Q-B-0179: Separator menu items are data
- Area: Dock
- Location: Workspace/Desktop/Dock/DockSeparatorMenu.h:1-16, Workspace/Desktop/Dock/DockSeparatorMenu.m:10-11
- Behaviour: The separator menu is described as data and applied through the same desktop manager methods as the preferences, so the menu, the preferences and the Dock cannot disagree. One integer on each item encodes both the action and its position.
- Why: Three places for the same settings would drift apart.
- Cause: ours
- Test: Tests/Dock/t_DockSeparatorMenu.m

### Q-B-0180: Dock service calls are one-way
- Area: Services/DBus
- Location: Workspace/Desktop/Dock/DockService.h:17-19
- Behaviour: Calls to the Dock service are one-way, so a caller never waits for a reply.
- Why: The window manager stopped drawing progress while it waited for a reply.
- Cause: gnustep
- Test: missing

### Q-B-0181: Dock service socket differs by platform
- Area: Services/DBus
- Location: Workspace/Desktop/Dock/DockService.m:43
- Behaviour: On Linux the socket descriptor is used for the port; on BSD a message port is used instead.
- Why: The platforms differ in what the port library supports.
- Cause: os
- Test: missing

### Q-B-0182: Service app name is never empty
- Area: Services/DBus
- Location: Workspace/Desktop/Dock/DockService.m:103-104, Workspace/Desktop/Dock/DockService.m:281-282
- Behaviour: The application name falls back to a sensible value when the bundle path does not end in the application suffix, and it finds the name of a sudo re-exec that has no bundle.
- Why: An empty name would leave progress without a label.
- Cause: ours
- Test: missing

### Q-B-0183: Progress from dead clients is cleared
- Area: Services/DBus
- Location: Workspace/Desktop/Dock/DockService.m:232-233
- Behaviour: A client that dies mid-operation never leaves its progress visible; its connection's progress is cleared.
- Why: A stuck progress indicator would stay on the Dock forever.
- Cause: ours
- Test: Tests/Dock/t_DockServiceConnection.m

### Q-B-0184: Suppressed application icons are honoured
- Area: Dock
- Location: Workspace/Desktop/Dock/DockService.m:287-288
- Behaviour: An application that asks for no icon through the suppression default gets none, for example the window manager.
- Why: The window manager should not appear as an application.
- Cause: gnustep
- Test: Tests/Dock/t_DockServiceConnection.m

### Q-B-0185: Service connection serves modal modes too
- Area: Services/DBus
- Location: Workspace/Desktop/Dock/DockService.m:395-397
- Behaviour: The service connection also answers in tracking modes, so clients are answered while menus or modal panels are open.
- Why: Clients stalled while the user had a menu open.
- Cause: gnustep
- Test: Tests/Dock/t_DockServiceConnection.m

### Q-B-0186: Folder stack dismissal and placement
- Area: Windows
- Location: Workspace/Desktop/Dock/DockStack.h:59-61, Workspace/Desktop/Dock/DockStack.m:131-132, Workspace/Desktop/Dock/DockStack.m:145-149
- Behaviour: The stack learns of dismissal from events its window passes on, since it is not always key. It is borderless yet takes the keyboard when the window manager allows, and Escape closes it. It holds the pointer so clicks elsewhere reach Workspace, even if the window manager does not activate the application.
- Why: The window manager may refuse activation and the stack would otherwise stay up.
- Cause: wm
- Test: missing

### Q-B-0187: Folder stack list is a capped menu
- Area: Dock
- Location: Workspace/Desktop/Dock/DockStack.m:25
- Behaviour: The stack's list is a menu capped at sixty items, because a menu longer than the screen cannot scroll.
- Why: A longer menu would be unreachable.
- Cause: menu
- Test: missing

### Q-B-0188: Stack menu state is cleaned up on dismissal
- Area: Dock
- Location: Workspace/Desktop/Dock/DockStack.m:164-167, Workspace/Desktop/Dock/DockStack.m:1093-1095, Workspace/Desktop/Dock/DockStack.m:1146-1147
- Behaviour: While the stack is held, an outside click dismisses it and is not forwarded, so it does not reopen on release. When the menu goes away the stack is unregistered, so the next click is not counted as a put-away. A click anywhere else dismisses the stack.
- Why: A forwarded click would reopen the stack on release.
- Cause: ours
- Test: missing

### Q-B-0189: Folder stack sorts like folder windows
- Area: Other
- Location: Workspace/Desktop/Dock/DockStack.m:87-88
- Behaviour: Items in a stack are ordered the same way as items in a folder window (digits by value, case ignored), not by the code point order of the C locale.
- Why: The two views must not show different orders.
- Cause: ours
- Test: missing

### Q-B-0190: Stack scroller visibility is fixed
- Area: Toolkit
- Location: Workspace/Desktop/Dock/DockStack.m:626-627
- Behaviour: The scroller is always visible rather than auto-hiding.
- Why: Auto-hiding with a document as tall as its view re-tiles in a loop.
- Cause: gnustep
- Test: missing

### Q-B-0191: Stack menu lifetime and submenus
- Area: Toolkit
- Location: Workspace/Desktop/Dock/DockStack.m:1084-1088, Workspace/Desktop/Dock/DockStack.m:1228-1231, Workspace/Desktop/Dock/DockStack.m:1279-1280, Workspace/Desktop/Dock/DockStack.m:1313-1317
- Behaviour: The stack holds the pointer until its menu is done, and the menu alone sees its own events. Context-menu submenus are held by their items while the list lives, and auto-enabling is off; a folder submenu is filled on opening. A submenu is attached only after its item is in the list, because adding an item changes its action.
- Why: The toolkit does not put away submenus on its own, and an empty submenu would look disabled.
- Cause: gnustep
- Test: missing

### Q-B-0192: Start-up shows the Dock once, with a bound
- Area: Startup
- Location: Workspace/Desktop/Dock/DockStartup.h:1-16, Workspace/Desktop/Dock/DockStartup.h:33-34, Workspace/Desktop/Dock/DockStartup.h:53
- Behaviour: The Dock appears once, with all its items. It waits only for the running-application sources and only up to a timeout.
- Why: A missing source must not keep the Dock hidden.
- Cause: ours
- Test: Tests/Dock/t_DockStartup.m

### Q-B-0193: Art fills a target fraction of the bar
- Area: Dock
- Location: Workspace/Desktop/Dock/DockStyleGeometry.h:225-229, Workspace/Desktop/Dock/DockStyleGeometry.h:240-247
- Behaviour: Art is drawn so its larger side fills a target fraction of the tile and is never drawn smaller. It stands on the shelf line, and a magnified icon grows up and sideways. Tilted art uses its bounding box, and geometry is independent of the image size.
- Why: Icons of different shapes should look equally big on the bar.
- Cause: ours
- Test: Tests/Dock/t_DockStyleGeometry.m

### Q-B-0194: Borders and corners are pixel-exact
- Area: Toolkit
- Location: Workspace/Desktop/Dock/DockStyleGeometry.h:356-357, Workspace/Desktop/Dock/DockStyleGeometry.h:389-390
- Behaviour: A border line is drawn half a device pixel inside its rectangle, so a one-pixel line covers one pixel row at every scale. Corner radius is capped at half the shorter side.
- Why: Lines blur or double at fractional scale otherwise.
- Cause: ours
- Test: Tests/Dock/t_DockStyleGeometry.m

### Q-B-0195: Dock window is an X dock-type window
- Area: Platform/X11
- Location: Workspace/Desktop/Dock/GWDockWindow.h:29-34, Workspace/Desktop/Dock/GWDockWindow.m:112-114, Workspace/Desktop/Dock/GWDockWindow.m:119-122, Workspace/Desktop/Dock/GWDockWindow.m:125-129
- Behaviour: The Dock is its own window typed as a dock, floating, never key or main, and it reserves a strut. The type and strut are set before mapping and again after mapping, so the window manager treats it as a dock.
- Why: The window manager identifies docks by these properties.
- Cause: x11
- Test: Tests/Dock/t_DockStartup.m

### Q-B-0196: Dock window level sits below the menu bar
- Area: Windows
- Location: Workspace/Desktop/Dock/GWDockWindow.m:77-80, Workspace/Desktop/Dock/GWDockWindow.m:43-44
- Behaviour: The Dock is above normal windows and below the main menu. Its level is set again after ordering front, because the windowing system may reset it.
- Why: Level resets would bury the Dock behind windows.
- Cause: wm
- Test: missing

### Q-B-0197: Dock drops end the drag
- Area: Dock
- Location: Workspace/Desktop/Dock/GWDockWindow.m:43-44
- Behaviour: A drop on the Dock ends the drag, and spring-opened items are closed before a drop is handled.
- Why: A spring-opened folder would otherwise stay open after the drop.
- Cause: ours
- Test: Tests/Dock/t_DockDragRemoval.m

### Q-B-0198: X11 Dock state and struts
- Area: Platform/X11
- Location: Workspace/Desktop/Dock/GWDockWindow.m:155-157, Workspace/Desktop/Dock/GWDockWindow.m:238-247, Workspace/Desktop/Dock/GWDockWindow.m:278-280, Workspace/Desktop/Dock/GWDockWindow.m:286-291
- Behaviour: The Dock reuses the backend's display and never closes it. It asks to skip the taskbar and pager and to be sticky, but not to be above, since the dock layer is correct. Its strut reserves only the bar, not the magnification room, and struts are measured from the root with the Y origin at the top; monitors short of the root edge get their own struts.
- Why: Magnification room must not push windows aside.
- Cause: x11
- Test: Tests/Desktop/t_PrimaryMonitor.m

### Q-B-0199: Dock position values are permanent
- Area: Other
- Location: Workspace/Desktop/DockPosition.h:15
- Behaviour: The dock-position values are stored in user defaults and must never change.
- Why: Changing a stored value would move every user's Dock.
- Cause: ours
- Test: missing

### Q-B-0200: Background PNG alpha is flagged
- Area: Performance
- Location: Workspace/Desktop/GWDesktopBackImageBitmap.h:13-18
- Behaviour: The PNG reader marks alpha as non-premultiplied even when there is none, and the backend converts each draw; the flag is cleared afterwards.
- Why: Conversion on every draw is costly.
- Cause: gnustep
- Test: Tests/Desktop/t_GWDesktopBackImageBitmap.m

### Q-B-0201: Desktop coordinates are in scaled points
- Area: Desktop
- Location: Workspace/Desktop/GWDesktopGridGeometry.h:17-20, Workspace/Desktop/GWDesktopGridGeometry.h:68-70
- Behaviour: Desktop view coordinates are screen device pixels divided by the scale factor, and the icon grid is right-aligned with leftover space left on the left.
- Why: Icons must line up at any scale factor.
- Cause: gnustep
- Test: Tests/Desktop/t_GWDesktopGridGeometry.m

### Q-B-0202: Desktop icons only on the primary monitor
- Area: Desktop
- Location: Workspace/Desktop/GWDesktopGridGeometry.h:33-36, Workspace/Desktop/GWDesktopManager.m:677, Workspace/Desktop/GWDesktopView.m:121-124
- Behaviour: Icons are placed only on the primary monitor, minus the menu bar and the Dock, while the background spans every monitor.
- Why: Icons on a secondary monitor are hard to find and clash with its layout.
- Cause: ours
- Test: Tests/Desktop/t_PrimaryMonitor.m

### Q-B-0203: Desktop icons reuse the file-icon machinery
- Area: Desktop
- Location: Workspace/Desktop/GWDesktopIcon.m:87-90
- Behaviour: Desktop icons use the shared file-icon drag, drop and rename behaviour without a fork.
- Why: A single implementation keeps the desktop and viewers consistent.
- Cause: ours
- Test: Tests/Desktop/t_GWDesktopIconLabel.m

### Q-B-0204: Desktop settings notice follows the change
- Area: Desktop
- Location: Workspace/Desktop/GWDesktopManager.h:31-32, Workspace/Desktop/GWDesktopManager.m:505-507, Workspace/Desktop/GWDesktopManager.m:480-481
- Behaviour: The manager posts its settings notice after applying a change, so observers see the new state. Setters are called only for a real change, because the notice also fires for the manager's own writes.
- Why: Observers reading early would see stale values.
- Cause: ours
- Test: missing

### Q-B-0205: Desktop waits for the Dock's sources, bounded
- Area: Startup
- Location: Workspace/Desktop/GWDesktopManager.h:53-55, Workspace/Desktop/GWDesktopManager.m:259-261, Workspace/Desktop/GWDesktopManager.m:277
- Behaviour: The Dock appears only once all saved and started items are in, within a bounded wait.
- Why: The bar should appear whole, but a stuck item must not hide it.
- Cause: ours
- Test: Tests/Dock/t_DockStartup.m

### Q-B-0206: Desktop takes the global menu on activation
- Area: Menus
- Location: Workspace/Desktop/GWDesktopManager.h:85-87, Workspace/Desktop/GWDesktopManager.m:217-226, Workspace/Desktop/GWDesktopManager.m:325-326
- Behaviour: The desktop gets the main menu after activation, and a nil menu takes the desktop off the menu bar. It is set as the X11 active window so the menu server shows menus at start-up.
- Why: The menu server needs an active window to know which menu to show.
- Cause: menu
- Test: missing

### Q-B-0207: Dock reappears on reactivation
- Area: Dock
- Location: Workspace/Desktop/GWDesktopManager.m:253-256
- Behaviour: Reactivating the desktop shows the Dock again, since deactivation orders it out.
- Why: Deactivation hides the Dock, so activation must bring it back.
- Cause: ours
- Test: missing

### Q-B-0208: Defaults written by other tools are read fresh
- Area: Other
- Location: Workspace/Desktop/GWDesktopManager.m:156-157, Workspace/Desktop/GWDesktopManager.m:473-476, Workspace/Desktop/GWDesktopManager.m:530-533, Workspace/Desktop/GWDesktopManager.m:543-544
- Behaviour: Defaults may be written by other tools while Workspace runs. The write order matters: a notice posted before later keys are written made observers read stale values and undid the change. Dock magnification and similar keys are written only on user change, never at quit.
- Why: A quit-time write would undo another tool's change.
- Cause: ours
- Test: missing

### Q-B-0209: Resolution change re-tiles after the backend settles
- Area: Desktop
- Location: Workspace/Desktop/GWDesktopManager.m:581-585, Workspace/Desktop/GWDesktopManager.m:618-626
- Behaviour: After a resolution change the backend may convert coordinates with the old height, so re-tiling waits until the backend has settled, done on a background thread because the main run loop is blocked in distributed objects. The window geometry is reframed by a debounced deferred pass, skipped when the frame already matches.
- Why: Re-tiling too early places icons using stale geometry.
- Cause: gnustep
- Test: Tests/Desktop/t_GWDesktopBackImageGeometry.m

### Q-B-0210: Struts follow the Dock
- Area: Platform/X11
- Location: Workspace/Desktop/GWDesktopManager.m:612-613
- Behaviour: Reserved edges are updated when the Dock moves to another monitor or changes height.
- Why: Stale struts would leave a gap or overlap.
- Cause: x11
- Test: Tests/Desktop/t_PrimaryMonitor.m

### Q-B-0211: Desktop refreshes only while visible
- Area: Performance
- Location: Workspace/Desktop/GWDesktopManager.m:784-821, Workspace/Desktop/GWDesktopManager.m:836-840
- Behaviour: The desktop refreshes for file operations and changes only when it is visible and active, and reloads only when its own folder is affected. A thumbnailer flood is handled as a whole-desktop refresh.
- Why: Hidden refreshes waste time and can slow other windows.
- Cause: ours
- Test: Tests/Desktop/t_GWDesktopIconLabel.m

### Q-B-0212: Volume checks run off the main thread
- Area: Performance
- Location: Workspace/Desktop/GWDesktopManager.m:856-857, Workspace/Desktop/GWDesktopManager.m:1281-1284
- Behaviour: Volume verification runs on a background thread, while mount change handling is always returned to the main thread.
- Why: Verification may touch a hung mount.
- Cause: ours
- Test: Tests/Desktop/t_GWVolumeIDMountTable.m

### Q-B-0213: Unmount also closes viewers
- Area: Volumes
- Location: Workspace/Desktop/GWDesktopManager.m:975
- Behaviour: Unmounting a volume also notifies viewers so they close.
- Why: Viewers of a gone volume are useless.
- Cause: ours
- Test: Tests/Desktop/t_GWVolumeRemovalTracker.m

### Q-B-0214: Mount watcher results use modal-safe modes
- Area: Volumes
- Location: Workspace/Desktop/GWDesktopManager.m:1152-1156
- Behaviour: Watcher results are handed over in modes that include modal alerts, because a plain main-thread perform missed them. A disk plugged in while an alert is open still gets its icon.
- Why: Results were lost while a panel was up.
- Cause: gnustep
- Test: Tests/Desktop/t_GWMountWatchStateDiff.m

### Q-B-0215: Mount polling fallbacks per platform
- Area: Volumes
- Location: Workspace/Desktop/GWDesktopManager.m:1195-1198, Workspace/Desktop/GWDesktopManager.m:1356-1361, Workspace/Desktop/GWDesktopManager.m:1385-1396, Workspace/Desktop/GWDesktopManager.m:1414-1418, Workspace/Desktop/GWDesktopManager.m:1498-1499
- Behaviour: On Linux the mount table is polled and the watcher stops on an invalid-descriptor event to avoid a busy loop. BSDs use their file-system change filter, except NextBSD, where a disk-arbitration helper reports changes line by line and only signals change. OpenBSD has no mount event, so it polls every five seconds (1.5 seconds elsewhere). The watcher blocks in the kernel and never runs a status call per mount on a timer, since one hung helper froze every Workspace.
- Why: A status call on a hung network mount blocks the caller.
- Cause: os
- Test: Tests/Desktop/t_GWVolumeIDMountTable.m

### Q-B-0216: Stopping the mount watcher uses a pipe
- Area: Volumes
- Location: Workspace/Desktop/GWDesktopManager.m:1331-1338, Workspace/Desktop/GWDesktopManager.m:1345-1346
- Behaviour: The watcher is stopped by writing to a pipe whose write end the stopper closes and whose read end the thread closes. Closing the read end after a timeout left the thread spinning on a closed descriptor, so deactivation waits a bounded time.
- Why: A spinning thread burns CPU and holds a descriptor.
- Cause: ours
- Test: missing

### Q-B-0217: Desktop volumes are not checked by status call
- Area: Volumes
- Location: Workspace/Desktop/GWDesktopView.m:193-195, Workspace/Desktop/GWDesktopView.m:201-206
- Behaviour: Once a path is a desktop disk, every item for it is shown as a disk in the path bar, parent window and Info. The desktop tracks mounts itself, since FUSE mounts from the network volume manager are invisible to the workspace's list.
- Why: The workspace's list misses some mounts.
- Cause: gnustep
- Test: Tests/Desktop/t_GWMountWatchStateDiff.m

### Q-B-0218: Unmount announcement covers one removal
- Area: Volumes
- Location: Workspace/Desktop/GWDesktopView.m:165-167, Workspace/Desktop/GWDesktopView.m:216-221, Workspace/Desktop/GWDesktopView.m:271-275, Workspace/Desktop/GWVolumeRemovalTracker.m:42-51
- Behaviour: An unmount announcement covers exactly one removal and expires after thirty seconds. A new mount resets it, and a failed unmount does not silence a later real removal. Network volumes are flagged as expected briefly; ordinary volumes are never flagged, so their loss alerts. A manually unmounted volume is removed from the tracked list so the timer does not reprocess it.
- Why: A silenced real removal would hide a lost volume from the user.
- Cause: ours
- Test: Tests/Desktop/t_GWVolumeRemovalTracker.m

### Q-B-0219: Removing a volume closes its viewers
- Area: Desktop
- Location: Workspace/Desktop/GWDesktopView.m:295-307
- Behaviour: Removing a volume closes its viewers and triggers a sidebar rebuild through the file-watcher notice.
- Why: Viewers of a removed volume must not stay open.
- Cause: ours
- Test: Tests/Desktop/t_GWVolumeRemovalTracker.m

### Q-B-0220: Desktop picture keeps physical size
- Area: Desktop
- Location: Workspace/Desktop/GWDesktopView.m:78-79, Workspace/Desktop/GWDesktopView.h:46-48, Workspace/Desktop/GWDesktopView.h:60-63, Workspace/Desktop/GWDesktopView.h:142-145
- Behaviour: The desktop picture has the same physical size regardless of scale factor. The primary rectangle is cached and refreshed on a screen change, and the wallpaper is rendered once per monitor at device pixels, with the cache cleared when image, style or geometry changes.
- Why: A scaled picture would change size at every scale.
- Cause: ours
- Test: Tests/Desktop/t_GWDesktopBackImageGeometry.m

### Q-B-0221: Removed volumes need a user-unmount record
- Area: Volumes
- Location: Workspace/Workspace.h:610-616, Workspace/Workspace.h:638-640, Workspace/WorkspaceVolumes.m:25-26, Workspace/WorkspaceVolumes.m:194-195
- Behaviour: User-initiated unmounts are recorded so no removal alert follows, whichever tool performed them. Watchers under a path are removed before it is unmounted, since listing a gone server would hang. A volume in use is forced only once the person agrees.
- Why: A removal alert for the user's own unmount is wrong, and a hung server blocks listing.
- Cause: os
- Test: Tests/Workspace/t_GWUnmountForce.m

### Q-B-0222: Mounted check reads the mount table
- Area: Volumes
- Location: Workspace/VolumeManager.h:19-32, Workspace/GWVolumeNaming.h:23-24, Workspace/GWVolumeNaming.m:220-221
- Behaviour: Whether a path is mounted is read from the kernel mount table, never by a status call on the path. A stale directory looks mounted otherwise, and a wedged mount blocks a status call forever.
- Why: Status calls on dead mounts hang.
- Cause: os
- Test: Tests/Workspace/t_VolumeManagerMountDetection.m

### Q-B-0223: Disk image mounts run off the main thread
- Area: Volumes
- Location: Workspace/VolumeManager.h:96-106, Workspace/VolumeManager.m:604-633, Workspace/VolumeManager.m:343-362, Workspace/VolumeManager.m:683-685
- Behaviour: A disk image mount runs on a background thread, which can take about ten seconds, with the settle delay moved there too. Its result returns to the main thread by a selector sent by name, since a perform call carries one object. Mount notices always go to observers on the main thread.
- Why: The main thread must not block on a mount.
- Cause: ours
- Test: Tests/Workspace/t_VolumeManagerMountNotice.m

### Q-B-0224: Alerts and mount state stay on the main thread
- Area: Volumes
- Location: Workspace/VolumeManager.m:79-81, Workspace/VolumeManager.m:312-315
- Behaviour: Alerts and file-system state are touched only on the main thread, and a caller on any thread is handed back to it.
- Why: The toolkit and the file-system objects are not thread safe.
- Cause: ours
- Test: Tests/Workspace/t_VolumeManagerMountNotice.m

### Q-B-0225: Mount bookkeeping is shared and synchronised
- Area: Volumes
- Location: Workspace/VolumeManager.m:152-156, Workspace/VolumeManager.m:176-179, Workspace/VolumeManager.m:242-246, Workspace/VolumeManager.m:683-685
- Behaviour: A tracked mount that is no longer real is removed by one shared check used by every mount method. Completed mounts are recorded in one synchronised place, and cleanup takes a snapshot because asynchronous mounts write concurrently. Contents that appear late, after retries, count as success.
- Why: Concurrent mounts otherwise corrupt the list and report false failures.
- Cause: ours
- Test: Tests/Workspace/t_VolumeManagerMountDetection.m

### Q-B-0226: Disk image tools tried in turn
- Area: Volumes
- Location: Workspace/VolumeManager.m:369-372, Workspace/VolumeManager.m:464-466
- Behaviour: Disk image tools are tried in turn, with failures of each silent until all fail, and then one combined alert is shown.
- Why: The user should see one result, not one per tool.
- Cause: ours
- Test: Tests/Workspace/t_VolumeManagerMountNotice.m

### Q-B-0227: FUSE images unmounted by ending their server
- Area: Volumes
- Location: Workspace/VolumeManager.m:700-702, Workspace/VolumeManager.m:731-735, Workspace/VolumeManager.m:839-840
- Behaviour: A FUSE image is unmounted by ending its serving process and waiting until the mount table drops it; otherwise umount is used. A mount point is removed only if empty, and its desktop icon only after that succeeds. The AVFS daemon is not stopped on unmount, since other applications may use it.
- Why: Listing a live mount point could hang, and other applications share the daemon.
- Cause: os
- Test: missing

### Q-B-0228: UI testing protocol is opt-in
- Area: Other
- Location: Workspace/Workspace+UITesting.m:1-20, Workspace/Workspace+UITesting.m:32, Workspace/Workspace+UITesting.m:158, Workspace/Workspace+UITesting.m:550
- Behaviour: The UI testing protocol is enabled only with the debug flag. On Windows there is no stderr capture, and the helper is started in the background without waiting.
- Why: Test hooks must not run in normal sessions, and the platform has no pipe duplication.
- Cause: os
- Test: Tests/Workspace/t_GWUnmountForce.m

### Q-B-0229: Menu paths drive the UI tests
- Area: Other
- Location: Workspace/Workspace+UITesting.m:732-790, Workspace/Workspace+UITesting.m:850-878, Workspace/Workspace+UITesting.m:1125-1180
- Behaviour: Menu items are reached by a path over the main menu. Disabled items are not run, shortcut lookup falls back to a key event, and the state is reported as JSON.
- Why: The UI tests need a stable way to reach items.
- Cause: ours
- Test: missing

### Q-B-0230: Workspace header keeps database layer out
- Area: Other
- Location: Workspace/Workspace.h:52, Workspace/Workspace.m:146-147, Workspace/Workspace.m:363-365
- Behaviour: The workspace header depends only on the daemon protocol headers of the database library, not on the library itself. Forward declarations are used for runtime-resolved methods, and the daemon disconnect code lives in one file.
- Why: Keeps layers separate and the build free of warnings and duplicate type information on Windows.
- Cause: os
- Test: missing

### Q-B-0231: Non-GNUstep application dots use timers
- Area: Dock
- Location: Workspace/Workspace.h:131-132, Workspace/Workspace.h:518-521, Workspace/Workspace.m:410, Workspace/WorkspaceApplication.m:511, Workspace/WorkspaceApplication.m:889-922
- Behaviour: The running dot for a non-GNUstep application is driven by fallback timers keyed by path and name. Duplicates are not created, and the timers are invalidated at shutdown.
- Why: These applications have no distributed-object connection to signal them.
- Cause: ours
- Test: missing

### Q-B-0232: Application termination arrives by several paths
- Area: AppShell
- Location: Workspace/WorkspaceApplication.m:1344-1361, Workspace/WorkspaceApplication.m:833-838, Workspace/WorkspaceApplication.m:496
- Behaviour: Termination can arrive by several paths, so the application is retained and handled once. Entries are removed from the list before the run loop runs and released later, because releasing a proxy talks to a dead peer. Termination is also taken from the workspace notice, since applications with no connection never report it.
- Why: Releasing early would let a dead peer block the run loop.
- Cause: gnustep
- Test: missing

### Q-B-0233: Distributed-object calls have timeouts
- Area: Services/DBus
- Location: Workspace/WorkspaceApplication.m:2034-2044, Workspace/WorkspaceApplication.m:2057-2061
- Behaviour: The root proxy of an application has request and reply timeouts, and stored identifiers are checked to be live processes inside the recorded application path before the handshake, since process identifiers are reused.
- Why: The one-shot convenience call blocks the main thread forever on a dead peer, which also froze the UI test server.
- Cause: gnustep
- Test: missing

### Q-B-0234: Activation falls back across mechanisms
- Area: Opening
- Location: Workspace/WorkspaceApplication.m:1872-1887, Workspace/X11AppSupport.m:1615-1664
- Behaviour: Activation tries the distributed-object route first, where a nil proxy does nothing, then the X11 manager and a raise by process identifier. Hide and activation fall back to windows of processes the application started, and quit closes windows gracefully first.
- Why: No single route reaches every kind of application.
- Cause: x11
- Test: missing

### Q-B-0235: Stop and hide of X11 applications
- Area: AppShell
- Location: Workspace/WorkspaceApplication.m:1919-2007, Workspace/WorkspaceApplication.m:1274-1277, Workspace/WorkspaceApplication.m:1298-1302, Workspace/WorkspaceApplication.m:1323-1324, Workspace/X11AppSupport.m:588-590
- Behaviour: X11 applications are hidden, unhidden and quit through the X11 manager, with a five-second timeout on a graceful quit. Hide Others and Show All reach them by iconifying and restoring windows, and the hidden state of X11 applications is recorded by the workspace since they do not announce unhide. GNUstep applications that hide themselves are not iconified.
- Why: X11 applications do not report their hidden state.
- Cause: x11
- Test: missing

### Q-B-0236: Recycling an application bundle offers its data
- Area: AppShell
- Location: Workspace/WorkspaceApplication.m:112-115
- Behaviour: Trashing an application bundle offers, once, to trash its user data. This is the one place every recycle path goes through.
- Why: Leftover data is otherwise forgotten.
- Cause: ours
- Test: missing

### Q-B-0237: Launched application records are kept
- Area: Dock
- Location: Workspace/WorkspaceApplication.m:696-719, Workspace/WorkspaceApplication.m:740-742, Workspace/WorkspaceApplication.m:785-799, Workspace/WorkspaceApplication.m:511-518
- Behaviour: A launched-application record is created at launch with the task's process identifier, and X11 monitoring is registered before the GNUstep status is known. Every tracked application stays in the launched list and the Dock is always told, so a later Dock click activates instead of relaunching. X11 adoption runs after the registry, so restored GNUstep applications are not adopted twice.
- Why: Earlier versions dropped X11 applications and relaunched them on click.
- Cause: ours
- Test: missing

### Q-B-0238: Externally launched apps registered by process id
- Area: Services/DBus
- Location: Workspace/WorkspaceApplication.m:805-810, Workspace/WorkspaceApplication.m:1150-1153
- Behaviour: An application launched outside Workspace is registered by its process identifier from the notice, not through its connection, since waiting on that would spin the run loop. An application without windows is reported to the window manager as frontmost so the menu bar shows its menu.
- Why: Connecting synchronously risks a stall.
- Cause: gnustep
- Test: missing

### Q-B-0239: Start-up finds running X11 applications off the main thread
- Area: Startup
- Location: Workspace/WorkspaceApplication.m:1496-1515, Workspace/X11AppSupport.m:1728-1773
- Behaviour: Running X11 applications are found by a window scan on the Dock's worker thread and applied on the main thread, and the Dock appears after this, since no registry knows them.
- Why: The window scan may be slow on a busy server.
- Cause: x11
- Test: missing

### Q-B-0240: Opening files runs AppImages in the background
- Area: Opening
- Location: Workspace/WorkspaceOpening.m:45-48, Workspace/WorkspaceOpening.m:685
- Behaviour: AppImages run through the system's runappimage tool where present, and are launched and monitored in the background.
- Why: Some systems ship a tool that runs AppImages reliably.
- Cause: os
- Test: missing

### Q-B-0241: Aliases and stationery open by Finder flags
- Area: Opening
- Location: Workspace/WorkspaceOpening.m:245-247, Workspace/WorkspaceOpening.m:398-399, Workspace/WorkspaceOpening.m:581-589
- Behaviour: An alias opens its target only if its Finder information marks it as an alias, and text starting with a particular word stays a file. A stationery pad with a creator code opens as a new copy in its application. Legacy classic creator codes map to application names through a fixed table.
- Why: Finder-compatibility rules decide what a file is.
- Cause: finder-spec
- Test: missing

### Q-B-0242: Network path dispatch is shallow
- Area: Volumes
- Location: Workspace/WorkspaceOpening.m:274-288
- Behaviour: Only the network root and its direct children dispatch to network services; deeper paths fall through to normal file handling, for example a squashfs file on a mounted share.
- Why: Deeper paths belong to the mounted file system.
- Cause: ours
- Test: Tests/Network/t_NetworkMountOnMainThread.m

### Q-B-0243: Document packages nobody claims
- Area: Opening
- Location: Workspace/WorkspaceOpening.m:431-434, Workspace/WorkspaceOpening.m:472-473, Workspace/WorkspaceOpening.m:546-551
- Behaviour: A document package that no application claims would loop back to Workspace, so Open as Folder is offered instead. An unreadable location file is never handed to another application. Asking the user about a URL is a last resort, since other applications take URLs over distributed objects.
- Why: A loop or a dead handoff would leave the user with nothing.
- Cause: gnustep
- Test: missing

### Q-B-0244: Smart folders and open-with windows
- Area: Windows
- Location: Workspace/WorkspaceOpening.m:710-711
- Behaviour: A smart folder is brought to the front if open, else opened over the folder it searches.
- Why: Two windows for the same search would be confusing.
- Cause: ours
- Test: missing

### Q-B-0245: Option forms of Go shortcuts run directly
- Area: Menus
- Location: Workspace/Workspace.h:657-660
- Behaviour: The Option forms of the Go shortcuts run directly, since the GUI library matches modifiers exactly.
- Why: The library would not match the Option form itself.
- Cause: gnustep
- Test: Tests/Workspace/t_GWMenuCommands.m

### Q-B-0246: Cycle Windows reaches every window
- Area: Windows
- Location: Workspace/Workspace.m:4421-4437
- Behaviour: Cycle Windows lists windows front to back, excluding the desktop and panels, and raises the backmost window, so each window is reached in turn.
- Why: Raising the second window would only swap the first two.
- Cause: ours
- Test: missing

### Q-B-0247: Trash flight window overlay
- Area: Windows
- Location: Workspace/GWTrashFlight.m:258-267, Workspace/GWTrashFlight.m:286-288, Workspace/GWTrashFlight.m:305-307
- Behaviour: The overlay is reshaped every frame because icons shrink, and is limited to the current icon rectangles. Its shape restriction is applied before the first display and again on each change. It is borderless, above all windows, and never a click target.
- Why: An unshaped first display leaves pixels beneath, and a click target would block the desktop.
- Cause: x11
- Test: Tests/Workspace/t_GWTrashFlightWindow.m

### Q-B-0248: Trash flight timing and path
- Area: Performance
- Location: Workspace/GWTrashFlight.m:19-21, Workspace/GWTrashFlight.m:177-182, Workspace/GWTrashFlight.m:162-165, Workspace/GWTrashFlightPath.m:63-67, Workspace/GWTrashFlightPath.m:80-83
- Behaviour: The flight position comes from elapsed wall-clock time, never from a frame count, since timers are not exact. The flight keeps itself alive for its duration, and finishes before its timer is invalidated. Its path is a cubic bow with a perpendicular biased upward, with no zero-width arc, and it ends exactly on target.
- Why: Frame counts run slow on loaded systems, and a timer invalidated inside its own tick could free the flight early.
- Cause: ours
- Test: Tests/Workspace/t_GWTrashFlightPath.m

### Q-B-0249: Window geometry and cascade
- Area: Windows
- Location: Workspace/GWWindowAnimationGeometry.h:7-9, Workspace/GWWindowAnimationGeometry.h:16-20
- Behaviour: The rectangle a window manager animates a folder window from or into is in X root coordinates, converted from the workspace's screen rectangle and rounded to whole pixels.
- Why: The window manager works in root coordinates.
- Cause: x11
- Test: Tests/Workspace/t_GWWindowAnimationGeometry.m

### Q-B-0250: X11 window scans are cheap and bounded
- Area: Performance
- Location: Workspace/X11AppSupport.h:75-85, Workspace/X11AppSupport.m:34-47, Workspace/X11AppSupport.m:1233-1249, Workspace/X11AppSupport.m:1392-1411, Workspace/X11AppSupport.m:1416-1440
- Behaviour: One reading of the client list serves a burst of questions, on the asking thread's connection. The window scan backs off, doubling to a ten-second cap, and gives up after twenty attempts for an application that never shows a window. Registered applications are snapshotted on the main thread and scanned on a worker, and the liveness check runs each tick on the main thread; a worker starts only when a scan is due.
- Why: Client-list reads are round trips, and an app that never maps a window should not be scanned forever.
- Cause: ours
- Test: Tests/Workspace/t_GWX11ScanThread.m

### Q-B-0251: X11 threads close their connections
- Area: Platform/X11
- Location: Workspace/X11AppSupport.h:132-136, Workspace/X11AppSupport.m:304-305, Workspace/Desktop/Dock/DockIcon.m:885-946
- Behaviour: A thread that queries windows must close its X connection before it ends, or the server keeps a client per thread.
- Why: Threads come and go, and each leaked connection stays on the server.
- Cause: x11
- Test: Tests/Workspace/t_GWX11ScanThread.m

### Q-B-0252: X11 windows are found by their owner
- Area: Windows
- Location: Workspace/X11AppSupport.h:188-204, Workspace/X11AppSupport.h:274-287, Workspace/X11AppSupport.m:651-654, Workspace/X11AppSupport.m:1172-1177, Workspace/X11AppSupport.m:1834-1837
- Behaviour: An application with no windows is made frontmost by the activate-application message, and when a frontmost application exits the menu bar is handed to the calling application. Icon geometry is set for X11 windows, except those the window manager shows as live miniatures. A window's owner is checked by process owner, not by the display variable in the environment, since one browser overwrites its environment. A window of unknown owner is not called foreign.
- Why: The window manager and menu server need an active window; process owner is reliable where environment is not.
- Cause: wm
- Test: Tests/Workspace/t_GWX11AppSupport.m

### Q-B-0253: Frame extents and persisted geometry
- Area: Platform/X11
- Location: Workspace/X11AppSupport.h:322-344, Workspace/X11AppSupport.h:347-350, Workspace/X11AppSupport.h:354-357, Workspace/X11AppSupport.h:359-372, Workspace/X11AppSupport.m:800-849, Workspace/X11AppSupport.m:860-881, Workspace/X11AppSupport.m:893-963
- Behaviour: A close animation is requested from the window manager while the window is mapped, on a separate connection, and synced before unmapping; it is sent only if the window manager advertises animation support. The content rectangle comes from the real client geometry, since frame tracking can be a few pixels off. The work area comes from the published work-area property, or is absent when none is published. Frame extents are read with retries, and geometry is persisted only for windows mapped and framed by the window manager.
- Why: Ghost or mid-framing windows would poison stored folder geometry.
- Cause: x11
- Test: Tests/Workspace/t_GWX11StaleResults.m

### Q-B-0254: Pointer over another application's window
- Area: Platform/X11
- Location: Workspace/X11AppSupport.h:492-503, Workspace/X11AppSupport.m:1130-1133
- Behaviour: Whether the pointer is over another application's window cannot be told from the toolkit, since its window-at-point call returns zero on the back end, so the answer is no when unsure. Windows counted as on screen include utility windows while mapped, but activation counts only taskbar windows.
- Why: A wrong yes would block legitimate actions.
- Cause: gnustep
- Test: missing

### Q-B-0255: X error handler swallows vanished windows
- Area: Platform/X11
- Location: Workspace/X11AppSupport.m:77-83, Workspace/X11AppSupport.m:99-104, Workspace/X11AppSupport.m:122-123
- Behaviour: The X error handler logs and ignores bad-window and bad-match errors, since windows vanish between discovery and use. The I/O error handler logs which connection broke before exit. Linux X servers also listen on an abstract socket.
- Why: A vanished window is normal; a dead connection must be diagnosable.
- Cause: x11
- Test: missing

### Q-B-0256: X client messages follow the EWMH shape
- Area: Platform/X11
- Location: Workspace/X11AppSupport.m:411-413
- Behaviour: Client messages follow the EWMH layout: one window, up to five values, sent to the window or to the root with redirect masks.
- Why: The window manager reads messages in this form only.
- Cause: x11
- Test: missing

### Q-B-0257: Toolkit's private window property and class hint
- Area: Platform/X11
- Location: Workspace/X11AppSupport.m:563-564, Workspace/X11AppSupport.m:1055-1057, Workspace/X11AppSupport.m:1172-1177
- Behaviour: The GUI back end sets a private property on every window, and its class hint carries only the application name, so it cannot identify one window. Applications may not set the process property, so they are also told apart by class hint: a viewer on a volume named like an application is not that application.
- Why: Identifying windows needs more than the class hint.
- Cause: gnustep
- Test: Tests/Workspace/t_GWWindowOwnership.m

### Q-B-0258: Own launch notices are ignored by scans
- Area: Performance
- Location: Workspace/X11AppSupport.m:1575-1577, Workspace/X11AppSupport.m:1530-1533
- Behaviour: The workspace's own launch notices are ignored, since watching its own windows would keep scans alive for the whole session. A result still in flight from an earlier instance of the same application name is dropped, since results are keyed by name and process identifiers differ.
- Why: Self-watching would never let the scan go idle.
- Cause: ours
- Test: Tests/Workspace/t_GWX11StaleResults.m

### Q-B-0259: Windows build has no X queries
- Area: Other
- Location: Workspace/X11AppSupport.m:1845-1847
- Behaviour: The Windows build makes no window queries and no X operations; every answer is none.
- Why: There is no X server on Windows.
- Cause: os
- Test: missing

### Q-B-0260: Process liveness by signal zero
- Area: Performance
- Location: Workspace/X11AppSupport.m:1416-1440
- Behaviour: Liveness is checked every tick on the main thread by a zero signal, and a worker is started only when a window scan is due.
- Why: A zero signal is cheap; a thread per tick is not.
- Cause: ours
- Test: missing

### Q-B-0261: Pointer-transparent windows honoured by hand
- Area: Platform/X11
- Location: Workspace/X11AppSupport.m:1728-1773
- Behaviour: Pointer-transparent windows of the workspace's own are honoured by hand, since the back end ignores the ignores-mouse setting on X11. The topmost child from a pointer query is skipped, and children are walked bottom to top.
- Why: The back end does not implement the setting on X11.
- Cause: gnustep
- Test: missing

### Q-B-0262: Helper modes run before the single-instance check
- Area: AppShell
- Location: Workspace/main.m:53-61, Workspace/main.m:74-78, Workspace/main.m:94, Workspace/main.m:121-123
- Behaviour: Privileged helper modes run before the single-instance check and talk over standard input and output. A debug variable disables the single-instance replacement so a second instance can run under a debugger; replacement is limited to this X display. Only Workspace writes the thumbnail store. The setup pool is drained before the event loop, and the loop drains its own pool per event.
- Why: Helpers must run without the GUI, and debugging must be possible.
- Cause: ours
- Test: missing

## Summary

Total cards: 262

### By Area

| Area | Cards |
|---|---|
| AppShell | 12 |
| Desktop | 9 |
| Dock | 39 |
| Menus | 14 |
| Opening | 16 |
| Other | 22 |
| Performance | 26 |
| Platform/X11 | 27 |
| Services/DBus | 16 |
| Startup | 11 |
| Toolkit | 22 |
| Volumes | 30 |
| Windows | 18 |

### By Cause

| Cause | Cards |
|---|---|
| eau | 2 |
| finder-spec | 3 |
| gnustep | 47 |
| menu | 5 |
| os | 34 |
| ours | 132 |
| unknown | 0 |
| wm | 7 |
| x11 | 32 |

Cards with Test missing: 106
