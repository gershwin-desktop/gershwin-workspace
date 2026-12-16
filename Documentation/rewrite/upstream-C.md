# Bug report drafts for causes outside this repository (quirk area C)

Source: `Documentation/rewrite/quirks/triage-C.tsv`, cards with the decision
`isolate-external` (39 cards, 22 drafts: libs-gui 11, libs-back 3, WindowManager 4, libs-base 2, Menu 1, OS 1, Eau 0). By plan decision 3 nothing outside
this repository is changed. The rewrite keeps each cause as a named,
isolated workaround in the Platform layer or one policy function, with its
quirk ID in a comment and a test. These drafts are for whoever maintains
the component. No Eau card exists in area C.

Each draft gives the symptom, the reproduction in prose, the suspected root
cause, the proposed fix and the card IDs. Reproductions assume the Gershwin
stack on Xvfb with the Gershwin WindowManager running unless stated.

## libs-gui

### G1. Window sizes and frames are device pixels under a scale factor, other sizes are points

- Symptom: with a user-space scale factor other than 1.0, a window's frame is
  in device pixels, but the content size passed to window creation is
  multiplied by the factor again, the minimum size is in different units from
  the frame, and Finder-style stored rectangles (points) do not match. Windows
  come out too large, a minimum width is off by the factor, and cascading
  offsets look wrong.
- Reproduce: set the scale factor to 1.25 or 1.5, create a window with a given
  content size, then read back its frame and minimum size; compare the ratios
  with a factor of 1.0. Open a second folder window and note the cascade step
  is too small unless scaled by hand.
- Suspected root: unit handling is inconsistent between `NSWindow` content
  sizing, minimum size, and frame accessors; some paths scale, some do not.
- Proposed fix: define one unit (points) for every public window API and
  convert once at the backend boundary; document it.
- Cards: Q-C-0021, Q-C-0088, Q-C-0203, Q-C-0251.
- Workaround in the rewrite: a single `Platform` conversion function, tested
  at factors 1.0, 1.2 and 1.5.

### G2. NSToolbar and its controls (five separate defects)

- G2a, items with their own view are not validated. Symptom: segmented
  controls, buttons and menu buttons in the toolbar stay enabled or disabled
  wrongly. Reproduce: add an item with a custom view and change the state that
  should disable it; the item does not update. Root: the toolbar validates
  only items without a view. Fix: validate every item through the delegate or
  the responder chain. Card: Q-C-0122.
- G2b, attaching a toolbar raises the window's minimum size by the toolbar
  height after the minimum was set. Symptom: a stored window reopens larger
  than it was closed. Reproduce: set a content minimum, attach a toolbar, read
  the minimum again. Root: the toolbar adjusts the minimum on attach. Fix: make
  the minimum a content minimum that the toolbar does not change. Card:
  Q-C-0089.
- G2c, a segmented control does not redraw when one segment's enabled state
  changes. Reproduce: toggle a segment's enabled state with no other event;
  the old look stays until something else redraws it. Root: the setter does
  not mark the control as needing display. Fix: mark it. Card: Q-C-0127.
- G2d, a search field in a toolbar sends its action without a control and the
  cell's string lags the typed text during editing. Reproduce: type quickly in
  the field and read the value in the action. Root: the cell and the field
  editor are updated at different moments. Fix: update the cell value before
  sending the action. Card: Q-C-0125.
- G2e, the toolbar's item size rules (minimum width 60 points) are not
  exposed, so the application has to repeat them. Fix: expose the metrics or
  make custom view items size themselves. Card: Q-C-0121.

### G3. NSTableView refuses to start a drag from an unselected row, and a class override needs care at startup

- Symptom: in a list view a drag from a row that is not yet selected does
  nothing, and a drag has to start horizontally.
- Reproduce: in a table view with a drag source, press on an unselected row and
  move the pointer vertically; no drag starts. Select the row first and it
  works.
- Suspected root: drag start requires a selected row and a mostly horizontal
  first movement.
- Proposed fix: a press on an unselected row selects it and allows a drag in
  any direction, as the reference toolkit does.
- Startup note (Q-C-0168): the workaround replaces a method using only C
  runtime calls, because any Objective-C message sent before the process
  arguments are set up triggers a class initialisation that needs them; a fix
  in the toolkit would remove the need.
- Cards: Q-C-0167, Q-C-0168.

### G4. NSScrollView decides about scrollers over a clip frame that is not final

- Symptom: during a window resize the scrollers appear and vanish on each
  layout pass, and in one case resizing a spatial window crashed.
- Reproduce: place a document view in a scroll view with autohiding scrollers,
  then resize the window in steps; at fractional scale factors the visible
  width is a fraction of a unit and the scrollers blink.
- Suspected root: scroller need is computed against a clip view frame that is
  slightly different from the final one.
- Proposed fix: compute the decision from the final clip frame, or add a small
  tolerance at fractional scales.
- Card: Q-C-0112. Test already exists (scroller blink and re-tile tests).

### G5. NSTextView grows to its container and paints outside the clip view

- Symptom: a text preview at default settings is drawn outside the scroll
  view's clip area.
- Reproduce: put a text view with default resizing flags in a scroll view and
  load a short text; the view extends beyond the visible area.
- Suspected root: default sizing lets the text view follow its container
  instead of the clip view.
- Proposed fix: default minimum size equal to the content area.
- Card: Q-C-0212.

### G6. Missing capabilities: PDF in NSImage, and NSMovieView

- Symptom: `NSImage` cannot read PDF files, and the movie view is a stub, so
  previews need external tools (poppler for PDF, ffmpeg for a poster frame).
- Reproduce: create an image from a PDF file and check that it has no
  representation; instantiate a movie view and try to play a file.
- Proposed fix: a PDF image representation and a basic movie view, or a
  documented plug-in point.
- Cards: Q-C-0210, Q-C-0211. These are feature requests, not defects.

### G7. Window frame autosave loses the theme border on every reopen

- Symptom: a panel whose frame is autosaved shrinks or drifts a little each
  time it is reopened.
- Reproduce: give a panel a themed border, enable frame autosave, close and
  reopen it several times and compare the frame.
- Suspected root: the saved frame includes the border but is restored as a
  content frame.
- Proposed fix: save and restore in the same frame kind.
- Card: Q-C-0246. The rewrite stores the corner and width itself.

## libs-back

### B1. Decoration offsets are not known before the first window is framed, and the tracked frame can differ from the real X geometry

- Symptom: the first folder window of a session opens 22 pixels off, a saved
  size grows or the window drifts upward each open and close cycle, and a
  window caught mid-framing stores poisoned geometry.
- Reproduce: start the application and open a folder with a stored frame; compare
  the frame with the stored one. Then close and reopen the window repeatedly and
  read the saved size each time. Read the window's real geometry with an X tool
  and compare it with the toolkit's frame.
- Suspected root: the backend caches decoration offsets from the first framed
  window and tracks frames without re-reading the server.
- Proposed fix: read the frame extents property when the window is mapped and
  report frames derived from the real geometry; expose a "framed" state.
- Cards: Q-C-0071, Q-C-0100, Q-C-0101.
- Workaround in the rewrite: `Platform/X11` reads extents and geometry live.

### B2. Pointer window lookup is a stub

- Symptom: the application cannot tell whether a window of another
  application covers a viewer, so hover and drop logic treat covered areas as
  its own.
- Reproduce: cover part of a folder window with another application's window
  and ask the toolkit which window is under a point in the covered area.
- Suspected root: the backend's window-at-point lookup returns nothing useful.
- Proposed fix: implement it with the server's pointer query and stacking
  order.
- Card: Q-C-0106.

### B3. Ordering a window front does not raise it above another application's windows, and the map request can overtake a property write

- Symptom: asking to reveal a window of this application that is already on
  screen leaves it behind another application; separately, a property set just
  before mapping is sometimes read too late by the WindowManager.
- Reproduce: bring another application's window over a folder window, then
  order the folder window front programmatically; it stays behind. For the
  second case, write a property then map the window and check whether the
  WindowManager saw it.
- Suspected root: the backend asks for focus only on becoming key, and maps
  windows through another connection than the one an application uses.
- Proposed fix: send the EWMH activation request on order-front for visible
  windows, and flush the application's connection before mapping.
- Cards: Q-C-0139, Q-C-0150.

## WindowManager

### W1. Close animation drops when the client changes the window before ordering out

- Symptom: if the window changes size, for example when its toolbar is detached,
  before it is ordered out, no close animation is shown.
- Reproduce: close a folder window whose toolbar is removed first; compare with a
  window closed untouched.
- Suspected root: the animation scales the live drawable, so it depends on the
  window staying alive and unchanged.
- Proposed fix: take a snapshot of the window when the close is requested and
  animate the snapshot.
- Cards: Q-C-0038, Q-C-0039. The application holds closing windows until the
  animation is over.

### W2. Focus offers keep arriving for a closing window

- Symptom: while a window closes and another takes over the keyboard, the
  WindowManager offers focus to the closing window and again later, so a menu
  command can go to the wrong window.
- Reproduce: close the key folder window while a second one opens; log which
  window is key over the next second.
- Suspected root: focus is re-offered by stacking order without regard to a
  window that is being closed.
- Proposed fix: stop offering focus to a window that is being closed, or send
  one clear final transfer.
- Cards: Q-C-0051, Q-C-0052.

### W3. Frame extents arrive late and may first be all zero

- Symptom: right after mapping, the frame-extents property is missing or zero,
  so a client may store a frame without a title bar.
- Reproduce: map a window and read the property repeatedly over the first
  hundred milliseconds, also on a loaded machine.
- Suspected root: the property is set after decoration, asynchronously.
- Proposed fix: set it before the window is mapped, or send a property change
  when the final value is known.
- Cards: Q-C-0097, Q-C-0102.

### W4. Birth and close animation requests

- Symptom: animations are skipped or look empty in these cases: the property is
  written just before mapping on another connection; the window is drawn after
  the zoom started; the source rectangle is only a flat list row; the client
  window is a borderless panel; and a sheet that was just dismissed leaves a
  frozen picture for about half a second.
- Reproduce: open a folder from a list view row, from an icon, and from a
  dialog that was just dismissed, and open a borderless panel; watch each
  animation.
- Suspected root: the protocol is a window property read at map time, with a
  16 point source minimum and titled windows only, and the drawable is scaled
  live.
- Proposed fix: accept a property update until first paint, accept any source
  size by falling back to a fade, animate borderless windows, and snapshot the
  client at map.
- Cards: Q-C-0103, Q-C-0134, Q-C-0150, Q-C-0158, Q-C-0205.

## Menu

### M1. Using the menu deactivates the application and hides its panels

- Symptom: while a menu of the separate Menu process is used, the application
  is deactivated, panels that hide on deactivation vanish, and no window is key,
  so commands cannot find "the key window".
- Reproduce: open the view options panel, then open a menu bar menu; the panel
  loses key status and may hide.
- Suspected root: the menu bar belongs to another process, so the application
  sees a deactivation.
- Proposed fix: keep the application active while the menu is tracked, or send
  a clear "menu tracking" notification.
- Card: Q-C-0250. The application keeps the last main window as the target.

## libs-base

### L1. Network service browsing aborts or throws without its daemon

- Symptom: with the Avahi backend and no daemon running, starting a browser
  aborts the whole process or throws; there may be no browser class at all.
- Reproduce: stop the mDNS daemon, then create a service browser and search for
  a type.
- Suspected root: the backend treats a missing daemon as fatal.
- Proposed fix: report an error through the delegate and offer a way to ask
  whether a backend can run.
- Cards: Q-C-0116, Q-C-0218, Q-C-0219. The application probes the daemon socket
  first and guards the calls.

### L2. First distributed notification post from a worker leaves a lock behind

- Symptom: if a worker thread makes the first post and the process exits, the
  notification server's lock file stays and every later process of the user
  hangs on it.
- Reproduce: start a process that posts a distributed notification from a
  worker thread for the first time and exits at once; start another and watch
  it wait.
- Suspected root: connecting takes a file lock and may start the server, and
  exit does not release it.
- Proposed fix: release the lock on abnormal exit, or time out.
- Card: Q-C-0240. The application posts only from the main thread.

## Operating systems

### O1. FreeBSD and OpenBSD resolvers cannot resolve .local or NetBIOS names

- Symptom: sshfs and SMB mount tools fail for hosts named by .local or by
  NetBIOS name.
- Reproduce: on a BSD without an mDNS-aware resolver, connect to a .local
  host name.
- Suspected root: the system resolver has no mDNS or NetBIOS support in its
  default configuration.
- Proposed fix: document it, or enable mDNS in the resolver configuration.
- Cards: Q-C-0228, Q-C-0232. The application resolves the address itself and
  passes the IPv4 address to the tool, keeping the name for the host key check.
