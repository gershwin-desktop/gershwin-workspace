# Upstream bug report drafts, part B (Workspace app, Desktop, Dock)

Source: `quirks/triage-B.tsv`. Per plan decision 3 nothing outside this repository is changed. Each draft below is for whoever maintains the component. Until it is fixed, the rewrite keeps one named, isolated workaround (Platform layer or one policy function) that carries the card ID in a comment and has a test. Confidence "suspected" means the cause was inferred from Workspace code and needs confirmation in the component.

## libs-base

### U-B-08 SIGPIPE is reset to its default action by a library (suspected)
- Cards: Q-B-0113
- Symptom: Workspace dies silently mid-operation when a peer closes a socket, although SIGPIPE was ignored at start.
- Reproduce: Start the app, load all frameworks and bundles, run a long copy to a network share or send to a DBus peer, then kill the peer. Observe that the process receives SIGPIPE under load although the ignore was set in main.
- Suspected root cause: some library (libs-base I/O, libdbus or a bundle) installs the default SIGPIPE disposition after load.
- Proposed fix: libraries must not change process-wide signal dispositions; use MSG_NOSIGNAL or SO_NOSIGPIPE on their own sockets.

### U-B-09 NSBundle keeps every bundle it ever opened
- Cards: Q-B-0125
- Symptom: Scanning every installed application bundle pins all of them in memory for the life of the process.
- Reproduce: Open each application bundle in a loop with NSBundle bundleWithPath, drop all references, and watch memory; nothing is released.
- Suspected root cause: a global bundle table holds a strong reference per path.
- Proposed fix: hold bundles weakly, or offer an uncached read of Info.plist.

### U-B-23 Root proxy convenience call has no timeout
- Cards: Q-B-0233
- Symptom: The main thread blocks forever when an application's distributed-objects peer is dead; it also froze the UI test server.
- Reproduce: Register a named service, kill the process without unregistering, then call the one-shot root-proxy-for-registered-name method from the main thread.
- Suspected root cause: no request or reply timeout is set on the connection created by the convenience method.
- Proposed fix: apply a default timeout (or expose one parameter) on that convenience method.

## libs-gui

### U-B-01 NSAlert has no accessory view; the themed alert panel is only built on the modal run path
- Cards: Q-B-0006, Q-B-0007, Q-B-0122
- Symptom: A confirmation with per-item checkboxes needs a hand-built window, which then lacks the alert beep; the low-disk warning gets its icon only if the private setup method is called before modal run.
- Reproduce: Look for an accessory view on NSAlert (absent in the current headers); try to show a warning panel without running it modally.
- Suspected root cause: NSAlert lacks the 10.5 accessory view API and builds its panel lazily in runModal.
- Proposed fix: add accessoryView and layout for it; build the panel on first access to the window; beep from the common alert path.
- Status: the accessory view, -layout, the suppression checkbox and more than three buttons are in Gershwin's libs-gui patch `alert-accessory-suppression` (gershwin-developer, Library/Patches/libs-gui); the conflict question (S-OPS-101), the data offer (S-OPS-408) and the disk choice of Write Image to Disk (S-ISO-101) are alerts with them.

### U-B-04 Submenu title items are greyed out by auto-enabling
- Cards: Q-B-0088
- Symptom: A menu title without an action is disabled although the items inside are enabled.
- Reproduce: Build a menu with a submenu container item that has no action and enable auto-enabling; the title greys.
- Suspected root cause: validation resolves a nil target for an item with no action and disables it, although an item with a submenu is a container.
- Proposed fix: treat items with a submenu as enabled.

### U-B-05 Pop-up menus do not support alternate items
- Cards: Q-B-0090
- Symptom: An Option-alternate item cannot be shown in a context menu, so Workspace shows a neutral totals item.
- Reproduce: Add an alternate item to a menu and pop it up; hold the modifier; the alternate does not replace the item.
- Suspected root cause: alternates are handled only in the menu-bar tracking path.
- Proposed fix: implement alternate item swapping in pop-up tracking.

### U-B-07 About panel initialiser keeps an unretained localised dictionary
- Cards: Q-B-0112
- Symptom: Showing the standard information panel a second time crashes.
- Reproduce: Open the standard information panel twice in one process.
- Suspected root cause: a cached dictionary is stored without a retain.
- Proposed fix: retain the cache, or build the panel once inside the library.

### U-B-12 Pop-up menu at a screen edge selects an item on a short click
- Cards: Q-B-0142
- Symptom: A menu positioned under the pointer at an edge lets the release of the opening click pick an item.
- Reproduce: Right-click a Dock item at a screen edge, release quickly.
- Suspected root cause: the menu is placed so that the pointer lies over an item and mouse-up selects.
- Proposed fix: ignore a mouse-up within a short interval of the open, or shift the origin like other toolkits.

### U-B-13 Dock tile method missing from the public header
- Cards: Q-B-0153
- Symptom: Code calling the application's dock tile method needs a local declaration.
- Reproduce: Compile a call to it with only the public headers; the compiler warns.
- Suspected root cause: the declaration is absent.
- Proposed fix: declare it in the NSApplication or NSDockTile header, as in the 10.5 API.

### U-B-14 Locking focus on an image creates an off-screen window per image
- Cards: Q-B-0154
- Symptom: Drawing a reflection with lock-focus is too slow for per-frame use.
- Reproduce: Call lockFocus on many distinct images each frame and measure.
- Suspected root cause: each lockFocus allocates a backing window.
- Proposed fix: render into a bitmap context without a window.

### U-B-20 Auto-hiding scroller re-tiles in a loop at equal heights
- Cards: Q-B-0190
- Symptom: With the document exactly as tall as its view the scroller toggles and re-tiles forever.
- Reproduce: Put a document view with height equal to the clip view in a scroll view with auto-hiding scrollers.
- Suspected root cause: the visible decision is not stable at equality, causing a feedback loop (the "autohide slack" in the plan).
- Proposed fix: add hysteresis or compare with a tolerance.

## libs-back

### U-B-02 Alt+W is only reliable when grabbed on the app connection and per window (suspected)
- Cards: Q-B-0030
- Symptom: A key grab on another connection does not reach the menu key handling.
- Reproduce: Grab the key on a separate connection and press it with the menu in another process.
- Suspected root cause: the backend consumes events on its connection and ignores key events delivered by grabs from elsewhere.
- Proposed fix: document or offer a hook for global key grabs.

### U-B-03 SIGTERM handler calls terminate from the signal handler
- Cards: Q-B-0058
- Symptom: If the signal lands while the main thread is inside Xlib, the quit waits forever for the display lock; only kill -9 helps.
- Reproduce: Send SIGTERM repeatedly while the app is redrawing.
- Suspected root cause: the backend's handler sends terminate: directly.
- Proposed fix: write to a pipe in the handler and quit from the run loop.

### U-B-11 Fills with alpha on ARGB windows replace instead of blend (suspected)
- Cards: Q-B-0141
- Symptom: A translucent fill leaves a solid rectangle in the window under a compositor.
- Reproduce: Fill a rectangle with partial alpha in a window with an alpha visual.
- Suspected root cause: the compositing operator is a source copy.
- Proposed fix: use over compositing for fills.

### U-B-15 Non-premultiplied bitmaps are converted on every draw
- Cards: Q-B-0156, Q-B-0200
- Symptom: Stretching a bitmap or drawing a PNG that is flagged non-premultiplied costs a conversion per draw.
- Reproduce: Draw a large PNG repeatedly and profile.
- Suspected root cause: no converted copy is cached.
- Proposed fix: cache the converted surface; mark PNG without alpha as opaque.

### U-B-16 The drag loop does not flush drawing
- Cards: Q-B-0158
- Symptom: Pending drawing is not shown until the drag ends.
- Reproduce: Update a view during a drag session without an explicit flush.
- Suspected root cause: the loop does not return to the run loop, which flushes at pass end.
- Proposed fix: flush windows each drag iteration.

### U-B-21 Window level is reset after ordering front
- Cards: Q-B-0196
- Symptom: A dock window drops behind other windows after ordering front.
- Reproduce: Set a window level above normal and call orderFront repeatedly.
- Suspected root cause: orderFront re-applies the default EWMH state.
- Proposed fix: keep level state across ordering.

### U-B-22 Coordinates use the old screen height after a resolution change
- Cards: Q-B-0209
- Symptom: Windows are placed at the wrong position until the backend settles.
- Reproduce: Change resolution with xrandr and query frames immediately.
- Suspected root cause: cached screen height is refreshed late.
- Proposed fix: refresh on RandR notify before converting.

### U-B-24 Window-at-point returns zero
- Cards: Q-B-0254
- Symptom: Whether the pointer is over another application's window cannot be asked.
- Reproduce: Call the window-number-at-point method over a window.
- Suspected root cause: the methods are stubs (known candidate in plan section 5).
- Proposed fix: implement via XQueryPointer or the stacking list.

### U-B-25 Class hint holds only the application name and no process property
- Cards: Q-B-0257
- Symptom: A viewer window cannot be told from an application window of the same name.
- Reproduce: Open a folder named like an application and compare class hints.
- Suspected root cause: res_class equals the app name; _NET_WM_PID is not set for all windows.
- Proposed fix: set _NET_WM_PID and a per-window class.

### U-B-26 The ignores-mouse setting is not implemented on X11
- Cards: Q-B-0261
- Symptom: Windows meant to be click-through take clicks.
- Reproduce: Set ignoresMouseEvents on a window and click it.
- Suspected root cause: no input shape is applied.
- Proposed fix: set an empty input region.

## WindowManager

### U-B-10 Window moved after redraw when a Dock resizes
- Cards: Q-B-0135
- Symptom: Resizing the Dock window per pointer movement flickers.
- Reproduce: Resize an undecorated dock window every frame while another client draws.
- Suspected root cause: the manager repositions after the client has drawn.
- Proposed fix: apply configure requests before the next frame, or honour static gravity.

### U-B-17 Shadow is drawn around the whole rectangle of transparent windows
- Cards: Q-B-0172, Q-B-0247
- Symptom: Label and flight windows get a rectangular shadow.
- Reproduce: Show a window with transparent edges, such as a label.
- Suspected root cause: shadow is based on the frame, not the alpha.
- Proposed fix: skip the shadow for tooltip, dnd and notification window types or use alpha.

### U-B-18 Live miniature protocol depends on message order
- Cards: Q-B-0175
- Symptom: A window answered while holding the application icon's rectangle is painted wrongly.
- Reproduce: Answer the miniature request before writing the rectangle.
- Suspected root cause: the manager acts on the answer without a valid rectangle.
- Proposed fix: ignore an answer until a valid rectangle exists; document the protocol.

### U-B-19 Borderless stack window may not receive the keyboard
- Cards: Q-B-0186
- Symptom: Escape does not close a stack because the manager refuses focus.
- Reproduce: Show a borderless window from the Dock and press Escape.
- Suspected root cause: no focus for windows without decoration.
- Proposed fix: honour _NET_ACTIVE_WINDOW requests for them.

## Menu

### U-B-06 Detached menu bar gives the application no modifier state and no key window
- Cards: Q-B-0091, Q-B-0093, Q-B-0206, Q-B-0245
- Symptom: Option alternates of Go items do nothing, no window is key while items are validated, and the menu server shows no menu until the app sets an X11 active window.
- Reproduce: Choose Go while holding Option; log key window during validation.
- Suspected root cause: menu choices are sent over a channel without modifier flags and without activating the sender first.
- Proposed fix: send modifier flags and the target window with each item, and activate before validation.

## OS differences (platform limitations, not defects)

### U-B-OS Items with no upstream bug; documented as platform adapters
- Cards: Q-B-0036, Q-B-0045, Q-B-0049, Q-B-0050, Q-B-0053, Q-B-0081, Q-B-0139, Q-B-0181, Q-B-0215, Q-B-0259
- Linux: pidfd and procfs for exit and mount events; glibc retains freed pages, so an idle trim is needed; X11 gives no pointer events outside a window.
- FreeBSD and OpenBSD: no parent filter in the process query, differing name fields, no executable path on OpenBSD, kqueue filesystem events, message ports instead of sockets.
- Windows: no X11, no key grabs, handle polling for exit.
- Action: no report to send; each stays in the Platform layer with its card ID and a Windows, FreeBSD and OpenBSD CI check.
