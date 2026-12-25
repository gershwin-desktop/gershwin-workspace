# Quirk cards: Viewers, panels and their Finder-compatible storage (C)

Area covered: the product code under `Workspace/` except `Workspace/Desktop/`, that is the `FileViewer` (browsing and spatial viewers, sidebar, toolbar, status bar, view options, DS_Store view state, window birth and close animations, X11 spatial path, Rewind), `Dialogs`, `Finder` (search, smart folders, search modules), `Network`, `Preferences`, `LookInside`, `ISOWrite`, `Thumbnailer`, `ViewOptions` and `History`. Source comments were extracted by script and read; each card keeps one rule, merging rules that several comments state. Cards are prose by clean-room rule: they paraphrase the observable behaviour and the reason, and copy no code, identifiers-as-implementation or comment text. File and line locations are for spec writers only.

Field conventions: `Test` names the first test file under `Tests/` or `Tools/uitest/` that names the class of the cited code. This is a name-level match. It does not show that the rule's assertion exists, so read the file before relying on it. `missing` means no such file names the class. The `Other` area holds the .DS_Store and volume-cache format rules, because the area list has no metadata slot. Cause `ours` also covers the rules where the reason is our own design.


### Q-C-0001: Updating the grey completion text must not re-enter the text-change handler
- Area: Dialogs
- Location: Workspace/Dialogs/CompletionField.h:48, Workspace/Dialogs/CompletionField.m:317
- Behaviour: Updating the grey completion text must not re-enter the text-change handler; the re-entrancy is blocked by a flag while the completion suffix is being rewritten.
- Why: Setting the string fires the change notification synchronously, which would recurse into the typeahead update.
- Cause: ours
- Test: Tests/completion.uitest

### Q-C-0002: Directory listings used for completion are cached per directory for a short
- Area: Dialogs
- Location: Workspace/Dialogs/CompletionField.m:36
- Behaviour: Directory listings used for completion are cached per directory for a short time (about 10 seconds) so typing does not rescan the application and PATH directories on each keystroke.
- Why: Scanning on every keystroke made command completion slow.
- Cause: ours
- Test: Tests/completion.uitest

### Q-C-0003: Application-name completion searches the standard application directories
- Area: Dialogs
- Location: Workspace/Dialogs/CompletionField.m:248, Workspace/Dialogs/CompletionField.m:36
- Behaviour: Application-name completion searches the standard application directories first and the PATH executables second, using the same cached listings, so it never walks the file system per keystroke.
- Why: The earlier implementation walked the file system on each keystroke and froze the field.
- Cause: ours
- Test: Tests/completion.uitest

### Q-C-0004: When several entries match
- Area: Dialogs
- Location: Workspace/Dialogs/CompletionField.m:140
- Behaviour: When several entries match, the first match by name is chosen after sorting by name, not in directory-listing order.
- Why: Directory order differs between file systems, so the same text would complete differently in different folders.
- Cause: os
- Test: Tests/completion.uitest

### Q-C-0005: PATH executables are considered only by an explicit Tab completion
- Area: Dialogs
- Location: Workspace/Dialogs/CompletionField.m:294
- Behaviour: PATH executables are considered only by an explicit Tab completion, never while the user is typing.
- Why: Keeps typing fast and the suggestion predictable.
- Cause: ours
- Test: Tests/completion.uitest

### Q-C-0006: The text storage holds the typed text followed by the grey suffix
- Area: Dialogs
- Location: Workspace/Dialogs/CompletionField.m:317, Workspace/Dialogs/CompletionField.m:331
- Behaviour: The text storage holds the typed text followed by the grey suffix; before recomputing, the old suffix is removed from the end of the string, and only then is the new one appended.
- Why: The user's new keystrokes go before the suffix, so the typed text must be recovered from the end.
- Cause: ours
- Test: Tests/completion.uitest

### Q-C-0007: No completion suggestion is shown while the caret is in the middle of the text
- Area: Dialogs
- Location: Workspace/Dialogs/CompletionField.m:343
- Behaviour: No completion suggestion is shown while the caret is in the middle of the text.
- Why: A suggestion appended at the end would be confusing and would garble the text being edited.
- Cause: ours
- Test: Tests/completion.uitest

### Q-C-0008: The typeahead update is deferred by about 50 ms of silence
- Area: Dialogs
- Location: Workspace/Dialogs/CompletionField.m:478
- Behaviour: The typeahead update is deferred by about 50 ms of silence; each keystroke cancels and reschedules it.
- Why: Recomputing mid-typing replaces the string under the caret and garbles the remaining keystrokes.
- Cause: ours
- Test: Tests/completion.uitest

### Q-C-0009: Right Arrow at the end of the typed text accepts the grey suffix
- Area: Dialogs
- Location: Workspace/Dialogs/CompletionField.m:514
- Behaviour: Right Arrow at the end of the typed text accepts the grey suffix (making it normal text) and puts the caret at the end; arrow keys are recognised by their function-key character.
- Why: Without this the arrow would step into the suggestion, which the update logic would then strip instead of accepting.
- Cause: unknown
- Test: Tests/completion.uitest

### Q-C-0010: Input refused by a dialog shakes the window instead of opening another alert
- Area: Dialogs
- Location: Workspace/Dialogs/Dialogs.h:67
- Behaviour: Input refused by a dialog shakes the window instead of opening another alert on top of the dialog.
- Why: Stacking an alert on the dialog is noisy; the shake gives the same feedback without a second window.
- Cause: ours
- Test: Tests/Workspace/t_ExecuteControllerCommand.m

### Q-C-0011: A URL is accepted
- Area: Dialogs
- Location: Workspace/Dialogs/OpenWithController.m:94
- Behaviour: A URL is accepted as a target without the file-type check that applies to file paths.
- Why: A URL has no file to check.
- Cause: ours
- Test: missing

### Q-C-0012: When the first word of the typed command does not resolve
- Area: Dialogs
- Location: Workspace/Dialogs/RunExternalController.m:218
- Behaviour: When the first word of the typed command does not resolve, longer space-joined prefixes are tried, and the longest one that resolves to an app or executable is taken, the rest being arguments.
- Why: Users type unquoted paths containing spaces such as an app bundle name.
- Cause: ours
- Test: missing

### Q-C-0013: When a Finder window frame is written
- Area: Other
- Location: Workspace/FileViewer/DSStoreInfo.h:223
- Behaviour: When a Finder window frame is written, the title-bar height is added to the stored bounds, and read back with it removed.
- Why: Finder stores window bounds including its title bar.
- Cause: finder-spec
- Test: Tests/FileViewer/t_DSStoreInfo.m

### Q-C-0014: Workspace writes an icon or list view record only when the options were
- Area: Other
- Location: Workspace/FileViewer/DSStoreInfo.m:1449, Workspace/FileViewer/DSStoreInfo.h:213, Workspace/FileViewer/DSStoreInfo.m:1456
- Behaviour: Workspace writes an icon or list view record only when the options were changed in Workspace; untouched options are not written, so a folder does not change in another Finder unless the user changed it. A window record is written only when a window frame is known.
- Why: Writing defaults would turn values that Finder ignores into ones it honours, silently changing folders.
- Cause: finder-spec
- Test: Tests/FileViewer/t_DSStoreInfo.m

### Q-C-0015: When migrating or partially saving
- Area: Other
- Location: Workspace/FileViewer/DSStoreInfo.h:272, Workspace/FileViewer/DSStoreInfo.h:286
- Behaviour: When migrating or partially saving, only fields not already set are filled from the source; a stale source never overwrites values already in the store.
- Why: Migration from old formats and partial saves must not clobber newer data.
- Cause: ours
- Test: Tests/FileViewer/t_DSStoreInfo.m

### Q-C-0016: On window close the icon positions are persisted from the live layout
- Area: Other
- Location: Workspace/FileViewer/DSStoreInfo.h:308, Workspace/FileViewer/DSStoreInfo.m:1027
- Behaviour: On window close the icon positions are persisted from the live layout, replacing all stored per-file positions with the ones actually shown.
- Why: Re-writing whatever a stale store contained put icons where they were not.
- Cause: ours
- Test: Tests/FileViewer/t_DSStoreInfo.m

### Q-C-0017: Per-file entries whose name is not an on-disk child of the folder are ignored
- Area: Other
- Location: Workspace/FileViewer/DSStoreInfo.h:327, Workspace/FileViewer/DSStoreInfo.m:941, Workspace/FileViewer/DSStoreInfo.m:997, Workspace/FileViewer/DSStoreInfo.m:1641
- Behaviour: Per-file entries (icon position, comments, labels) whose name is not an on-disk child of the folder are ignored on load and removed on write.
- Why: A foreign Finder or a renamed file can leave ghost entries that would place a nonexistent icon or collide with a live file of the same position.
- Cause: finder-spec
- Test: Tests/FileViewer/t_DSStoreInfo.m

### Q-C-0018: Finder 10.6 keeps a folder's view
- Area: Other
- Location: Workspace/FileViewer/DSStoreInfo.h:345, Workspace/FileViewer/DSStoreInfo.m:362
- Behaviour: Finder 10.6 keeps a folder's view and window records in the parent folder's store under the folder's own name. On read these win over records under the "." key.
- Why: This is the record Finder 10.6 honours; the "." records are what newer Finders and older Workspace wrote.
- Cause: finder-spec
- Test: Tests/FileViewer/t_DSStoreInfo.m

### Q-C-0019: Writing view state for a folder puts the window
- Area: Other
- Location: Workspace/FileViewer/DSStoreInfo.h:349
- Behaviour: Writing view state for a folder puts the window, view and icon records into the parent's store under the folder's name; nothing is written when there is no parent or nothing to write.
- Why: Finder 10.6 reads them there.
- Cause: finder-spec
- Test: Tests/FileViewer/t_DSStoreInfo.m

### Q-C-0020: A cooperative save replaces only the record codes Workspace owns under a key
- Area: Other
- Location: Workspace/FileViewer/DSStoreInfo.h:375, Workspace/FileViewer/DSStoreInfo.m:1155
- Behaviour: A cooperative save replaces only the record codes Workspace owns under a key; record codes it does not know survive. For a volume cache write the picture and view records are replaced, while the icon, window and list records are merged in place.
- Why: Finder codes that Workspace does not understand must not be lost.
- Cause: finder-spec
- Test: Tests/FileViewer/t_DSStoreInfo.m

### Q-C-0021: Stored window rectangles are in points
- Area: Other
- Location: Workspace/FileViewer/DSStoreInfo.h:388
- Behaviour: Stored window rectangles are in points as Finder means them, while frames in the app are screen pixels; the GNUstep scale factor converts between them.
- Why: The rectangles must round-trip correctly at fractional scale factors.
- Cause: gnustep
- Test: Tests/FileViewer/t_DSStoreInfo.m

### Q-C-0022: When no window server is available
- Area: Other
- Location: Workspace/FileViewer/DSStoreInfo.h:400
- Behaviour: When no window server is available (headless test runs), the main screen lookup returns nil and geometry falls back to a zero-height screen, which still round-trips because read and write share it.
- Why: Tests run without a display.
- Cause: gnustep
- Test: Tests/FileViewer/t_DSStoreInfo.m

### Q-C-0023: The DS_Store view style maps to a view name
- Area: Other
- Location: Workspace/FileViewer/DSStoreInfo.h:406
- Behaviour: The DS_Store view style maps to a view name: icon, list, or browser (the column view); unknown styles default to icon.
- Why: One shared mapping keeps the browser and spatial viewers in agreement.
- Cause: finder-spec
- Test: Tests/FileViewer/t_DSStoreInfo.m

### Q-C-0024: Finder label colours are mapped from labels with approximate RGB values
- Area: Other
- Location: Workspace/FileViewer/DSStoreInfo.m:64
- Behaviour: Finder label colours are mapped from labels with approximate RGB values.
- Why: Finder does not publish exact label colours.
- Cause: finder-spec
- Test: Tests/FileViewer/t_DSStoreInfo.m

### Q-C-0025: When two list columns share a sort index in Finder data
- Area: Other
- Location: Workspace/FileViewer/DSStoreInfo.m:233
- Behaviour: When two list columns share a sort index in Finder data, the order of Finder's own column list decides which shows first.
- Why: Which of the two Finder shows first is not documented; this gives a stable result.
- Cause: finder-spec
- Test: Tests/FileViewer/t_DSStoreInfo.m

### Q-C-0026: Records are read from the "." key
- Area: Other
- Location: Workspace/FileViewer/DSStoreInfo.m:356, Workspace/FileViewer/DSStoreInfo.m:362, Workspace/FileViewer/DSStoreInfo.m:367
- Behaviour: Records are read from the "." key, the parent store and finally the FinderInfo extended attribute of the folder; a folder with state only in FinderInfo is still loaded, with its window bounds taken from there when no store provides them.
- Why: Classic and spatial Finder keep per-folder state in FinderInfo with no .DS_Store.
- Cause: finder-spec
- Test: Tests/FileViewer/t_DSStoreInfo.m

### Q-C-0027: Legacy records are read only for fields the modern records left open
- Area: Other
- Location: Workspace/FileViewer/DSStoreInfo.m:456, Workspace/FileViewer/DSStoreInfo.m:470, Workspace/FileViewer/DSStoreInfo.m:926, Workspace/FileViewer/DSStoreInfo.m:610, Workspace/FileViewer/DSStoreInfo.m:903
- Behaviour: Legacy records (fwi0, fwsw, icvo, the legacy column array) are read only for fields the modern records left open; the modern bwsp and icvp records win.
- Why: Old Workspace and pre-10.6 Finder data must not override current data.
- Cause: finder-spec
- Test: Tests/FileViewer/t_DSStoreInfo.m

### Q-C-0028: A FinderInfo view value of 0 means icon view for every folder
- Area: Other
- Location: Workspace/FileViewer/DSStoreInfo.m:527
- Behaviour: A FinderInfo view value of 0 means icon view for every folder, including folders whose view was never chosen, so no view style is read from it.
- Why: Otherwise folders with no chosen view would get one and a view record on the next save.
- Cause: finder-spec
- Test: Tests/FileViewer/t_DSStoreInfo.m

### Q-C-0029: Icon view sizes
- Area: Other
- Location: Workspace/FileViewer/DSStoreInfo.m:681
- Behaviour: Icon view sizes and spacing are written as reals; integers are accepted on read.
- Why: Finder writes reals and reads both forms.
- Cause: finder-spec
- Test: Tests/FileViewer/t_DSStoreInfo.m

### Q-C-0030: Some newer Finder records store origins top-left with y going down
- Area: Other
- Location: Workspace/FileViewer/DSStoreInfo.m:715, Workspace/FileViewer/DSStoreInfo.h:380
- Behaviour: Some newer Finder records store origins top-left with y going down; these are converted to and from the app's bottom-left coordinates.
- Why: Coordinate systems differ between Finder generations and the app.
- Cause: finder-spec
- Test: Tests/FileViewer/t_DSStoreInfo.m

### Q-C-0031: The legacy list-view column record is decoded with its column codes in the
- Area: Other
- Location: Workspace/FileViewer/DSStoreInfo.m:794, Workspace/FileViewer/DSStoreInfo.m:808
- Behaviour: The legacy list-view column record (lsvo) is decoded with its column codes in the order of the lsvp column ids, field meanings derived from the lsvp that Finder writes for the same settings.
- Why: The meaning was not documented; it was reverse-engineered.
- Cause: finder-spec
- Test: Tests/FileViewer/t_DSStoreInfo.m

### Q-C-0032: An existing per-file position record is patched in place
- Area: Other
- Location: Workspace/FileViewer/DSStoreInfo.m:1092
- Behaviour: An existing per-file position record is patched in place, keeping the trailing bytes Finder wrote.
- Why: Finder may write data the app does not understand and must not lose it.
- Cause: ours
- Test: Tests/FileViewer/t_DSStoreInfo.m

### Q-C-0033: Records are composed in layers
- Area: Other
- Location: Workspace/FileViewer/DSStoreInfo.m:1179, Workspace/FileViewer/DSStoreInfo.m:1181, Workspace/FileViewer/DSStoreInfo.m:1388
- Behaviour: Records are composed in layers: Finder defaults, then the stored values, then Workspace's own. A stored value equal to the new one keeps its stored type, so an integer Finder wrote stays an integer.
- Why: Keys that only Finder knows survive, and no spurious changes are written.
- Cause: finder-spec
- Test: Tests/FileViewer/t_DSStoreInfo.m

### Q-C-0034: Every icon
- Area: Other
- Location: Workspace/FileViewer/DSStoreInfo.m:1211, Workspace/FileViewer/DSStoreInfo.m:1238, Workspace/FileViewer/DSStoreInfo.m:1282, Workspace/FileViewer/DSStoreInfo.m:1349
- Behaviour: Every icon, list and window record written starts from the complete default set Finder writes for a fresh folder. Finder drops an icon record missing any of its required keys, and ignores one with a non-zero view options version, so the version is taken from defaults only.
- Why: Finder silently ignores incomplete or differently versioned records.
- Cause: finder-spec
- Test: Tests/FileViewer/t_DSStoreInfo.m

### Q-C-0035: A picture background is written
- Area: Other
- Location: Workspace/FileViewer/DSStoreInfo.m:1336, Workspace/FileViewer/DSStoreInfo.m:1478
- Behaviour: A picture background is written as an alias record that Finder resolves by path; the older path records are still written as well because older Workspace versions read them back.
- Why: Finder ignores the older form, but older Workspace reads it.
- Cause: finder-spec
- Test: Tests/FileViewer/t_DSStoreInfo.m

### Q-C-0036: The view style is written only when the user chose one for this folder
- Area: Other
- Location: Workspace/FileViewer/DSStoreInfo.m:1442
- Behaviour: The view style is written only when the user chose one for this folder; otherwise Finder uses its global last-used view.
- Why: Writing a default would override the global view.
- Cause: finder-spec
- Test: Tests/FileViewer/t_DSStoreInfo.m

### Q-C-0037: Pre-10.6 records are no longer written
- Area: Other
- Location: Workspace/FileViewer/DSStoreInfo.m:1478
- Behaviour: Pre-10.6 records (icvo, fwi0, fwsw, the background colour, and older list records) are no longer written, because Finder 10.6 reads other records and writing them only makes cooperative saves differ.
- Why: Keeping them only changed bytes that nothing reads.
- Cause: finder-spec
- Test: Tests/FileViewer/t_DSStoreInfo.m

### Q-C-0038: A closing window is kept alive until the window manager's close animation has
- Area: Spatial
- Location: Workspace/FileViewer/GWCloseAnimationHold.h:11, Workspace/FileViewer/GWCloseAnimationHold.h:14, Workspace/FileViewer/GWCloseAnimationHold.m:18
- Behaviour: A closing window (and its toolbar and toolbar delegate) is kept alive until the window manager's close animation has finished; then the toolbar is detached and the window released.
- Why: The window manager animates the window's picture only while it is alive, and a window changing size before it is ordered out drops its animation.
- Cause: ours
- Test: Tests/FileViewer/t_GWCloseAnimationHold.m

### Q-C-0039: The window must not change size before it is ordered out
- Area: Spatial
- Location: Workspace/FileViewer/GWCloseAnimationHold.h:14
- Behaviour: The window must not change size before it is ordered out, because doing so (as detaching the toolbar does) drops the window manager's close animation.
- Why: Observed window-manager behaviour.
- Cause: wm
- Test: Tests/FileViewer/t_GWCloseAnimationHold.m

### Q-C-0040: A window showing the Trash is titled Trash
- Area: ViewerWindow
- Location: Workspace/FileViewer/GWFolderTitle.h:14
- Behaviour: A window showing the Trash is titled Trash, never by the hidden folder that holds it; a disk is titled by its own name.
- Why: The hidden folder name would otherwise show.
- Cause: ours
- Test: Tests/FileViewer/t_GWFolderTitle.m

### Q-C-0041: Browsing
- Area: Other
- Location: Workspace/FileViewer/GWFolderViewOptions.h:7, Workspace/FileViewer/GWFolderViewOptions.h:35, Workspace/FileViewer/GWFolderViewOptions.h:63
- Behaviour: Browsing and spatial windows share one conversion between folder view options and the icon/list views, so a folder looks the same in either. The scroll position is applied only when asked, because re-applying it whenever a window is brought forward would undo the user's scrolling.
- Why: Two viewers must agree on the same folder; re-applying scroll undoes user scrolling.
- Cause: finder-spec
- Test: Tests/FileViewer/t_DSStoreInfo.m

### Q-C-0042: An arrangement wins over snap-to-grid
- Area: Other
- Location: Workspace/FileViewer/GWFolderViewOptions.h:30, Workspace/FileViewer/GWFolderViewOptions.m:13
- Behaviour: An arrangement wins over snap-to-grid, as in Finder's single arrange-by key; the arrange-by values "none" and "grid" are what Finder 10.6 writes, others are Finder's arrange-by choices.
- Why: Finder stores arrangement as one key.
- Cause: finder-spec
- Test: Tests/FileViewer/t_DSStoreInfo.m

### Q-C-0043: The list view options are applied in a fixed order
- Area: Other
- Location: Workspace/FileViewer/GWFolderViewOptions.h:47
- Behaviour: The list view options are applied in a fixed order (visibility, order, sort, widths, text size, icon size, relative dates, calculate sizes) so the sort column is one of the visible columns.
- Why: Columns applied out of order would show a sort column that is hidden.
- Cause: finder-spec
- Test: Tests/FileViewer/t_DSStoreInfo.m

### Q-C-0044: Only the window part of a viewer's preferences goes into the folder's stored
- Area: Other
- Location: Workspace/FileViewer/GWFolderViewOptions.h:69
- Behaviour: Only the window part of a viewer's preferences (geometry, view type, sidebar width) goes into the folder's stored settings; the icon size, label position and arrangement come from the view and are written only when the user changed them.
- Why: Those are the folder's icon view options and must not be written from defaults.
- Cause: finder-spec
- Test: Tests/FileViewer/t_DSStoreInfo.m

### Q-C-0045: A folder opens
- Area: Other
- Location: Workspace/FileViewer/GWFolderViewOptions.h:76
- Behaviour: A folder opens as a spatial window when its stored ShowToolbar flag is 0; a folder with no stored flag uses the default for the viewer kind.
- Why: Finder's toolbar-less windows are its spatial windows.
- Cause: finder-spec
- Test: Tests/FileViewer/t_DSStoreInfo.m

### Q-C-0046: A background picture is stored
- Area: Other
- Location: Workspace/FileViewer/GWFolderViewOptions.h:84
- Behaviour: A background picture is stored as an alias record whose volume name is the mount point name, the default name Finder gives the root volume.
- Why: This is the form Finder 10.6 resolves; the name used on the reading machine is unknown.
- Cause: finder-spec
- Test: Tests/FileViewer/t_DSStoreInfo.m

### Q-C-0047: A grid spacing of 0 means the view's own spacing
- Area: Other
- Location: Workspace/FileViewer/GWFolderViewOptions.m:119
- Behaviour: A grid spacing of 0 means the view's own spacing, which Finder has no value for; the stored spacing is kept in that case.
- Why: Writing 0 would lose the stored value.
- Cause: finder-spec
- Test: Tests/FileViewer/t_DSStoreInfo.m

### Q-C-0048: An arrangement the view cannot show is kept
- Area: Other
- Location: Workspace/FileViewer/GWFolderViewOptions.m:127
- Behaviour: An arrangement the view cannot show (for example a newer Finder's date-added key) is kept as stored and not replaced by "none" unless the user changes the arrangement.
- Why: Writing "none" back would destroy a value the user never touched.
- Cause: finder-spec
- Test: Tests/FileViewer/t_DSStoreInfo.m

### Q-C-0049: A hidden list column keeps its place in the column order
- Area: Other
- Location: Workspace/FileViewer/GWFolderViewOptions.m:202
- Behaviour: A hidden list column keeps its place in the column order, as Finder does.
- Why: Finder keeps position for hidden columns.
- Cause: finder-spec
- Test: Tests/FileViewer/t_DSStoreInfo.m

### Q-C-0050: The ShowToolbar flag is always written
- Area: Other
- Location: Workspace/FileViewer/GWFolderViewOptions.m:291
- Behaviour: The ShowToolbar flag is always written, because a record without it gets Finder's default (show) on the next write, which would reopen a spatial window as a browsing one.
- Why: Finder's default for a missing flag differs from what the app wants.
- Cause: finder-spec
- Test: Tests/FileViewer/t_DSStoreInfo.m

### Q-C-0051: When a window takes over the keyboard focus from the key window
- Area: ViewerWindow
- Location: Workspace/FileViewer/GWKeyHandover.h:9, Workspace/FileViewer/GWKeyHandover.h:13, Workspace/FileViewer/GWKeyHandover.m:76
- Behaviour: When a window takes over the keyboard focus from the key window, the handover stays in force for a while, since the window manager keeps passing focus around as the old window closes. The handover ends only when the window manager has left the focus alone for a while, counted from its last offer.
- Why: The window manager may offer focus to the closing window, and a late offer can arrive after the replacement has its own focus.
- Cause: ours
- Test: Tests/FileViewer/t_GWKeyHandover.m

### Q-C-0052: While a handover is in progress
- Area: ViewerWindow
- Location: Workspace/FileViewer/GWKeyHandover.h:25, Workspace/FileViewer/GWKeyHandover.m:137
- Behaviour: While a handover is in progress, a window refuses the window manager's focus offer for each event it receives, so it never becomes key even briefly; the focus goes back to the taking window. A window that does not refuse the offer becomes key.
- Why: A menu command could otherwise be sent to the wrong window during the transition.
- Cause: wm
- Test: Tests/FileViewer/t_GWKeyHandover.m

### Q-C-0053: Debugging the focus handover is done by starting the app with a GNUstep focus
- Area: ViewerWindow
- Location: Workspace/FileViewer/GWKeyHandover.h:13
- Behaviour: Debugging the focus handover is done by starting the app with a GNUstep focus debug flag.
- Why: Debug aid for focus issues.
- Cause: wm
- Test: Tests/FileViewer/t_GWKeyHandover.m

### Q-C-0054: The back
- Area: History
- Location: Workspace/FileViewer/GWNavigationHistory.h:7, Workspace/FileViewer/GWNavigationHistory.h:28, Workspace/FileViewer/GWNavigationHistory.h:35
- Behaviour: The back and forward history is kept free of AppKit and FSNode so it can be tested headless; items are compared by equality and an item that is no longer valid (deleted folder) is dropped before any step. The history is capped at a maximum number of items before the current one.
- Why: The history must not grow without bound and must not step into folders that vanished.
- Cause: ours
- Test: Tests/FileViewer/t_GWNavigationHistory.m

### Q-C-0055: A stored history limit below the minimum is treated
- Area: History
- Location: Workspace/FileViewer/GWNavigationHistory.h:53
- Behaviour: A stored history limit below the minimum is treated as not chosen, because it would leave back and forward with nothing to step to.
- Why: Preference values come from user defaults and may be bad.
- Cause: ours
- Test: Tests/FileViewer/t_GWNavigationHistory.m

### Q-C-0056: When the current folder has vanished from the history
- Area: History
- Location: Workspace/FileViewer/GWNavigationHistory.m:148
- Behaviour: When the current folder has vanished from the history, the item after it becomes current, and the position is clamped into range.
- Why: Keeps the position valid after pruning.
- Cause: ours
- Test: Tests/FileViewer/t_GWNavigationHistory.m

### Q-C-0057: Going back
- Area: History
- Location: Workspace/FileViewer/GWNavigationHistory.m:167
- Behaviour: Going back and forth between two folders collapses the repeated pair so Back does not walk through the same pair again and again.
- Why: Usability of Back.
- Cause: ours
- Test: Tests/FileViewer/t_GWNavigationHistory.m

### Q-C-0058: Rewind schedule settings are written atomically
- Area: Other
- Location: Workspace/FileViewer/GWRewind.h:14, Workspace/FileViewer/GWRewind.h:112, Workspace/FileViewer/GWRewind.m:581
- Behaviour: Rewind schedule settings are written atomically, keeping lines for unknown keys and refusing disallowed values; the external snapshot job reads the file every minute and must never see a half-written file.
- Why: A background job reads the file at any moment.
- Cause: finder-spec
- Test: Tests/FileViewer/t_GWRewind.m

### Q-C-0059: A restored item never replaces an existing one
- Area: Other
- Location: Workspace/FileViewer/GWRewind.h:56
- Behaviour: A restored item never replaces an existing one: it takes its own name if free, otherwise a numbered name before the extension.
- Why: Nothing in the folder may be overwritten by a restore.
- Cause: ours
- Test: Tests/FileViewer/t_GWRewind.m

### Q-C-0060: A folder created after a snapshot is not part of that snapshot
- Area: Other
- Location: Workspace/FileViewer/GWRewind.m:245
- Behaviour: A folder created after a snapshot is not part of that snapshot.
- Why: Restoring must not invent content.
- Cause: ours
- Test: Tests/FileViewer/t_GWRewind.m

### Q-C-0061: When the stored schedule value is not one the job allows
- Area: Other
- Location: Workspace/FileViewer/GWRewind.m:427
- Behaviour: When the stored schedule value is not one the job allows, the job's own default is used.
- Why: Bad stored values must not break the schedule.
- Cause: ours
- Test: Tests/FileViewer/t_GWRewind.m

### Q-C-0062: Folder listings loaded asynchronously carry a generation number
- Area: Other
- Location: Workspace/FileViewer/GWRewindPanel.h:34
- Behaviour: Folder listings loaded asynchronously carry a generation number, and a listing that completes after the window moved to another folder is dropped.
- Why: Otherwise a slow listing would overwrite the folder currently shown.
- Cause: ours
- Test: missing

### Q-C-0063: Whether Rewind is available for a folder is a cheap check
- Area: Other
- Location: Workspace/FileViewer/GWRewindPanel.h:43
- Behaviour: Whether Rewind is available for a folder is a cheap check, since it runs on every menu validation.
- Why: Menu validation runs often.
- Cause: ours
- Test: missing

### Q-C-0064: Search result entries may have been moved or deleted
- Area: Search
- Location: Workspace/FileViewer/GWSearchResultsView.h:15, Workspace/FileViewer/GWSearchResultsView.m:99
- Behaviour: Search result entries may have been moved or deleted since the search ran; they leave the list on reload and nothing else changes it.
- Why: Results are a snapshot.
- Cause: ours
- Test: missing

### Q-C-0065: A copied sidebar cell owns its own reference to the text colour
- Area: Sidebar
- Location: Workspace/FileViewer/GWSidebarCell.m:37
- Behaviour: A copied sidebar cell owns its own reference to the text colour.
- Why: Ownership rule to avoid over-release of a shared colour.
- Cause: ours
- Test: Tests/FileViewer/t_GWSidebarCell.m

### Q-C-0066: A file operation changes the sidebar only when it mounts or unmounts a disk
- Area: Sidebar
- Location: Workspace/FileViewer/GWSidebarChanges.h:14
- Behaviour: A file operation changes the sidebar only when it mounts or unmounts a disk, moves or removes a listed folder or an ancestor of one, or adds or removes items in a folder holding a listed path or in a mount root.
- Why: Avoids refreshing the sidebar on every file operation.
- Cause: ours
- Test: Tests/FileViewer/t_GWSidebarChanges.m

### Q-C-0067: The places listed under the user's header are the Desktop
- Area: Sidebar
- Location: Workspace/FileViewer/GWSidebarPlaces.h:14
- Behaviour: The places listed under the user's header are the Desktop, the home folder, and the standard user folders; missing folders are left out, and the home folder is always listed.
- Why: Stated order and rule.
- Cause: ours
- Test: Tests/FileViewer/t_GWSidebarPlaces.m

### Q-C-0068: A mount point on the same device
- Area: Sidebar
- Location: Workspace/FileViewer/GWSidebarVolumes.m:48
- Behaviour: A mount point on the same device as its root is not a mounted disk; it is an empty stub folder left by a disk that went away and is not listed.
- Why: The stale folder would otherwise show as a disk.
- Cause: os
- Test: Tests/FileViewer/t_GWSidebarVolumes.m

### Q-C-0069: The view settings load from the folder's own .DS_Store first
- Area: Spatial
- Location: Workspace/FileViewer/GWSpatialViewer.m:163, Workspace/FileViewer/GWSpatialViewer.m:336, Workspace/FileViewer/GWSpatialViewer.m:1086
- Behaviour: The view settings load from the folder's own .DS_Store first, then the per-volume cache, then defaults; the DS_Store settings are applied after the preferences are loaded so they win; they are re-read before reuse of a window and before a view type change.
- Why: A window reused from an earlier session would otherwise show stale labels, icon sizes and positions.
- Cause: finder-spec
- Test: Tests/FileViewer/t_GWSpatialScrollResize.m

### Q-C-0070: A legacy per-folder settings file is migrated once into .DS_Store
- Area: Spatial
- Location: Workspace/FileViewer/GWSpatialViewer.m:183, Workspace/FileViewer/GWSpatialViewer.m:192
- Behaviour: A legacy per-folder settings file is migrated once into .DS_Store, filling only fields the store lacks, and then deleted so it is never read or written again.
- Why: Merging must not overwrite newer .DS_Store values; the migration runs once.
- Cause: ours
- Test: Tests/FileViewer/t_GWSpatialScrollResize.m

### Q-C-0071: The window frame for a restored window is computed from the window manager's
- Area: Spatial
- Location: Workspace/FileViewer/GWSpatialViewer.m:283
- Behaviour: The window frame for a restored window is computed from the window manager's live frame extents rather than from cached decoration offsets, which are not known before the first window of a session is framed; the cached route gave a 22 pixel error on the first open only.
- Why: The first and later openings of a window must have the same frame.
- Cause: gnustep
- Test: Tests/FileViewer/t_GWSpatialScrollResize.m

### Q-C-0072: The window manager reports the title-bar size through the _NET_FRAME_EXTENTS
- Area: Spatial
- Location: Workspace/FileViewer/GWSpatialViewer.m:283
- Behaviour: The window manager reports the title-bar size through the _NET_FRAME_EXTENTS property, which the app reads at activation.
- Why: Title-bar height is not known until a window is framed.
- Cause: wm
- Test: Tests/FileViewer/t_GWSpatialScrollResize.m

### Q-C-0073: A window with no stored geometry is first opened
- Area: Spatial
- Location: Workspace/FileViewer/GWSpatialViewer.m:293
- Behaviour: A window with no stored geometry is first opened and arranged logically before it appears.
- Why: Otherwise it would show at a default place and move.
- Cause: finder-spec
- Test: Tests/FileViewer/t_GWSpatialScrollResize.m

### Q-C-0074: The show-preview setting is remembered separately per view type
- Area: Spatial
- Location: Workspace/FileViewer/GWSpatialViewer.m:226
- Behaviour: The show-preview setting is remembered separately per view type (icon, list, columns).
- Why: Each view type can show the preview independently.
- Cause: ours
- Test: Tests/FileViewer/t_GWSpatialScrollResize.m

### Q-C-0075: The window's folder path is published
- Area: Spatial
- Location: Workspace/FileViewer/GWSpatialViewer.m:364, Workspace/FileViewer/GWSpatialViewer.m:390
- Behaviour: The window's folder path is published as an X11 property so the window manager can show a path popup when the title bar is modifier-clicked; the path popup itself lives in the window title bar.
- Why: The window manager draws the popup, not the app.
- Cause: ours
- Test: Tests/FileViewer/t_GWSpatialScrollResize.m

### Q-C-0076: The path popup relies on the window manager reading a Gershwin-specific X11
- Area: Spatial
- Location: Workspace/FileViewer/GWSpatialViewer.m:364, Workspace/FileViewer/GWSpatialViewer.m:390
- Behaviour: The path popup relies on the window manager reading a Gershwin-specific X11 property; the app only sets it.
- Why: Window-manager feature, outside this repository.
- Cause: wm
- Test: Tests/FileViewer/t_GWSpatialScrollResize.m

### Q-C-0077: The preview pane is reserved at a fixed width on the right in every view type
- Area: Spatial
- Location: Workspace/FileViewer/GWSpatialViewer.m:429
- Behaviour: The preview pane is reserved at a fixed width on the right in every view type when shown; the scroll view stays width-sizable so the browser re-tiles on resize, and the layout is recomputed at setup and at each change of toggle or view type.
- Why: Keeps all view types consistent.
- Cause: ours
- Test: Tests/FileViewer/t_GWSpatialScrollResize.m

### Q-C-0078: A spatial window shows an item count
- Area: Spatial
- Location: Workspace/FileViewer/GWSpatialViewer.m:490
- Behaviour: A spatial window shows an item count and free space line and has no toolbar, path bar or sidebar; those keys in the stored record are left as they are.
- Why: Finder's spatial window has no chrome.
- Cause: finder-spec
- Test: Tests/FileViewer/t_GWSpatialScrollResize.m

### Q-C-0079: The viewer must answer the default-key query used when a viewer closes
- Area: Spatial
- Location: Workspace/FileViewer/GWSpatialViewer.m:514
- Behaviour: The viewer must answer the default-key query used when a viewer closes; the spatial viewer once lacked it, causing an unrecognised selector on that path.
- Why: Crash on close of spatial viewer.
- Cause: ours
- Test: Tests/FileViewer/t_GWSpatialScrollResize.m

### Q-C-0080: The window's delegate is set again when the window is reused
- Area: Spatial
- Location: Workspace/FileViewer/GWSpatialViewer.m:573
- Behaviour: The window's delegate is set again when the window is reused, since closing clears it and the key-window handling would not fire.
- Why: Reused windows would not become key handled.
- Cause: ours
- Test: Tests/FileViewer/t_GWSpatialScrollResize.m

### Q-C-0081: Showing the selected file in the preview pane is guarded
- Area: Spatial
- Location: Workspace/FileViewer/GWSpatialViewer.m:610
- Behaviour: Showing the selected file in the preview pane is guarded so the preview can never break selection or opening.
- Why: Preview is optional.
- Cause: ours
- Test: Tests/FileViewer/t_GWSpatialScrollResize.m

### Q-C-0082: The viewer watches its folder's .DS_Store file
- Area: Spatial
- Location: Workspace/FileViewer/GWSpatialViewer.m:693, Workspace/FileViewer/GWSpatialViewer.m:817, Workspace/FileViewer/GWSpatialViewer.m:821
- Behaviour: The viewer watches its folder's .DS_Store file so changes made by another program (or by a foreign Finder) are reloaded.
- Why: Interoperability.
- Cause: ours
- Test: Tests/FileViewer/t_GWSpatialScrollResize.m

### Q-C-0083: Saving view settings tries the folder's .DS_Store first
- Area: Spatial
- Location: Workspace/FileViewer/GWSpatialViewer.m:769, Workspace/FileViewer/GWSpatialViewer.m:779
- Behaviour: Saving view settings tries the folder's .DS_Store first (if writable and not blocked by policy), falls back to the per-volume cache, and cleans the cache on success. The non-DS_Store remainder (last selection) goes to user defaults, without the window geometry.
- Why: Storage tiers.
- Cause: ours
- Test: Tests/FileViewer/t_GWSpatialScrollResize.m

### Q-C-0084: The status line under the contents shows the room left on the disk when the
- Area: StatusBar
- Location: Workspace/FileViewer/GWStatusBarText.h:5, Workspace/FileViewer/GWStatusBarText.h:10
- Behaviour: The status line under the contents shows the room left on the disk when the disk reports it, and leaves that out when it does not.
- Why: Some disks do not report free space.
- Cause: ours
- Test: Tests/FileViewer/t_GWStatusBarText.m

### Q-C-0085: When the parent folder cannot be written
- Area: Other
- Location: Workspace/FileViewer/GWViewSettingsManager.m:110
- Behaviour: When the parent folder cannot be written, Finder persists nothing for the folder, so the per-volume cache keeps its view settings. A volume root or the home folder has no parent record, so its own "." record is all there is.
- Why: Otherwise view settings of such folders would be lost.
- Cause: finder-spec
- Test: Tests/FinderViewOptions/t_FinderRecords.m

### Q-C-0086: A viewer's window
- Area: ViewerWindow
- Location: Workspace/FileViewer/GWViewer.m:112, Workspace/FileViewer/GWViewer.m:116, Workspace/FileViewer/GWViewerBrowser.h:41, Workspace/FileViewer/GWViewerIconsView.h:39, Workspace/FileViewer/GWViewerListView.h:55, Workspace/FileViewer/GWViewerSidebar.h:40, Workspace/FileViewer/GWViewerToolbar.h:24, Workspace/FileViewer/GWViewerItemFlow.m:221
- Behaviour: A viewer's window, sidebar, toolbar and node view can outlive the viewer. When a viewer is deallocated it must tell each of them, and they must stop messaging it, including notifications that arrive later from background threads.
- Why: Notifications from network services come on a background thread and can arrive after the window is freed.
- Cause: ours
- Test: Tests/FileViewer/t_GWViewerIconsViewResize.m

### Q-C-0087: A key string taken for a viewer is not retained at that point
- Area: ViewerWindow
- Location: Workspace/FileViewer/GWViewer.m:187
- Behaviour: A key string taken for a viewer is not retained at that point because the single retain happens below; retaining it there would leak.
- Why: Ownership rule to avoid a leak in the defaults key.
- Cause: ours
- Test: Tests/FileViewer/t_GWViewerIconsViewResize.m

### Q-C-0088: A further browsing window onto a folder whose stored place is taken steps down
- Area: ViewerWindow
- Location: Workspace/FileViewer/GWViewer.m:293
- Behaviour: A further browsing window onto a folder whose stored place is taken steps down and to the right by a cascade step, scaled by the window's user-space scale factor, so it does not hide the window already open there.
- Why: Otherwise the new window would be hidden exactly behind the open one.
- Cause: ours
- Test: Tests/FileViewer/t_GWViewerIconsViewResize.m

### Q-C-0089: The minimum window size is set only after the toolbar is added
- Area: ViewerWindow
- Location: Workspace/FileViewer/GWViewer.m:375
- Behaviour: The minimum window size is set only after the toolbar is added, because adding the toolbar raises the minimum size by its height; a stored window was otherwise reopened larger than it was closed.
- Why: The minimum is meant for the whole window including toolbar, and the early value distorted restored sizes.
- Cause: gnustep
- Test: Tests/FileViewer/t_GWViewerIconsViewResize.m

### Q-C-0090: While the inspector is shown
- Area: ViewerWindow
- Location: Workspace/FileViewer/GWViewer.m:523
- Behaviour: While the inspector is shown, the node view is not width-sizable; the window's resize handler lays it out explicitly beside the pane and re-tiles the browser columns.
- Why: GNUstep autoresizing would let the node view absorb the whole width change and grow over the pane.
- Cause: gnustep
- Test: Tests/FileViewer/t_GWViewerIconsViewResize.m

### Q-C-0091: A new browsing window gives the keyboard to its items
- Area: ViewerWindow
- Location: Workspace/FileViewer/GWViewer.m:664, Workspace/FileViewer/GWViewer.m:1211
- Behaviour: A new browsing window gives the keyboard to its items, not to the sidebar or toolbar.
- Why: Those would otherwise be the initial responder.
- Cause: ours
- Test: Tests/FileViewer/t_GWViewerIconsViewResize.m

### Q-C-0092: Toolbar items are revalidated after a change that arrives without an event in
- Area: ViewerWindow
- Location: Workspace/FileViewer/GWViewer.m:982
- Behaviour: Toolbar items are revalidated after a change that arrives without an event in the window, such as a menu item or a history step.
- Why: Otherwise the toolbar would show the old state until the next event.
- Cause: gnustep
- Test: Tests/FileViewer/t_GWViewerIconsViewResize.m

### Q-C-0093: Items that appear or vanish without a selection change also update the item
- Area: ViewerWindow
- Location: Workspace/FileViewer/GWViewer.m:1158
- Behaviour: Items that appear or vanish without a selection change (for example an archive written by another program) also update the item count.
- Why: The count must track the folder, not only the selection.
- Cause: ours
- Test: Tests/FileViewer/t_GWViewerIconsViewResize.m

### Q-C-0094: The stored scroll position of a folder is pending until the scroll to the top
- Area: ViewerWindow
- Location: Workspace/FileViewer/GWViewerBase.h:86
- Behaviour: The stored scroll position of a folder is pending until the scroll to the top that opening and navigating end with has happened; otherwise that scroll would drop it.
- Why: Ordering of scroll events on open.
- Cause: ours
- Test: missing

### Q-C-0095: Bar visibility is written to a folder's record
- Area: ViewerWindow
- Location: Workspace/FileViewer/GWViewerBase.h:112
- Behaviour: Bar visibility (toolbar, path bar, status bar) is written to a folder's record as a snapshot but never applied on read, because Finder 10.6 ignores it on read.
- Why: Finder keeps only a copy of its global settings there.
- Cause: finder-spec
- Test: missing

### Q-C-0096: The X window identifier of a viewer is zero before the window exists
- Area: ViewerWindow
- Location: Workspace/FileViewer/GWViewerBase.h:122
- Behaviour: The X window identifier of a viewer is zero before the window exists and on Windows, where there is no X window.
- Why: Window-id code must handle the absence.
- Cause: os
- Test: missing

### Q-C-0097: The window decoration extents of the last framed window are reused when the
- Area: ViewerWindow
- Location: Workspace/FileViewer/GWViewerBase.m:42
- Behaviour: The window decoration extents of the last framed window are reused when the window manager is slow, since they only change with the theme.
- Why: The window manager sometimes answers late.
- Cause: wm
- Test: missing

### Q-C-0098: A folder's settings are read before they are written
- Area: ViewerWindow
- Location: Workspace/FileViewer/GWViewerBase.m:276, Workspace/FileViewer/GWViewerBase.m:294
- Behaviour: A folder's settings are read before they are written, so icon positions stored since the window opened survive. Only options the user changed are written; untouched options stay as stored, because writing all of them would create records for every folder opened and turn values Finder ignores into ones it reads.
- Why: Opening a folder must not change it on disk.
- Cause: ours
- Test: missing

### Q-C-0099: On close the window asks the window manager to shrink it into the folder's
- Area: ViewerWindow
- Location: Workspace/FileViewer/GWViewerBase.m:799
- Behaviour: On close the window asks the window manager to shrink it into the folder's icon in the place, or fade it when the folder is no longer visible; a window whose folder went away closes the same way without an icon to shrink to.
- Why: Window-manager close animation.
- Cause: wm
- Test: missing

### Q-C-0100: Viewers persist the content rectangle rather than the full frame
- Area: ViewerWindow
- Location: Workspace/FileViewer/GWViewerBase.m:859, Workspace/FileViewer/GWViewerBase.m:887
- Behaviour: Viewers persist the content rectangle (without title bar and border) rather than the full frame; the content rectangle is measured from the real X geometry of the client window, not from the toolkit's tracked frame, which can be a few pixels off, so that the saved size would otherwise grow on every open and close.
- Why: Restoring a full frame adds the title height again each cycle, so the window drifts upward and grows.
- Cause: x11
- Test: missing

### Q-C-0101: Geometry is saved only for a mapped
- Area: ViewerWindow
- Location: Workspace/FileViewer/GWViewerBase.m:899
- Behaviour: Geometry is saved only for a mapped, framed client window; a ghost window that was never mapped or is caught mid-framing must not be saved, since it would poison the store for later opens.
- Why: Otherwise every later open of the folder would be wrong.
- Cause: x11
- Test: missing

### Q-C-0102: The window manager sets its frame extents asynchronously
- Area: ViewerWindow
- Location: Workspace/FileViewer/GWViewerBase.m:927
- Behaviour: The window manager sets its frame extents asynchronously and may first report all zeros; zero top extents mean not framed yet, so the code keeps polling (up to a limit of attempts) instead of accepting a frame without a title bar.
- Why: A frame without the title bar would be stored or restored wrong.
- Cause: wm
- Test: missing

### Q-C-0103: A newly restored window is drawn synchronously once it is mapped
- Area: ViewerWindow
- Location: Workspace/FileViewer/GWViewerBase.m:979
- Behaviour: A newly restored window is drawn synchronously once it is mapped, because the window manager starts the birth zoom at once and scales the live drawable; a draw before mapping is useless since reading pixels from an unmapped window fails.
- Why: Otherwise the birth animation would show an empty window.
- Cause: wm
- Test: missing

### Q-C-0104: A stored window rectangle is moved in from the screen edges it hangs off
- Area: ViewerWindow
- Location: Workspace/FileViewer/GWViewerGeometry.h:77
- Behaviour: A stored window rectangle is moved in from the screen edges it hangs off and shrunk only when it is bigger than the screen area, including its title bar; a window stored on a larger screen is therefore fitted to the current one, rather than fought by the window manager's own shrink rule.
- Why: Window sizes come from a folder's record, which may have been written on another screen.
- Cause: ours
- Test: Tests/FileViewer/t_GWItemFlowSlider.m

### Q-C-0105: The path bar lays its components out at their natural width with a small gap
- Area: PathBar
- Location: Workspace/FileViewer/GWViewerIconsPath.m:361
- Behaviour: The path bar lays its components out at their natural width (icon plus label) with a small gap between them, not in equal cells.
- Why: A design rule of the path bar.
- Cause: ours
- Test: Tests/FileViewer/t_GWViewerPathBarSelection.m

### Q-C-0106: A window of another application can cover a viewer
- Area: Browsing
- Location: Workspace/FileViewer/GWViewerIconsView.m:60
- Behaviour: A window of another application can cover a viewer; the application's own view system does not see it, so the window server must be asked which window is under the pointer.
- Why: Otherwise hover and drop logic would wrongly treat covered areas as ours.
- Cause: x11
- Test: Tests/ViewOptions/t_ViewOptionsModel.m

### Q-C-0107: A right click on empty space uses the empty-space menu even when it lands
- Area: Browsing
- Location: Workspace/FileViewer/GWViewerIconsView.m:117
- Behaviour: A right click on empty space uses the empty-space menu even when it lands first on a background that a left click would clear.
- Why: Otherwise the menu would belong to icons the user has just clicked away from.
- Cause: ours
- Test: Tests/ViewOptions/t_ViewOptionsModel.m

### Q-C-0108: In the carousel view
- Area: Browsing
- Location: Workspace/FileViewer/GWViewerItemFlow.m:57
- Behaviour: In the carousel view, keyboard input goes to the list under it, and the carousel follows the selection; a click turns it, a double click opens the front item.
- Why: Consistent keyboard model across views.
- Cause: ours
- Test: Tests/Contract/Viewers/t_ItemFlow.m, Tests/Contract/Viewers/t_Keyboard.m

### Q-C-0109: A right click on an unselected row makes that row the selection before the
- Area: Browsing
- Location: Workspace/FileViewer/GWViewerListView.m:146
- Behaviour: A right click on an unselected row makes that row the selection before the menu is built, so the menu is about that row alone.
- Why: Menus must apply to what is visibly targeted.
- Cause: ours
- Test: Tests/FileViewer/t_GWViewerListViewViewer.m

### Q-C-0110: The viewer settings key encodes the kind of viewer
- Area: ViewerWindow
- Location: Workspace/FileViewer/GWViewerPrefs.h:20, Workspace/FileViewer/GWViewerPrefs.h:32
- Behaviour: The viewer settings key encodes the kind of viewer (browser or spatial), the path, and a uniquing number for extra root viewers. A legacy key shared by both kinds is only read as a fallback, so existing users keep their settings on the first run after the split and nothing writes to it.
- Why: Spatial and browsing viewers were split; old data must still be found.
- Cause: ours
- Test: Tests/FileViewer/t_GWViewerPrefsKeys.m

### Q-C-0111: The one-pixel top separator is shown only in spatial mode
- Area: Browsing
- Location: Workspace/FileViewer/GWViewerScrollView.m:78, Workspace/FileViewer/GWViewerScrollView.m:254
- Behaviour: The one-pixel top separator is shown only in spatial mode and is added as the top subview, because the clip view covers the whole bounds and would hide a line drawn in drawRect; it does not catch clicks.
- Why: Visual design and hit testing.
- Cause: ours
- Test: Tests/FileViewer/t_GWSpatialScrollResize.m

### Q-C-0112: The separator is pinned to the top edge on each resize
- Area: Browsing
- Location: Workspace/FileViewer/GWViewerScrollView.m:97, Workspace/FileViewer/GWViewerScrollView.m:119, Workspace/FileViewer/GWViewerScrollView.m:161, Workspace/FileViewer/GWViewerScrollView.m:175
- Behaviour: The separator is pinned to the top edge on each resize. The scrollbar decision waits for the clip view's real frame, because NSScrollView decides whether scrollers are needed over a slightly different clip; deciding earlier made the scrollers toggle on each pass, and resizing a spatial window crashed the app.
- Why: A crash found in the field.
- Cause: gnustep
- Test: Tests/FileViewer/t_GWSpatialScrollResize.m

### Q-C-0113: The mounted state of a network row is cached per row model
- Area: Sidebar
- Location: Workspace/FileViewer/GWViewerSidebar.m:680, Workspace/FileViewer/GWViewerSidebar.m:795
- Behaviour: The mounted state of a network row is cached per row model; the cache is dropped whenever the model is rebuilt, so it needs no separate invalidation. Without the cache each row draw did a full mount-table lookup.
- Why: Sidebar draws run on every redraw.
- Cause: gnustep
- Test: missing

### Q-C-0114: A network mount made outside the app is recognised by matching the host name
- Area: Sidebar
- Location: Workspace/FileViewer/GWViewerSidebar.m:811
- Behaviour: A network mount made outside the app is recognised by matching the host name against the mount table, which the platform layer reads (mntent on Linux, getmntinfo on the BSDs).
- Why: Mounts may come from command line tools.
- Cause: os
- Test: missing

### Q-C-0115: The sidebar listens for file-change broadcasts instead of registering its own
- Area: Sidebar
- Location: Workspace/FileViewer/GWViewerSidebar.m:904
- Behaviour: The sidebar listens for file-change broadcasts instead of registering its own watchers, because the desktop watches the volume mount roots for the lifetime of the session.
- Why: Avoids duplicate watchers.
- Cause: ours
- Test: missing

### Q-C-0116: Network service discovery runs in the background on its own thread
- Area: Sidebar
- Location: Workspace/FileViewer/GWViewerSidebar.m:1134
- Behaviour: Network service discovery runs in the background on its own thread; the sidebar never waits for it, rebuilds when services change, and guards the browser calls with exception handling because the discovery daemon may not be running.
- Why: Crashes were reported when the discovery daemon was absent.
- Cause: os
- Test: missing

### Q-C-0117: Saved searches are not folders
- Area: Sidebar
- Location: Workspace/FileViewer/GWViewerSidebar.m:1245
- Behaviour: Saved searches are not folders, so the sidebar highlights only places and disks for the shown folder.
- Why: A search result is never the folder shown.
- Cause: ours
- Test: missing

### Q-C-0118: Volume rows are rebuilt when a change happens inside a mount root
- Area: Sidebar
- Location: Workspace/FileViewer/GWViewerSidebar.m:1270, Workspace/FileViewer/GWViewerSidebar.m:1286
- Behaviour: Volume rows are rebuilt when a change happens inside a mount root, since the watcher reports the changed child path, not the root, so the path is matched by prefix. Every file operation is broadcast to every window, so the sidebar filters them first.
- Why: Performance, and the watcher reports child paths.
- Cause: ours
- Test: missing

### Q-C-0119: After a mount succeeds
- Area: Sidebar
- Location: Workspace/FileViewer/GWViewerSidebar.m:1566
- Behaviour: After a mount succeeds, the navigation is deferred briefly so mount notifications settle first; navigating at once closed the viewer window.
- Why: Race between the mount notifications and the window rebuild.
- Cause: ours
- Test: missing

### Q-C-0120: Option-activating a place opens it where Option on its Go menu item does
- Area: Sidebar
- Location: Workspace/FileViewer/GWViewerSidebar.m:1589
- Behaviour: Option-activating a place opens it where Option on its Go menu item does.
- Why: Consistency with the menu.
- Cause: ours
- Test: missing

### Q-C-0121: Toolbar item sizes must agree with the toolkit's own toolbar item geometry
- Area: Toolbar
- Location: Workspace/FileViewer/GWViewerToolbar.m:29
- Behaviour: Toolbar item sizes must agree with the toolkit's own toolbar item geometry (minimum item width of 60 points), or the items are laid out wrong.
- Why: The app computes sizes that the toolkit then also computes.
- Cause: gnustep
- Test: missing

### Q-C-0122: Toolbar items with their own view are not validated by the toolkit
- Area: Toolbar
- Location: Workspace/FileViewer/GWViewerToolbar.m:95
- Behaviour: Toolbar items with their own view are not validated by the toolkit, so every toolbar item asks the toolbar delegate whether it is enabled, keeping segments, buttons and menus in step with the window.
- Why: Toolkit does not validate custom item views.
- Cause: gnustep
- Test: missing

### Q-C-0123: Toolbar actions are sent along the responder chain just like menu items
- Area: Toolbar
- Location: Workspace/FileViewer/GWViewerToolbar.m:273
- Behaviour: Toolbar actions are sent along the responder chain just like menu items, so they reach the window or the application exactly as menu commands do and are enabled by the same validation.
- Why: A single command path avoids two behaviours.
- Cause: ours
- Test: missing

### Q-C-0124: Toolbar actions that act on the window go to the window
- Area: Toolbar
- Location: Workspace/FileViewer/GWViewerToolbar.m:340
- Behaviour: Toolbar actions that act on the window go to the window, and application-wide actions go to the application object.
- Why: Routing follows what the menu does.
- Cause: ours
- Test: missing

### Q-C-0125: The search field's text is read from the window's field itself
- Area: Toolbar
- Location: Workspace/FileViewer/GWViewerToolbar.m:417
- Behaviour: The search field's text is read from the window's field itself, because the cell may send changes without a control and can lag behind the typed text while editing.
- Why: Search typing is racy otherwise.
- Cause: gnustep
- Test: missing

### Q-C-0126: The path menu is rebuilt only when the window shows another folder
- Area: Toolbar
- Location: Workspace/FileViewer/GWViewerToolbar.m:520
- Behaviour: The path menu is rebuilt only when the window shows another folder, so an open menu is not replaced under the pointer.
- Why: Rebuilding while the menu is open would dismiss it.
- Cause: ours
- Test: missing

### Q-C-0127: A segmented control is not redrawn for a change of one segment's enabled
- Area: Toolbar
- Location: Workspace/FileViewer/GWViewerToolbar.m:571
- Behaviour: A segmented control is not redrawn for a change of one segment's enabled state unless something else redraws it, so the toolbar forces the redraw when a back or forward state changes without an event.
- Why: A column selection changed the state invisibly.
- Cause: gnustep
- Test: missing

### Q-C-0128: There is one toolbar configuration for all browsing windows
- Area: Toolbar
- Location: Workspace/FileViewer/GWViewerToolbarModel.h:14
- Behaviour: There is one toolbar configuration for all browsing windows, so customising one window changes them all; the toolkit stores it under one defaults key per identifier.
- Why: Single identifier keeps the configuration shared.
- Cause: ours
- Test: Tests/FileViewer/t_GWViewerToolbarModel.m

### Q-C-0129: The toolbar item identifiers are stored in users' toolbar configurations
- Area: Toolbar
- Location: Workspace/FileViewer/GWViewerToolbarModel.m:12
- Behaviour: The toolbar item identifiers are stored in users' toolbar configurations, so they must never change.
- Why: Renaming an identifier would drop the user's customised toolbar.
- Cause: ours
- Test: Tests/FileViewer/t_GWViewerToolbarModel.m

### Q-C-0130: Drag events pass through the window's send-event hook
- Area: ViewerWindow
- Location: Workspace/FileViewer/GWViewerWindow.m:48
- Behaviour: Drag events pass through the window's send-event hook, and the spring-loaded folder loader hears of each drag event before it is handled, so it knows where a drop landed before a confirmation panel can appear.
- Why: The loader needs the drop location before the drop handler may block.
- Cause: ours
- Test: Tools/uitest/tests/test_utils.py

### Q-C-0131: Typing in a folder window selects items in its item view regardless of which
- Area: ViewerWindow
- Location: Workspace/FileViewer/GWViewerWindow.m:248
- Behaviour: Typing in a folder window selects items in its item view regardless of which part has focus, except for Command and Control shortcuts, which stay with the window.
- Why: A window just opened or whose sidebar was clicked has no focused item view.
- Cause: ours
- Test: Tools/uitest/tests/test_utils.py

### Q-C-0132: Every way of opening an item goes through one open entry point
- Area: Spatial
- Location: Workspace/FileViewer/GWViewersManager.h:119
- Behaviour: Every way of opening an item goes through one open entry point. A folder opens a viewer, growing from the icon of the source viewer where possible; other items go to the system; packages are opened as folders when asked.
- Why: One path for double-click, menu, dock, desktop, Finder and the bus.
- Cause: ours
- Test: Tests/FileViewer/t_GWSpatialScrollResize.m

### Q-C-0133: The open animation picture is armed when the open starts
- Area: Spatial
- Location: Workspace/FileViewer/GWViewersManager.h:128, Workspace/FileViewer/GWViewersManager.h:199
- Behaviour: The open animation picture is armed (icon taken) when the open starts, is played only once the open is committed (after questions such as trust prompts), and disarmed when the open is cancelled or fails.
- Why: Playing it early would show a window that never opened.
- Cause: ours
- Test: Tests/FileViewer/t_GWSpatialScrollResize.m

### Q-C-0134: A frozen picture of a window whose sheet was just dismissed is held by the
- Area: Spatial
- Location: Workspace/FileViewer/GWViewersManager.m:72
- Behaviour: A frozen picture of a window whose sheet was just dismissed is held by the window manager for about half a second, so an open animation played directly after a question in a sheet would be invisible.
- Why: Window manager sheet slide-out timing.
- Cause: wm
- Test: Tests/FileViewer/t_GWSpatialScrollResize.m

### Q-C-0135: The animation target is only an icon on a visible
- Area: Spatial
- Location: Workspace/FileViewer/GWViewersManager.m:596, Workspace/FileViewer/GWViewersManager.m:1904, Workspace/FileViewer/GWViewersManager.h:159
- Behaviour: The animation target is only an icon on a visible, unminimised window; a folder no longer visible gets a plain fade, and the close animation target is resolved while the window is still mapped.
- Why: Animating toward a hidden target would point at nothing.
- Cause: wm
- Test: Tests/FileViewer/t_GWSpatialScrollResize.m

### Q-C-0136: The X11 window-property code for the birth animation is compiled on every
- Area: Spatial
- Location: Workspace/FileViewer/GWViewersManager.m:27
- Behaviour: The X11 window-property code for the birth animation is compiled on every platform that has X11 and is not guarded by the Linux macro, because a Linux-only guard silently disabled the birth animation on the BSDs while the close animation kept working.
- Why: Platform guard mistake found in the field.
- Cause: ours
- Test: Tests/FileViewer/t_GWSpatialScrollResize.m

### Q-C-0137: The birth animation is an X11 feature
- Area: Spatial
- Location: Workspace/FileViewer/GWViewersManager.m:27
- Behaviour: The birth animation is an X11 feature and is disabled on Windows.
- Why: No X11 on Windows.
- Cause: os
- Test: Tests/FileViewer/t_GWSpatialScrollResize.m

### Q-C-0138: A viewer that a change notification is walking is kept alive until the
- Area: Spatial
- Location: Workspace/FileViewer/GWViewersManager.m:123, Workspace/FileViewer/GWViewersManager.m:776, Workspace/FileViewer/GWViewersManager.m:1440
- Behaviour: A viewer that a change notification is walking is kept alive until the notification is handled, and viewers are removed from the list only after the loop; copies of the viewers list are iterated when viewers may close during iteration.
- Why: A viewer can call out to another process, and the next file-system message can free it mid-update.
- Cause: ours
- Test: Tests/FileViewer/t_GWSpatialScrollResize.m

### Q-C-0139: Revealing a window asked for by another application activates the window
- Area: Spatial
- Location: Workspace/FileViewer/GWViewersManager.m:354
- Behaviour: Revealing a window asked for by another application activates the window through the window manager, since a window already on screen is not lifted above another app's windows by ordering alone; activating it also restores a minimised window.
- Why: The toolkit asks for focus only when a window becomes key.
- Cause: gnustep
- Test: Tests/FileViewer/t_GWSpatialScrollResize.m

### Q-C-0140: Viewer creation has a single path
- Area: Spatial
- Location: Workspace/FileViewer/GWViewersManager.m:376, Workspace/FileViewer/GWViewersManager.m:1637, Workspace/FileViewer/GWViewersManager.m:1709
- Behaviour: Viewer creation has a single path. A replacement window inherits the predecessor's frame before anything is displayed, takes over its identity before the successor is created, and the old window is closed last, so a replacement never flashes at the wrong position and root detection sees the array as on close-first.
- Why: Mode switch and replacement must not flicker or get the wrong identity.
- Cause: ours
- Test: Tests/FileViewer/t_GWSpatialScrollResize.m

### Q-C-0141: The help text for browsing viewers is loaded only when the first browsing
- Area: Spatial
- Location: Workspace/FileViewer/GWViewersManager.m:443
- Behaviour: The help text for browsing viewers is loaded only when the first browsing viewer opens, because it holds about 2 MB.
- Why: Sessions with only spatial windows never need it.
- Cause: ours
- Test: Tests/FileViewer/t_GWSpatialScrollResize.m

### Q-C-0142: The open animation uses the icon the user acted on
- Area: Spatial
- Location: Workspace/FileViewer/GWViewersManager.m:801
- Behaviour: The open animation uses the icon the user acted on, taken at the moment of the request, not the icon the desktop shows, because the icon may change while a question is pending.
- Why: Open may wait for questions.
- Cause: ours
- Test: Tests/FileViewer/t_GWSpatialScrollResize.m

### Q-C-0143: A folder whose stored record has no toolbar opens
- Area: Spatial
- Location: Workspace/FileViewer/GWViewersManager.m:864
- Behaviour: A folder whose stored record has no toolbar opens as a spatial window, and one with a toolbar opens as a browsing window, whatever the default kind.
- Why: Finder keeps the window kind in this flag.
- Cause: finder-spec
- Test: Tests/FileViewer/t_GWSpatialScrollResize.m

### Q-C-0144: The folder's settings are read once when a window is opened
- Area: Spatial
- Location: Workspace/FileViewer/GWViewersManager.m:870
- Behaviour: The folder's settings are read once when a window is opened and handed to the new window, so they are not read a second time.
- Why: Reading them lays out every record of the folder's store.
- Cause: ours
- Test: Tests/FileViewer/t_GWSpatialScrollResize.m

### Q-C-0145: A network service shown in a folder mounts when opened instead of being
- Area: Spatial
- Location: Workspace/FileViewer/GWViewersManager.m:925
- Behaviour: A network service shown in a folder mounts when opened instead of being treated as a directory.
- Why: Services are not directories.
- Cause: ours
- Test: Tests/FileViewer/t_GWSpatialScrollResize.m

### Q-C-0146: When a volume is unmounted
- Area: Spatial
- Location: Workspace/FileViewer/GWViewersManager.m:1384, Workspace/FileViewer/GWViewersManager.m:1412
- Behaviour: When a volume is unmounted, viewers are closed if they show the unmounted path or any folder inside it, not just if their base node is the volume, since browsing viewers start at the root and navigate. The mount monitor is the most reliable notification, as it fires after the mount is complete.
- Why: Browsing viewers always start at "/", so the base node alone is not the volume.
- Cause: ours
- Test: Tests/FileViewer/t_GWSpatialScrollResize.m

### Q-C-0147: An existing viewer for a folder is reused only if it is of the requested kind
- Area: Spatial
- Location: Workspace/FileViewer/GWViewersManager.m:1741
- Behaviour: An existing viewer for a folder is reused only if it is of the requested kind, so a browsing window never satisfies a request for a spatial one.
- Why: Otherwise a mode switch or window-manager navigation would activate the wrong kind.
- Cause: ours
- Test: Tests/FileViewer/t_GWSpatialScrollResize.m

### Q-C-0148: The birth-animation property is written only when the running window manager
- Area: Spatial
- Location: Workspace/FileViewer/GWViewersManager.m:1795, Workspace/FileViewer/GWViewersManager.m:1803, Workspace/FileViewer/GWViewersManager.m:1929
- Behaviour: The birth-animation property is written only when the running window manager advertises the protocol in its supported list; otherwise it would linger unread. The close animation request is sent only under the same condition.
- Why: Another window manager does not read it.
- Cause: wm
- Test: Tests/FileViewer/t_GWSpatialScrollResize.m

### Q-C-0149: The 9-value animation property is written
- Area: Spatial
- Location: Workspace/FileViewer/GWViewersManager.m:1861
- Behaviour: The 9-value animation property is written as the platform's long type, not as 32-bit integers, because Xlib takes 32-bit format data from long elements, which are 8 bytes on 64-bit systems; the window manager reads 32-bit values, so this is correct on both sides.
- Why: Passing a 32-bit array would corrupt the property on 64-bit systems.
- Cause: x11
- Test: Tests/FileViewer/t_GWSpatialScrollResize.m

### Q-C-0150: Before the window is mapped
- Area: Spatial
- Location: Workspace/FileViewer/GWViewersManager.m:1870, Workspace/FileViewer/GWViewersManager.m:1875, Workspace/FileViewer/GWViewersManager.m:1893, Workspace/FileViewer/GWViewersManager.m:1893
- Behaviour: Before the window is mapped, the animation property is written and the X connection is synced, so the property is on the server before the map request. Errors from the window vanishing are swallowed only around the app's own X calls.
- Why: The map request goes through a separate X connection and could overtake the property.
- Cause: x11
- Test: Tests/FileViewer/t_GWSpatialScrollResize.m

### Q-C-0151: The X error handler is process-global
- Area: Spatial
- Location: Workspace/FileViewer/GWX11SpatialPath.m:31
- Behaviour: The X error handler is process-global, so the app installs its own handler only around its own calls, saves the previous one and restores it, rather than swallowing errors for the whole run.
- Why: A global handler would hide protocol errors from the toolkit's own connection.
- Cause: x11
- Test: Tests/FileViewer/t_GWX11SpatialPath.m

### Q-C-0152: The initial spatial path property is set after a short delay
- Area: Spatial
- Location: Workspace/FileViewer/GWX11SpatialPath.m:81
- Behaviour: The initial spatial path property is set after a short delay so the window is fully mapped and its window reference is valid.
- Why: The window reference is not ready at once.
- Cause: gnustep
- Test: Tests/FileViewer/t_GWX11SpatialPath.m

### Q-C-0153: The navigation request written by the window manager is watched on the X
- Area: Spatial
- Location: Workspace/FileViewer/GWX11SpatialPath.m:100, Workspace/FileViewer/GWX11SpatialPath.m:124
- Behaviour: The navigation request written by the window manager is watched on the X connection's socket in the run loop rather than polled, and the property is also read once after each selection, because a window manager's write sends no event to the app.
- Why: Polling woke the process every second for nothing; a request written before the selection sends no event.
- Cause: x11
- Test: Tests/FileViewer/t_GWX11SpatialPath.m

### Q-C-0154: Queued X events are drained after each sync
- Area: Spatial
- Location: Workspace/FileViewer/GWX11SpatialPath.m:139, Workspace/FileViewer/GWX11SpatialPath.m:167
- Behaviour: Queued X events are drained after each sync and once control is back in the run loop, never from inside code still changing the viewer, because a sync moves events into Xlib's queue where the socket no longer wakes the run loop.
- Why: Events could be stuck unread.
- Cause: x11
- Test: Tests/FileViewer/t_GWX11SpatialPath.m

### Q-C-0155: One persistent X connection serves all atom operations on the main thread
- Area: Spatial
- Location: Workspace/FileViewer/GWX11SpatialPath.m:220
- Behaviour: One persistent X connection serves all atom operations on the main thread, closed on invalidation, instead of opening one per operation.
- Why: Each open and close cost a handshake and a round trip.
- Cause: ours
- Test: Tests/FileViewer/t_GWX11SpatialPath.m

### Q-C-0156: On Windows there are no X11 atoms
- Area: Spatial
- Location: Workspace/FileViewer/GWX11SpatialPath.m:392
- Behaviour: On Windows there are no X11 atoms, so the spatial path object only keeps the path.
- Why: No X server.
- Cause: os
- Test: Tests/FileViewer/t_GWX11SpatialPath.m

### Q-C-0157: The birth rectangle belongs to one open request only
- Area: Spatial
- Location: Workspace/FileViewer/GWWindowBirthRequest.h:13
- Behaviour: The birth rectangle belongs to one open request only. Arming takes the newer icon; taking or dropping it clears it, and an open that finds its window already open drops nothing, so a later unrelated window no longer grows from an old icon.
- Why: Previously a stale rectangle survived an open that reused a window.
- Cause: ours
- Test: Tests/FileViewer/t_GWWindowBirthRequest.m

### Q-C-0158: A growing window needs a source at least 16 points on each side
- Area: Spatial
- Location: Workspace/FileViewer/GWWindowBirthRequest.h:39
- Behaviour: A growing window needs a source at least 16 points on each side, since the window manager draws from it and a zero-height list row gives it nothing to scale.
- Why: Window manager requirement.
- Cause: wm
- Test: Tests/FileViewer/t_GWWindowBirthRequest.m

### Q-C-0159: A new folder window with no place of its own opens down
- Area: Spatial
- Location: Workspace/FileViewer/GWWindowCascade.h:12
- Behaviour: A new folder window with no place of its own opens down and to the right of the key window, and past any window already at that corner, always within the screen area.
- Why: Windows must not hide each other exactly.
- Cause: ours
- Test: Tests/FileViewer/t_GWWindowCascade.m

### Q-C-0160: When the folder's parent cannot be written
- Area: Spatial
- Location: Workspace/FileViewer/GWVolumeCache.h:60, Workspace/FileViewer/GWVolumeCache.m:85, Workspace/FileViewer/GWVolumeCache.m:149
- Behaviour: When the folder's parent cannot be written, the per-volume cache keeps the view records Finder reads, merged with what is already there; ghost entries are ignored on read.
- Why: Stand-in for the parent store.
- Cause: ours
- Test: Tests/FinderViewOptions/t_FinderRecords.m

### Q-C-0161: Mount points are never stat-ed
- Area: Other
- Location: Workspace/FileViewer/GWVolumeID.h:75, Workspace/FileViewer/GWVolumeID.h:92, Workspace/FileViewer/GWVolumeID.h:97, Workspace/FileViewer/GWVolumeID.m:102, Workspace/FileViewer/GWVolumeID.m:112
- Behaviour: Mount points are never stat-ed: the mount table is read only, so a hung network mount (its server gone) cannot hang the app; the test may point at a fixture table. On Linux the live table is read with getmntent, on the BSDs with getmntinfo, which ignores any table file.
- Why: A hung mount would block any stat call.
- Cause: os
- Test: Tests/FileViewer/t_GWVolumeID.m

### Q-C-0162: The SMB/CIFS file-system magic number is the Linux CIFS value
- Area: Other
- Location: Workspace/FileViewer/GWVolumeID.m:70
- Behaviour: The SMB/CIFS file-system magic number is the Linux CIFS value; an earlier constant was malformed and never matched.
- Why: Filesystem type detection.
- Cause: os
- Test: Tests/FileViewer/t_GWVolumeID.m

### Q-C-0163: The live Linux mount table is /proc/self/mounts
- Area: Other
- Location: Workspace/FileViewer/GWVolumeID.m:91
- Behaviour: The live Linux mount table is /proc/self/mounts, the only one that supports the poll notification the mount watcher blocks on; /etc/mtab does not.
- Why: Mount-change watching depends on it.
- Cause: os
- Test: Tests/FileViewer/t_GWVolumeID.m

### Q-C-0164: The mount owning a path is the deepest mount point that is a directory prefix
- Area: Other
- Location: Workspace/FileViewer/GWVolumeID.m:160
- Behaviour: The mount owning a path is the deepest mount point that is a directory prefix of it, found from the same table read.
- Why: Nested mounts.
- Cause: os
- Test: Tests/FileViewer/t_GWVolumeID.m

### Q-C-0165: A removable medium's cache identity is taken from the file system itself
- Area: Other
- Location: Workspace/FileViewer/GWVolumeID.m:292
- Behaviour: A removable medium's cache identity is taken from the file system itself, not from the device-based fsid, which changes on every insert; otherwise the saved layout is never found again.
- Why: Layouts on removable media were lost.
- Cause: os
- Test: Tests/FileViewer/t_GWVolumeID.m

### Q-C-0166: The BSDs report the file-system type
- Area: Other
- Location: Workspace/FileViewer/GWVolumeID.m:443
- Behaviour: The BSDs report the file-system type as a name, where Linux reports a number.
- Why: Platform difference in statfs.
- Cause: os
- Test: Tests/FileViewer/t_GWVolumeID.m

### Q-C-0167: In a list view
- Area: Browsing
- Location: Workspace/FileViewer/NSTableView+DragFix.m:30
- Behaviour: In a list view, pressing on any row selects that row first and allows the drag to start in any direction, so a drag works without first selecting the row.
- Why: The toolkit's table view refuses drags from rows that are not selected and needs a horizontal drag.
- Cause: gnustep
- Test: missing

### Q-C-0168: The table view override is installed using only C runtime calls
- Area: Toolkit
- Location: Workspace/FileViewer/NSTableView+DragFix.m:93
- Behaviour: The table view override is installed using only C runtime calls, not Objective-C messages, so that no class initialisation runs before the process arguments are set up.
- Why: Early messages trigger initialisation that needs the arguments.
- Cause: gnustep
- Test: missing

### Q-C-0169: Search criteria rows are offered in a fixed order that starts with the kinds
- Area: Search
- Location: Workspace/Finder/GWSearchBar.m:27
- Behaviour: Search criteria rows are offered in a fixed order that starts with the kinds of criteria the name and contents search cannot express (kind, then dates); other modules follow by name.
- Why: Keeps the first rows of the search bar useful.
- Cause: ours
- Test: Tests/Search/t_GWSearchBarSegments.m

### Q-C-0170: The segments of the search scope run from contents to file name
- Area: Search
- Location: Workspace/Finder/GWSearchBar.m:357
- Behaviour: The segments of the search scope run from contents to file name, while the match values do not follow that order.
- Why: Mapping between UI order and data values.
- Cause: ours
- Test: Tests/Search/t_GWSearchBarSegments.m

### Q-C-0171: Typing in the search field waits 0.4 seconds of pause before a search starts
- Area: Search
- Location: Workspace/Finder/GWSearchController.m:14
- Behaviour: Typing in the search field waits 0.4 seconds of pause before a search starts, since each change would otherwise restart a walk of the disk.
- Why: A disk walk per keystroke is too slow.
- Cause: ours
- Test: Tests/Search/t_GWSearchControllerResults.m

### Q-C-0172: Internal metadata files are left out of the list
- Area: Search
- Location: Workspace/Finder/GWSearchController.m:228
- Behaviour: Internal metadata files are left out of the list, so the result count leaves them out too.
- Why: Count and list must match.
- Cause: ours
- Test: Tests/Search/t_GWSearchControllerResults.m

### Q-C-0173: A search runs in a separate search tool process that walks the disk
- Area: Search
- Location: Workspace/Finder/GWSearchEngine.h:7, Workspace/Finder/GWSearchResultSet.h:7
- Behaviour: A search runs in a separate search tool process that walks the disk; the found paths come back in batches on the main thread and gone ones are dropped. A long search never stalls a window.
- Why: Disk walks can be long.
- Cause: ours
- Test: Tests/Search/t_GWSearchEngineFrees.m

### Q-C-0174: A content search is answered by the metadata index when all searched folders
- Area: Search
- Location: Workspace/Finder/GWSearchEngine.m:72
- Behaviour: A content search is answered by the metadata index when all searched folders are indexed, since the index already holds the words of documents an extractor can read; other criteria, such as a camera model, are known only to the index and always go there.
- Why: Reading every file is what makes a content search slow.
- Cause: ours
- Test: Tests/Search/t_GWSearchEngineFrees.m

### Q-C-0175: A search of the whole computer skips the kernel's process
- Area: Search
- Location: Workspace/Finder/GWSearchQuery.h:62
- Behaviour: A search of the whole computer skips the kernel's process and device views, which are not files and some of which never end.
- Why: Walking them would hang or find nothing.
- Cause: os
- Test: Tests/Search/t_GWSearchQuery.m

### Q-C-0176: Relative date criteria are resolved against the current time when a search
- Area: Search
- Location: Workspace/Finder/GWSearchQuery.h:57
- Behaviour: Relative date criteria are resolved against the current time when a search runs, and every date is turned into a calendar day before comparison.
- Why: Saved searches must mean the same thing when run later.
- Cause: ours
- Test: Tests/Search/t_GWSearchQuery.m

### Q-C-0177: A saved search is written
- Area: Search
- Location: Workspace/Finder/GWSearchQuery.m:13
- Behaviour: A saved search is written as a versioned property list, so a later format can make an older reader refuse it instead of misreading it.
- Why: Forward compatibility.
- Cause: ours
- Test: Tests/Search/t_GWSearchQuery.m

### Q-C-0178: A search that a smart folder cannot hold is refused with a reason
- Area: Search
- Location: Workspace/Finder/GWSmartFolders.h:38, Workspace/Finder/GWSmartFolders.h:42
- Behaviour: A search that a smart folder cannot hold is refused with a reason, and a smart folder that cannot be shown is reported with its reason, rather than silently saving a search that finds other files.
- Why: Smart folders are a subset of searches.
- Cause: ours
- Test: Tests/Search/t_GWSmartFolders.m

### Q-C-0179: Live search folders written by older versions are converted to smart folders
- Area: Search
- Location: Workspace/Finder/GWSmartFolders.h:45
- Behaviour: Live search folders written by older versions are converted to smart folders; one that a smart folder cannot hold is left as it is.
- Why: Migration.
- Cause: ours
- Test: Tests/Search/t_GWSmartFolders.m

### Q-C-0180: The date module source is shared by the creation
- Area: Search
- Location: Workspace/Finder/Modules/FModuleDate.h:25
- Behaviour: The date module source is shared by the creation and modification date modules, which cannot share a class because both bundles load into one process; they share source, not code.
- Why: Class names would collide in one process.
- Cause: ours
- Test: missing

### Q-C-0181: Labels
- Area: Search
- Location: Workspace/Finder/Modules/FModuleLabel/FModuleLabel.m:138, Workspace/Finder/Modules/FModuleTags/FModuleTags.m:117
- Behaviour: Labels and tags are read from file metadata afresh for each file during a search, because a shared per-path cache would hide a change made since the last search.
- Why: Stale results.
- Cause: ours
- Test: Tests/FindCriteria/t_FindCriteria.m

### Q-C-0182: Permission choices are stored under stable choice numbers rather than popup
- Area: Search
- Location: Workspace/Finder/Modules/FModulePermissions/FModulePermissions.m:30
- Behaviour: Permission choices are stored under stable choice numbers rather than popup indexes, because the offered choices differ per system, so saved searches stay valid everywhere.
- Why: Saved searches must keep their meaning.
- Cause: ours
- Test: Tests/FindCriteria/t_FindModulePermissions.m

### Q-C-0183: Permissions are read with lstat
- Area: Search
- Location: Workspace/Finder/Modules/FModulePermissions/FModulePermissions.m:30
- Behaviour: Permissions are read with lstat, never stat, because a link's own mode is always 0777 and following it would report the target's permissions under the link's name.
- Why: Symbolic links.
- Cause: os
- Test: Tests/FindCriteria/t_FindModulePermissions.m

### Q-C-0184: A tag search offers "is"
- Area: Search
- Location: Workspace/Finder/Modules/FModuleTags/FModuleTags.m:13
- Behaviour: A tag search offers "is" and "contains" but no "is not", since a file with several tags would match it through another tag, which a smart folder cannot express either.
- Why: Semantics.
- Cause: ours
- Test: Tests/FindCriteria/t_FindCriteria.m

### Q-C-0185: Only criteria with the same meaning in a search bar
- Area: Search
- Location: Workspace/Finder/SmartFolder/GWFindCriteria.h:11, Workspace/Finder/SmartFolder/GWFindCriteria.m:35
- Behaviour: Only criteria with the same meaning in a search bar and a smart folder are converted; the others fail with a message naming them. Wildcards in saved text would change its meaning, so they are refused.
- Why: Avoid saving a search that finds other files.
- Cause: ours
- Test: Tests/FindCriteria/t_FindCriteria.m

### Q-C-0186: On the BSDs partitions are listed from the device directory
- Area: ISOWrite
- Location: Workspace/ISOWrite/BlockDeviceInfo.m:609
- Behaviour: On the BSDs partitions are listed from the device directory and the mount table, without reading the raw device, which may need privileges.
- Why: Raw reads need privileges.
- Cause: os
- Test: Tests/Workspace/t_BlockDeviceFormattable.m

### Q-C-0187: The disk holding the root
- Area: ISOWrite
- Location: Workspace/ISOWrite/BlockDeviceInfo.m:800, Workspace/ISOWrite/ISOWriteHandler.m:68
- Behaviour: The disk holding the root, boot or swap partition is never offered as a write target, and a drop is accepted only on a mount point that is a writable block device.
- Why: Writing over the system disk would destroy the system.
- Cause: ours
- Test: Tests/Workspace/t_BlockDeviceFormattable.m

### Q-C-0188: If the unmount command reports failure
- Area: ISOWrite
- Location: Workspace/ISOWrite/BlockDeviceInfo.m:860
- Behaviour: If the unmount command reports failure but the mount point is already gone, the unmount counts as success.
- Why: A race with a device that was already unmounted.
- Cause: ours
- Test: Tests/Workspace/t_BlockDeviceFormattable.m

### Q-C-0189: The privileged helper is started through sudo with the environment kept by
- Area: ISOWrite
- Location: Workspace/ISOWrite/DiskFormatOperation.m:191, Workspace/ISOWrite/DiskFormatOperation.m:205, Workspace/ISOWrite/ISOWriteOperation.m:313
- Behaviour: The privileged helper is started through sudo with the environment kept by the helper's own wrapper, because sudo strips the library path; the device, image and label reach the helper as separate arguments, so a quote in a file name cannot become a shell command run as root.
- Why: sudo sanitises the environment.
- Cause: os
- Test: missing

### Q-C-0190: A format runs its helper on a separate thread
- Area: ISOWrite
- Location: Workspace/ISOWrite/DiskFormatOperation.m:243
- Behaviour: A format runs its helper on a separate thread, and the desktop stays usable while it works; the thread keeps the operation alive.
- Why: Large disks take a long time.
- Cause: ours
- Test: missing

### Q-C-0191: The helper task is run to the end while its error output is read line by line
- Area: ISOWrite
- Location: Workspace/ISOWrite/GWHelperTask.h:14
- Behaviour: The helper task is run to the end while its error output is read line by line on the calling thread; it is asked to stop about ten times a second and is terminated when asked. The error reported is the first error line, else the last line that is not a progress or info line, else the exit status.
- Why: The messages from the helper carry the error.
- Cause: ours
- Test: Tests/Workspace/t_GWHelperTask.m

### Q-C-0192: A pipe cannot be waited on with a timeout
- Area: ISOWrite
- Location: Workspace/ISOWrite/GWHelperTask.m:97
- Behaviour: A pipe cannot be waited on with a timeout, so a stop request is noticed only with the next line of output.
- Why: Platform limitation of pipes.
- Cause: gnustep
- Test: Tests/Workspace/t_GWHelperTask.m

### Q-C-0193: A drop that is refused gives a message saying why
- Area: ISOWrite
- Location: Workspace/ISOWrite/ISOWriteHandler.h:64
- Behaviour: A drop that is refused gives a message saying why, for the callers that show it.
- Why: Diagnostics.
- Cause: ours
- Test: missing

### Q-C-0194: A write counts
- Area: ISOWrite
- Location: Workspace/ISOWrite/ISOWriteOperation.m:322
- Behaviour: A write counts as successful only when the helper exits with status 0; sudo refusing a password or a helper that was killed produces no error line, and stopping kills the helper, which would otherwise go on writing as root.
- Why: Silent failures.
- Cause: ours
- Test: missing

### Q-C-0195: Rescanning the partition table after a write makes the system mount the new
- Area: ISOWrite
- Location: Workspace/ISOWrite/ISOWriteOperation.m:380
- Behaviour: Rescanning the partition table after a write makes the system mount the new disk automatically, so a future burn workflow has to unmount, write, rescan, wait for the automount and only then eject.
- Why: Automount side effect.
- Cause: os
- Test: missing

### Q-C-0196: A failed read during verification counts
- Area: ISOWrite
- Location: Workspace/ISOWrite/ISOWriteOperation.m:457
- Behaviour: A failed read during verification counts as a mismatch, since a negative length would make the buffer read far past its end.
- Why: Memory safety.
- Cause: ours
- Test: missing

### Q-C-0197: Verification cannot be stopped halfway
- Area: ISOWrite
- Location: Workspace/ISOWrite/ISOWriteOperation.m:544
- Behaviour: Verification cannot be stopped halfway, so Stop is disabled during it.
- Why: Partial verification would be meaningless.
- Cause: ours
- Test: missing

### Q-C-0198: The write state changes only on the main thread
- Area: ISOWrite
- Location: Workspace/ISOWrite/ISOWriteState.h:13
- Behaviour: The write state changes only on the main thread; the helper's thread reports to it. Its table of transitions is fixed: completed, failed and cancelled are final, and a stop requested at the last moment comes too late once the image is written.
- Why: The progress row and the Stop button read it.
- Cause: ours
- Test: Tests/Workspace/t_ISOWriteState.m

### Q-C-0199: Whether the Look Inside panel is open is decided by a rule kept apart from
- Area: LookInside
- Location: Workspace/LookInside/GWLookInsideController.h:7
- Behaviour: Whether the Look Inside panel is open is decided by a rule kept apart from the window: closing always wins, from the panel or the folder window, and an empty selection with nothing open does nothing.
- Why: The rule must be testable without a display.
- Cause: ours
- Test: Tests/Workspace/t_GWLookInsideToggle.m

### Q-C-0200: When the selection changes
- Area: LookInside
- Location: Workspace/LookInside/GWLookInsideController.h:51
- Behaviour: When the selection changes, an open panel follows it; an emptied selection keeps the last preview instead of blanking it, and a closed panel stays closed.
- Why: Moving with arrow keys must not flicker the panel.
- Cause: ours
- Test: Tests/Workspace/t_GWLookInsideToggle.m

### Q-C-0201: The controller does not link the panel
- Area: LookInside
- Location: Workspace/LookInside/GWLookInsideController.h:83, Workspace/LookInside/GWLookInsideController.m:10, Workspace/LookInside/GWLookInsideController.m:178
- Behaviour: The controller does not link the panel: it finds the panel class by name, so a headless test can override the creation seam and count calls.
- Why: Testability.
- Cause: ours
- Test: Tests/Workspace/t_GWLookInsideToggle.m

### Q-C-0202: A folder window whose own folder is its selection keeps showing the last item
- Area: LookInside
- Location: Workspace/LookInside/GWLookInsideController.m:148
- Behaviour: A folder window whose own folder is its selection (a click on empty space) keeps showing the last item, not the folder.
- Why: Matches the Finder.
- Cause: ours
- Test: Tests/Workspace/t_GWLookInsideToggle.m

### Q-C-0203: At a scale factor other than 1.0 the content size passed to the window must
- Area: LookInside
- Location: Workspace/LookInside/GWLookInsideGeometry.h:17, Workspace/LookInside/GWLookInsideGeometry.m:10, Workspace/LookInside/GWLookInsideGeometry.m:27, Workspace/LookInside/GWLookInsidePanel.m:77
- Behaviour: At a scale factor other than 1.0 the content size passed to the window must be divided by the scale factor, because the toolkit multiplies the size by it, while the origin is passed unconverted. The visible-frame rectangle is already in device pixels, so the panel is created empty and resized afterwards.
- Why: Otherwise the window is doubled in size at a higher scale.
- Cause: gnustep
- Test: Tests/Workspace/t_GWLookInsideGeometry.m

### Q-C-0204: Command-Down opens the item in its window
- Area: LookInside
- Location: Workspace/LookInside/GWLookInsideKeys.m:46
- Behaviour: Command-Down opens the item in its window and the panel does not take that chord, so it keeps working as in folder windows.
- Why: Consistent shortcuts.
- Cause: ours
- Test: Tests/Workspace/t_GWLookInsideKeys.m

### Q-C-0205: The Look Inside panel is an ordinary titled
- Area: LookInside
- Location: Workspace/LookInside/GWLookInsidePanel.h:7, Workspace/LookInside/GWLookInsidePanel.m:393
- Behaviour: The Look Inside panel is an ordinary titled, resizable window, not a borderless one, so the window manager plays its open and close animations from and to the item icon as for a folder window; the birth animation is requested through the same property as viewers.
- Why: The window manager animates only ordinary windows.
- Cause: wm
- Test: Tests/Workspace/t_GWLookInsideToggle.m

### Q-C-0206: Full screen is the window manager's job
- Area: LookInside
- Location: Workspace/LookInside/GWLookInsidePanel.m:359
- Behaviour: Full screen is the window manager's job: moving the panel to the screen frame at a higher level would leave the title bar, menu bar and Dock on top.
- Why: Window manager full screen.
- Cause: wm
- Test: Tests/Workspace/t_GWLookInsideToggle.m

### Q-C-0207: Arrow keys in the panel are passed to the source folder window's view
- Area: LookInside
- Location: Workspace/LookInside/GWLookInsidePanel.m:450
- Behaviour: Arrow keys in the panel are passed to the source folder window's view, which moves its own selection, and the new selection is read back from whichever accessor that window answers, because the Desktop does not report its selection.
- Why: Avoids reimplementing selection.
- Cause: ours
- Test: Tests/Workspace/t_GWLookInsideToggle.m

### Q-C-0208: A folder's size is added up on a background thread
- Area: LookInside
- Location: Workspace/LookInside/GWLookInsidePreviewView.m:55
- Behaviour: A folder's size is added up on a background thread; the result is dropped if the view has moved on to another item meanwhile.
- Why: A large tree would stall the preview.
- Cause: ours
- Test: Tests/Workspace/t_GWLookInsideInfo.m

### Q-C-0209: The directory enumerator is kept in the outer autorelease pool
- Area: LookInside
- Location: Workspace/LookInside/GWLookInsidePreviewView.m:109
- Behaviour: The directory enumerator is kept in the outer autorelease pool, since the inner pool is emptied during the walk.
- Why: Otherwise the enumerator is freed mid-walk.
- Cause: ours
- Test: Tests/Workspace/t_GWLookInsideInfo.m

### Q-C-0210: PDF previews are rendered with an external poppler tool
- Area: LookInside
- Location: Workspace/LookInside/GWLookInsidePreviewView.m:274
- Behaviour: PDF previews are rendered with an external poppler tool, because the toolkit's image class reads no PDF; without that tool a PDF shows the icon and facts.
- Why: Toolkit limitation.
- Cause: gnustep
- Test: Tests/Workspace/t_GWLookInsideInfo.m

### Q-C-0211: Video previews take a poster frame from ffmpeg when it is installed
- Area: LookInside
- Location: Workspace/LookInside/GWLookInsidePreviewView.m:341
- Behaviour: Video previews take a poster frame from ffmpeg when it is installed, and the toolkit's movie view is a stub; without ffmpeg a video shows the icon and facts, and ffmpeg is never required.
- Why: No video playback in the toolkit; optional tool.
- Cause: gnustep
- Test: Tests/Workspace/t_GWLookInsideInfo.m

### Q-C-0212: A preview text view is given a minimum height equal to the content area
- Area: LookInside
- Location: Workspace/LookInside/GWLookInsidePreviewView.m:802
- Behaviour: A preview text view is given a minimum height equal to the content area, because at default settings it grows to its container and paints outside the clip view.
- Why: Toolkit text view sizing.
- Cause: gnustep
- Test: Tests/Workspace/t_GWLookInsideInfo.m

### Q-C-0213: The preview is laid out again on every size change
- Area: LookInside
- Location: Workspace/LookInside/GWLookInsidePreviewView.m:1193
- Behaviour: The preview is laid out again on every size change.
- Why: Preview content depends on the size.
- Cause: ours
- Test: Tests/Workspace/t_GWLookInsideInfo.m

### Q-C-0214: The folder preview lists its contents without dot files
- Area: LookInside
- Location: Workspace/LookInside/GWLookInsidePreviewView.m:595
- Behaviour: The folder preview lists its contents without dot files, as Finder does.
- Why: Hidden files are not shown.
- Cause: ours
- Test: Tests/Workspace/t_GWLookInsideInfo.m

### Q-C-0215: A NetBIOS node status query is sent to the host with the wildcard name
- Area: Network
- Location: Workspace/Network/NBNSProbe.h:20, Workspace/Network/NBNSProbe.m:143, Workspace/Network/NBNSProbe.m:292
- Behaviour: A NetBIOS node status query is sent to the host with the wildcard name, since Windows hosts answer whatever name is asked. A reply is accepted only when it is a response to a query with one answer; nil is returned on timeout.
- Why: The name to look up is not yet known at this point.
- Cause: os
- Test: missing

### Q-C-0216: The machine's own addresses are known
- Area: Network
- Location: Workspace/Network/NBNSProbe.h:43, Workspace/Network/WSDiscoveryProbe.m:520
- Behaviour: The machine's own addresses are known so a probe result does not list our own shares; a multicast probe leaves through one interface only, so it is sent once for each local IPv4 address.
- Why: A machine with two interfaces would probe only the one the routing table prefers.
- Cause: ours
- Test: Tests/Network/t_WSDiscoveryParse.m

### Q-C-0217: Network browsing runs on a background thread with its own run loop
- Area: Network
- Location: Workspace/Network/NetworkServiceManager.h:45, Workspace/Network/NetworkServiceManager.m:133
- Behaviour: Network browsing runs on a background thread with its own run loop, kept alive by a port source so it does not exit when there are no timers; browser delegate calls arrive there and UI notifications are posted to the main thread.
- Why: The run loop exits at once without a source; the UI must never wait for network I/O.
- Cause: os
- Test: Tests/Network/t_MDNSDaemonProbe.m

### Q-C-0218: Browsing waits for the mDNS daemon to be listening on the socket the
- Area: Network
- Location: Workspace/Network/NetworkServiceManager.m:57
- Behaviour: Browsing waits for the mDNS daemon to be listening on the socket the toolkit's backend was built with, because the Avahi backend aborts the whole process when it browses without its daemon.
- Why: Crash on start without the daemon.
- Cause: os
- Test: Tests/Network/t_MDNSDaemonProbe.m

### Q-C-0219: Mdns browsing is used only when the base library has a browser class with a
- Area: Network
- Location: Workspace/Network/NetworkServiceManager.m:90, Workspace/Network/NetworkServiceManager.m:106
- Behaviour: Mdns browsing is used only when the base library has a browser class with a backend. The SMB discovery by WS-Discovery and NetBIOS needs neither, and is started regardless, because many Windows hosts do not announce over mDNS.
- Why: Discovery must work without mDNS.
- Cause: gnustep
- Test: Tests/Network/t_MDNSDaemonProbe.m

### Q-C-0220: Browsing starts a few seconds after startup
- Area: Network
- Location: Workspace/Network/NetworkServiceManager.m:137
- Behaviour: Browsing starts a few seconds after startup, so window restoration finishes first; the user never waits for it.
- Why: Startup time.
- Cause: ours
- Test: Tests/Network/t_MDNSDaemonProbe.m

### Q-C-0221: NetBIOS names are case-insensitive
- Area: Network
- Location: Workspace/Network/NetworkServiceManager.m:288
- Behaviour: NetBIOS names are case-insensitive, and the same machine may appear under a different spelling from mDNS, so the two sources are matched loosely.
- Why: Duplicate hosts.
- Cause: os
- Test: Tests/Network/t_MDNSDaemonProbe.m

### Q-C-0222: A network that just announced a service triggers an extra SMB round
- Area: Network
- Location: Workspace/Network/NetworkServiceManager.m:475
- Behaviour: A network that just announced a service triggers an extra SMB round, since hosts that never announce appear only then.
- Why: Timing of discovery.
- Cause: ours
- Test: Tests/Network/t_MDNSDaemonProbe.m

### Q-C-0223: A resolved service that is the local machine is removed from the list
- Area: Network
- Location: Workspace/Network/NetworkServiceManager.m:509
- Behaviour: A resolved service that is the local machine is removed from the list, and the UI is rebuilt at once.
- Why: Do not list yourself.
- Cause: ours
- Test: Tests/Network/t_MDNSDaemonProbe.m

### Q-C-0224: A server already mounted from an earlier session or a crash is found
- Area: Network
- Location: Workspace/Network/NetworkVolumeManager.m:298, Workspace/Network/NetworkVolumeManager.m:314
- Behaviour: A server already mounted from an earlier session or a crash is found and reused; a mount found but not working is cleaned up first.
- Why: Avoid duplicate or dead mounts.
- Cause: ours
- Test: Tests/Network/t_NetworkMountTable.m

### Q-C-0225: Before an unmount the path is marked
- Area: Network
- Location: Workspace/Network/NetworkVolumeManager.m:443, Workspace/Network/NetworkVolumeManager.m:466
- Behaviour: Before an unmount the path is marked as expected, so the desktop does not report a volume removed unexpectedly, and viewers are told to close their windows first.
- Why: Otherwise the user sees a false alarm.
- Cause: ours
- Test: Tests/Network/t_NetworkMountTable.m

### Q-C-0226: After a successful kill the FUSE mount is gone
- Area: Network
- Location: Workspace/Network/NetworkVolumeManager.m:489, Workspace/Network/NetworkVolumeManager.m:514
- Behaviour: After a successful kill the FUSE mount is gone, and no fusermount cleanup is run, because it can hang on a busy mount. An empty mount point is removed with rmdir, which refuses a non-empty directory without listing it.
- Why: A listing of a still-mounted volume could hang.
- Cause: os
- Test: Tests/Network/t_NetworkMountTable.m

### Q-C-0227: Everything a mount changes besides the mount itself runs on the main thread
- Area: Network
- Location: Workspace/Network/NetworkVolumeManager.m:569
- Behaviour: Everything a mount changes besides the mount itself (volume lists, desktop, viewers) runs on the main thread; a mount made on a worker hands that over and waits.
- Why: These parts are not thread safe.
- Cause: ours
- Test: Tests/Network/t_NetworkMountTable.m

### Q-C-0228: The SMB name passed to the mount tool is the IPv4 address when known
- Area: Network
- Location: Workspace/Network/NetworkVolumeManager.m:636
- Behaviour: The SMB name passed to the mount tool is the IPv4 address when known, since NetBIOS and .local names do not resolve on every network.
- Why: Name resolution differs.
- Cause: os
- Test: Tests/Network/t_NetworkMountTable.m

### Q-C-0229: A value that would break out of quoting in the generated mount configuration
- Area: Network
- Location: Workspace/Network/NetworkVolumeManager.m:726
- Behaviour: A value that would break out of quoting in the generated mount configuration is refused, not escaped.
- Why: The configuration format has no escape syntax relied on.
- Cause: ours
- Test: Tests/Network/t_NetworkMountTable.m

### Q-C-0230: The SSH configuration remembers a server's host key on first sight
- Area: Network
- Location: Workspace/Network/SFTPMount.h:53, Workspace/Network/SFTPMount.m:161
- Behaviour: The SSH configuration remembers a server's host key on first sight and must match later; a password is sent only to a server that had that key before. Only algorithms the SSH settings deem safe are offered.
- Why: Protection against a changed or impostor host.
- Cause: ours
- Test: Tests/Network/t_SFTPHostKeys.m

### Q-C-0231: The mDNS lookup with dns-sd is given three seconds using a deadline poll
- Area: Network
- Location: Workspace/Network/SFTPMount.m:113
- Behaviour: The mDNS lookup with dns-sd is given three seconds using a deadline poll, not a delayed block, because the block would outlive the task which is released when the method returns.
- Why: Lifetime of the task object.
- Cause: ours
- Test: Tests/Network/t_SFTPHostKeys.m

### Q-C-0232: On the BSDs a .local host name is resolved with dns-sd
- Area: Network
- Location: Workspace/Network/SFTPMount.m:301
- Behaviour: On the BSDs a .local host name is resolved with dns-sd, and the IP address is passed to sshfs, since the system resolver may not handle mDNS; the host name stays for the SSH host key check.
- Why: sshfs needs an address on these systems.
- Cause: os
- Test: Tests/Network/t_SFTPHostKeys.m

### Q-C-0233: Verbose flags differ by platform
- Area: Network
- Location: Workspace/Network/SFTPMount.m:334
- Behaviour: Verbose flags differ by platform: stacked -v on Linux, -d on the BSDs, where -d means debug there.
- Why: Same option has different meaning on each system.
- Cause: os
- Test: Tests/Network/t_SFTPHostKeys.m

### Q-C-0234: Cached hosts are shown first at start
- Area: Network
- Location: Workspace/Network/SMBDiscovery.h:29, Workspace/Network/SMBDiscovery.h:37, Workspace/Network/SMBDiscovery.m:18
- Behaviour: Cached hosts are shown first at start (only those still answering at their address), the first probe round runs a few seconds later, then rounds repeat about every five minutes. Requests for a round are coalesced and at least 45 seconds apart, and never block.
- Why: Hosts that went away must disappear; on a network without mDNS nothing else would trigger a round.
- Cause: ours
- Test: Tests/Network/t_SMBDiscoveryRecord.m

### Q-C-0235: A probe blocks
- Area: Network
- Location: Workspace/Network/WSDiscoveryProbe.h:17, Workspace/Network/WSDiscoveryProbe.m:351
- Behaviour: A probe blocks, so it runs on a background thread; connections are non-blocking with a hard timeout, so a target that does not answer cannot stall discovery.
- Why: Silent hosts.
- Cause: os
- Test: Tests/Network/t_WSDiscoveryParse.m

### Q-C-0236: The probe reads its small set of XML elements with a local-name scanner
- Area: Network
- Location: Workspace/Network/WSDiscoveryProbe.m:93
- Behaviour: The probe reads its small set of XML elements with a local-name scanner, not a full XML parser, since the vocabulary is controlled.
- Why: Simplicity.
- Cause: ours
- Test: Tests/Network/t_WSDiscoveryParse.m

### Q-C-0237: The Dock preference panel listens for changes made while it is open
- Area: Preferences
- Location: Workspace/Preferences/DesktopPref.m:102
- Behaviour: The Dock preference panel listens for changes made while it is open, by defaults or another tool, and reloads.
- Why: Settings may change elsewhere.
- Cause: ours
- Test: missing

### Q-C-0238: Items in the preference tabs are found by their contents
- Area: Preferences
- Location: Workspace/Preferences/DesktopPref.m:300
- Behaviour: Items in the preference tabs are found by their contents, not by index, so reordering the tabs in the interface file cannot send a setting to the wrong one.
- Why: Fragile index use.
- Cause: ours
- Test: missing

### Q-C-0239: The delay control sits indented under the switch that enables it
- Area: Preferences
- Location: Workspace/Preferences/SpringLoadingPref.m:79, Workspace/Preferences/SpringLoadingPref.m:84
- Behaviour: The delay control sits indented under the switch that enables it, and its label is sized to its text, so it is never cut off in any language.
- Why: Localisation.
- Cause: ours
- Test: missing

### Q-C-0240: Change notifications are posted only from the main thread
- Area: Thumbnails
- Location: Workspace/Thumbnailer/GWThumbnailer.m:203
- Behaviour: Change notifications are posted only from the main thread: the first post connects to the notification server, which takes a file lock and may start it; a worker doing that while the process exits leaves the lock behind, and every process of the user then fails to register names for 15 seconds.
- Why: Found as a real problem.
- Cause: gnustep
- Test: Tests/FSNode/t_GWThumbnailStore.m

### Q-C-0241: When Workspace itself moves
- Area: Thumbnails
- Location: Workspace/Thumbnailer/GWThumbnailer.m:315
- Behaviour: When Workspace itself moves, renames, trashes or deletes files, their thumbnail entries (and those inside a moved folder) are dropped at once; a copy costs only a stat.
- Why: Cheap cleanup.
- Cause: ours
- Test: Tests/FSNode/t_GWThumbnailStore.m

### Q-C-0242: At most one worker runs per folder
- Area: Thumbnails
- Location: Workspace/Thumbnailer/GWThumbnailer.m:476, Workspace/Thumbnailer/GWThumbnailer.m:500
- Behaviour: At most one worker runs per folder. A request for a busy folder is kept and runs when the worker is done, replacing an earlier pending request, since only the latest wish counts; a worker always reports its finish, so a folder is never left marked busy.
- Why: Make and remove must not interleave; a file created during a listing must still get a thumbnail.
- Cause: ours
- Test: Tests/FSNode/t_GWThumbnailStore.m

### Q-C-0243: A change in the shared view options applies to every column view at once
- Area: ViewOptions
- Location: Workspace/ViewOptions/GWViewOptionsModel.h:140
- Behaviour: A change in the shared view options applies to every column view at once and is kept in the defaults.
- Why: One source of truth.
- Cause: ours
- Test: Tests/ViewOptions/t_ViewOptionsModel.m

### Q-C-0244: Only the options of the kind of view shown are written to a folder's record
- Area: ViewOptions
- Location: Workspace/ViewOptions/GWViewOptionsModel.h:144, Workspace/ViewOptions/GWViewOptionsPanel.m:954
- Behaviour: Only the options of the kind of view shown are written to a folder's record; the view style is written only for "Always open in", and dropped otherwise, since without it Finder stops counting the view as chosen.
- Why: Finder semantics.
- Cause: finder-spec
- Test: Tests/ViewOptions/t_ViewOptionsModel.m

### Q-C-0245: A stored arrangement that the pop-up does not offer is treated
- Area: ViewOptions
- Location: Workspace/ViewOptions/GWViewOptionsModel.m:105
- Behaviour: A stored arrangement that the pop-up does not offer is treated as none.
- Why: Only offered values are valid.
- Cause: ours
- Test: Tests/ViewOptions/t_ViewOptionsModel.m

### Q-C-0246: The panel's place is stored
- Area: ViewOptions
- Location: Workspace/ViewOptions/GWViewOptionsModel.h:157
- Behaviour: The panel's place is stored as its upper-left corner in screen pixels plus its width in points, because the window system's frame autosave loses the theme border a little more each time the panel reopens.
- Why: Frame autosave drift.
- Cause: gnustep
- Test: Tests/ViewOptions/t_ViewOptionsModel.m

### Q-C-0247: There is one view options panel for the front viewer window
- Area: ViewOptions
- Location: Workspace/ViewOptions/GWViewOptionsPanel.h:7
- Behaviour: There is one view options panel for the front viewer window; changes apply at once and are kept in the folder's records, and the panel follows the front window.
- Why: Design.
- Cause: ours
- Test: Tests/ViewOptions/t_ViewOptionsPanelFits.m

### Q-C-0248: The panel shows whether the folder's records hold its settings
- Area: ViewOptions
- Location: Workspace/ViewOptions/GWViewOptionsPanel.h:17, Workspace/ViewOptions/GWViewOptionsPanel.m:916
- Behaviour: The panel shows whether the folder's records hold its settings (saved or unsaved). Moving to another window first flushes a pending write to the window the change was made in; before this, moving on only cancelled the pending write, so a change made just before was lost.
- Why: Lost-change bug.
- Cause: ours
- Test: Tests/ViewOptions/t_ViewOptionsPanelFits.m

### Q-C-0249: Changes are written to the folder's record 0.4 seconds after the last change
- Area: ViewOptions
- Location: Workspace/ViewOptions/GWViewOptionsPanel.m:24
- Behaviour: Changes are written to the folder's record 0.4 seconds after the last change, so dragging a slider writes once.
- Why: Writes per drag.
- Cause: ours
- Test: Tests/ViewOptions/t_ViewOptionsPanelFits.m

### Q-C-0250: The menu bar belongs to another application
- Area: ViewOptions
- Location: Workspace/ViewOptions/GWViewOptionsPanel.m:480, Workspace/ViewOptions/GWViewOptionsPanel.m:561
- Behaviour: The menu bar belongs to another application, so using a menu deactivates the panel and its window is not hidden on deactivation; while a menu is used the panel has no key window, and the window it acts on is the one that was main last.
- Why: Menu bar is in another process.
- Cause: menu
- Test: Tests/ViewOptions/t_ViewOptionsPanelFits.m

### Q-C-0251: Only the panel's width is user-adjustable
- Area: ViewOptions
- Location: Workspace/ViewOptions/GWViewOptionsPanel.m:482, Workspace/ViewOptions/GWViewOptionsPanel.m:796
- Behaviour: Only the panel's width is user-adjustable; the minimum width is given in pixels like the frame, scaled by the user-space scale factor.
- Why: Units differ between minimum size and frame.
- Cause: gnustep
- Test: Tests/ViewOptions/t_ViewOptionsPanelFits.m

### Q-C-0252: The cleanup that drops thumbnails for vanished or changed sources does file
- Area: Thumbnails
- Location: Workspace/Thumbnailer/GWThumbnailer.h:68
- Behaviour: The cleanup that drops thumbnails for vanished or changed sources does file I/O and runs off the main thread.
- Why: Responsiveness.
- Cause: ours
- Test: Tests/FSNode/t_GWThumbnailStore.m

## Summary

Cards: 252. Test missing: 45.

| Area | Cards | Test missing |
|---|---:|---:|
| ViewerWindow | 26 | 10 |
| Sidebar | 12 | 8 |
| Toolbar | 9 | 7 |
| PathBar | 1 | 0 |
| StatusBar | 1 | 0 |
| Spatial | 46 | 0 |
| Browsing | 7 | 2 |
| ViewOptions | 9 | 0 |
| Search | 18 | 2 |
| Network | 22 | 1 |
| Preferences | 3 | 3 |
| LookInside | 16 | 0 |
| ISOWrite | 13 | 7 |
| Dialogs | 12 | 2 |
| Thumbnails | 4 | 0 |
| History | 4 | 0 |
| Toolkit | 1 | 1 |
| Other | 48 | 2 |

| Cause | Cards |
|---|---:|
| ours | 137 |
| gnustep | 25 |
| wm | 15 |
| menu | 1 |
| x11 | 8 |
| finder-spec | 38 |
| os | 27 |
| unknown | 1 |
