# Quirk cards: FSNode, Operation, Inspector, DBKit, DSStore, context menus, Tools (A)

This file records the quirk cards for the product code in FSNode/, Operation/, Inspector/, DBKit/, DSStore/, CloudContextMenu/, GitContextMenu/ and Tools/ (excluding Tools/uitest, Tools/mac-* and the Python and shell helpers). Cards are prose only, by the clean-room rule: each behaviour and reason is paraphrased from comments and the code around them, and no code, pseudo-code or comment text is copied. Locations (file:line) are for spec writers only. Method: all comment blocks in scope were extracted by script and screened by keyword (about 1,300 candidates); license headers, API-only doc comments, layout constants and build-flag notes were dropped, and rules stated in several places were merged into one card. Test field: a Tests/ file is named when it mentions a distinctive identifier of the card; this is a name-level pointer, not proof that the behaviour is pinned. "unverified" means the card's key is too generic to search for, and needs a manual check.

### Q-A-0001: Cloud daemon reachable only on localhost with stored credentials
- Area: Other
- Location: CloudContextMenu/CloudRCClient.h:7
- Behaviour: The rclone remote-control daemon is reached only on localhost and only with the user and password that Sharing stored; no other host or user is accepted.
- Why: The daemon can mount and read or write remote storage, so it must not be an open service.
- Cause: ours
- Test: Tests/CloudContextMenu/t_CloudRCClient.m (identifier match only)

### Q-A-0002: Cloud password passed by environment, not arguments
- Area: Other
- Location: CloudContextMenu/CloudContextMenu.m:118
- Behaviour: The rclone password reaches the child process through its environment, never as a command-line argument.
- Why: Arguments are visible to other users in the process list.
- Cause: ours
- Test: Tests/CloudContextMenu/t_CloudContextMenu.m (identifier match only)

### Q-A-0003: Cloud menu queries the daemon while it is built
- Area: Performance
- Location: CloudContextMenu/CloudContextMenu.m:181
- Behaviour: The context menu asks the local daemon what storages exist while the menu is built, not later.
- Why: The daemon answers in milliseconds, so the synchronous query is acceptable there and avoids a menu that changes after opening.
- Cause: ours
- Test: Tests/CloudContextMenu/t_CloudContextMenu.m (identifier match only)

### Q-A-0004: Dialogs never started from inside menu tracking (GNUstep hang)
- Area: Toolkit
- Location: CloudContextMenu/CloudContextMenu.m:281,CloudContextMenu/CloudContextMenu.m:366
- Behaviour: Dialogs and modal sessions are started only after the context menu has finished tracking, never from inside its tracking loop.
- Why: A modal session started from inside that loop can hang or crash GNUstep.
- Cause: gnustep
- Test: Tests/CloudContextMenu/t_CloudContextMenu.m (identifier match only)

### Q-A-0005: Alert text with paths or server text is never a format string
- Area: Other
- Location: CloudContextMenu/CloudContextMenu.m:299,Operation/FileOpInfo.m:718,FSNode/FSNFunctions.m:1406
- Behaviour: Text that contains paths or a server's message is always passed as an argument to an alert, never used as a format string.
- Why: A "%" in a name or server message would otherwise be read as a format directive.
- Cause: ours
- Test: Tests/Workspace/t_AlertMessagesAreNotFormats.m (identifier match only)

### Q-A-0006: Cloud mount runs in background; rclone mount cannot be stopped
- Area: Other
- Location: CloudContextMenu/CloudContextMenu.m:348,CloudContextMenu/CloudContextMenu.m:358,CloudContextMenu/CloudContextMenu.m:366
- Behaviour: Mounting a cloud storage runs in the background and is shown in the progress panel that Copy also uses; the Stop button is enabled only for sign-in rows, because the rclone mount cannot be stopped half way.
- Why: Reaching a server can take a long time, and rclone offers no clean way to abort a mount in progress.
- Cause: unknown
- Test: Tests/CloudContextMenu/t_CloudContextMenu.m (identifier match only)

### Q-A-0007: Unreachable cloud storage kept only when the user confirms
- Area: Other
- Location: CloudContextMenu/CloudContextMenu.m:531
- Behaviour: A storage that cannot be reached when added is kept only if the user confirms, because the server may just be offline for now.
- Why: Silently dropping a configured storage would lose the user's settings.
- Cause: ours
- Test: Tests/CloudContextMenu/t_CloudContextMenu.m (identifier match only)

### Q-A-0008: Cloud sign-in fields validated before the browser opens
- Area: Other
- Location: CloudContextMenu/CloudContextMenu.m:561
- Behaviour: The required fields are validated before the sign-in browser opens.
- Why: A browser sign-in must not be wasted on input that the storage cannot use.
- Cause: ours
- Test: Tests/CloudContextMenu/t_CloudContextMenu.m (identifier match only)

### Q-A-0009: rclone 1.60 dot-folder on Windows shares; kinds gated by version
- Area: Other
- Location: CloudContextMenu/CloudRCClient.m:24
- Behaviour: rclone 1.60 creates a folder named with a full-width dot at the top of each Windows share it uploads into; 1.61 does not. Kinds that need the fix are offered only with a rclone version that handles them.
- Why: The folder appears in the user's share, so the installed rclone version decides which kinds are offered.
- Cause: unknown
- Test: Tests/CloudContextMenu/t_CloudRCClient.m (identifier match only)

### Q-A-0010: Storage tops need a folder parameter for rclone uploads
- Area: Other
- Location: CloudContextMenu/CloudRCClient.m:54,CloudContextMenu/CloudRCClient.h:32
- Behaviour: Some storage kinds (a Windows share, an S3 or Backblaze B2 bucket) need a folder below the server that the storage keeps in its own settings, because rclone has no setting for it; the top of such a storage cannot hold files, so the server must be given the folder.
- Why: Without a folder below the top, copies would stay in rclone's cache and never reach the server.
- Cause: unknown
- Test: Tests/CloudContextMenu/t_CloudRCClient.m (identifier match only)

### Q-A-0011: Server string accepts host, host:port/folder, URL and UNC forms
- Area: Other
- Location: CloudContextMenu/CloudRCClient.m:121
- Behaviour: A server may be given as a host, a host with port and folder, a URL-style address, or a Windows UNC path; all four are split into host, port and folder.
- Why: Windows users write UNC paths, and the form is not otherwise recognised.
- Cause: os
- Test: Tests/CloudContextMenu/t_CloudRCClient.m (identifier match only)

### Q-A-0012: Windows domain precedes user name (DOMAIN backslash user)
- Area: Other
- Location: CloudContextMenu/CloudRCClient.m:227
- Behaviour: On a Windows share the domain is written before the user name (DOMAIN then backslash then user), and that prefix is split off the user.
- Why: Windows writes the domain first, so the user name would otherwise carry it.
- Cause: os
- Test: Tests/CloudContextMenu/t_CloudRCClient.m (identifier match only)

### Q-A-0013: rclone sign-in settings base64-encoded without padding
- Area: Other
- Location: CloudContextMenu/CloudSignIn.m:17
- Behaviour: Sign-in settings are passed to rclone as base64 without padding.
- Why: This is the encoding rclone expects.
- Cause: unknown
- Test: Tests/CloudContextMenu/t_CloudContextMenu.m (identifier match only)

### Q-A-0014: Background tool relaunches itself detached as daemon
- Area: Other
- Location: DBKit/DBKDaemon.h:17
- Behaviour: A background tool that is also a daemon relaunches itself detached and exits; the daemon serves one instance of its class from the run loop and exits if that instance cannot be created.
- Why: The caller that starts the tool must not wait for it.
- Cause: ours
- Test: Tests/DBKit/t_DBKDaemon.m (identifier match only)

### Q-A-0015: Daemon connection waits at most four seconds
- Area: Performance
- Location: DBKit/DBKDaemon.h:24
- Behaviour: Connecting to a daemon that is not running launches the tool and waits at most four seconds; when it does not come up the connection returns nil.
- Why: A bounded wait keeps the caller responsive when the tool is missing or broken.
- Cause: ours
- Test: Tests/DBKit/t_DBKDaemon.m (identifier match only)

### Q-A-0016: Records buffered and written in offset order
- Area: Performance
- Location: DBKit/DBKRecordsFile.h:12
- Behaviour: Records are buffered and written to the file in offset order, once the buffer is full.
- Why: Scattered small writes are slow; sorted writes are cheaper. DBKit is being replaced (see PLAN section 10).
- Cause: ours
- Test: Tests/DBKit/t_DBKRecordsFile.m (identifier match only)

### Q-A-0017: .DS_Store root buddy block lives at file offset 0x1000
- Area: Metadata
- Location: DSStore/DSBuddyAllocator.m:186
- Behaviour: The buddy allocator's root block is block 0 at file offset 0x1000 (a 2048-byte block); the root is always reserved there and the store's other blocks follow it.
- Why: Finder rejects a .DS_Store whose root block lies anywhere else.
- Cause: finder-spec
- Test: Tests/DSStore/t_DSStoreCrafted.m (identifier match only)

### Q-A-0018: .DS_Store first allocation must land at offset 0x40
- Area: Metadata
- Location: DSStore/DSBuddyAllocator.m:206
- Behaviour: The first allocation (the superblock record, about 20 bytes) must land at file offset 0x40, so the smallest bucket is seeded at 0x40 and not at 0x20.
- Why: Finder expects the superblock record at that offset.
- Cause: finder-spec
- Test: Tests/DSStore/t_DSStoreCrafted.m (identifier match only)

### Q-A-0019: .DS_Store header trailer kept for layout parity
- Area: Metadata
- Location: DSStore/DSBuddyAllocator.h:30,DSStore/DSBuddyAllocator.m:27
- Behaviour: The 16-byte header trailer after the superblock is written with fixed content that Finder ignores; it is kept so the allocator layout stays as the reference writes it.
- Why: Keeps the file layout identical to what Finder produces.
- Cause: finder-spec
- Test: Tests/DSStore/t_DSStoreCrafted.m (identifier match only)

### Q-A-0020: .DS_Store B-tree nodes sized to content, not padded pages
- Area: Metadata
- Location: DSStore/DSStore.m:483,DSStore/DSStore.m:509
- Behaviour: Each B-tree node is allocated at its real content size (rounded to a buddy block, minimum 256 bytes), not padded to a fixed page size. Blocks are handed out to the levels in the order the levels are written.
- Why: Finder rejects files whose nodes are padded out to 8 KiB blocks.
- Cause: finder-spec
- Test: unverified (no distinctive identifier)

### Q-A-0021: .DS_Store superblock levels field is depth minus one
- Area: Metadata
- Location: DSStore/DSStore.m:563
- Behaviour: The superblock's level count is the number of internal levels, that is tree depth minus one, so a leaf-only tree records zero.
- Why: Finder rejects the file when this is off by one.
- Cause: finder-spec
- Test: unverified (no distinctive identifier)

### Q-A-0022: .DS_Store internal node rightmost child lives in next-node word
- Area: Metadata
- Location: DSStore/DSStore.m:325,DSStore/DSStore.m:525
- Behaviour: In an internal node the rightmost child is stored in the node's own next-node word and not as a sibling; each pivot record is preceded by the block number of its left child.
- Why: This is the layout the reference writer uses and Finder reads.
- Cause: finder-spec
- Test: unverified (no distinctive identifier)

### Q-A-0023: .DS_Store oversized record gets its own node (Finder acceptance open)
- Area: Metadata
- Location: DSStore/DSStore.m:443
- Behaviour: A record larger than a page gets a node of its own instead of being split out of the tree, so a save never drops it. Whether Finder accepts such an oversized node is not known.
- Why: Splitting before the record used to leave it out silently.
- Cause: finder-spec
- Test: unverified (no distinctive identifier)

### Q-A-0024: .DS_Store superblock node count must still be read
- Area: Metadata
- Location: DSStore/DSStore.m:177
- Behaviour: The superblock's node count is read even though it is unused.
- Why: Reading skips advance the read position, and every later field would be misread.
- Cause: finder-spec
- Test: unverified (no distinctive identifier)

### Q-A-0025: .DS_Store load bounded against corrupt counts and cycles
- Area: Metadata
- Location: DSStore/DSStore.m:138,DSStore/DSStore.m:198,DSStore/DSStore.m:214,DSStore/DSStore.h:107
- Behaviour: Loading a corrupt store is bounded: an entry count cannot run past its block, and a child or sibling link that revisits a block on the current path aborts the load instead of recursing.
- Why: A hostile or damaged file would otherwise overflow the stack.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0026: .DS_Store write failure reported so settings are kept
- Area: Metadata
- Location: DSStore/DSStore.m:581
- Behaviour: A store that cannot be written reports failure so that the caller keeps its settings in the volume cache.
- Why: Silently losing view settings is the failure to avoid.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0027: .DS_Store entry index built lazily and dropped on change
- Area: Performance
- Location: DSStore/DSStore.h:100
- Behaviour: Entries are looked up through an index built on the first lookup and dropped on any change except setting an entry.
- Why: Without the index, writing a folder of thousands of icons scanned the entry list once per icon.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0028: .DS_Store replaced record found by identity, not comparison
- Area: Performance
- Location: DSStore/DSStore.m:622
- Behaviour: A replaced record is found by identity, not by comparing every entry.
- Why: Setting thousands of icon positions was slow when each record was compared against all others.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0029: .DS_Store records immutable; changed values copied
- Area: Metadata
- Location: DSStore/DSStore.m:1031
- Behaviour: Records read from a store are immutable; a changed column value is written to a copy and a visible column is added when the store has none.
- Why: Shared records must not change under other holders.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0030: .DS_Store icon positions: top-left centre, y flipped by view height
- Area: Metadata
- Location: DSStore/DSStore.m:1275,DSStore/DSStore.m:1285,DSStore/DSStore.h:246,FSNode/FSNFunctions.h:402
- Behaviour: Icon positions are stored as icon centres with a top-left origin; GNUstep views use a bottom-left origin, so the y value is flipped using the view height. The icon-height argument is accepted for API compatibility and ignored.
- Why: Icon centres do not need the icon size to convert.
- Cause: finder-spec
- Test: unverified (no distinctive identifier)

### Q-A-0031: .DS_Store edits preserve bytes and keys Workspace does not own
- Area: Metadata
- Location: DSStore/DSStoreEntry.h:68
- Behaviour: When editing an existing record, only the fields Workspace owns change; every other byte and key is carried forward unchanged.
- Why: Workspace must be a cooperative editor so that settings written by other tools survive.
- Cause: ours
- Test: Tests/DSStore/t_DSStoreBackgroundPicture.m (identifier match only)

### Q-A-0032: .DS_Store placeholder for the extended field is incomplete
- Area: Metadata
- Location: DSStore/DSStoreEntry.m:226
- Behaviour: The placeholder record for the extended field is written as eight zero bytes, although the native record has more structure there.
- Why: Known gap: Finder accepts the placeholder, but the native content is not reproduced.
- Cause: finder-spec
- Test: Tests/DSStore/t_DSStoreBackgroundPicture.m (identifier match only)

### Q-A-0033: .DS_Store list-view columns array order and visibility
- Area: Metadata
- Location: DSStore/DSStoreEntry.m:380,DSStore/DSStoreEntry.m:631
- Behaviour: The list-view column array lists every column with a visibility, in the dictionary's order, then columns given only a width as visible.
- Why: The column order is part of what Finder reads back.
- Cause: finder-spec
- Test: Tests/DSStore/t_DSStoreBackgroundPicture.m (identifier match only)

### Q-A-0034: .DS_Store comment edit touches only the comment record
- Area: Metadata
- Location: DSStore/DSStore.h:220
- Behaviour: Setting a comment touches only the comment record of the item in its parent folder's store; positions and view settings are kept.
- Why: Finder stores the comment there, and other records must survive a comment edit.
- Cause: finder-spec
- Test: Tests/DSStore/t_DSStoreFullNode.m (identifier match only)

### Q-A-0035: .DS_Store window geometry: bwsp plist versus fwi0 record
- Area: Metadata
- Location: DSStore/DSStore.h:209
- Behaviour: Browser windows store their frame in the binary bwsp plist (bounds and sidebar width); legacy and spatial windows use the 16-byte fwi0 record (top, left, bottom, right, view style, flags).
- Why: These are the two window-geometry records Finder uses.
- Cause: finder-spec
- Test: unverified (no distinctive identifier)

### Q-A-0036: OpenBSD endian macros undefined before local byte swaps
- Area: Other
- Location: DSStore/DSStoreCodecs.m:9
- Behaviour: The byte-swap helpers undefine the system macros of the same names before defining their own.
- Why: On OpenBSD the system endian header defines them as macros, which would break the local definitions.
- Cause: os
- Test: missing

### Q-A-0037: Path tree first-component filter for event subtrees
- Area: Operations
- Location: DBKit/DBKPathsTree.m:369
- Behaviour: A path tree answers whether the first component of a path is inserted, which is how events deeper than an inserted path are filtered.
- Why: Filtering by the first component keeps deeper events within the allowed subtree.
- Cause: ours
- Test: Tests/DBKit/t_DBKIndexingDefaults.m (identifier match only)

### Q-A-0038: Path containment checked at separator boundaries only
- Area: Other
- Location: Tools/ddbd/DDBMDStorage.m:27,FSNode/FSNFunctions.m:256
- Behaviour: A path is inside a storage or folder only when the name ends at a separator; a sibling whose name starts with the same text is not inside.
- Why: A prefix check without a separator lets "/Users/foobar" count as inside "/Users/foo".
- Cause: ours
- Test: missing

### Q-A-0039: ddbd file updates applied one at a time in order on a thread
- Area: Other
- Location: Tools/ddbd/DDBUpdateQueue.h:8,Tools/ddbd/ddbd.m:42
- Behaviour: File updates are applied one at a time in the order they were added, on a thread of their own, so the caller is not kept waiting.
- Why: The order of file operations must be kept; the caller must not block on them.
- Cause: ours
- Test: Tests/Tools/t_DDBUpdateQueue.m (identifier match only)

### Q-A-0040: Git modal dialogs deferred and built as custom windows on GNUstep
- Area: Other
- Location: GitContextMenu/GitContextMenu.m:357,GitContextMenu/GitContextMenu.m:674,GitContextMenu/GitContextMenu.h:12
- Behaviour: Dialogs are deferred off the context menu's own modal loop; custom modal dialogs are built as windows because NSAlert has no accessory view on GNUstep, and each is taken off screen once its modal session ends.
- Why: A nested modal run from inside the menu loop can deadlock or crash GNUstep; the window must disappear even if the pool does not drain.
- Cause: gnustep
- Test: unverified (no distinctive identifier)

### Q-A-0041: Git output drained concurrently; reading after exit deadlocks
- Area: Other
- Location: GitContextMenu/GitContextMenu.m:1122,GitContextMenu/GitContextMenu.m:1187,GitContextMenu/GitContextMenu.m:1222
- Behaviour: Git output is drained by a background reader while the command runs, never read only after the process has exited.
- Why: Reading only after exit deadlocks once output exceeds the pipe buffer and hangs the main thread.
- Cause: ours
- Test: missing

### Q-A-0042: Git reader hands bytes to main thread; no notification-centre use
- Area: Other
- Location: GitContextMenu/GitContextMenu.m:1187,GitContextMenu/GitContextMenu.m:1254,GitContextMenu/GitContextMenu.h:32
- Behaviour: The reader thread does not use the notification centre; it hands the bytes back to the main thread by a direct call, and all access to the pending-task table happens on the main thread under a lock.
- Why: GNUstep posts notifications from a background read thread, which led to crashes when the observer was removed on that thread.
- Cause: gnustep
- Test: missing

### Q-A-0043: Running git tasks retained until they terminate
- Area: Other
- Location: GitContextMenu/GitContextMenu.m:588,GitContextMenu/GitContextMenu.h:39
- Behaviour: A running git task is retained by the app until it terminates.
- Why: Releasing the last reference while the child runs makes GNUstep crash on the child's exit notification.
- Cause: gnustep
- Test: missing

### Q-A-0044: Git task retained before leaving the pending table
- Area: Other
- Location: GitContextMenu/GitContextMenu.m:1275
- Behaviour: Objects needed after a task finishes are retained before the task is removed from the pending table.
- Why: Removing the entry frees them, and touching them afterwards is a use-after-free.
- Cause: ours
- Test: missing

### Q-A-0045: Git run has a 60-second watchdog
- Area: Other
- Location: GitContextMenu/GitContextMenu.m:21,GitContextMenu/GitContextMenu.m:1333
- Behaviour: Every git run has a 60-second ceiling; a watchdog ends a run that hangs, for example while waiting for a credential prompt.
- Why: A hung git must not freeze the user interface.
- Cause: ours
- Test: missing

### Q-A-0046: Git badge recomputation debounced to 200 ms
- Area: Performance
- Location: GitContextMenu/GitContextMenu.m:14,GitContextMenu/GitContextMenu.m:1896,GitContextMenu/GitContextMenu.h:93
- Behaviour: Badge recomputation is debounced: a repository's timer restarts on each file-system event and the git run happens 200 ms after the last one.
- Why: A build that changes many files should cost one git run, not one per event.
- Cause: ours
- Test: missing

### Q-A-0047: Git badge computed by one worker, never in parallel
- Area: Performance
- Location: GitContextMenu/GitContextMenu.m:1988
- Behaviour: A single worker thread computes badges one repository at a time, so git processes never run in parallel.
- Why: Parallel git runs multiply the load on the machine.
- Cause: ours
- Test: missing

### Q-A-0048: Own git runs stamped so their .git watch events are ignored
- Area: Other
- Location: GitContextMenu/GitContextMenu.h:106,GitContextMenu/GitContextMenu.m:2021
- Behaviour: Before running git for a repository, the time is stamped; watch events that arrive shortly after are ignored because git itself rewrites the index.
- Why: Without this, a badge computation would trigger its own watch event and recompute forever.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0049: Git untracked count stops at the display limit
- Area: Performance
- Location: GitContextMenu/GitContextMenu.m:1698
- Behaviour: Untracked and changed paths are counted as a stream and git is stopped once the limit is reached.
- Why: The badge shows "99+" at most, and a checkout with millions of untracked files must not be listed in full.
- Cause: ours
- Test: missing

### Q-A-0050: Badge count tri-state; notify only on real change
- Area: Other
- Location: GitContextMenu/GitContextMenu.m:1846,GitContextMenu/GitContextMenu.m:2013
- Behaviour: A badge count is tri-state: a cached number, zero for a clean repository, or minus one while a computation is pending. Subscribers are notified only when the value actually changes.
- Why: Icons show nothing until the value is known, and unchanged counts must not cause redraws.
- Cause: ours
- Test: Tests/FSNodeDisplay/t_FSNIconBadgeRelay.m (identifier match only)

### Q-A-0051: Badge invalidated after a successful git mutation
- Area: Other
- Location: GitContextMenu/GitContextMenu.m:1406,GitContextMenu/GitContextMenu.m:2067
- Behaviour: After a successful git operation the cached badge is dropped; the icon keeps the old number until the debounced recomputation returns.
- Why: Repository state changed, so the number is stale, but clearing it would blank the icon.
- Cause: ours
- Test: missing

### Q-A-0052: Git watches only repo root and .git, not the working tree
- Area: Performance
- Location: GitContextMenu/GitContextMenu.m:2413,GitContextMenu/GitContextMenu.h:58
- Behaviour: Only the repository root and its .git directory are watched, not the working tree.
- Why: A large checkout has tens of thousands of folders, and watching them made opening a folder of checkouts slow.
- Cause: ours
- Test: Tests/GitContextMenu/t_GitWatchSet.m (identifier match only)

### Q-A-0053: Git watches kept briefly across view switches
- Area: Performance
- Location: GitContextMenu/GitContextMenu.m:2127,GitContextMenu/GitContextMenu.m:2162
- Behaviour: Watches on a repository stay for a while after its last icon goes, so that switching views does not drop and re-create every watch.
- Why: Re-creating every watch on each view switch was slow.
- Cause: ours
- Test: Tests/GitContextMenu/t_GitWatchSet.m (identifier match only)

### Q-A-0054: fswatcher proxy calls on the main thread, deferred to next run loop pass
- Area: Toolkit
- Location: GitContextMenu/GitContextMenu.m:2289,GitContextMenu/GitContextMenu.m:2371,GitContextMenu/GitContextMenu.m:2477
- Behaviour: All calls to the shared file-watcher service happen on the main thread, and a watch request is deferred to the next run-loop pass.
- Why: GNUstep distributed-object proxies are thread-affine; a synchronous call under the watch lock let a nested icon lifecycle re-enter and deadlock.
- Cause: gnustep
- Test: Tests/GitContextMenu/t_GitWatcherConnection.m (identifier match only)

### Q-A-0055: Prefer the SYSTEM-domain fswatcher build on the BSDs
- Area: Platform/X11
- Location: GitContextMenu/GitContextMenu.m:2302
- Behaviour: The system-domain file watcher is preferred over a path lookup, because on the BSDs it is the build that carries the kqueue backend.
- Why: A different watcher binary on the path may lack the backend needed on the BSDs.
- Cause: os
- Test: Tests/GitContextMenu/t_GitWatcherConnection.m (identifier match only)

### Q-A-0056: Git binary located by search; missing git reported, not fatal
- Area: Other
- Location: GitContextMenu/GitContextMenu.m:1003
- Behaviour: The git binary is located by searching, not assumed at a fixed path; a missing git is reported in the output window and never crashes.
- Why: Git is not at /usr/bin on every platform.
- Cause: ours
- Test: Tests/GitContextMenu/t_GitWatchSet.m (identifier match only)

### Q-A-0057: Git output window references cleared on close
- Area: Other
- Location: GitContextMenu/GitContextMenu.m:1519,GitContextMenu/GitContextMenu.m:1554
- Behaviour: The output window's references are cleared when it closes, so a later display builds a fresh window instead of touching a freed one.
- Why: The window is released on close by default, and stale references would dangle.
- Cause: ours
- Test: missing

### Q-A-0058: Git output decoded as Latin-1 when not UTF-8
- Area: Other
- Location: GitContextMenu/GitContextMenu.m:1493
- Behaviour: Output that is not valid UTF-8 is decoded as Latin-1, so the text view never receives nil.
- Why: Binary-ish output must still show.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0059: Branch choice offered as a drop-down of existing branches
- Area: Other
- Location: GitContextMenu/GitContextMenu.m:437
- Behaviour: The branch choice is a drop-down of existing branches; free text is used only when the branches cannot be listed.
- Why: Users cannot mistype a branch name.
- Cause: ours
- Test: missing

### Q-A-0060: Threads used directly, not libdispatch, in the file operation executor
- Area: Other
- Location: Operation/FileOpInfo.m:631
- Behaviour: Threads are started directly rather than through libdispatch, because GNUstep's libdispatch is not dependable on every system; the executor runs its connection's run loop for the whole operation.
- Why: Dispatch queues were unreliable on some systems.
- Cause: gnustep
- Test: missing

### Q-A-0061: Connection's last reference never dropped on the executor thread
- Area: Toolkit
- Location: Operation/FileOpInfo.m:618
- Behaviour: The last reference to a connection must not be dropped on the executor thread, or the connection withdraws from a run loop that is being polled.
- Why: A connection deallocated on the wrong thread crashes the run loop.
- Cause: gnustep
- Test: unverified (no distinctive identifier)

### Q-A-0062: Conflict panel built custom (five choices, Apply to All)
- Area: Toolkit
- Location: Operation/GWConflictPanel.h:12
- Behaviour: Conflict questions use a custom panel, because the three-button alert cannot show five choices and an Apply to All checkbox, and GNUstep's NSAlert has no accessory view.
- Why: The alert APIs cannot express the choices.
- Cause: gnustep
- Test: missing

### Q-A-0063: Locked means user-immutable flag; per-platform mechanism
- Area: Inspector
- Location: Inspector/FinderInfoLocker.h:21,Inspector/FinderInfoLocker.m:212,Inspector/FinderInfoLocker.m:248
- Behaviour: The Locked flag is the user-immutable flag. On BSD it is set directly; on Linux it needs a privileged change, so the application re-runs its own binary under sudo; Windows has neither and refuses Locked.
- Why: Only the owner-level flag Finder shows as Locked is meant; the mechanism differs per platform.
- Cause: os
- Test: Tests/Inspector/t_FinderInfoLocker.m (identifier match only)

### Q-A-0064: Privileged immutable-flag helper refuses links and foreign files
- Area: Inspector
- Location: Inspector/FinderInfoLocker.h:31,Inspector/FinderInfoLocker.m:63,Inspector/FinderInfoLocker.m:67
- Behaviour: The privileged helper refuses relative paths, symlinks, anything but regular files and folders, and files the invoking user does not own; it opens the file once and changes the descriptor, so the checked file is the one changed.
- Why: A path swapped between check and change must not redirect the root action.
- Cause: ours
- Test: Tests/Inspector/t_FinderInfoLocker.m (identifier match only)

### Q-A-0065: Folder Info has no type or stationery; folder icon kept in Icon file
- Area: Inspector
- Location: Inspector/FinderInfoModel.h:55,Inspector/FinderInfoModel.m:24,Inspector/InfoWindow.m:361
- Behaviour: Folders have no type, creator or stationery settings; their custom icon is kept in a file named Icon with a carriage return; for folders the field shows a window rectangle.
- Why: Finder stores folder data in those places, and type fields do not apply.
- Cause: finder-spec
- Test: Tests/Inspector/t_FinderInfoModel.m (identifier match only)

### Q-A-0066: Comment written to xattr and to the parent store record
- Area: Metadata
- Location: Inspector/FinderInfoModel.m:216
- Behaviour: A comment is written twice: as the extended attribute and as the item's comment record in the parent folder's store.
- Why: Finder shows a comment only when the folder store has the record.
- Cause: finder-spec
- Test: missing

### Q-A-0067: Locked file unlocked for attribute writes, then locked again
- Area: Inspector
- Location: Inspector/FinderInfoModel.m:245
- Behaviour: A file that is locked is unlocked for the write of its extended attributes and locked again afterwards.
- Why: Locked files refuse attribute writes.
- Cause: os
- Test: missing

### Q-A-0068: Unix facts from lstat; unknown values left out, never guessed
- Area: Inspector
- Location: Inspector/InfoModel.h:107,Inspector/InfoWindow.m:603
- Behaviour: Unix facts come from lstat; a value the system does not know is left out of the window, never guessed.
- Why: Showing a guessed value would be wrong data.
- Cause: ours
- Test: Tests/Inspector/t_InfoModelUnix.m (identifier match only)

### Q-A-0069: ACL section disabled by compile condition; libacl not linked
- Area: Inspector
- Location: Inspector/InfoModel.h:57,Inspector/InfoModel.h:59
- Behaviour: The ACL part of the Info window is compiled out by a disabled condition: the code stays, no ACL control appears and libacl is not linked until the part is reworked.
- Why: The ACL code is not finished; enabling it needs the library and the rework.
- Cause: ours
- Test: Tests/Inspector/t_InfoModelUnix.m (identifier match only)

### Q-A-0070: Unix-only Info facts compiled out on Windows
- Area: Other
- Location: Inspector/InfoModel.h:51
- Behaviour: Unix-only facts (lstat values, special bits, octal mode) are compiled out on Windows.
- Why: Windows has no such facts.
- Cause: os
- Test: missing

### Q-A-0071: File-system type names mapped between Linux and BSDs
- Area: Inspector
- Location: Inspector/InfoModel.m:113
- Behaviour: File system type names are mapped between platforms: vfat on Linux is msdosfs on the BSDs; iso9660 is cd9660.
- Why: The same file system has different names per system.
- Cause: os
- Test: missing

### Q-A-0072: Write-only drop box keeps the ability to receive files
- Area: Inspector
- Location: Inspector/InfoModel.m:171
- Behaviour: A drop box (write-only folder) still lets files be put in it when its permissions are changed.
- Why: Changing the mode bits must not remove the ability to add files.
- Cause: ours
- Test: missing

### Q-A-0073: Birth time shown only where the system records one
- Area: Inspector
- Location: Inspector/InfoModel.m:253
- Behaviour: The birth time is shown only where the system records one: FreeBSD, and statx on Linux where the file system keeps it.
- Why: stat on Linux returns no birth time; OpenBSD and DragonFly do not expose it.
- Cause: os
- Test: unverified (no distinctive identifier)

### Q-A-0074: Over-long path buffer refused rather than shown truncated
- Area: Inspector
- Location: Inspector/InfoModel.m:280
- Behaviour: A path that fills the whole buffer is refused rather than shown, because it may be truncated.
- Why: A cut-off target would show a wrong path.
- Cause: ours
- Test: missing

### Q-A-0075: Link facts taken with lstat, not GNUstep attributes call
- Area: Inspector
- Location: Inspector/InfoModel.m:313
- Behaviour: GNUstep's attributesOfItemAtPath follows symbolic links, so link facts are taken with lstat instead.
- Why: The Info window must describe the link itself.
- Cause: gnustep
- Test: Tests/Finder/t_FModuleContentsSearch.m (identifier match only)

### Q-A-0076: ACL type per file system: NFSv4 on ZFS, POSIX elsewhere
- Area: Inspector
- Location: Inspector/InfoModel.m:476,Inspector/InfoModel.m:567
- Behaviour: On FreeBSD a ZFS file system takes NFSv4 ACLs, and everything else POSIX.1e access ACLs; the ACL is validated against the file on FreeBSD only. Linux has only the POSIX type.
- Why: Each system stores and validates ACLs differently.
- Cause: os
- Test: missing

### Q-A-0077: Symbolic links have no ACL of their own
- Area: Inspector
- Location: Inspector/InfoModel.m:496
- Behaviour: An ACL is read through the file, which follows links, so a symbolic link has no ACL of its own to read.
- Why: The link's own ACL does not exist.
- Cause: os
- Test: Tests/Inspector/t_InfoModelUnix.m (identifier match only)

### Q-A-0078: Link permissions not editable (chmod follows the link)
- Area: Inspector
- Location: Inspector/InfoWindow.m:965
- Behaviour: Permissions of a symbolic link are not editable, because chmod on a link changes its target.
- Why: Editing would change the wrong object.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0079: ACL changes applied on request only
- Area: Inspector
- Location: Inspector/InfoWindow.m:583
- Behaviour: ACL changes are applied on request, never while the text is being typed.
- Why: A half-typed entry must never reach the file.
- Cause: ours
- Test: missing

### Q-A-0080: Folder size walked in background; window freed on main thread
- Area: Performance
- Location: Inspector/InfoWindow.m:1117,Inspector/SummaryInfoModel.h:46,Inspector/SummaryInfoModel.m:170
- Behaviour: Folder sizes are walked in the background, and the window is released on the main thread, never on the worker.
- Why: A deep tree takes long, and an AppKit window must not be freed on a worker thread.
- Cause: ours
- Test: Tests/Inspector/t_SummaryInfoModel.m (identifier match only)

### Q-A-0081: Summed sizes count regular files only, links not followed
- Area: Inspector
- Location: Inspector/SummaryInfoModel.m:53
- Behaviour: Summed sizes count regular files only; links are not followed, so a link into another volume does not count that volume.
- Why: Following links would count whole other volumes.
- Cause: ours
- Test: missing

### Q-A-0082: Labels from Info window use the single labelling writer
- Area: Inspector
- Location: Inspector/SummaryInfoModel.h:51
- Behaviour: A label applied from the Info window goes through the single labelling writer, so open viewers refresh too.
- Why: Otherwise open viewers would keep showing the old label.
- Cause: ours
- Test: Tests/Inspector/t_SummaryInfoModel.m (identifier match only)

### Q-A-0083: Name field shows the on-disk name, extension included
- Area: Inspector
- Location: Inspector/InfoWindow.m:1278
- Behaviour: The Name field shows the file name as it is on disk, extension included and not translated; a disk's name is its label.
- Why: Renaming must use the real name.
- Cause: ours
- Test: missing

### Q-A-0084: Info contents preview rebuilt only when content changed
- Area: Inspector
- Location: Inspector/InfoWindow.m:425
- Behaviour: The contents preview is rebuilt only when the item or its contents changed.
- Why: Rebuilding it on every refresh is wasteful.
- Cause: ours
- Test: missing

### Q-A-0085: Info section keys in defaults stay English
- Area: Inspector
- Location: Inspector/InfoWindow.m:20
- Behaviour: Section keys in the defaults are the English titles, independent of the displayed translation.
- Why: The defaults must not change when the language changes.
- Cause: ours
- Test: missing

### Q-A-0086: Kernel file-to-file copy only on Linux
- Area: Operations
- Location: Operation/GWFileDataCopier.m:131
- Behaviour: Sending data from one file to another in the kernel is used only on Linux; the BSDs use it only for sockets.
- Why: The BSDs do not support file-to-file send.
- Cause: os
- Test: unverified (no distinctive identifier)

### Q-A-0087: Kernel copy fallback only on unsupported-operation errors
- Area: Operations
- Location: Operation/GWFileDataCopier.m:93,Operation/GWFileDataCopier.m:131
- Behaviour: Kernel-side copy is tried first; when the kernel says it cannot copy between these files at all, the plain read and write loop is used. Other errors are retried the plain way once.
- Why: Only the errors meaning unsupported should fall back; I/O or space errors deserve a real retry.
- Cause: os
- Test: unverified (no distinctive identifier)

### Q-A-0088: BSD copies use whole-file fsync, not range sync
- Area: Operations
- Location: Operation/GWFileDataCopier.m:188,Operation/GWFileDataCopier.m:218
- Behaviour: There is no range sync on the BSDs; a whole-file fsync is used instead, and windows written earlier are already clean.
- Why: Only whole-file flushing exists there.
- Cause: os
- Test: unverified (no distinctive identifier)

### Q-A-0089: Copied pages dropped from page cache after writing
- Area: Performance
- Location: Operation/GWFileDataCopier.m:200
- Behaviour: After a copy's data has been written, the pages are dropped from the cache.
- Why: A multi-gigabyte copy would otherwise push everything else the user has open out of memory.
- Cause: ours
- Test: missing

### Q-A-0090: Removable and network copies written in waited windows
- Area: Operations
- Location: Operation/GWFileDataCopier.h:14,Operation/GWFileDataCopier.h:44,Operation/GWFileDataCopier.m:518
- Behaviour: On removable and network destinations the data is written in windows that are waited for, because write returns once the data is in the page cache and a copy would look done too early. The progress shown never runs more than one window ahead of what is written.
- Why: Progress on a slow USB stick or share would otherwise be far ahead of the data.
- Cause: os
- Test: unverified (no distinctive identifier)

### Q-A-0091: Copy write window grows slowly, at most doubling
- Area: Performance
- Location: Operation/GWFileDataCopier.m:55
- Behaviour: The write window grows slowly, at most doubling per step.
- Why: A burst of cache-speed writes must not inflate the window beyond what the device sustains.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0092: Small files flushed once at the end, not one by one
- Area: Performance
- Location: Operation/GWFileDataCopier.m:518
- Behaviour: A file smaller than one window is left to the flush at the end of the operation; syncing every small file made copies of many small files crawl.
- Why: Per-file syncs are the slow part on small-file copies.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0093: Copy speed on a monotonic clock
- Area: Performance
- Location: Operation/GWFileDataCopier.m:244
- Behaviour: Copy speed is measured on a monotonic clock, so a clock change cannot produce a bogus speed.
- Why: Wall-clock jumps would distort the rate.
- Cause: os
- Test: unverified (no distinctive identifier)

### Q-A-0094: Copy starts at the destination's current offset
- Area: Operations
- Location: Operation/GWFileDataCopier.m:436
- Behaviour: A copy starts at the destination's current position and may append to a file that already has data.
- Why: The windows are file ranges, and the destination can hold earlier data.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0095: Windows copy path through file manager never reached
- Area: Operations
- Location: Operation/GWFileDataCopier.m:626
- Behaviour: The Windows path through the file manager's copy is never reached; the data copy is used everywhere.
- Why: Keeps one copy path.
- Cause: ours
- Test: Tests/Operation/t_GWFileDataCopier.m (identifier match only)

### Q-A-0096: File manager copies data itself, rest via system manager
- Area: Operations
- Location: Operation/GWFileManager.h:23
- Behaviour: The file manager walks folders, recreates links and sets owners, permissions and dates as the system file manager does; only the data of regular files is copied by the new path.
- Why: Only data copying needed a faster route.
- Cause: ours
- Test: Tests/Operation/t_GWFileManager.m (identifier match only)

### Q-A-0097: Copy errors carry the system manager's error shape
- Area: Operations
- Location: Operation/GWFileManager.m:59
- Behaviour: Handlers receive the same error dictionary the system file manager gives, so a handler cannot tell which copier reported the error.
- Why: Callers must keep working unchanged.
- Cause: ours
- Test: missing

### Q-A-0098: New copy target private until owner and permissions are set
- Area: Operations
- Location: Operation/GWFileManager.m:143
- Behaviour: A new destination file is created private to the copier and gets its owner, then its permissions; set-user-ID bits never exist while another user owns it.
- Why: A copied setuid file would otherwise run as its copier.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0099: Descriptors made blocking before the data copy
- Area: Operations
- Location: Operation/GWFileManager.m:140
- Behaviour: The source is switched to blocking reads before the data copy, which expects blocking descriptors.
- Why: Non-blocking descriptors break the copy loop.
- Cause: os
- Test: unverified (no distinctive identifier)

### Q-A-0100: Trash deletes and emptying the Trash are not undoable
- Area: Operations
- Location: Operation/GWFileUndoRecord.h:51
- Behaviour: Deleting and emptying the Trash cannot be undone, as in the Finder.
- Why: These operations leave nothing to restore.
- Cause: finder-spec
- Test: Tests/Undo/t_UndoRecord.m (identifier match only)

### Q-A-0101: Undo verifies every item is still the same item
- Area: Operations
- Location: Operation/GWFileUndoRecord.h:77,Operation/GWFileUndoRecord.m:273
- Behaviour: An undo first checks that every item is still the very item the operation produced, not another with the same name, and that every name it returns to is free; nothing is done otherwise.
- Why: The disk may have changed since the operation; undo must not overwrite or destroy.
- Cause: ours
- Test: missing

### Q-A-0102: Merged-move source folders recreated before undo
- Area: Operations
- Location: Operation/GWFileUndoRecord.h:87
- Behaviour: Source folders removed by a merged move are re-created first, with their permissions, parents first, so the undo can put items back.
- Why: Undo operations run on their own and cannot wait for a folder to be made.
- Cause: ours
- Test: missing

### Q-A-0103: Undo operations grouped per pair of folders
- Area: Operations
- Location: Operation/GWFileUndoRecord.m:175
- Behaviour: An undo operation is made per pair of folders the items went between, and a merged move gives one per source folder.
- Why: A single operation cannot take items from many folders.
- Cause: ours
- Test: missing

### Q-A-0104: Merged folder not checked as an item in undo
- Area: Operations
- Location: Operation/GWFileUndoRecord.m:318,Operation/GWFileUndoRecord.m:251
- Behaviour: A merged folder is not checked as an item; only the items that moved into or out of it must exist, and the destination must still be there and the name free.
- Why: The merged folder itself is not an item of the operation.
- Cause: ours
- Test: missing

### Q-A-0105: Undo stack depth of twenty, checked before use
- Area: Operations
- Location: Operation/GWFileUndoStack.m:15
- Behaviour: The undo stack holds twenty levels; Finder keeps one, but more costs nothing, and each level is checked against the disk before it is used.
- Why: Deliberate deviation from Finder.
- Cause: ours
- Test: missing

### Q-A-0106: Replace is never the default conflict choice
- Area: Operations
- Location: Operation/FileOpInfo.h:252,Operation/GWConflictPanel.m:142
- Behaviour: When a name is taken at the destination, the default choice is never Replace, and Replace never sits next to the default button.
- Why: Replace deletes what is there, so it must not be the easy click.
- Cause: ours
- Test: Tests/Operation/t_FileOpConflicts.m (identifier match only)

### Q-A-0107: Apply to All never replaces a folder silently
- Area: Operations
- Location: Operation/FileOpInfo.h:180
- Behaviour: An Apply to All answer for Replace never deletes a folder without asking.
- Why: Replacing a folder deletes its contents.
- Cause: ours
- Test: missing

### Q-A-0108: Folder merge keeps extra destination items; asks only for clashes
- Area: Operations
- Location: Operation/FileOpInfo.h:75,Operation/FileOpInfo.m:1738
- Behaviour: Merging a folder into an existing folder puts the items of one into the other, keeping the destination's extra items; folders present in both merge without asking, other clashes are asked about.
- Why: The user chose to merge; asking again for every folder would be tedious.
- Cause: ours
- Test: missing

### Q-A-0109: Operation ends when sudo refuses authorisation
- Area: Operations
- Location: Operation/FileOpInfo.m:572
- Behaviour: When sudo refuses (no password, or the wrong one three times), the operation ends; sudo has already told the user.
- Why: Repeating the message would add nothing.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0110: Items needing administrator are reported one by one
- Area: Operations
- Location: Operation/FileOpInfo.m:519,Operation/FileOpInfo.h:232
- Behaviour: Without a way to become administrator the user's own attempt is all there is; each item it cannot change is reported separately. The item that needs authorisation is named.
- Why: Users need to know which items were skipped and why.
- Cause: ours
- Test: missing

### Q-A-0111: Confirmation asked only for undo-proof operations by default
- Area: Operations
- Location: Operation/Operation.m:37
- Behaviour: Operations that cannot be undone from the Trash ask for confirmation by default; a copy or move the user just dragged does not ask.
- Why: Asking after every drag would be noise.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0112: Confirmation sentences are whole localizable strings
- Area: Operations
- Location: Operation/FileOpInfo.m:221,Operation/FileOpInfo.m:345
- Behaviour: Each confirmation sentence is one localizable string with its placeholders, never pieced together from fragments.
- Why: Word order and where the paths go differ between languages.
- Cause: ours
- Test: missing

### Q-A-0113: Move sources removed only after the device flush completes
- Area: Operations
- Location: Operation/FileOpInfo.m:725,Operation/FileOpInfo.m:2476
- Behaviour: The flush of copied data cannot be cut short; a stop waits for the flush, and the sources of a move are removed only after it.
- Why: A move whose data is not yet on the device must not lose its source.
- Cause: ours
- Test: missing

### Q-A-0114: Deferred move to removable media deletes only unchanged sources
- Area: Operations
- Location: Operation/GWDeferredMove.h:14,Operation/GWDeferredMove.h:22,Operation/GWDeferredMove.m:108
- Behaviour: A move to a removable device deletes nothing until the copied data is on the device; each source is deleted only if it is still the file that was copied, and a source that changed is kept and reported. On Windows no snapshot is recorded, so a source is always kept.
- Why: A pulled stick must not lose the only copy of a file.
- Cause: ours
- Test: Tests/Operation/t_GWDeferredMove.m (identifier match only)

### Q-A-0115: Sources removed through open folders, never following links
- Area: Operations
- Location: Operation/GWDeferredMove.m:147,Operation/GWDeferredMove.m:204
- Behaviour: Sources are deleted through the folders that hold them, opened one inside the other without following links; a name that does not decode is left out, so its folder stays.
- Why: A folder owner could swap a link in and have root delete files elsewhere.
- Cause: ours
- Test: Tests/Operation/t_GWDeferredMove.m (identifier match only)

### Q-A-0116: Source deletion: files first, stop at first failure
- Area: Operations
- Location: Operation/GWDeferredMove.h:50
- Behaviour: Sources are deleted files first, then the folders that became empty; a failed delete stops the rest, which stays in place.
- Why: Stopping at the first failure avoids deleting what the user still needs.
- Cause: ours
- Test: Tests/Operation/t_GWDeferredMove.m (identifier match only)

### Q-A-0117: Windows uses wide-character calls for names
- Area: Operations
- Location: Operation/GWDeferredMove.m:27
- Behaviour: On Windows the wide-character system calls are used, because the file system name encoding is UTF-16 there.
- Why: The narrow calls cannot reach every name.
- Cause: os
- Test: unverified (no distinctive identifier)

### Q-A-0118: Rename in place never falls back to copy; replacement set aside
- Area: Operations
- Location: Operation/FileOpInfo.m:2333,Operation/FileOpInfo.m:2347
- Behaviour: Renaming in place uses the rename call itself, never a move that may fall back to copying, so an item is never half there. A replaced item is first renamed aside and deleted only after the new one is in place.
- Why: Replacement must be atomic from the user's point of view.
- Cause: ours
- Test: missing

### Q-A-0119: Copy and move keep extended attributes through the metadata copier
- Area: Operations
- Location: Operation/FileOpInfo.m:2105
- Behaviour: Copies and moves go through the metadata copier, because the system file manager leaves behind extended attributes and the sidecar.
- Why: Otherwise quarantine marks, tags and comments would be lost.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0120: Progress bar never moves backwards
- Area: Operations
- Location: Operation/GWProgressEstimate.h:27
- Behaviour: The progress bar never moves backwards, even when a retry after an error would seem to restart a step.
- Why: A jumping bar confuses the user.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0121: Remaining time shown in five-second steps
- Area: Operations
- Location: Operation/GWProgressEstimate.m:88
- Behaviour: Remaining time is shown in steps of five seconds.
- Why: A count that changes every second promises a precision the estimate lacks.
- Cause: ours
- Test: missing

### Q-A-0122: Progress weight mixes bytes and items only when bytes exist
- Area: Operations
- Location: Operation/FileOpInfo.m:811
- Behaviour: The progress weight is bytes and items together when there are bytes, items alone otherwise.
- Why: Byte counts are meaningless for small-item operations.
- Cause: ours
- Test: missing

### Q-A-0123: Progress panel redrawn explicitly after off-screen changes
- Area: Operations
- Location: Operation/GWProgressPanel.m:408
- Behaviour: Rows changed while the panel is off screen are redrawn explicitly on display.
- Why: Nothing was drawn while the panel was hidden.
- Cause: gnustep
- Test: unverified (no distinctive identifier)

### Q-A-0124: Progress panel created at once, placement left to window manager
- Area: Operations
- Location: Operation/GWProgressPanel.m:257
- Behaviour: The progress panel is created at once, not deferred: its frame changes as rows come and go, and a panel not yet shown is placed by the window manager on its own terms.
- Why: Deferring creation would let the window manager place it unpredictably.
- Cause: wm
- Test: Tests/CloudContextMenu/t_CloudContextMenu.m (identifier match only)

### Q-A-0125: Trash origins kept in the Trash store (ptb records)
- Area: Metadata
- Location: Operation/GWTrashOrigins.h:12
- Behaviour: The original location of each trashed item is kept in the Trash folder's .DS_Store, as the reference does: the old name and the old folder from the root with a trailing slash.
- Why: Lets items be put back even after a restart.
- Cause: finder-spec
- Test: Tests/Operation/t_GWTrashOrigins.m (identifier match only)

### Q-A-0126: Unreadable Trash store left alone, missing one created
- Area: Operations
- Location: Operation/GWTrashOrigins.m:20
- Behaviour: A Trash store that exists but cannot be read is left alone, and a missing one is created.
- Why: Overwriting an unreadable store would lose origins.
- Cause: ours
- Test: missing

### Q-A-0127: Alias bookmark header offsets and tag order (10.6 layout)
- Area: Metadata
- Location: FSNode/FSNAlias.m:780
- Behaviour: In a 10.6 bookmark the markers "book" and "mark" sit at offsets 0 and 8 and the header size at offset 16; later bookmarks store the total size at offset 4 and the header size at offset 12. Each branch reads its own layout, and the tags are written in the order the 10.6 Finder uses.
- Why: Reading the wrong offsets misparses every record that follows; the layout was confirmed against a captured reference bookmark.
- Cause: finder-spec
- Test: unverified (no distinctive identifier)

### Q-A-0128: Alias POSIX path relative to mount point (no leading slash on startup volume)
- Area: Metadata
- Location: FSNode/FSNAlias.m:1080,FSNode/FSNAlias.m:1190
- Behaviour: The Finder stores the POSIX path relative to the volume mount point: the startup volume has no leading slash and other volumes keep one. The absolute path is rebuilt from the mount point when read.
- Why: Writing an absolute path where the Finder writes a relative one breaks resolution.
- Cause: finder-spec
- Test: unverified (no distinctive identifier)

### Q-A-0129: Alias CNID path zero when no Finder-side identity is available
- Area: Metadata
- Location: FSNode/FSNAlias.m:1157
- Behaviour: The CNID path holds the containing folder's id and the target's id as two big-endian 4-byte values; both are zero when the system cannot query them.
- Why: Zeros are the honest value when there is no Finder-side file-system identity.
- Cause: finder-spec
- Test: unverified (no distinctive identifier)

### Q-A-0130: Alias record must be resource 0 of type alis
- Area: Metadata
- Location: FSNode/FSNAlias.m:1216,FSNode/FSNAlias.h:100
- Behaviour: An alias file's record is resource 0 of type alis in the resource fork, the only form the Finder's resolution reads. The fork is built by the shared metadata writer.
- Why: Other containers are not resolved by Finder 10.6.
- Cause: finder-spec
- Test: Tests/Links/t_AliasFile.m (identifier match only)

### Q-A-0131: Alias Finder Info flags and has-been-inited bit
- Area: Metadata
- Location: FSNode/FSNAlias.m:1237
- Behaviour: The Finder Info of an alias file has type alis, creator MACS, the alias and custom-icon flags, and flags 0x8400. The has-been-inited bit stays clear so the Finder re-examines the item instead of trusting the stored state.
- Why: A set bit makes the Finder skip its own check.
- Cause: finder-spec
- Test: Tests/Links/t_AliasFile.m (identifier match only)

### Q-A-0132: Alias data written as metadata; data fork stays empty
- Area: Metadata
- Location: FSNode/FSNAlias.m:1253,FSNode/FSNAlias.m:611
- Behaviour: A freshly written alias stores its Finder Info and fork the way the metadata layer stores everything: extended attributes where the file system has them, otherwise a "._" sidecar. The data fork stays empty.
- Why: Alias data travels as metadata, so a copy by a metadata-aware tool keeps it.
- Cause: ours
- Test: Tests/FSNode/t_FSNAliasCreate.m (identifier match only)

### Q-A-0133: Alias resolution searches ancestors innermost first, bounded depth
- Area: Other
- Location: FSNode/FSNAlias.m:1335
- Behaviour: Resolution searches below each surviving ancestor, innermost first, up to a depth limit; it never sweeps an unrelated tree from the root.
- Why: A moved target is usually near where it was; a root sweep is slow and can match the wrong file.
- Cause: ours
- Test: missing

### Q-A-0134: Alias path-first resolution fails without a file-system identity
- Area: Metadata
- Location: FSNode/FSNAlias.m:1351
- Behaviour: When there is no Finder-side file-system identity (CNID zero, a foreign file system), nothing identifies a moved object, so path-first resolution fails outright instead of guessing.
- Why: A guess could return a different file of the same name.
- Cause: finder-spec
- Test: unverified (no distinctive identifier)

### Q-A-0135: Alias file recognised only by Finder Info, not data-fork content
- Area: Metadata
- Location: FSNode/FSNAliasFile.h:17
- Behaviour: A file counts as an alias only when its Finder Info says so (from an extended attribute or sidecar), not because its data fork looks like a record; a text file that starts with the word book is not an alias.
- Why: Otherwise ordinary text files would be read as aliases.
- Cause: finder-spec
- Test: Tests/FSNode/t_FSNAliasCreate.m (identifier match only)

### Q-A-0136: Show Original works for aliases and links, even when target is gone
- Area: Other
- Location: FSNode/FSNAliasFile.h:30,FSNode/FSNAliasFile.h:35
- Behaviour: Show Original treats an alias file and a symbolic link alike, and it stays available for a link whose target is gone so the command can say so.
- Why: Silently disabling the command would hide the broken link.
- Cause: ours
- Test: Tests/Links/t_ShowOriginal.m (identifier match only)

### Q-A-0137: Windows calls use wide-character paths; no links, permissions or sudo
- Area: Toolkit
- Location: FSNode/FSNAliasFile.m:61,FSNode/FSNAliasFile.m:108,FSNode/FSNFunctions.m:774,FSNode/FSNAuthorization.m:13,FSNode/FSNListView.m:539,FSNode/FSNListView.m:621
- Behaviour: On Windows the file-manager calls with wide-character paths are used because the narrow POSIX calls cannot reach every name; there are no lstat, links, st_blocks or permission bits, and nobody is asked for a password.
- Why: These are the Windows substitutes for the POSIX calls the rest of the code uses.
- Cause: os
- Test: Tests/FSNode/t_FSNAuthorization.m (identifier match only)

### Q-A-0138: Alias creation shares the workspace operation layer
- Area: Metadata
- Location: FSNode/FSNAlias.h:23
- Behaviour: The file operation for creating alias records runs through the same operation layer as the other workspace operations, not as a separate path.
- Why: One path for every file operation keeps undo and progress uniform.
- Cause: ours
- Test: Tests/FSNode/t_FSNArrivals.m (identifier match only)

### Q-A-0139: Arrange By order matches the Finder (labels, kinds, dates, sizes)
- Area: FolderModel
- Location: FSNode/FSNArrangement.h:19,FSNode/FSNArrangement.m:21,FSNode/FSNIcon.h:263
- Behaviour: Arrange By and Sort By order items the way the Finder does: name and kind alphabetically with folders taking no precedence, dates newest first, labels unlabelled first and then by the localized label name, not by label number. Sizes differ by decision: folders first, then the largest file first (Finder puts the smallest first).
- Why: Matching the Finder's order is the interoperability target.
- Cause: finder-spec
- Test: Tests/FSNodeModel/t_FSNodeNameOrder.m (identifier match only)

### Q-A-0140: Name sort compares digit runs by value
- Area: FolderModel
- Location: FSNode/FSNArrangement.m:88
- Behaviour: Names compare with digit runs by value, so arranging by name never puts a 10 before a 2.
- Why: Plain text order would put file10 before file2.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0141: Removal and admin rights: writable folder, sticky-folder owner, limit
- Area: Other
- Location: FSNode/FSNAuthorization.h:23,FSNode/FSNAuthorization.h:28,FSNode/FSNAuthorization.h:34
- Behaviour: A user may remove an item only when its folder is writable and, for a sticky folder such as the temporary directory, the user owns the item or folder. A tree is checked for at most a limit of entries and answers yes when the limit runs out, so the operation then reports the rest item by item. An administrator is offered only where the volume takes changes at all.
- Why: Sticky folders and read-only media refuse changes even to root.
- Cause: ours
- Test: Tests/FSNode/t_FSNAuthorization.m (identifier match only)

### Q-A-0142: Cross-process lock waits one second and breaks locks older than twenty
- Area: Other
- Location: FSNode/FSNFunctions.h:71
- Behaviour: A lock shared between processes waits up to a second for a live holder; a lock older than twenty seconds belongs to a dead holder and is broken.
- Why: Without a time limit a crashed process would block everyone.
- Cause: ours
- Test: Tests/FSNode/t_FSNDistributedLock.m (identifier match only)

### Q-A-0143: Modifier keys from events; global modifier query unusable here
- Area: Toolkit
- Location: FSNode/FSNFunctions.h:87
- Behaviour: The modifier keys are taken from the event carrying them, or from the previous state for timer and window-server events; the global modifier query does not work in this AppKit and returns zero.
- Why: The global query silently reports no keys.
- Cause: gnustep
- Test: Tests/FSNode/t_FSNDragModifierFlags.m (identifier match only)

### Q-A-0144: Drop modifier rules: Option copies, Command links, forced copy across volumes
- Area: DragDrop
- Location: FSNode/FSNFunctions.h:92,FSNode/FSNFunctions.h:115,FSNode/FSNBrowserMatrix.m:667,FSNode/FSNIcon.m:3094
- Behaviour: For drops, Option copies, Command makes an alias (a link), and no key moves, unless the destination forces a copy (for example across volumes). The drag cursor shows the alias arrow for Command-Option drags.
- Why: These are the Finder's modifier rules.
- Cause: finder-spec
- Test: Tests/FSNode/t_FSNDragModifierFlags.m (identifier match only)

### Q-A-0145: Drop offer fixed on entry; keys may change but the offer does not
- Area: DragDrop
- Location: FSNode/FSNFunctions.h:97,FSNode/FSNFunctions.h:120,FSNode/FSNFunctions.h:123,FSNode/FSNIcon.m:3414,FSNode/FSNIcon.m:3442
- Behaviour: The drop offer is settled when the drag enters a place and kept until it leaves; the keys held may change on the way but the offer does not. Files that cannot leave their source volume are copied rather than moved. The view behind a drag is told about the enter itself when the drag was not proxied to it.
- Why: Each view used to keep its own must-copy flag, and a drag that passed a view boundary got inconsistent offers.
- Cause: ours
- Test: Tests/FSNodeIcons/t_FSNDropOperation.m (identifier match only)

### Q-A-0146: Trash drops are put-backs; other drops by source meaning
- Area: DragDrop
- Location: FSNode/FSNFunctions.h:164
- Behaviour: A drop of items from the Trash is a put-back, a move moves, a link makes a link or an alias, and anything else copies; with no source folder the drop is a plain operation.
- Why: The source folder decides the meaning of a Trash drop.
- Cause: ours
- Test: Tests/FSNodeIcons/t_FSNDropTarget.m (identifier match only)

### Q-A-0147: Duplicate names "copy" then "copy 2", never reusing a name
- Area: Other
- Location: FSNode/FSNFunctions.h:153
- Behaviour: A duplicate is named "name copy.ext", then "name copy 2.ext" and so on, and never reuses a name taken in the folder; the words come from the localized strings.
- Why: Duplicates must never overwrite.
- Cause: ours
- Test: Tests/FSNodeIcons/t_FSNIconsViewDuplicateDrop.m (identifier match only)

### Q-A-0148: Non-opaque window shape uses backend alpha threshold or compositor
- Area: Platform/X11
- Location: FSNode/FSNFunctions.h:207,FSNode/FSNFunctions.h:215,FSNode/FSNFunctions.h:221,FSNode/FSNFunctions.m:1756
- Behaviour: A non-opaque window that a compositing manager blends shows its own alpha. Otherwise its shape is a bitmap built from the picture with an alpha threshold that matches the X backend's own threshold (158 of 256).
- Why: The X backend shapes windows with that threshold, so a picture rendered differently would leave a fringe.
- Cause: x11
- Test: unverified (no distinctive identifier)

### Q-A-0149: X11-only window device; compositing manager announced by EWMH selection
- Area: Platform/X11
- Location: FSNode/FSNCompositor.m:24,FSNode/FSNCompositor.m:30
- Behaviour: The window-device work is X11-only: only the X11 backend's device is an X display, and a compositing manager is detected through the EWMH selection for the screen before a non-opaque window is left unshaped.
- Why: Other backends have no such device, and the X backend leaves non-opaque windows unshaped only when a compositor is present.
- Cause: x11
- Test: unverified (no distinctive identifier)

### Q-A-0150: Window shows a screen copy until painted (no backend background)
- Area: Platform/X11
- Location: FSNode/FSNCompositor.m:52
- Behaviour: A window being shown has no background of its own, so it is filled with a copy of the screen beneath until the application draws into it.
- Why: The X backend never gives a window a background, so an unpainted window would show as garbage.
- Cause: x11
- Test: unverified (no distinctive identifier)

### Q-A-0151: Drag image window is override-redirect and clear until drawn
- Area: Platform/X11
- Location: FSNode/FSNCompositor.m:62,FSNode/FSNFunctions.h:225,FSNode/FSNIconDragSession.m:479
- Behaviour: A drag image window is made override-redirect so that no window manager takes it over or adds a shadow, and it is kept clear until drawn so a compositor does not treat it as opaque.
- Why: A window manager would otherwise manage or decorate the drag picture.
- Cause: wm
- Test: unverified (no distinctive identifier)

### Q-A-0152: Drag image shaped before first show, not after
- Area: Platform/X11
- Location: FSNode/FSNIconDragSession.m:460
- Behaviour: A drag image is drawn straight to the screen and shaped before it first shows; shown unshaped even once, it kept showing its rectangle around the icons.
- Why: The rectangle lingered on screen when the window appeared first unshaped.
- Cause: x11
- Test: unverified (no distinctive identifier)

### Q-A-0153: Removed folder under a view reloads the nearest existing folder
- Area: Other
- Location: FSNode/FSNContainerSupport.h:31
- Behaviour: When a view's contents change, a view showing a folder that is removed reloads the nearest folder that still exists, not nothing.
- Why: A folder that vanished under a view should not leave it empty.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0154: Cut-item set touched only on the main thread
- Area: Other
- Location: FSNode/FSNCutMarker.m:11
- Behaviour: The set of cut items is touched only on the main thread, so it is kept without a lock.
- Why: All drawing and menu commands are on the main thread.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0155: Copy and link drag cursors carry badges; Windows cannot read cursors
- Area: Toolkit
- Location: FSNode/FSNDragPointer.h:12,FSNode/FSNDragPointer.m:206
- Behaviour: Copy and link pointers are the user's cursor with a badge (plus, or a bent arrow); Windows cannot read its cursor back to draw, so GNUstep's drag cursors carry the badges there.
- Why: Windows cursors cannot be composed from their own pixels.
- Cause: gnustep
- Test: unverified (no distinctive identifier)

### Q-A-0156: Drop operation preference follows held keys, move first
- Area: DragDrop
- Location: FSNode/FSNDragPointer.m:222
- Behaviour: When a drop target allows several operations, the one the held keys ask for is chosen first, move first.
- Why: Keys decide, defaults fill in.
- Cause: ours
- Test: Tests/FSNodeIcons/t_FSNDragPointer.m (identifier match only)

### Q-A-0157: Drag redraw forced because the drag loop starves normal redraw
- Area: Toolkit
- Location: FSNode/FSNIcon.m:96,FSNode/FSNIconDragSession.m:149
- Behaviour: During a drag the icon's moving picture is redrawn right away, because the drag loop does not return to the run loop that would redraw it; the picture is taken while the icons are where the gesture began.
- Why: The drag loop starves normal redraws, and a later capture is a frame behind the pointer.
- Cause: gnustep
- Test: unverified (no distinctive identifier)

### Q-A-0158: Free-position drag picture in its own window; hidden before drop runs
- Area: DragDrop
- Location: FSNode/FSNIconDragSession.h:7,FSNode/FSNIconDragSession.m:167,FSNode/FSNIconDragSession.m:353
- Behaviour: A free-position move of icons carries their picture in a window of its own. The picture goes before the drop runs, because a confirmation panel may appear and the picture must not float over it; a press that becomes a drag keeps its window in front.
- Why: The picture must not float over confirmation panels.
- Cause: ours
- Test: Tests/FSNodeIcons/t_FSNDragImageMargin.m (identifier match only)

### Q-A-0159: Window stacking order cached for a quarter second
- Area: Other
- Location: FSNode/FSNIconDragSession.m:16
- Behaviour: The stacking order of windows is cached for a quarter second, because asking the X server costs a round trip and motion events arrive much faster.
- Why: Per-motion queries would make the drag sluggish.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0160: Drop onto a window only where the user let go; no drop on chrome
- Area: Other
- Location: FSNode/FSNIconDragSession.m:361
- Behaviour: A drop into a window is where the user put the item; letting go where nothing takes the drop puts nothing anywhere.
- Why: Items must not land on a title bar or window edge.
- Cause: ours
- Test: missing

### Q-A-0161: Drag picture keeps a clear margin to avoid compositor shadows
- Area: Other
- Location: FSNode/FSNIconDragSession.h:25
- Behaviour: The picture has a clear margin so a compositor that finds opaque edges does not draw a shadow around the whole square.
- Why: An icon filling its square would otherwise show a box shadow.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0162: Icon decoration queued per client with urgency and generations
- Area: Performance
- Location: FSNode/FSNIconLoader.h:37,FSNode/FSNIconLoader.h:57,FSNode/FSNIconLoader.h:66
- Behaviour: Decoration work is queued per client: urgent items go before bulk ones, a client and node pair is queued once, and items carrying an old generation are dropped; cancelling a client costs only its own items, not the whole queue.
- Why: A window of thousands of icons must not wait behind a stale reload.
- Cause: ours
- Test: Tests/FSNode/t_FSNIconLoader.m (identifier match only)

### Q-A-0163: Finished decoration client is never messaged again
- Area: Other
- Location: FSNode/FSNIconLoader.m:102
- Behaviour: Once a client has finished it is never messaged again, because it may already be gone.
- Why: Clients can be released while work is queued.
- Cause: ours
- Test: missing

### Q-A-0164: Column remembers the last row for the loader's next request
- Area: Performance
- Location: FSNode/FSNBrowserColumn.h:68
- Behaviour: Only the icon loader's next row is usually the one needed, so the column remembers the last row found and starts from there.
- Why: The loader asks for rows in order.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0165: Placement mode and grid direction follow the Finder
- Area: Other
- Location: FSNode/FSNIconPlacement.h:15,FSNode/FSNIconPlacement.h:27
- Behaviour: Each icon's placement has a mode (automatic, the layout engine may move it; manual, the user placed it) and each grid has a direction: Finder icon view is reading order, desktop icons appear from the top-right in column-major order.
- Why: The Finder's placement rules define where new items appear.
- Cause: finder-spec
- Test: Tests/FSNode/t_FSNPlacementCells.m (identifier match only)

### Q-A-0166: Saved icon position placed in the nearest grid cell, cells may be shared
- Area: IconView
- Location: FSNode/FSNIconPlacement.h:114,FSNode/FSNIconsView.m:1227
- Behaviour: Icons with a saved position are placed in the cell nearest their position, and two icons may share a cell; Finder does not avoid a taken cell.
- Why: Finder shows both icons in the cell rather than moving one.
- Cause: finder-spec
- Test: missing

### Q-A-0167: Snap to Grid is a view switch and leaves stored positions alone
- Area: IconView
- Location: FSNode/FSNIconsView.m:1196,FSNode/FSNIconsView.h:170
- Behaviour: Snap to Grid is a switch of its own: icons with saved positions are drawn at the centre of the nearest grid cell while no arrangement is set; the saved positions themselves are unchanged.
- Why: Snapping must not rewrite stored positions.
- Cause: finder-spec
- Test: Tests/FSNodeIcons/t_FSNIconsViewOptions.m (identifier match only)

### Q-A-0168: Arrange By ignores saved positions; None keeps them
- Area: IconView
- Location: FSNode/FSNIconsView.h:163,FSNode/FSNIconsView.m:305
- Behaviour: Arrange By lays icons out in reading order of the chosen order and ignores their saved positions; None keeps them where they are.
- Why: An arrangement owns the order of the icons.
- Cause: finder-spec
- Test: missing

### Q-A-0169: Grid spacing measured between cell starts; zero means computed
- Area: IconView
- Location: FSNode/FSNIconsView.h:197
- Behaviour: The grid spacing is the distance between the starts of neighbouring cells in both directions; zero keeps the spacing computed from the icon and text size.
- Why: Matches the icon-view setting Finder keeps.
- Cause: finder-spec
- Test: Tests/FSNodeIcons/t_FSNIconsViewOptions.m (identifier match only)

### Q-A-0170: Only desktop and folder icon views honour saved positions
- Area: Metadata
- Location: FSNode/FSNIconsView.h:219,FSNode/FSNIconsView.m:773,FSNode/FSNIconsView.m:790
- Behaviour: Only the desktop and folder-window icon views honour saved positions, and they are restored from the file's extended attribute and the folder's store; views that honour none reflow to the current width.
- Why: Saved positions are per folder, and browsing views reflow.
- Cause: finder-spec
- Test: Tests/FSNodeIcons/t_FSNIconsViewAutoYields.m (identifier match only)

### Q-A-0171: Saved icon position read from fdLocation first; (0,0) means none
- Area: IconView
- Location: FSNode/FSNIconsView.m:2965,FSNode/FSNIconsView.m:2975
- Behaviour: Restored positions come from the file's fdLocation attribute first, then the folder store or the per-volume cache; a (0,0) attribute means no position, because the Finder writes zero by default.
- Why: Zeros would otherwise stack every item at the origin.
- Cause: finder-spec
- Test: Tests/FSNode/t_FSNIlocTransform.m (identifier match only)

### Q-A-0172: Off-screen saved positions rescued; non-scroll views drop them
- Area: IconView
- Location: FSNode/FSNIconsView.m:938,FSNode/FSNIconsView.m:2114
- Behaviour: A stored position that maps off screen is rescued onto a reachable place, using a single canonical position transform; a view that cannot scroll drops positions outside its usable area and falls back to the grid.
- Why: Items placed under the Dock or past the screen edge become unreachable.
- Cause: ours
- Test: missing

### Q-A-0173: Non-scrolling view sized exactly to its holder
- Area: IconView
- Location: FSNode/FSNIconsView.m:700,FSNode/FSNIconsView.m:695
- Behaviour: A view that cannot scroll is exactly as big as the area that holds it; growing it to reach an icon outside would show nothing more.
- Why: Extra size only adds invisible area.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0174: Wide labels widen the icon frame up to twice the cell width
- Area: IconView
- Location: FSNode/FSNIconsView.m:878,FSNode/FSNIconsView.m:2259
- Behaviour: A wide label widens its icon's frame up to twice the cell width so the whole title draws; clean-up leaves the grid cells empty for these labels.
- Why: Truncating titles at the cell edge loses the name.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0175: Automatic placement uses plain cell width for wide labels
- Area: IconView
- Location: FSNode/FSNIconsView.m:961,FSNode/FSNIconsView.m:2282
- Behaviour: Automatically placed icons are packed at the plain cell width; a wide-label icon that falls into automatic placement drops its widened frame so it does not overlap.
- Why: Otherwise a widened icon overlaps its neighbour.
- Cause: ours
- Test: Tests/FSNode/t_FSNPlacementCells.m (identifier match only)

### Q-A-0176: Only position-honouring views record assigned positions
- Area: IconView
- Location: FSNode/FSNIconsView.m:1091,FSNode/FSNIconsView.m:1105
- Behaviour: Only position-honouring views record assigned positions; browsing views recompute the grid on every reflow. A view that cannot scroll puts extra icons round the grid again, on top of the ones there.
- Why: Recorded positions in a browsing view would stick across reflows.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0177: Position keys use the on-disk name, never the localized name
- Area: IconView
- Location: FSNode/FSNIconsView.m:868,FSNode/FSNIconsView.m:1091
- Behaviour: Position keys use the on-disk name, never the localized display name.
- Why: Positions must survive a language change.
- Cause: ours
- Test: Tests/FSNodeIcons/t_FSNIconsViewAutoYields.m (identifier match only)

### Q-A-0178: Drop positions recorded before the watcher creates the icons
- Area: IconView
- Location: FSNode/FSNIconsView.m:1621
- Behaviour: A drop does not bring files in: it starts a file operation, and the icons appear when the watcher reports the new names; the wanted positions are recorded beforehand so the icons land where they were dropped.
- Why: The icons are created later by the watcher, so the position must be remembered first.
- Cause: finder-spec
- Test: missing

### Q-A-0179: All icon-position persistence through the injected store, one write per folder
- Area: Metadata
- Location: FSNode/FSNIconsView.m:1613,FSNode/FSNIconsView.m:1581
- Behaviour: All persistence of icon positions goes through the injected position store, and a batch writes once per folder.
- Why: Opening each folder's store once keeps batch moves cheap.
- Cause: ours
- Test: missing

### Q-A-0180: Reload drops cached metadata so outside changes show
- Area: Metadata
- Location: FSNode/FSNIconsView.m:3103,FSNode/FSNIconsView.m:3301
- Behaviour: A reload drops the cached metadata of the folder's files, or of all of them when the event names none, so labels and positions reflect outside changes.
- Why: Stale labels after an external edit.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0181: Internal metadata files hidden and do not trigger reloads
- Area: Metadata
- Location: FSNode/FSNIconsView.m:3542,FSNode/FSNodeRep.h:401,FSNode/FSNodeRep.h:404
- Behaviour: Internal metadata files of other systems are never shown, and a change made only of such files does not reload the view.
- Why: A folder's store being saved must not make every window flicker.
- Cause: ours
- Test: Tests/FSNode/t_FSNInternalMetadataName.m (identifier match only)

### Q-A-0182: Genuine removal forgets the transient position
- Area: IconView
- Location: FSNode/FSNIconsView.m:3572
- Behaviour: A genuine removal drops the transient position entry, so a same-name file created later is placed fresh.
- Why: Old positions must not follow a new file.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0183: Selection followed on folder change only when it was in view
- Area: IconView
- Location: FSNode/FSNIconsView.m:3172,FSNode/FSNListView.m:2987
- Behaviour: A selection that was in view when the folder changed is followed; one the user had scrolled away from is not pulled back.
- Why: Scrolling must not be undone by a file change.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0184: Selection reports once per gesture, not per icon; rename ends on change
- Area: Selection
- Location: FSNode/FSNIconsView.m:3633,FSNode/FSNIconsView.m:3281
- Behaviour: While a selection is being made, selecting an icon does not report each step; a selection change ends any rename, and a new folder's rename starts after it.
- Why: Reporting each step would flood listeners; a rename must not survive a selection change.
- Cause: ours
- Test: missing

### Q-A-0185: Whole-selection decisions applied without per-icon re-decision
- Area: Selection
- Location: FSNode/FSNIconsView.m:1299
- Behaviour: When the model has already decided the whole selection, the view applies it without re-deciding per icon.
- Why: Per-icon decisions would change the result.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0186: Selection survives reload and rename by device and inode
- Area: Selection
- Location: FSNode/FSNSelectionIdentity.h:22,FSNode/FSNSelectionIdentity.h:36,FSNode/FSNSelectionIdentity.m:13
- Behaviour: A selection survives a reload or rename by the item's device and inode (links not followed); where there are none, as on Windows, only a name match is possible.
- Why: Rename or reload would drop the selection otherwise.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0187: Inodes come with the directory read; no per-entry stat
- Area: Selection
- Location: FSNode/FSNSelectionIdentity.m:63
- Behaviour: Inodes of a folder's entries come with the directory read, so nothing is stat'ed per entry.
- Why: A stat per entry is slow on large folders.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0188: Selection model looks items up by identity, not by search
- Area: Selection
- Location: FSNode/FSNSelectionModel.h:62
- Behaviour: Each item's position is looked up by identity, so a folder of thousands never needs a search per item.
- Why: Linear search per item is quadratic.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0189: Shift-range survives repeated hand-over of the same selection
- Area: Selection
- Location: FSNode/FSNSelectionModel.m:98,FSNode/FSNSelectionModel.m:150,FSNode/FSNSelectionModel.m:159
- Behaviour: Views hand over items and selection before every event. The same items in the same order keep the Shift range, and a selection that is the model's own keeps it; a selection made elsewhere drops it.
- Why: Handing over the same state per event must not reset Shift-click extension.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0190: Shift-range cleared when item order changes
- Area: Selection
- Location: FSNode/FSNSelectionModel.m:111,FSNode/FSNSelectionModel.m:136
- Behaviour: When the item order changes, positions and the Shift range are cleared, since they mean nothing in the new order.
- Why: Index positions point at other items after a reorder.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0191: Control key leaves selection to the menu; Tab walks name order
- Area: Selection
- Location: FSNode/FSNSelectionModel.h:107,FSNode/FSNSelectionModel.h:126,FSNode/FSNSelectionModel.h:148
- Behaviour: Mouse, arrow and Tab behaviour: Control does not change the selection (the menu acts on the item); with nothing selected an arrow selects the first item; Tab and Shift-Tab move through name order, the order views sort by.
- Why: These match Finder's selection rules.
- Cause: finder-spec
- Test: unverified (no distinctive identifier)

### Q-A-0192: Type-select prefix resets after the type-select timeout
- Area: Selection
- Location: FSNode/FSNSelectionModel.h:136
- Behaviour: Typed characters select the first item whose name starts with all characters typed within the type-select timeout.
- Why: Type-select needs a time window to reset.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0193: Arrow keys use nearest item, tolerant of hand-placed icons
- Area: Selection
- Location: FSNode/FSNSelectionModel.h:49,FSNode/FSNSelectionModel.h:158,FSNode/FSNSelectionModel.m:547,FSNode/FSNSelectionModel.m:596
- Behaviour: Arrow keys move to the nearest item in the direction; icons placed by hand that are not lined up still count within 45 degrees of the arrow, after every lined-up one.
- Why: Hand-placed icons rarely line up exactly.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0194: Background click drops selection; band ends at last pointer position
- Area: Selection
- Location: FSNode/FSNIconsView.h:339,FSNode/FSNIconsView.m:2471,FSNode/FSNIconsView.m:2420,FSNode/FSNIcon.m:1265
- Behaviour: A click on the background drops the selection unless Shift or Command starts a band; rubber-band selection follows only the newest pointer position, but always acts on the final one even after the button is up. X11 delivers motion faster than it can be followed.
- Why: The last position decides where the band ends.
- Cause: finder-spec
- Test: unverified (no distinctive identifier)

### Q-A-0195: Right or Control click on an icon leaves selection; menu rules
- Area: Selection
- Location: FSNode/FSNIcon.m:1058,FSNode/FSNIcon.m:1066,FSNode/FSNBrowserMatrix.m:586,FSNode/FSNIcon.m:1176,FSNode/FSNFunctions.h:392,FSNode/FSNBrowserMatrix.m:501
- Behaviour: A right click or Control-click on an icon's image or name leaves the selection alone; the menu of an unselected icon is about that icon and makes it the selection, while a selected icon's menu covers the whole selection. A one-button mouse uses Control-click for the menu.
- Why: Finder behaviour, and one-button mice need the key.
- Cause: finder-spec
- Test: missing

### Q-A-0196: Label hit test uses icon-local coordinates
- Area: Selection
- Location: FSNode/FSNIcon.m:1247
- Behaviour: The label hit test uses the converted point in the icon's own coordinates; with the window point, a click near the window origin started a rename on any icon.
- Why: The rename hit test was wrong for icons away from the origin.
- Cause: ours
- Test: Tests/Desktop/t_GWDesktopIconLabel.m (identifier match only)

### Q-A-0197: Double-click opens on release; drag starts on the second press
- Area: Rename
- Location: FSNode/FSNIcon.m:1265,FSNode/FSNIcon.m:1247
- Behaviour: A press that follows a click closely is the second click of a double click; it drags the icon as usual, and the item opens when the button comes up where it went down. Only a single click starts a rename after a wait.
- Why: Finder opens on release, not on press.
- Cause: finder-spec
- Test: missing

### Q-A-0198: Rename starts after double-click interval on the sole selected item
- Area: Rename
- Location: FSNode/FSNRenameController.h:24,FSNode/FSNRenameController.h:63,FSNode/FSNRenameController.h:75
- Behaviour: Renaming starts after the double-click interval for a click on the only selected item, unless another press comes first; Return starts it at once; the editor is sized for the theme's bezel and sits over the name.
- Why: A rename must not begin during a double click.
- Cause: ours
- Test: Tests/FSNode/t_FSNIconWrapsLabel.m (identifier match only)

### Q-A-0199: Rename allowed beside an open panel; name validation and extension prompt
- Area: Rename
- Location: FSNode/FSNRenameController.m:20,FSNode/FSNRenameController.h:98
- Behaviour: Renaming goes on while a panel is open beside the window; a rename is checked for a leading dot or a changed extension, and the user is asked about those, and names with a slash, a colon, control characters or only dots are refused.
- Why: The file system and the reference refuse those names; extension changes can change what opens the file.
- Cause: ours
- Test: Tests/FSNodeSelection/t_FSNRenamePolicy.m (identifier match only)

### Q-A-0200: Rename applied after all views update; editing ends before field editor
- Area: Rename
- Location: FSNode/FSNRenameController.m:465,FSNode/FSNRenameController.m:504
- Behaviour: A rename applies after every view has taken the change in, and the session ends before the field editor goes, so ending editing is not reported back as a second change.
- Why: The change must reach every view before selection moves to it.
- Cause: ours
- Test: missing

### Q-A-0201: Old-path identities recorded before a rename
- Area: Rename
- Location: FSNode/FSNBrowserColumn.m:332
- Behaviour: Before a rename the old path's identities are recorded, because after the rename nothing can examine the old path.
- Why: Selection by identity needs the state from before the change.
- Cause: ours
- Test: missing

### Q-A-0202: Pending or open rename cancelled when its view goes away
- Area: Rename
- Location: FSNode/FSNBrowser.m:61,FSNode/FSNIconsView.m:109,FSNode/FSNListView.m:4584
- Behaviour: A rename waiting for the double-click interval, or open for typing, is cancelled when its view goes away.
- Why: A rename must not go on in a view that no longer exists.
- Cause: ours
- Test: Tests/FSNode/t_FSNRenameSession.m (identifier match only)

### Q-A-0203: Extension dot belongs to the extension in the displayed name
- Area: Rename
- Location: FSNode/FSNFunctions.m:143
- Behaviour: The dot in front of an extension belongs to the extension, so the displayed name without its extension cuts one character more; otherwise the name is shown with a trailing dot.
- Why: A trailing dot looked wrong.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0204: Path containment checked by whole components
- Area: Other
- Location: FSNode/FSNFunctions.m:256,FSNode/FSNFunctions.m:359
- Behaviour: Path containment is judged by whole components: a sibling whose name starts with the parent's name is not inside it.
- Why: A prefix match would treat "/Users/foobar" as inside "/Users/foo".
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0205: Alert text carrying a name is an argument, never a format
- Area: Metadata
- Location: FSNode/FSNFunctions.m:1406
- Behaviour: Localized alert text that contains a name is passed as an argument, never as a format.
- Why: Names may contain percent signs.
- Cause: ours
- Test: Tests/Workspace/t_AlertMessagesAreNotFormats.m (identifier match only)

### Q-A-0206: Browser reaches application methods by run-time name (inverted dependency)
- Area: Toolkit
- Location: FSNode/FSNFunctions.m:1440,FSNode/FSNBrowserMatrix.m:41,FSNode/FSNBrowserMatrix.m:85,FSNode/FSNBrowserMatrix.m:602
- Behaviour: The framework cannot link the application, so it reaches the application class and its methods at run time by name; this is a dependency inverted in the wrong direction.
- Why: Circular library dependency; the rewrite should invert it with a delegate or protocol injected by the application.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0207: Column view options: one global set in defaults, misleading Finder keys
- Area: Metadata
- Location: FSNode/FSNColumnViewOptions.h:7,FSNode/FSNColumnViewOptions.h:22,FSNode/FSNColumnViewOptions.h:98,FSNode/FSNBrowser.h:177
- Behaviour: The column view options are one set for all folders, kept once in the application's defaults, not per folder; the defaults keys are named by what they mean, because two of the Finder's own names are swapped (its show-preview key means show icons).
- Why: Finder keeps the options globally, and the names are misleading in Finder's defaults.
- Cause: finder-spec
- Test: Tests/FSNodeBrowser/t_FSNBrowserViewOptions.m (identifier match only)

### Q-A-0208: Column option setters write only their own key
- Area: ColumnView
- Location: FSNode/FSNColumnViewOptions.m:160
- Behaviour: Each setter writes only its own key, so the other options stay unwritten and their defaults can still change in a newer release.
- Why: Writing all keys would freeze the defaults.
- Cause: ours
- Test: Tests/FSNodeBrowser/t_FSNColumnViewOptions.m (identifier match only)

### Q-A-0209: Column text size clamped to 10-16, default 12
- Area: ColumnView
- Location: FSNode/FSNBrowser.h:184,FSNode/FSNColumnViewOptions.h:52
- Behaviour: The name text size is held to 10 to 16 points and is 12 when never set; a reload of the defaults posts a change only when an option actually changed.
- Why: Finder offers only that range.
- Cause: finder-spec
- Test: Tests/FSNodeBrowser/t_FSNBrowserViewOptions.m (identifier match only)

### Q-A-0210: Column options apply to all column views; per-column widths kept
- Area: ColumnView
- Location: FSNode/FSNBrowser.m:228,FSNode/FSNBrowser.h:213
- Behaviour: Column view options apply to every column view at once; a width the user set for one column is kept unless the widths of all columns change.
- Why: Per-column widths are user data.
- Cause: ours
- Test: Tests/FSNode/t_FSNListColumnsFit.m (identifier match only)

### Q-A-0211: Columns do not stretch; empty columns fill
- Area: ColumnView
- Location: FSNode/FSNBrowser.m:810
- Behaviour: Columns do not stretch to fill the view; empty columns do, as in the Finder.
- Why: Finder's column view shows empty space as empty columns.
- Cause: finder-spec
- Test: missing

### Q-A-0212: Re-showing a folder does not scroll when already shown
- Area: ColumnView
- Location: FSNode/FSNBrowser.m:1049
- Behaviour: Showing the folder again does not scroll the columns when the next column already shows it.
- Why: Scrolling for nothing is jarring.
- Cause: ours
- Test: Tests/DBKit/t_DBKBTree.m (identifier match only)

### Q-A-0213: Preview column after a single-file selection; folder gets its own column
- Area: ColumnView
- Location: FSNode/FSNBrowser.m:683
- Behaviour: After a selection, the column opened after it is the preview column for a single file, and a folder selected gets its own column.
- Why: Matches the Finder's column view.
- Cause: finder-spec
- Test: missing

### Q-A-0214: Preview provider view rebuilt for each size
- Area: ColumnView
- Location: FSNode/FSNBrowserPreviewView.m:123
- Behaviour: A preview provider's view is built for one frame and never resized; a new size asks for a new view.
- Why: Provider views lay out only when built.
- Cause: ours
- Test: missing

### Q-A-0215: Option-drag on column resize grip applies to all columns
- Area: ColumnView
- Location: FSNode/FSNBrowserResizeHandle.m:62,FSNode/FSNBrowserScroll.m:68
- Behaviour: Option held at the end of a resize drag resizes every column; the grip is a square under the scroller's bottom end, as the Finder has it.
- Why: Finder behaviour.
- Cause: finder-spec
- Test: missing

### Q-A-0216: Trash flight uses selected cells; external paths searched across columns
- Area: ColumnView
- Location: FSNode/FSNBrowser.m:2156,FSNode/FSNBrowser.m:2165,FSNode/FSNBrowserCell.h:75,FSNode/FSNBrowser.h:232,FSNode/FSNBrowser.h:240
- Behaviour: The Trash fly-off animation uses the selected cells only, but an external caller passing paths is served by searching every loaded column, since one browser shows many folders.
- Why: Paths passed by other code are not in a selection.
- Cause: ours
- Test: missing

### Q-A-0217: Browser releases scroller target and timer before teardown
- Area: ColumnView
- Location: FSNode/FSNBrowser.m:99,FSNode/FSNBrowser.h:78
- Behaviour: A browser clears its scroller's target before release, and its double-click timer is invalidated in dealloc, so a closed browser cannot fire into freed memory.
- Why: The scroll view and timer keep references to a freed object.
- Cause: ours
- Test: missing

### Q-A-0218: Base icon copied to a writable bitmap before compositing
- Area: Toolkit
- Location: FSNode/FSNFunctions.m:1246
- Behaviour: The base icon is copied into a bitmap the code allocates, because the bitmap from imageRepWithData is read-only (backed by the TIFF buffer).
- Why: Writing into it would fail.
- Cause: gnustep
- Test: unverified (no distinctive identifier)

### Q-A-0219: Cached logo rep retained against autorelease
- Area: Toolkit
- Location: FSNode/FSNFunctions.m:1286
- Behaviour: A cached logo and its rep are retained, because they come from autoreleased calls and would otherwise be freed.
- Why: Autoreleased objects vanish at the end of the pool.
- Cause: ours
- Test: missing

### Q-A-0220: Wildcard description keys longest first; folder resolved once
- Area: Performance
- Location: FSNode/FSNFunctions.m:1555,FSNode/FSNFunctions.m:1575
- Behaviour: The wildcard description keys are kept longest first so the first match is the most specific, and a folder's path is resolved once, not once per entry.
- Why: Resolving from the root per entry cost a system call per folder above it.
- Cause: ours
- Test: missing

### Q-A-0221: glibc memory trimmed after startup bursts
- Area: Performance
- Location: FSNode/FSNFunctions.m:1852
- Behaviour: On glibc the process gives freed memory back to the system after bursts, because only the top of the heap is returned otherwise and about 25 MB stays resident.
- Why: Memory held after startup is wasted.
- Cause: os
- Test: missing

### Q-A-0222: Two-line title computed by halving, not per character
- Area: Performance
- Location: FSNode/FSNFunctions.h:302,FSNode/FSNFunctions.m:614,FSNode/FSNFunctions.m:654
- Behaviour: A two-line title is found by halves, since a longer start is never narrower; measuring once per character made long names slow. A first line that fits no character still takes one, so the name moves on.
- Why: Per-character layout was too slow.
- Cause: ours
- Test: Tests/FSNodeModel/t_FSNTwoLineTitle.m (identifier match only)

### Q-A-0223: Two-line title breaks at spaces, hyphens or underscores
- Area: IconView
- Location: FSNode/FSNFunctions.h:302,FSNode/FSNFunctions.m:583
- Behaviour: A two-line title breaks after the last space, hyphen or underscore that keeps the first line in the width; when cut, no space is left before the ellipsis.
- Why: Finder breaks names that way.
- Cause: finder-spec
- Test: Tests/FSNodeModel/t_FSNTwoLineTitle.m (identifier match only)

### Q-A-0224: Contents opened only for files and folders, never FIFOs or devices
- Area: Other
- Location: FSNode/FSNFunctions.h:362
- Behaviour: An item is opened for its contents only when it leads, through links, to a file or folder; FIFOs, devices and sockets are not opened, since reading a FIFO waits for a writer that may never come.
- Why: Opening a FIFO blocks forever.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0225: Page and Home keys scroll without changing selection
- Area: Other
- Location: FSNode/FSNFunctions.h:384
- Behaviour: Page Up, Page Down, Home and End scroll the view without changing the selection.
- Why: Finder behaviour.
- Cause: ours
- Test: missing

### Q-A-0226: Size text in Finder units (1000, one decimal below 10)
- Area: Metadata
- Location: FSNode/FSNFunctions.h:243
- Behaviour: A size is shown as Finder writes it: units of 1000, no fraction for bytes and kilobytes, one decimal below 10 for larger units (and none when it would read .0).
- Why: Matches the size column.
- Cause: finder-spec
- Test: Tests/FSNode/t_FSNListColumnsFit.m (identifier match only)

### Q-A-0227: Size on disk counts blocks; packages sized as one thing
- Area: Metadata
- Location: FSNode/FSNFunctions.h:253,FSNode/FSNListView.m:1668
- Behaviour: The size on disk is the blocks used, which is what Finder lists, and symbolic links are not followed; a package is sized as one thing, without sizing every folder.
- Why: Finder lists allocated size.
- Cause: finder-spec
- Test: Tests/FSNodeDisplay/t_FSNFinderSize.m (identifier match only)

### Q-A-0228: Label menu order and label names (gray keyed as Grey)
- Area: Metadata
- Location: FSNode/FSNFunctions.h:427,FSNode/FSNFunctions.m:1524,FSNode/FSNFunctions.m:1506
- Behaviour: The label menu lists None, then the seven colours in the order of the label numbers, each tagged with its number, with a dot in front; the strings table's key for the gray label is Grey.
- Why: The label numbering is Finder's.
- Cause: finder-spec
- Test: Tests/FSNodeBrowser/t_FSNLabelMenuItems.m (identifier match only)

### Q-A-0229: Label colour read lazily from the metadata provider
- Area: Metadata
- Location: FSNode/FSNIcon.m:1025,FSNode/FSNIcon.m:1034,FSNode/FSNIcon.m:1522,FSNode/FSNListView.m:3989,FSNode/FSNBrowserCell.m:464,FSNode/FSNMetadataProvider.h:25
- Behaviour: A label colour is read lazily from the metadata provider when the icon is drawn and no colour is set yet; a label that is absent means no label, and a provider that cannot answer the label number leaves it at none.
- Why: Label reading is slow and most files have none, so it is done on demand and cached.
- Cause: finder-spec
- Test: missing

### Q-A-0230: Scalar-returning metadata calls sent directly
- Area: Other
- Location: FSNode/FSNIcon.m:990
- Behaviour: A method that returns a scalar is sent directly, not through the generic performSelector path, which would treat the integer as an object pointer.
- Why: The result would be garbage.
- Cause: gnustep
- Test: Tests/FSNodeBrowser/t_FSNBrowserViewOptions.m (identifier match only)

### Q-A-0231: Row cell reuses looked-up path; title measured once
- Area: Performance
- Location: FSNode/FSNTextCell.m:191,FSNode/FSNTextCell.m:473,FSNode/FSNTextCell.m:391,FSNode/FSNTextCell.m:446
- Behaviour: A row's cell is reused across draws; the looked-up path is remembered and only a real change invalidates it. Shortening a title lays out the text several times, so the measurement is kept and reused and the whole title is sized once.
- Why: Icon views redraw labels many times.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0232: Date shortened by dropping the time first
- Area: Performance
- Location: FSNode/FSNTextCell.m:335
- Behaviour: Dates are shortened in this order: the time is dropped first, then the numeric short date is shown.
- Why: Keeps the date legible in a narrow column.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0233: Finder date words: time dropped first, then numeric short date
- Area: Metadata
- Location: FSNode/FSNTextCell.m:335
- Behaviour: Finder drops the time before anything else of a date and then shows the numeric short date.
- Why: Matches Finder.
- Cause: finder-spec
- Test: unverified (no distinctive identifier)

### Q-A-0234: Label dot composited into the icon image
- Area: Other
- Location: FSNode/FSNTextCell.m:56
- Behaviour: A label-coloured dot is composited straight into the icon image, so the badge is part of the picture.
- Why: Drawing the dot separately would cost a second pass for every icon.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0235: Icon images and tag colours loaded later; visible rows first
- Area: Performance
- Location: FSNode/FSNIcon.m:236,FSNode/FSNIcon.m:399,FSNode/FSNListView.m:3957,FSNode/FSNBrowserCell.h:101,FSNode/FSNBrowserColumn.m:1230,FSNode/FSNBrowserColumn.m:478
- Behaviour: Icon images and tag colours load later, through the loader, not when the view fills; the visible rows are decorated synchronously (bounded to a screenful) so the first paint is complete, and the rest is queued. A large directory must not pay the icon pipeline per entry.
- Why: A folder of thousands would stall the fill.
- Cause: ours
- Test: missing

### Q-A-0236: Browser rows built from a directory snapshot, no stat per entry
- Area: Performance
- Location: FSNode/FSNBrowserColumn.m:478,FSNode/FSNBrowserColumn.m:742
- Behaviour: Rows of a browser column are built from a directory snapshot with no stat per entry; attribute-based sort orders pull the attributes once per node, during the sort.
- Why: A stat per entry is slow on big folders.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0237: Matrix selection applied only when it changed
- Area: Performance
- Location: FSNode/FSNBrowserMatrix.m:112,FSNode/FSNBrowserMatrix.m:121
- Behaviour: The selection is applied to the matrix only when it differs from the model's; both lists are in row order, so equal selections compare pairwise.
- Why: Redundant selection changes cause redraws.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0238: Loader items for a browser column dropped on reload via generation
- Area: Performance
- Location: FSNode/FSNBrowserColumn.h:65
- Behaviour: Pending icon-loader items for a column carry its generation, and a reload bumps it, so stale work is dropped.
- Why: Stale decoration after a reload wastes time.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0239: Selection handed out without copying
- Area: Performance
- Location: FSNode/FSNBrowserColumn.m:742
- Behaviour: The selection is handed out as it stands: menus ask for it once per item each time they are updated, and the watcher takes away the rows of items that went.
- Why: Copying it on each call is wasteful.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0240: Icon views re-tile from clip-view notifications; scroll drives decoration
- Area: Performance
- Location: FSNode/FSNIconsView.m:2684,FSNode/FSNIconsView.m:2711,FSNode/FSNIconsView.m:2696
- Behaviour: Resizes are seen through the clip view's frame notification, which re-tiles the layout even where the scroll view does not propagate the resize; scrolling drives lazy decoration of icons that scroll into view.
- Why: The scroll view does not reliably propagate resizes.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0241: Backing-scale change observed by name (libs-gui posts it selectively)
- Area: Toolkit
- Location: FSNode/FSNIconsView.m:4546,FSNode/FSNListView.m:4546
- Behaviour: The backing-scale change is observed by name, because libs-gui posts it only where windows have per-monitor scales.
- Why: Other backends do not post the notification.
- Cause: gnustep
- Test: unverified (no distinctive identifier)

### Q-A-0242: Sort arrow drawn by the list (no table indicator in GNUstep)
- Area: Toolkit
- Location: FSNode/FSNListView.m:203
- Behaviour: The sort-direction arrow in a column header is drawn by the list, because GNUstep's table view of this version has no indicator image support.
- Why: No built-in indicator.
- Cause: gnustep
- Test: unverified (no distinctive identifier)

### Q-A-0243: Table superview frame change through a category
- Area: Toolkit
- Location: FSNode/FSNListView.m:4524,FSNode/FSNListView.h:318
- Behaviour: The table's superview frame change is reported through a category on the table view, since no notification is sent for it by the table view.
- Why: The table does not post the change.
- Cause: gnustep
- Test: unverified (no distinctive identifier)

### Q-A-0244: List columns refit from default widths on width change
- Area: ListView
- Location: FSNode/FSNListView.m:1090,FSNode/FSNListView.m:1097,FSNode/FSNListView.m:983,FSNode/FSNListView.m:1050
- Behaviour: When a list changes width, columns the user did not resize are fitted again from their default widths; a folder with no columns of its own shows all default ones when they fit.
- Why: The room a growing window gains goes back to the flexible columns.
- Cause: ours
- Test: missing

### Q-A-0245: Name column stays first on the left
- Area: ListView
- Location: FSNode/FSNListView.m:1766
- Behaviour: The name column stays at the left edge.
- Why: Finder keeps the name first.
- Cause: finder-spec
- Test: missing

### Q-A-0246: Rows moved only after numbers arrive; drag arrivals settle first
- Area: ListView
- Location: FSNode/FSNListView.m:1734,FSNode/FSNListView.m:1749
- Behaviour: Rows are moved only after the numbers have come in, and a batch of arrivals during one drag reports the order once it settles, so the list does not reshuffle under the pointer.
- Why: A list that moves while numbers arrive cannot be read.
- Cause: finder-spec
- Test: unverified (no distinctive identifier)

### Q-A-0247: List row height is text size plus seven (icon plus seven for 32 pt)
- Area: ListView
- Location: FSNode/FSNListView.m:1827,FSNode/FSNListView.h:44
- Behaviour: A list row is the text size plus seven points, and the icon plus seven points for 32-point icons; sizes between which Finder does not offer are not mapped.
- Why: Matches the list view.
- Cause: finder-spec
- Test: Tests/FSNodeListView/t_FSNListViewOptions.m (identifier match only)

### Q-A-0248: Size column never truncated
- Area: ListView
- Location: FSNode/FSNListView.m:1378
- Behaviour: A size column is never cut, so the column keeps room for the longest size.
- Why: Sizes are short and must not be truncated.
- Cause: finder-spec
- Test: missing

### Q-A-0249: Sort direction remembered per column
- Area: ListView
- Location: FSNode/FSNListView.m:1408,FSNode/FSNListView.m:1327
- Behaviour: Finder keeps a sort direction per column, so leaving the sort column keeps the direction it had.
- Why: Finder behaviour and per-column memory.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0250: Packages sized without sizing contents
- Area: ListView
- Location: FSNode/FSNListView.m:1668
- Behaviour: A package is sized as one thing, without sizing its contents when sizes are computed for all folders.
- Why: Finder does not size every folder unless asked.
- Cause: finder-spec
- Test: Tests/FinderViewOptions/t_FolderViewOptions.m (identifier match only)

### Q-A-0251: Label sort puts unlabelled first, then by localized name
- Area: ListView
- Location: FSNode/FSNListView.m:1618,FSNode/FSNArrangement.m:21
- Behaviour: In a list, items with no label sort first, then by the label's localized name; the colour is ignored for sorting.
- Why: Finder behaviour.
- Cause: finder-spec
- Test: missing

### Q-A-0252: Equal values sorted by name in either direction
- Area: ListView
- Location: FSNode/FSNListView.m:1176
- Behaviour: Equal values keep a stable order by name whatever the direction.
- Why: Stable readable order.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0253: Recursive expansion capped at a thousand rows
- Area: ListView
- Location: FSNode/FSNListView.m:232,FSNode/FSNListView.m:253
- Behaviour: An option-click expands at most a thousand rows, so a huge tree cannot hang the list; the name column gives width first, but only down to a comfortable width.
- Why: Unbounded expansion hangs the list.
- Cause: ours
- Test: missing

### Q-A-0254: Expanded folder items loaded on demand
- Area: ListView
- Location: FSNode/FSNListView.m:2215
- Behaviour: Folder items for expanded folders are loaded when they have none, and again for folders at or below a changed prefix.
- Why: Avoids reloading everything on each change.
- Cause: ours
- Test: missing

### Q-A-0255: List cell icons and tags loaded later
- Area: ListView
- Location: FSNode/FSNListView.m:3957,FSNode/FSNListView.m:4278
- Behaviour: List cells get their icon and tag colour later through the loader, as icon cells do.
- Why: Large directories must not pay the icon pipeline at fill time.
- Cause: ours
- Test: missing

### Q-A-0256: Row order and selection kept in step; read before sort
- Area: ListView
- Location: FSNode/FSNListView.m:1192,FSNode/FSNListView.m:2293
- Behaviour: The table shows the rows in order with the same rows selected; the selection is read before a sort, since the table's selection is by row number.
- Why: Selection by row number changes when the rows are re-sorted.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0257: Column header click sorts; reorder drag does not
- Area: ListView
- Location: FSNode/FSNListView.m:2686
- Behaviour: A column header click sorts, but a drag that reorders columns does not.
- Why: A drag must not sort as well.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0258: List cell tag colour and path from the row object
- Area: ListView
- Location: FSNode/FSNListView.m:2664,FSNode/FSNListView.m:4962
- Behaviour: A list cell's tag colour and path come from the row's object if it responds, and Control-click is the context menu.
- Why: Matches the icon view.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0259: List option change announced only on user action
- Area: ListView
- Location: FSNode/FSNListView.h:72,FSNode/FSNListView.h:79
- Behaviour: A change of list options is posted only when the user changes them by hand; a change made in code is not announced.
- Why: Avoids a feedback loop when the view applies saved options.
- Cause: finder-spec
- Test: Tests/FSNodeListView/t_FSNListViewOptions.m (identifier match only)

### Q-A-0260: List columns identified by Finder column names
- Area: ListView
- Location: FSNode/FSNListView.h:44,FSNode/FSNListView.h:386
- Behaviour: The list's columns are identified by Finder's own names, in the order Finder lists them; columns without a Finder name are left out of the saved order.
- Why: The lsvp record uses those names.
- Cause: finder-spec
- Test: Tests/FSNodeListView/t_FSNListViewOptions.m (identifier match only)

### Q-A-0261: Scroll position kept per folder
- Area: ListView
- Location: FSNode/FSNListView.h:593,FSNode/FSNIconsView.h:204
- Behaviour: The scrolled position is kept per folder as Finder keeps it: points from the left and the top of the content; setting it before the view has size works, because it is applied later.
- Why: Finder records scroll per folder.
- Cause: finder-spec
- Test: Tests/FSNodeIcons/t_FSNIconsViewOptions.m (identifier match only)

### Q-A-0262: Folder sizes computed on a background thread in plain C
- Area: Other
- Location: FSNode/FSNListView.h:278,FSNode/FSNListView.m:539
- Behaviour: Folder sizes in the size column are computed on a background thread, plain C so that no object is built per entry; a list cancels the computation when its folder goes.
- Why: A big tree must not block the list or build objects per entry on a worker.
- Cause: finder-spec
- Test: missing

### Q-A-0263: Location files written as Finder-style property lists
- Area: Other
- Location: FSNode/FSNLocationFile.h:12,FSNode/FSNLocationFile.m:18
- Behaviour: Location files (.webloc, .inetloc, .fileloc) are property lists with a URL key, written in the Finder's tab-indented form, with a classic fork and Finder Info, so an older Finder opens them and shows the name.
- Why: Interoperability with Finder's files.
- Cause: finder-spec
- Test: unverified (no distinctive identifier)

### Q-A-0264: Dropped URL named without scheme; ftp named by protocol
- Area: Other
- Location: FSNode/FSNLocationFile.m:113,FSNode/FSNLocationFile.m:256
- Behaviour: A URL dropped on a folder is named after the URL without its scheme and slashes; the Finder names and types an ftp location after the protocol.
- Why: Matches Finder's naming.
- Cause: finder-spec
- Test: unverified (no distinctive identifier)

### Q-A-0265: Location file never guesses a URL; names never hold separators
- Area: Other
- Location: FSNode/FSNLocationFile.h:22,FSNode/FSNLocationFile.m:94
- Behaviour: A location file never guesses: a relative URL is refused, and a name never contains the path separator.
- Why: A guessed URL would open the wrong thing.
- Cause: ours
- Test: Tests/Links/t_FinderLinks.m (identifier match only)

### Q-A-0266: Metadata provider answers Finder facts; none without a provider
- Area: Metadata
- Location: FSNode/FSNMetadataProvider.h:30,FSNode/FSNMetadataProvider.h:59,FSNode/FSNMetadataProvider.h:63,FSNode/FSNMetadataProvider.h:36,FSNode/FSNMetadataProvider.h:49
- Behaviour: The provider answers the Finder facts (invisibility, hidden extension, name locked, icon position, label), and where no provider is injected each answer is no.
- Why: The framework must work without the application's store.
- Cause: finder-spec
- Test: Tests/FSNode/t_FSNTextCellLabelLookup.m (identifier match only)

### Q-A-0267: Disk images recognised from device names per system
- Area: Other
- Location: FSNode/FSNMountTable.m:180,FSNode/FSNMountTable.m:184
- Behaviour: Disk kinds are read from device names: loop devices are disk images on Linux and md is software RAID, while on the BSDs md, vnd and svnd are where disk images attach.
- Why: Each system names its image devices differently.
- Cause: os
- Test: missing

### Q-A-0268: Mount table from procfs format; absent on BSDs
- Area: Other
- Location: FSNode/FSNMountTable.h:12,FSNode/FSNMountTable.h:36
- Behaviour: The mount table is read from the procfs format where it exists, and is absent on the BSDs; the mount source is read from it.
- Why: The BSDs have no such file.
- Cause: os
- Test: missing

### Q-A-0269: Name comparison written out for case folding
- Area: Other
- Location: FSNode/FSNNameCompare.m:11
- Behaviour: Name comparison is written out because the GNUstep localized standard compare does not fold case in its numeric search.
- Why: The numeric search loses case folding.
- Cause: ours
- Test: Tests/FSNodeModel/t_FSNCompareNamesCost.m (identifier match only)

### Q-A-0270: Package decided in one place
- Area: Other
- Location: FSNode/FSNode.h:212,FSNode/FSNode.m:951
- Behaviour: A package is decided in one place: by the list of extensions or the Finder's kHasBundle flag, whatever the folder's name.
- Why: One decision for the whole app.
- Cause: ours
- Test: Tests/FSNode/t_FSNPackageKind.m (identifier match only)

### Q-A-0271: Name-locked bit separate from the operation lock
- Area: Other
- Location: FSNode/FSNode.h:231,FSNode/FSNode.h:231
- Behaviour: The Finder name-locked bit is separate from the lock used by file operations; a name-locked item cannot be renamed in place.
- Why: The two concepts differ.
- Cause: finder-spec
- Test: Tests/FSNodeDisplay/t_FSNNameLocked.m (identifier match only)

### Q-A-0272: Display names computed once per node during sort
- Area: Performance
- Location: FSNode/FSNode.h:270
- Behaviour: A sort computes the displayed name once per node, not twice per comparison.
- Why: Names are costly to compute.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0273: Disk named by file-system label; root disk is System Disk
- Area: Metadata
- Location: FSNode/FSNode.m:426
- Behaviour: A disk shows its file-system label; the root disk shows as System Disk.
- Why: Finder naming.
- Cause: finder-spec
- Test: Tests/FSNode/t_FSNVolumeName.m (identifier match only)

### Q-A-0274: Empty data fork required for an alias file
- Area: Other
- Location: FSNode/FSNode.m:694
- Behaviour: An alias file has an empty data fork and keeps its record in Finder Info and the resource fork, so only an empty file can be an alias.
- Why: Limits the check to empty files.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0275: Application sorted by the name without .app
- Area: Other
- Location: FSNode/FSNode.m:1243
- Behaviour: Finder orders by the name it shows, so an application is sorted without its .app suffix.
- Why: Matches the Finder.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0276: Icons open only regular files, non-blocking
- Area: Metadata
- Location: FSNode/FSNodeRepIcons.m:105,FSNode/FSNodeRepIcons.m:113
- Behaviour: Only regular files are opened for an icon, with a non-blocking open, because a device node or a FIFO can block indefinitely.
- Why: Blocking an icon load stalls the caller.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0277: Only empty files may be aliases; metadata not read for others
- Area: Metadata
- Location: FSNode/FSNodeRepIcons.m:488
- Behaviour: Only an empty file can be an alias file, so other files never have their metadata read for it.
- Why: Cheap test first.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0278: Application icon cached while its icon file is unchanged
- Area: Metadata
- Location: FSNode/FSNodeRepIcons.m:440
- Behaviour: An application's icon comes from the store while its icon file is unchanged, without decoding that file again.
- Why: Decoding is slow.
- Cause: ours
- Test: missing

### Q-A-0279: Invalid application directory gets no application icon
- Area: IconView
- Location: FSNode/FSNodeRepIcons.m:258
- Behaviour: An application directory that is not a valid application (no Info plist) shows no application icon.
- Why: A folder named .app is not an application.
- Cause: ours
- Test: Tests/Dock/Collab/DockDragStubs.m (identifier match only)

### Q-A-0280: Git badge drawn only when a logo is supplied
- Area: Other
- Location: FSNode/FSNodeRepIcons.m:593
- Behaviour: The Git repository badge is drawn over the icon when the decoration delegate supplies a logo, at every icon size.
- Why: Badges are optional.
- Cause: ours
- Test: missing

### Q-A-0281: Thumbnail store opened lazily
- Area: Metadata
- Location: FSNode/FSNodeRepIcons.m:889
- Behaviour: The thumbnail store is opened only when first needed, so a process that never draws an icon never opens it.
- Why: Opening it early costs time.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0282: .DS_Store saved atomically via a temporary name
- Area: Other
- Location: FSNode/FSNodeRep.m:251
- Behaviour: A .DS_Store is written atomically: to a temporary name with six random characters added, then renamed over the old one.
- Why: A crash must not leave a half-written store.
- Cause: ours
- Test: missing

### Q-A-0283: Folder custom icon file hidden regardless of settings
- Area: Metadata
- Location: FSNode/FSNodeRep.m:260
- Behaviour: A folder's custom icon is kept in a file named Icon with a carriage return; Finder never lists it, so it is hidden whatever the hide-system-files setting.
- Why: Finder keeps it hidden.
- Cause: finder-spec
- Test: unverified (no distinctive identifier)

### Q-A-0284: FUSE-mounted images shown as discs; network shares are not
- Area: Other
- Location: FSNode/FSNodeRep.m:704,FSNode/FSNodeRep.m:713
- Behaviour: A disk image mounted by a FUSE program shows as a disc wherever it sits, including when mounted before the app started; network shares that FUSE places under the volumes folder are not disk images.
- Why: FUSE mounts are not all disc images.
- Cause: ours
- Test: Tests/Network/t_DiskImageKinds.m (identifier match only)

### Q-A-0285: Theme icons re-cached on theme change
- Area: Metadata
- Location: FSNode/FSNodeRep.m:101,FSNode/FSNodeRep.m:168
- Behaviour: Icons from the theme are re-cached when the theme changes.
- Why: Cached icons would go stale.
- Cause: ours
- Test: missing

### Q-A-0286: Disk name from the application's label, notified on rename
- Area: Other
- Location: FSNode/FSNodeRep.h:43,FSNode/FSNodeRep.h:336,FSNode/FSNodeRep.h:341
- Behaviour: A disk is named by its file-system label, which FSNode gets from the application rather than reading it; when the disk is renamed the application posts a notice.
- Why: FSNode cannot read labels itself.
- Cause: ours
- Test: missing

### Q-A-0287: Icon caches bounded by entry count
- Area: Performance
- Location: FSNode/FSNodeRep.h:353
- Behaviour: Icon caches are bounded by entry count (types, applications, custom icons, thumbnails per file).
- Why: Images are large.
- Cause: ours
- Test: missing

### Q-A-0288: Folder order stored in the folder itself
- Area: Other
- Location: FSNode/FSNodeRep.h:459
- Behaviour: The folder order is stored in the folder itself, so every window showing it and the folder's Info window agree.
- Why: One store, one truth.
- Cause: finder-spec
- Test: missing

### Q-A-0289: Red badge count from the decoration delegate
- Area: Other
- Location: FSNode/FSNodeRep.h:317,FSNode/FSNodeRep.h:324
- Behaviour: The count shown on a red badge comes from the decoration delegate; the delegate is told when an icon for a node appears so it can start watching the repository.
- Why: The count is the delegate's business.
- Cause: ours
- Test: Tests/FSNodeDisplay/t_FSNIconBadgeRelay.m (identifier match only)

### Q-A-0290: Inactive selection drawn grey
- Area: Performance
- Location: FSNode/FSNodeRep.h:230
- Behaviour: A container keeps its selection but draws it grey when another window has focus.
- Why: Standard inactive selection.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0291: Thumbnail store: one place, read-only mode never writes
- Area: Other
- Location: FSNode/GWThumbnailStore.h:9,FSNode/GWThumbnailStore.h:82,FSNode/GWThumbnailStore.h:142,FSNode/GWThumbnailStore.h:162
- Behaviour: The thumbnail store is the one place for expensive-to-make images; a read-only store never writes; the cleanup drops entries whose source is gone or changed; index changes are written within about a second.
- Why: Thumbnails are expensive; the store must not write where it is read-only.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0292: Thumbnail index changes batched for a second and flushed on quit
- Area: Performance
- Location: FSNode/GWThumbnailStore.m:56,FSNode/GWThumbnailStore.m:282
- Behaviour: Index changes are batched for one second before they are written, and any still waiting are flushed when the app quits.
- Why: Writing per change is slow; a quit must not lose changes.
- Cause: ours
- Test: missing

### Q-A-0293: Unreadable files never recorded as failed thumbnails
- Area: Other
- Location: FSNode/GWThumbnailStore.h:38,FSNode/GWThumbnailStore.h:59
- Behaviour: A file the user cannot read is not looked up, stored or recorded as failed; thumbnails are kept at the desktop's scale.
- Why: A failure record would hide a file that becomes readable.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0294: Thumbnail store on Windows: binary mode, ACL modes, lock, rename
- Area: Other
- Location: FSNode/GWThumbnailStore.m:33,FSNode/GWThumbnailStore.m:135,FSNode/GWThumbnailStore.m:143,FSNode/GWThumbnailStore.m:172,FSNode/GWThumbnailStore.m:225
- Behaviour: Windows: files are opened in binary mode so the PNG bytes survive; directories take their mode from the profile's ACL; the index lock is exclusive; rename over a file is done by a different route; a symbolic link is judged by its own age.
- Why: Each Windows CRT behaves differently.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0295: Temporary thumbnail names claimed exclusively
- Area: Other
- Location: FSNode/GWThumbnailStore.m:189,FSNode/GWThumbnailStore.m:677
- Behaviour: A temporary name is claimed exclusively, so a second writer cannot take it.
- Why: Two writers must not share a file.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0296: Legacy thumbnail entries adopted; orphan files resolved
- Area: Other
- Location: FSNode/GWThumbnailStore.m:334,FSNode/GWThumbnailStore.m:974
- Behaviour: An older version listed a bare file name with no stamp; such a thumbnail is kept and adopted, and a file no entry names is adopted or deleted depending on its text chunks.
- Why: Upgrade path from older versions.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0297: Thumbnail work on GNUstep threads, not libdispatch
- Area: Other
- Location: FSNode/GWThumbnailStore.m:578,FSNode/GWWorkerPool.h:9
- Behaviour: Thumbnail work runs on GNUstep threads, not libdispatch, because the workers race the main thread's startup.
- Why: Dispatch is not dependable here.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0298: Index merged with other processes' changes
- Area: Other
- Location: FSNode/GWThumbnailStore.m:664
- Behaviour: Another process's index changes are merged in without undoing changes this process made while the file was being written.
- Why: Two processes share one index.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0299: Store directory removal fails while entries remain
- Area: Other
- Location: FSNode/GWThumbnailStore.m:1181
- Behaviour: Removing a directory of the store fails as it should while other entries are in it.
- Why: Safe removal.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0300: PNG decoded only when libpng can and size is bounded
- Area: Other
- Location: FSNode/GWThumbnailPNG.h:24,FSNode/GWThumbnailPNG.h:30
- Behaviour: A PNG is expanded to 8-bit RGBA only when libpng can decode it and it is not too large; the stored PNG carries its source stamp in text chunks written ahead of the image data.
- Why: Readers of only the head must see the stamp.
- Cause: ours
- Test: Tests/FSNode/t_GWThumbnailFormat.m (identifier match only)

### Q-A-0301: Images decoded and scaled in pieces
- Area: Other
- Location: FSNode/GWThumbnailImage.h:31,FSNode/GWThumbnailImage.m:94
- Behaviour: An image is decoded and scaled down in pieces; samples come back in the rep's own order whatever its layout.
- Why: Large pictures must not be decoded in full.
- Cause: ours
- Test: Tests/FSNode/t_GWThumbnailStore.m (identifier match only)

### Q-A-0302: Thumbnail validity by modification time (and change time when needed)
- Area: Other
- Location: FSNode/GWThumbnailFormat.h:68,FSNode/GWThumbnailFormat.h:76,FSNode/GWThumbnailFormat.h:83
- Behaviour: A stored thumbnail records its source's modification time, and the change time only where content can change without touching the modification time.
- Why: A thumbnail must match its source.
- Cause: ours
- Test: Tests/FSNode/t_GWThumbnailFormat.m (identifier match only)

### Q-A-0303: Thumbnail never upscaled
- Area: Other
- Location: FSNode/GWThumbnailFormat.h:110
- Behaviour: A thumbnail fits a box keeping the aspect ratio and never scales up.
- Why: Upscaled thumbnails look bad.
- Cause: ours
- Test: Tests/FSNode/t_GWThumbnailFormat.m (identifier match only)

### Q-A-0304: Store's own files never stored
- Area: Other
- Location: FSNode/GWThumbnailStore.h:92
- Behaviour: Files inside the store are never stored themselves.
- Why: Avoids nested thumbnails.
- Cause: ours
- Test: Tests/Search/t_GWSearchResultSet.m (identifier match only)

### Q-A-0305: Rescue area excludes Dock and menu-bar strips on the desktop
- Area: Other
- Location: FSNode/FSNIconsView.h:259,FSNode/FSNIconsView.m:2114
- Behaviour: The usable area for the rescue guard is the whole visible view, except that the desktop excludes Dock and menu-bar strips so an icon is never put behind them.
- Why: Icons must not hide behind the Dock.
- Cause: ours
- Test: missing

### Q-A-0306: Spring-loaded folder: short rest opens, border crossings do not close
- Area: Selection
- Location: FSNode/FSNSpringLoader.h:7,FSNode/FSNSpringLoader.m:23,FSNode/FSNSpringLoader.m:27
- Behaviour: A folder under a file drag opens after a short rest; crossing a border or title bar on the way back does not close the window; GNUstep repeats drag updates every 30 ms, so no updates for a while means the drag ended.
- Why: Spring-open must not fire on a drag that ended, nor close a window on a border crossing.
- Cause: ours
- Test: Tests/FSNodeIcons/t_FSNSpringFlash.m (identifier match only)

### Q-A-0307: Spring-load kept alive while a large folder opens
- Area: DragDrop
- Location: FSNode/FSNSpringLoader.m:412
- Behaviour: Opening a large folder can take longer than the drag may go quiet, so activity is kept alive while it loads.
- Why: A slow open must not look like the drag ended.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0308: Title keeps a small left margin
- Area: Other
- Location: FSNode/FSNTextCell.m:34
- Behaviour: A title keeps a small margin on the left, which it must leave free or it is shortened.
- Why: Titles must not touch the edge.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0309: inotify IN_ATTRIB watched so label, tag and comment writes are reported
- Area: FolderModel
- Location: Tools/fswatcher/fswatcher-inotify.m:32
- Behaviour: Attribute changes are watched because Finder labels, tags and comments live in extended attributes; writing one changes neither content nor modification time, so viewers and the indexer would otherwise never hear of it.
- Why: Without the bit those changes are invisible to every listener.
- Cause: os
- Test: unverified (no distinctive identifier)

### Q-A-0310: inotify queue overflow recovered by re-reading watched folders
- Area: FolderModel
- Location: Tools/fswatcher/fswatcher-inotify.m:214,Tools/fswatcher/fswatcher.m:523,Tools/fswatcher/fswatcher-descriptor.h:20
- Behaviour: When the kernel drops events on queue overflow, the changed entries of each watched folder are found by listing it again and comparing; a watched file is reported as changed.
- Why: Events are lost on overflow, and a listing comparison is the only way back.
- Cause: os
- Test: unverified (no distinctive identifier)

### Q-A-0311: inotify delete-self and move-self events carry no name
- Area: FolderModel
- Location: Tools/fswatcher/fswatcher-inotify.m:308,Tools/fswatcher/fswatcher-inotify.m:313
- Behaviour: Events about the watched object itself never carry a trailing name; requiring one silently dropped the delete and move events, so the watch was never retired. Such events are accepted for files and dropped for folders, where they describe the folder itself.
- Why: A past bug: the watch on a deleted folder was never removed.
- Cause: os
- Test: unverified (no distinctive identifier)

### Q-A-0312: inotify watch retired when its object is gone
- Area: FolderModel
- Location: Tools/fswatcher/fswatcher-inotify.m:339,Tools/fswatcher/fswatcher-kqueue.m:106
- Behaviour: When the watched path no longer denotes what is watched, the watch is dropped, as the kqueue backend does on delete, rename and revoke.
- Why: A stale watch keeps reporting nothing and holds a descriptor.
- Cause: os
- Test: unverified (no distinctive identifier)

### Q-A-0313: inotify batches creates and deletes per folder
- Area: Performance
- Location: Tools/fswatcher/fswatcher-inotify.m:276
- Behaviour: Consecutive creates or deletes in one folder go to viewers as one notification, so a viewer lays out once for thousands of new files; any other event ends the run so each viewer sees events in order.
- Why: Per-file notifications make a bulk copy redo the layout thousands of times.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0314: kqueue opens watched folders for events without blocking unmount where available
- Area: FolderModel
- Location: Tools/fswatcher/fswatcher-kqueue.m:106
- Behaviour: The event-only open flag is used where the system defines it (Darwin), and a plain read-only open elsewhere, since not all BSD kqueue systems have it.
- Why: The flag does not exist on every BSD.
- Cause: os
- Test: unverified (no distinctive identifier)

### Q-A-0315: kqueue backend: one autorelease pool per event
- Area: Toolkit
- Location: Tools/fswatcher/fswatcher-kqueue.m:261
- Behaviour: Each event is processed inside its own pool, because the loop never returns and one pool around it would keep every notification ever sent.
- Why: A single pool around a never-ending loop is a leak.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0316: fswatcher: polling backend notices a vanished path
- Area: FolderModel
- Location: Tools/fswatcher/fswatcher-polling.m:232
- Behaviour: A listing that cannot be read means the watched path is gone and is handled as such.
- Why: The polling backend has no event that says so.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0317: fswatcher sends change of folder contents only as a listing comparison
- Area: FolderModel
- Location: Tools/fswatcher/fswatcher-kqueue.m:234,Tools/fswatcher/fswatcher-descriptor.h:20
- Behaviour: A folder change without any entry appearing or vanishing means something inside an entry changed; the kqueue backend knows only that a folder changed, so entries are compared between listings.
- Why: kqueue reports folder writes without names.
- Cause: os
- Test: unverified (no distinctive identifier)

### Q-A-0318: searchtool: stops when the Finder that asked for the search is gone
- Area: Search
- Location: Tools/searchtool/searchtool.m:127
- Behaviour: The search process exits when its requesting Finder has gone away.
- Why: Nothing should keep searching for a client that no longer exists.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0319: searchtool: excluded virtual file systems when the whole computer is searched
- Area: Search
- Location: Tools/searchtool/searchtool.m:139
- Behaviour: When the whole computer is searched, the kernel's virtual file systems are not entered; the excluded set comes from the request.
- Why: Walking virtual file systems yields nothing useful and can block.
- Cause: os
- Test: unverified (no distinctive identifier)

### Q-A-0320: searchtool: cheap checks first, and a failing cheap check never opens the file
- Area: Search
- Location: Tools/searchtool/SearchModuleOrder.h:14,Tools/searchtool/searchtool.m:175
- Behaviour: Search modules run cheapest first: those that use the directory listing, then those that consult the metadata store, then those that read the file; a file that fails a cheap check is never opened.
- Why: Reading every file is the expensive way to search.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0321: Volume label: length counted in UTF-16 units
- Area: Operations
- Location: Tools/volume-label-helper/GWVolumeLabelTool.h:35
- Behaviour: The label limit is counted in UTF-16 code units, because the file system stores labels in UTF-16, not in UTF-8 bytes.
- Why: Byte counts would allow labels that are too long.
- Cause: os
- Test: unverified (no distinctive identifier)

### Q-A-0322: Volume label: renaming offered only where the label can be read back without privileges
- Area: Operations
- Location: Tools/volume-label-helper/GWVolumeLabelTool.h:40
- Behaviour: Only file systems whose label can also be read back without privileges (Linux label links, FreeBSD GEOM labels) are offered for renaming.
- Why: A rename whose new name cannot be verified would be a silent failure.
- Cause: os
- Test: Tests/Workspace/t_GWVolumeNaming.m (identifier match only)

### Q-A-0323: Volume label helper runs as root: programs looked up only in system directories
- Area: Operations
- Location: Tools/volume-label-helper/GWVolumeLabelTool.h:115
- Behaviour: The helper searches the system's own directories for the label program and never the caller's search path; Workspace looks in the same places, so it offers renaming only where the helper will run.
- Why: A root helper must not run a program found through the user's path.
- Cause: ours
- Test: missing

### Q-A-0324: Volume label helper accepts only /dev disk devices
- Area: Operations
- Location: Tools/volume-label-helper/GWVolumeLabelTool.h:95
- Behaviour: Only names under the device directory count as disk devices (a block device on Linux, a character device on FreeBSD, which has no block devices), so the helper cannot be pointed at other files.
- Why: A root helper must be unable to touch arbitrary paths.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0325: Volume label programs read UTF-8 whatever the locale
- Area: Operations
- Location: Tools/volume-label-helper/main.c:82
- Behaviour: Workspace passes the label in UTF-8 and the FAT and exFAT programs convert from the locale's character set, so the helper forces a UTF-8 locale for them.
- Why: The label would be mangled under a non-UTF-8 user locale.
- Cause: os
- Test: unverified (no distinctive identifier)

### Q-A-0326: formatdisk helper accepts block and character device nodes
- Area: Operations
- Location: Tools/formatdisk-helper/main.m:275
- Behaviour: BSD systems represent disks as character device nodes, so both device kinds are accepted.
- Why: Accepting only block devices would reject every disk on the BSDs.
- Cause: os
- Test: unverified (no distinctive identifier)

### Q-A-0327: gw-diskarb keeps its watcher across a diskarbitrationd restart
- Area: Operations
- Location: Tools/gw-diskarb/main.c:228
- Behaviour: The disk-arbitration session is kept alive by the service manager, so the app does not silently stop hearing of disks after a restart of that service.
- Why: Otherwise disk events vanish with no error.
- Cause: os
- Test: unverified (no distinctive identifier)

### Q-A-0328: BadgeTest declares the dock tile the GNUstep gui implements
- Area: Toolkit
- Location: Tools/BadgeTest/main.m:10
- Behaviour: The GNUstep application class implements the dock tile but its header does not declare it, so the test declares it itself.
- Why: A missing declaration would warn under -Wall.
- Cause: gnustep
- Test: unverified (no distinctive identifier)

### Q-A-0329: WorkspaceStub must answer the class the icon code looks up by name
- Area: Other
- Location: Tools/appimage-icon-test/WorkspaceStub.m:3
- Behaviour: The icon code looks up the application class by a default name at first use and calls a selector on it, so the test stub must answer the same selector as the real class.
- Why: Otherwise the icon test crashes on the lookup.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0330: Destination classifier: SMB flush is a round trip per call, so small windows cost more
- Area: Operations
- Location: Operation/GWDestinationClassifier.m:100
- Behaviour: Network shares answer every flush with a round trip of their own, so write windows on a share are costed far above a local device.
- Why: A small window on a share is much slower than on a local disk.
- Cause: os
- Test: unverified (no distinctive identifier)

### Q-A-0331: Destination classifier: removable detection follows the kernel's view, incl. port and card slot
- Area: Operations
- Location: Operation/GWDestinationClassifier.h:82,Operation/GWDestinationClassifier.m:529
- Behaviour: A device counts as removable if the kernel says so, if it hangs off a removable USB port or PCIe slot, or is an SD card; many USB disks do not set the removable bit themselves. Results are cached per device.
- Why: The removable bit alone misses most USB sticks and card readers.
- Cause: os
- Test: Tests/Operation/t_GWDestinationClassifier.m (identifier match only)

### Q-A-0332: Destination classifier: longest mount point wins; the later mount wins a tie
- Area: Operations
- Location: Operation/GWDestinationClassifier.m:397
- Behaviour: Among mounts containing a path the longest wins, and of two mounts on one point the later, visible one wins, as in the mount table's order.
- Why: A stacked mount hides the one below.
- Cause: os
- Test: missing

### Q-A-0333: Destination classifier: a directory whose file system is unknown counts as local
- Area: Operations
- Location: Operation/GWDestinationClassifier.m:615
- Behaviour: When the file system cannot be told, the destination is treated as local, the plain fast path.
- Why: Guessing remote or removable would slow every such copy.
- Cause: ours
- Test: Tests/Operation/t_GWDestinationClassifier.m (identifier match only)

### Q-A-0334: Destination classifier: statx without sync, so network servers are never asked
- Area: Operations
- Location: Operation/GWDestinationClassifier.m:683
- Behaviour: Where the destination goes is judged from what the kernel already has, with the no-sync and no-automount flags, so a network server is not contacted just to find out.
- Why: Asking a dead share would block the copy.
- Cause: os
- Test: missing

### Q-A-0335: Destination classifier: FAT and exFAT count as removable
- Area: Operations
- Location: Operation/GWDestinationClassifier.m:844
- Behaviour: FAT and exFAT are taken as sticks and cards, since fixed disks of the BSDs practically never carry them.
- Why: A heuristic that picks the safe write path.
- Cause: os
- Test: unverified (no distinctive identifier)

### Q-A-0336: Privileged channel: messages in binary property list
- Area: Operations
- Location: Operation/GWPrivilegedChannel.m:46
- Behaviour: Messages between the app and the root side are binary property lists, because file names may hold control characters that XML cannot write.
- Why: XML cannot represent every name.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0337: Privileged channel: partial and malformed messages handled without crashing
- Area: Operations
- Location: Operation/GWPrivilegedChannel.h:54,Operation/GWPrivilegedExecutor.m:12
- Behaviour: A partial message stays in the buffer until complete; a message that is not an array starting with a name is malformed and stops reading; a missing or wrong argument yields nil rather than a crash.
- Why: The root side is trusted, but a cut-short message must not crash the app.
- Cause: ours
- Test: unverified (no distinctive identifier)

### Q-A-0338: Privileged executor: sudo's error text is kept for the user
- Area: Operations
- Location: Operation/GWPrivilegedExecutor.h:20,Operation/GWPrivilegedExecutor.m:136
- Behaviour: When the root side goes away early, the error text sudo wrote is kept and shown; the wait for it is short because the process has closed its output.
- Why: The reason sudo failed is only in its error output.
- Cause: os
- Test: unverified (no distinctive identifier)

### Q-A-0339: Privileged executor: conflict kind validated before choices are offered
- Area: Operations
- Location: Operation/GWPrivilegedExecutor.m:203
- Behaviour: A conflict kind outside the known range is refused, since it would offer the wrong choices.
- Why: Choices must match the kind of conflict.
- Cause: ours
- Test: unverified (no distinctive identifier)

## Summary

Total cards: 339. Test field: 114 name-level hits, 90 missing, 135 unverified (generic key).

| Area | Cards | | Cause | Cards |
|---|---:| --- |---|---:|
| Other | 80 | | ours | 204 |
| Operations | 54 | | finder-spec | 66 |
| Metadata | 47 | | os | 40 |
| Performance | 33 | | gnustep | 19 |
| Inspector | 20 | | unknown | 4 |
| ListView | 18 | | x11 | 4 |
| Toolkit | 16 | | wm | 2 |
| IconView | 16 | |  |  |
| Selection | 14 | |  |  |
| ColumnView | 10 | |  |  |
| FolderModel | 9 | |  |  |
| Rename | 7 | |  |  |
| Platform/X11 | 6 | |  |  |
| DragDrop | 6 | |  |  |
| Search | 3 | |  |  |

Cards with Test missing, by Area:

Other 24; Operations 18; Inspector 10; Performance 9; ListView 7; ColumnView 6; Metadata 5; IconView 4; Rename 3; Toolkit 2; Selection 2

## Most important for the rewrite

- Q-A-0017: .DS_Store root buddy block lives at file offset 0x1000
- Q-A-0023: .DS_Store oversized record gets its own node (Finder acceptance open)
- Q-A-0127: Alias bookmark header offsets and tag order (10.6 layout)
- Q-A-0048: Own git runs stamped so their .git watch events are ignored
- Q-A-0004: Dialogs never started from inside menu tracking (GNUstep hang)
- Q-A-0041: Git output drained concurrently; reading after exit deadlocks
- Q-A-0090: Removable and network copies written in waited windows
- Q-A-0114: Deferred move to removable media deletes only unchanged sources
- Q-A-0064: Privileged immutable-flag helper refuses links and foreign files
- Q-A-0143: Modifier keys from events; global modifier query unusable here

## Notes for the planner

- DSStore/DSBuddyAllocator.h and .m carry the header "BSD-2-Clause OR GPL-3.0-or-later" and describe themselves as a port of a third-party Python implementation of the .DS_Store format. That is not the rewrite licence and needs a licence check before the file is put on REUSE.txt.
- Several Finder-format rules are marked finder-spec but their acceptance by Finder is not verified (for example Q-A-0023, the oversized node). Those need the Finder 10.6 fixtures as a referee.
- Cards that point at inherited files (for example DBKit/*, FSNode/FSNIconsView.m, Operation/FileOpInfo.m) describe behaviour only. The implementers must get these cards and not the files.
- Duplicate rules are merged, but the same behaviour may still appear under two areas where a view and a model both implement it; the planner should check for double counting when sizing the rewrite.
- Not carded: pure API doc comments, layout constants, and the Inspector and thumbnail UI metrics. The Operation/FileOpInfo.m and FSNode/FSNListView.m passes were keyword-only and deserve a second read by a reviewer.

