/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* What a viewer window tells the window manager (Views.md 4.5): the folder
 * path for the title bar's path popup and the navigation the window
 * manager asks for in return (S-VIEW-340), the birth animation from the
 * icon the user opened (S-VIEW-339) and the close animation into the
 * folder's icon (S-VIEW-338).  The Look Inside window grows and shrinks
 * the same way (S-LOOK-012).  Everything goes through GWWindowServer and
 * does nothing where the window manager does not offer it. */

#import <AppKit/AppKit.h>

@interface GWViewerEffects : NSObject

/* The icon the user acted on, in screen coordinates, for the one open
 * request that follows; an open that reuses a window never takes it. */
+ (void)armBirthFromScreenRect:(NSRect)rect;
+ (void)disarmBirth;
/* Called by a window that is about to appear for the first time, before
 * it maps: asks for the birth animation if one is armed.  YES when it did,
 * and the window should be drawn at once once mapped. */
+ (BOOL)prepareBirthOfWindow:(NSWindow *)window;
/* The same for a window that knows where it grows from, as the Look
 * Inside window does (S-LOOK-012): an empty source asks for nothing. */
+ (BOOL)prepareBirthOfWindow:(NSWindow *)window fromScreenRect:(NSRect)source;

/* Asks the window manager to shrink window into target (screen
 * coordinates) or, with an empty target, to fade it; the window is kept
 * alive, unchanged, until the animation is over.  Call while it is still
 * mapped. */
+ (void)closeWindow:(NSWindow *)window intoScreenRect:(NSRect)target;

/* Asks the window manager to make window full screen or to leave it
 * (S-VIEW-335); NO where it cannot, and the window is then left alone. */
+ (BOOL)setFullScreen:(BOOL)fullScreen ofWindow:(NSWindow *)window;
/* Brings window to the front and has the window manager activate it, which
 * also raises it above other applications' windows and restores it from
 * minimized (S-VIEW-336). */
+ (void)activateWindow:(NSWindow *)window;
/* Brings a window that belongs to no folder (the Preferences window) to
 * the front and makes it key, also over a full screen folder window:
 * the window manager keeps a full screen window above every other one
 * except the windows it was made for, so window is marked as made for the
 * full screen one among windows while it is shown, and unmarked when none
 * is full screen (S-PREF-001). */
+ (void)bringForward:(NSWindow *)window overFullScreenOf:(NSArray *)windows;

/* Publishes path on window; handler runs with each path the window
 * manager asks the window to show. */
- (instancetype)initWithWindow:(NSWindow *)window
             navigationHandler:(void (^)(NSString *path))handler;
- (void)publishPath:(NSString *)path;
/* A request written before the window was watched sends no event, so it
 * is read once after each selection too. */
- (void)takeNavigationRequest;
- (void)stop;

@end
