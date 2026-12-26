# Upstream bug report drafts, from quirk cards A (FSNode, Operation, Inspector, DBKit, DSStore, context menus, Tools)

These drafts come from the triage of `quirks/A-fsnode-operation.md` (task T-004a). By decision 3 of the plan, nothing outside this repository is changed: each cause below stays an isolated, named workaround in the Platform layer (or one policy function) with its quirk ID in a comment, and this text is what to hand to the maintainer of the component. All reproductions are derived from what the quirk cards record about the old code; each one must be confirmed on a current build before it is sent. No bug here involves Menu, Eau or an OS defect: the OS differences on the cards (kernel copy calls, mount tables, ACLs, inotify details, label tools and so on) are specification, not defects, and are triaged as keep-spec.

Cards with the same cause are merged into one draft. Component totals: libs-base 7, libs-gui 11, libs-back 2, WindowManager 2, Menu 0, Eau 0, OS 0.

## libs-base

### B-1. File-handle notifications are posted from a background reader thread, which crashes observers
- Symptom: A helper process whose output is read through a notification-based file handle crashes the application when the observer is removed, because the notification arrives on the reader thread.
- Reproduce: Start a child process with an output pipe, ask the pipe's file handle to read in the background with notification, and remove the observer from the main thread while the child is still writing. The crash shows up intermittently, most often with long outputs.
- Suspected root cause: The read-in-background machinery posts its completion notification on the thread that did the read, and the notification center is not safe against an observer being removed on another thread at the same moment.
- Proposed fix: Post the completion notification on the thread that requested the read (or on the main run loop), as the reference documentation describes for background reads.
- Workaround: the helper-task runner in Services reads on its own thread and hands the bytes to the main thread with a direct call, and never uses the notification center for this. Cards: Q-A-0042.

### B-2. Releasing the last reference to a running task crashes on the child's exit
- Symptom: Dropping the last reference to a task object while its child is still running makes the application crash when the child exits.
- Reproduce: Start a task, release the only reference (for example by removing it from a table) while the child runs, then let the child exit. The termination notification is delivered to a freed object.
- Suspected root cause: The task does not keep itself alive until its termination notification has been delivered; the run-loop source for the child's exit holds an unretained pointer.
- Proposed fix: Retain the task for the duration of the child's life, until after the termination notification is posted.
- Workaround: the helper-task runner retains each task until it ends. Cards: Q-A-0043.

### B-3. Distributed-object proxies are thread-affine and re-enter under a lock
- Symptom: A synchronous call on a proxy of the file-watcher service, made while a lock was held, let a nested icon lifecycle run inside the call and deadlock.
- Reproduce: Call a distributed-object proxy from a worker thread, or from the main thread while holding a lock that the callbacks processed during the call also need. The call runs the run loop in a mode that dispatches other work, which re-enters the locked code.
- Suspected root cause: The distributed-object call waits by running the run loop, so unrelated callbacks run inside the call. Proxies are also bound to the thread that made the connection.
- Proposed fix: Document the thread affinity and the run-loop re-entrancy, and offer a wait mode that dispatches only the reply for the call.
- Workaround: all calls to the watcher happen on the main thread and a watch request is deferred to the next run-loop pass, in one connection class in Services. Cards: Q-A-0054.

### B-4. The last reference to a connection dropped on a polling thread crashes the run loop
- Symptom: A connection that is released on the thread that is polling its run loop crashes the process.
- Reproduce: Create a connection on the executor thread of a file operation, run that thread's run loop, and release the connection's last reference from within the run-loop thread while it polls.
- Suspected root cause: The connection removes its sources from the run loop it was added to during dealloc, which is not allowed while that run loop is running its poll.
- Proposed fix: Make dealloc of a connection safe from the run-loop thread, for example by deferring the removal to the next turn, or document the rule.
- Workaround: the executor never drops the last reference on its own thread; the owner thread releases it. Cards: Q-A-0061.

### B-5. libdispatch is not dependable on every supported system
- Symptom: Dispatch queues misbehave on some systems, and workers started through them raced the main thread during startup.
- Reproduce: Start the application with several background decoding tasks queued through libdispatch on a system where the library is the platform's own build; the failure is intermittent. (This needs a concrete failing platform from the maintainers, since the card does not name one.)
- Suspected root cause: Unknown; the card only records that it is unreliable.
- Proposed fix: Collect a reproducer per platform before filing. Until then the project rule stands: no new libdispatch use anywhere.
- Workaround: one thread helper in Platform replaces all background execution. Cards: Q-A-0060, Q-A-0297.

### B-6. attributesOfItemAtPath follows symbolic links
- Symptom: Asking for the attributes of a symbolic link answers for its target.
- Reproduce: Create a symbolic link to a file of another size and owner, then ask the file manager for the attributes of the link path. The size, owner and type are those of the target.
- Suspected root cause: The implementation uses stat in place of lstat for this call, which differs from the documented behaviour that the link itself is described.
- Proposed fix: Use lstat, and keep the target-following variant for the call that is documented to follow links.
- Workaround: the metadata layer reads link facts with lstat in one function. Cards: Q-A-0075.

### B-7. localizedStandardCompare loses case folding in its numeric search
- Symptom: Names that differ only in case, with digits inside, compare in the wrong order, so a sort by name is not what a user expects.
- Reproduce: Compare two names such as a mixed-case name with a number and a lower-case one with the same number, using the standard localized compare, and check whether they compare as equal ignoring case.
- Suspected root cause: The numeric option switches to a path that does not apply the case-insensitive option.
- Proposed fix: Apply case folding in the numeric branch of the compare.
- Workaround: one name comparison function is written out, with digit runs compared by value. Cards: Q-A-0269.

## libs-gui

### G-1. NSAlert has no accessory view, and a modal session started inside menu tracking hangs
- Symptom: A conflict question with five choices and an "Apply to All" check box cannot be built with the alert. A dialog started from inside a context menu's tracking loop can hang or crash.
- Reproduce: Build an alert and look for a way to add a view (none exists in this version). Separately, from a context menu action invoked while the menu is still tracking, run a modal alert; the nested modal session can deadlock.
- Suspected root cause: The alert class lacks the accessory view API of the reference, and nested modal sessions inside a menu's own event loop are not supported.
- Proposed fix: Add an accessory view and more than three buttons, and either support a nested modal run inside menu tracking or end tracking before an action runs.
- Workaround: one custom modal panel helper in Platform builds these dialogs, and a deferred-modal runner starts any dialog after the menu has finished tracking. Cards: Q-A-0004, Q-A-0040, Q-A-0062.
- Status: the accessory view, -layout, the suppression checkbox and more than three buttons are in Gershwin's libs-gui patch `alert-accessory-suppression` (gershwin-developer, Library/Patches/libs-gui); the conflict question (S-OPS-101), the data offer (S-OPS-408) and the disk choice of Write Image to Disk (S-ISO-101) are alerts with them.

### G-2. Rows changed while a panel is off screen are not drawn
- Symptom: A progress panel that was updated while hidden shows stale rows when it appears.
- Reproduce: Add and change rows in a panel that is not on screen, then order it front.
- Suspected root cause: Drawing is skipped while the window is off screen and no full redisplay is queued when it appears.
- Proposed fix: Mark the content dirty when a window is ordered in after changes made while hidden.
- Workaround: the panel redraws all rows explicitly when it is shown. Cards: Q-A-0123.

### G-3. The global modifier-flags query always returns zero
- Symptom: The class method that reports the currently held modifier keys returns no keys.
- Reproduce: Hold Option and call the query from a timer or a drag callback.
- Suspected root cause: The backend does not implement the query and the front end returns a default.
- Proposed fix: Implement it in the backend from the pointer state query, or document it as unavailable.
- Workaround: one function takes modifiers from the event that carries them, or from the previous state. Cards: Q-A-0143.

### G-4. The drag loop does not return to the run loop, so deferred redraws never happen
- Symptom: The moving picture of dragged icons does not repaint during a drag unless redrawn directly.
- Reproduce: Start a drag of icons that draws a moving picture and let the picture change while the drag loop is running.
- Suspected root cause: The loop that follows the pointer handles events without running the run loop's display pass.
- Proposed fix: Run the pending display pass inside the drag tracking loop.
- Workaround: one drag helper redraws the picture at once. Cards: Q-A-0157.

### G-5. Scroll view does not forward a resize to its document
- Symptom: An icon view does not re-tile when its enclosing scroll view is resized.
- Reproduce: Put a view that lays out by width in a scroll view and resize the window.
- Suspected root cause: The scroll view does not propagate the new content size to a document view that does not auto-size.
- Proposed fix: Post the frame change notification for the clip view and the document on resize.
- Workaround: observe the clip view's frame change notification in one layout helper. Cards: Q-A-0240.

### G-6. The backing-scale change notification is posted only for per-monitor windows
- Symptom: Views on other backends are never told that the scale changed.
- Reproduce: Change the scale on a backend that has a single scale, and watch for the notification by name.
- Suspected root cause: The notification is posted by the window code only when a window has its own scale.
- Proposed fix: Post it for every backend, including when the value is the same for all windows.
- Workaround: observe by name in the Platform layer and republish. Cards: Q-A-0241.

### G-7. NSTableView has no sort indicator image support
- Symptom: A sort-direction arrow cannot be shown in a column header.
- Reproduce: Set an indicator image on a column of a table view; nothing is drawn.
- Suspected root cause: The indicator image API of the reference is missing in this version.
- Proposed fix: Implement indicator images in the header cell.
- Workaround: ListLayout draws the arrow itself. Cards: Q-A-0242.

### G-8. NSTableView posts no notification for the frame change of its superview
- Symptom: A list cannot react to a resize of the enclosing clip view.
- Reproduce: Observe the table view for a superview frame change and resize the window; nothing arrives.
- Suspected root cause: The table does not post or forward it.
- Proposed fix: Post the clip view frame change for the table as the reference does.
- Workaround: a category on the table view reports the change in Platform. Cards: Q-A-0243.

### G-9. Drag updates repeat every 30 ms and then go silent when the pointer rests
- Symptom: A spring-loading rule built on drag updates sees an unbroken stream while moving and nothing when still, so the two cases look alike.
- Reproduce: Drag a file over a folder and hold still; watch how often the destination's update method is called.
- Suspected root cause: The drag loop repeats updates on a timer only while the pointer moves.
- Proposed fix: Document the cadence, or repeat updates regularly while the drag is over a destination.
- Workaround: the spring loader treats both a steady stream and silence as a rest. Cards: Q-A-0306.

### G-10. NSApplication implements dockTile, but the header does not declare it
- Symptom: A call to the dock tile accessor on the application object gives a warning under -Wall.
- Reproduce: Compile a call to dockTile on the application object with warnings on.
- Suspected root cause: The method exists in the implementation but is not in the public header.
- Proposed fix: Declare it in the header.
- Workaround: the test tool declares it itself; this is not a product workaround. Cards: Q-A-0328.

### G-11. A bitmap representation made from data is read-only
- Symptom: Writing into the pixels of a representation created from image data fails or changes the shared buffer.
- Reproduce: Create a bitmap representation from TIFF data and write into its bitmap data.
- Suspected root cause: The representation points into the data buffer instead of owning a copy.
- Proposed fix: Copy on write, or document that the data is read-only.
- Workaround: copy the pixels into an owned bitmap before compositing, in one helper. Cards: Q-A-0218.

## libs-back

### K-1. X11 windows have no background, no shape API and no compositor query
- Symptom: A newly shown window displays garbage until it is painted; a window that must be non-rectangular is shaped with a fixed alpha threshold (158 of 256) that the application has to match; a drag image shaped only after its first show keeps showing its rectangle; and there is no backend call to learn whether a compositing manager is running or what the window device is.
- Reproduce: Order in a window that draws late, over other windows, and compare what appears before the first paint. Show a borderless window with transparent areas, with and without a compositing manager, and compare its outline.
- Suspected root cause: The backend never sets a window background and applies its own alpha threshold when it builds the shape.
- Proposed fix: Give windows a clear or copied background until first paint, expose the threshold or a shape setter, and add a way to ask whether a compositor is active.
- Workaround: Platform/X11 fills a new window with a screen copy, shapes before the first show using the same threshold, and detects the compositor from the EWMH selection. Cards: Q-A-0148, Q-A-0149, Q-A-0150, Q-A-0152.

### K-2. The Windows backend cannot read the cursor back to compose drag cursors
- Symptom: Copy and link drag cursors cannot be composed from the user's own cursor on Windows.
- Reproduce: Try to read the current cursor image on the Windows backend and add a badge.
- Suspected root cause: The backend offers no way to get the pixels of the current cursor.
- Proposed fix: Provide the cursor image or built-in badge cursors.
- Workaround: the GNUstep drag cursors carry the badges on Windows. Cards: Q-A-0155.

## WindowManager

### W-1. A panel that is not yet shown is placed by the window manager on its own terms
- Symptom: A progress panel that is created lazily appears at a position the application does not control.
- Reproduce: Create a panel whose frame changes as rows come and go, and order it in after its first content is set, without a requested position.
- Suspected root cause: The window manager applies its own placement to windows without a position hint, which can differ each time.
- Proposed fix: Honour a position hint or the last requested frame for panels.
- Workaround: the panel is created at once and its frame is set explicitly before the first show. Cards: Q-A-0124.

### W-2. Drag image windows are managed or shaded like normal windows
- Symptom: A window manager manages and decorates the drag picture, and a compositing manager adds a box shadow around the whole square, even though the picture is shaped.
- Reproduce: Start a drag of icons and look at the drag window with the manager's shadows turned on.
- Suspected root cause: The drag window is a normal top-level window unless marked otherwise, and a compositor treats opaque edges as the shadow outline.
- Proposed fix: Support a window type hint for drag images that is never managed or shaded.
- Workaround: the drag window is override-redirect, kept clear until drawn, and its picture keeps a clear margin. Cards: Q-A-0151, Q-A-0161.
