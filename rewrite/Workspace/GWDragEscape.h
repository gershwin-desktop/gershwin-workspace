/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* A tap of Escape cancels a drag of ours, whichever view started it
 * (S-CORE-096).  The toolkit's drag loop takes no key events, so every drag
 * source of the application runs its drag through here. */

#import <AppKit/AppKit.h>

/* Runs -[view dragImage:at:offset:event:pasteboard:source:slideBack:] with
 * Escape watched meanwhile: on Escape the offer is withdrawn and the drag
 * ended as a release would, so nothing is dropped anywhere.  Keys typed
 * during the drag are delivered after it, unless it was cancelled.
 * Whether Escape cancelled it. */
BOOL GWDragImage(NSView *view, NSImage *image, NSPoint point, NSEvent *event, NSPasteboard *board,
                 id source);

/* Whether the drag under way was cancelled, so a drop target refuses it;
 * NO again once the drag has ended. */
BOOL GWDragIsCancelled(void);

/* Whether Space was typed during the drag under way since the last call;
 * spring-loading takes it as the sign to spring at once (S-CORE-093). */
BOOL GWDragTakeSpaceTap(void);

/* Takes hold of the drag pasteboard for the life of the application.  The
 * toolkit lets go of it each time a drag from another program leaves one of
 * our windows and can hand the released object to the next window entered,
 * which then refuses the drag or the application crashes: such a drag never
 * sprang a folder open and was never dropped (S-CORE-117).  Called once at
 * start, before any window shows. */
void GWHoldDragPasteboard(void);
