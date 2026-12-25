# x11: drag pasteboard freed on XdndLeave; next drag refused or crashes in GSViewAcceptsDrag

<!-- SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause -->

This directory is ready to send upstream to gnustep/libs-back:

- `0001-x11-keep-the-XDND-drag-pasteboard-across-XdndLeave.patch` - the fix
  (commit message, ChangeLog entry and diff). It applies with `git apply` to
  libs-back master (01062ba) and to `back-0_30_0`.
- `repro/` - a drag source, a drop target and a script that drives them with
  xdotool.

The text below is written as the upstream issue.

---

## Summary

When a file is dragged into a GNUstep application from another program over
XDND, the X back end can free the drag pasteboard while it is still in use.
The application then refuses the drag (no drop, no spring-loading) or
crashes with SIGSEGV in `GSViewAcceptsDrag()` or in a view's
`-draggingEntered:` / `-draggingUpdated:`. It usually happens on the second
or third drag that crosses window edges.

Affected: libs-back 0.30.0 and current master; `Source/x11/XGDragView.m` has
not changed between them. Seen with GWorkspace-based file managers, which
query the drag pasteboard heavily, and with the small programs in `repro/`.

## Cause

For a drag from another application, `XGDragView` keeps the drag pasteboard
in `dragPasteboard`:

- XdndEnter: `-setupDragInfoFromXEvent:` does
  `ASSIGN(dragPasteboard, [NSPasteboard pasteboardWithName: NSDragPboard])`
- XdndLeave: `-resetDragInfo` does `DESTROY(dragPasteboard)`

`dragPasteboard` is the only owner of that `NSPasteboard`. libs-gui caches
pasteboards by name in a map table that does not retain them, and
`+pasteboardWithName:` returns an autoreleased object.

Every query of the pasteboard (`-types`, `-availableTypeFromArray:`,
`-propertyListForType:`, and the `changeCount` refresh inside
`+pasteboardWithName:`) is a synchronous DO call to gpbs. While the reply is
awaited, the run loop runs in `NSConnectionReplyMode`, and `XGServer`
registers the X connection for that mode as well
(`XGServer.m`: `setupRunLoopInputSourcesForMode: NSConnectionReplyMode`). So a
queued XdndLeave is handled in the middle of those calls, and
`-resetDragInfo` frees the pasteboard under the caller:

```
#0  -[XGDragView resetDragInfo]                     XGDragView.m:206
#1  -[XGServer(EventOps) processEvent:]             XGServerEvent.m:879
#2  -[XGServer(EventOps) receivedEvent:type:extra:forMode:]
#3-#8  libgnustep-base (NSRunLoop / NSConnection waiting for the gpbs reply)
#9-#10 libffi
#11 libgnustep-gui (-[NSPasteboard availableTypeFromArray:])
#12 GSViewAcceptsDrag ()
#13-#14 libgnustep-gui (-[NSWindow sendEvent:], GSAppKitDraggingEnter)
```

The same happens from inside the application's own `-draggingUpdated:`, and
from inside `+pasteboardWithName:` during the next XdndEnter: there the cached
object is freed between the map lookup and the return, and the freed object
is stored in `dragPasteboard` and handed to the next window the drag enters.
With `NSZombieEnabled=YES` this shows up as:

```
*** -[NSPasteboard retain]: message sent to deallocated instance 0x...
*** -[NSPasteboard release]: message sent to deallocated instance 0x...
*** -[NSPasteboard propertyListForType:]: message sent to deallocated instance 0x...
*** -[NSPasteboard availableTypeFromArray:]: message sent to deallocated instance 0x...
```

and drag callbacks that see `[info draggingPasteboard] == nil` while a drag
is over the window. Without zombies the target crashes:

```
Program received signal SIGSEGV, Segmentation fault.
#0  objc_msg_lookup () from libobjc.so.4
#1  -[DropView inspect:what:] (...) at droptarget.m:40
#2-#3 libgnustep-gui
```

## Fix

Do not release `dragPasteboard` in `-resetDragInfo`. `NSDragPboard` is one
long-lived pasteboard, so holding it costs nothing; while it is held,
`+pasteboardWithName:` on the next XdndEnter returns the same object,
refreshed from gpbs, and a re-entrant XdndLeave can no longer free it under
a caller. The patch only changes `-resetDragInfo` (and adds a comment in
`-setupDragInfoFromXEvent:`).

Another approach would be to have every caller retain the pasteboard around
its gpbs calls, but that touches libs-gui (`GSViewAcceptsDrag`, `NSWindow`)
and every application's drag callbacks. Fixing ownership in the back end
covers all of them.

## Reproduction

Requirements: GNUstep make/base/gui/back (X11 back end), gpbs, xdotool,
xwininfo; Xvfb if there is no X display. `strace` only for `SLOW_GPBS=1`.

```
cd repro
make
NSZombieEnabled=YES SLOW_GPBS=1 ./run-repro.sh 4
SLOW_GPBS=1 ./run-repro.sh 4
```

- `dragsource` - a window that starts a file drag (`NSFilenamesPboardType`,
  `/tmp`) on mouse down.
- `droptarget` - two windows, "Drop A" and "Drop B", whose views query the
  drag pasteboard in `-draggingEntered:` / `-draggingUpdated:` the way a file
  manager does, and log what they see.
- `run-repro.sh` - per round: mouse down in the source, glide in small steps
  into A, out onto the root window, into B, straight back into A, then cross
  A's edge quickly 40 times and release over A. It reports drops, messages to
  freed objects and nil pasteboards, or the target's exit status.

`SLOW_GPBS=1` runs gpbs under `strace` with a 15 ms delay on each write. This
changes no GNUstep code; it widens the window in which X events arrive while
a gpbs reply is awaited, the way a busy gpbs or a loaded machine does. The
bug also happens without it with a real file manager; with the minimal target
and an idle gpbs it is rare.

Results on Ubuntu 24.04 (gnustep-base 1.29, gnustep-gui 0.30, Xvfb), same
script and settings, stock back 0.30.0 against back 0.30.0 with the patch:

| run | stock 0.30.0 | patched |
| --- | --- | --- |
| `NSZombieEnabled=YES SLOW_GPBS=1`, 8 rounds | 11 messages to freed pasteboards, 10 callbacks with a nil pasteboard, 2 of 8 drops | 0, 0, 5 of 8 drops |
| `SLOW_GPBS=1`, no zombies | SIGSEGV in each of 3 runs (in round 2 in the 2 runs that logged rounds) | no crash in 2 x 10 rounds (7 and 8 of 10 drops) |
| normal gpbs, 5 rounds | 5 of 5 drops, 0 freed (race not hit) | 5 of 5 drops, 0 freed |

The drops still missed by the patched build only happen with `SLOW_GPBS=1`:
gpbs answers so late that the source's drop can come before the target's
accept status. At normal speed every drop arrives.

## Notes for GNUstep-based applications

Until a fixed libs-back is installed, an application can avoid the crash by
holding its own reference to the drag pasteboard for its whole life, so that
`-resetDragInfo` never frees it:

```objc
[[NSPasteboard pasteboardWithName: NSDragPboard] retain];
```

WorkspaceNext does this in `GWHoldDragPasteboard()` (spec S-CORE-117); it can
be removed once the fixed libs-back is the minimum required version.
