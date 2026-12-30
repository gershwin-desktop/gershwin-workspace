/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The window system as the rest of the application sees it: typed
 * requests ("make this window full screen", "reserve this edge", "animate
 * this window into that rectangle") and typed answers.  It is the only
 * code that talks to X11 (S-PLAT-001).  Without X11 (Windows, Wayland, no
 * display) every call answers "none", NO or empty and never raises or
 * blocks (S-PLAT-801, S-PLAT-802), through the same methods.
 *
 * Rectangles are root coordinates in device pixels (top left origin, Y
 * down) unless a method says otherwise; GWGeometry.h converts. */

#ifndef GW_WINDOW_SERVER_H
#define GW_WINDOW_SERVER_H

#import <Foundation/Foundation.h>

#import "GWGeometry.h"
#import "GWShortcuts.h"

@class NSWindow;

/* An X window id; 0 is "none". */
typedef unsigned long GWWindowID;

typedef NS_ENUM(NSInteger, GWWindowType) {
  GWWindowTypeNormal,  /* S-PLAT-105: left to the toolkit */
  GWWindowTypeDesktop, /* S-PLAT-101 */
  GWWindowTypeDock,    /* S-PLAT-102 */
  GWWindowTypeOverlay  /* S-PLAT-312 */
};

/* The decoration sizes the window manager reports (S-PLAT-204). */
typedef struct {
  long left;
  long right;
  long top;
  long bottom;
} GWFrameExtents;

/* One window of the window manager's client list (S-PLAT-501). */
@interface GWClientWindow : NSObject
@property (nonatomic, readonly) GWWindowID windowID;
@property (nonatomic, readonly, copy) NSString *title;
@property (nonatomic, readonly, copy) NSString *windowClass;    /* WM_CLASS class */
@property (nonatomic, readonly, copy) NSString *windowInstance; /* WM_CLASS instance */
@property (nonatomic, readonly) int pid;                        /* 0 when not published */
@property (nonatomic, readonly) BOOL hidden;                    /* minimized */
@property (nonatomic, readonly) BOOL skipsTaskbar;
@property (nonatomic, readonly) BOOL mapped;
/* A dialog or a window transient for another: it belongs to an application
 * but is not one of its windows of its own. */
@property (nonatomic) BOOL secondary;
- (instancetype)initWithID:(GWWindowID)windowID
                     title:(NSString *)title
                     class:(NSString *)windowClass
                  instance:(NSString *)instance
                       pid:(int)pid
                    hidden:(BOOL)hidden
              skipsTaskbar:(BOOL)skipsTaskbar
                    mapped:(BOOL)mapped;
@end

@interface GWWindowServer : NSObject <GWKeyGrabbing>

/* S-PLAT-002: for the main thread.  Uses the toolkit's X display when its
 * back end is the X11 one, else a connection of its own, kept for the life
 * of the process. */
+ (GWWindowServer *)sharedServer;

/* A connection of its own to displayName (nil: $DISPLAY), closed when the
 * object goes away.  A worker thread makes one, uses it and lets it go
 * before it ends, or the server keeps one client per thread that ran. */
- (instancetype)initWithDisplayName:(NSString *)displayName;

/* Closes a connection of its own now rather than when the object goes,
 * which may be later than the thread or the X server lives.  Every call
 * answers none afterwards. */
- (void)close;

/* NO when there is no X11 display: every other call then answers none. */
@property (nonatomic, readonly) BOOL connected;

/* The X window of an NSWindow of this process, 0 without one. */
- (GWWindowID)windowIDForWindow:(NSWindow *)window;

- (GWWindowID)rootWindow;

/* The root size asked of the server now, in device pixels; the cached
 * display size lags behind a RandR change (S-PLAT-101, S-PLAT-202). */
- (NSSize)rootSize;

/* S-PLAT-201: lit monitors in RandR output order (NSValue rects, root
 * coordinates) and the index of the RandR primary among them or -1.  Empty
 * without RandR; GWMonitors applies the rule. */
- (NSArray *)monitorRectsWithPrimaryIndex:(NSInteger *)primaryIndex;

/* S-PLAT-004: a client message with up to five values, source indication
 * "application".  toRoot sends it to the root with the redirect masks. */
- (BOOL)sendMessage:(NSString *)type
          forWindow:(GWWindowID)window
             values:(const long *)values
              count:(NSUInteger)count
             toRoot:(BOOL)toRoot;

/* Property access: 32-bit values (CARDINAL or ATOM or WINDOW, read and
 * written as longs) and UTF-8 strings.  nil when unset. */
- (NSArray *)longsOfProperty:(NSString *)name window:(GWWindowID)window;
- (BOOL)setLongs:(const long *)values
           count:(NSUInteger)count
            type:(NSString *)type
        property:(NSString *)name
          window:(GWWindowID)window;
- (NSString *)stringOfProperty:(NSString *)name window:(GWWindowID)window;
- (BOOL)setString:(NSString *)value property:(NSString *)name window:(GWWindowID)window;
- (void)deleteProperty:(NSString *)name window:(GWWindowID)window;

/* Flushes requests to the server and waits until it has handled them. */
- (void)synchronize;

/* S-PLAT-005: handles the events Xlib has queued (property changes on
 * windows given to -watchPropertiesOfWindow:).  Call after a sync and when
 * the run loop is back in control, never while a viewer is changing. */
- (void)drainEvents;
/* Asks for property change events of window; handler runs from
 * -drainEvents with the window and property name.  Only on a connection
 * of its own, whose socket the run loop then watches. */
- (void)watchPropertiesOfWindow:(GWWindowID)window
                        handler:(void (^)(GWWindowID window, NSString *property))handler;

/* S-PLAT-006: whether a compositing manager owns the screen's selection. */
- (BOOL)hasCompositingManager;

/* S-PLAT-101, S-PLAT-102, S-PLAT-105: type, initial states (state names
 * without the _NET_WM_STATE_ prefix), all workspaces for desktop and dock,
 * and the process id.  S-PLAT-312: an overlay is left out of the window
 * manager's care (override redirect), set before the window is shown. */
- (BOOL)setType:(GWWindowType)type forWindow:(GWWindowID)window;
- (BOOL)setPid:(int)pid forWindow:(GWWindowID)window;

/* S-PLAT-102: the input region of window, root-independent pixels from
 * its top left, rounded outwards; set again only when it changed.  An
 * empty rect removes the shape. */
- (BOOL)setInputRect:(NSRect)rect forWindow:(GWWindowID)window;

/* Shows only rect of window, pixels from its top left, rounded outwards;
 * an empty rect shows all of it.  The pointer's region is not touched. */
- (BOOL)setVisibleRect:(NSRect)rect forWindow:(GWWindowID)window;

/* (T-036) S-PLAT-312: the visible region of window, NSValue rects in
 * pixels from its top left; the window never takes the pointer.  Called
 * before the first display and again on each change. */
- (BOOL)setShapeRects:(NSArray *)rects forWindow:(GWWindowID)window;

/* S-PLAT-103, S-PLAT-104: reserves barRect at edge with both strut
 * properties; an empty barRect releases the edge. */
- (BOOL)reserveRect:(NSRect)barRect atEdge:(GWScreenEdge)edge forWindow:(GWWindowID)window;

/* S-PLAT-203: the window manager's work area for the current desktop.  NO
 * when none is published. */
- (BOOL)getWorkArea:(NSRect *)area;

/* S-PLAT-204: the frame extents, waiting up to attempts times for a
 * non-zero top; after that the extents of the last framed window, and NO
 * if no window was ever framed. */
- (BOOL)getFrameExtents:(GWFrameExtents *)extents
               ofWindow:(GWWindowID)window
               attempts:(NSUInteger)attempts;

/* S-PLAT-205: the client window's own rectangle in root coordinates
 * (without decorations), only while it is mapped and framed. */
- (BOOL)getContentRect:(NSRect *)rect ofWindow:(GWWindowID)window;
/* The window's rectangle in root coordinates, as the server has it now,
 * whether a window manager framed it or not; NO while it is not shown
 * (S-PLAT-717: the window a file panel is placed over). */
- (BOOL)getRootRect:(NSRect *)rect ofWindow:(GWWindowID)window;

/* S-PLAT-301 */
- (BOOL)activateWindow:(GWWindowID)window;
/* S-PLAT-314: whether the keyboard focus is on window, on a window inside
 * it, or on the frame the window manager put around it. */
- (BOOL)inputFocusIsInWindow:(GWWindowID)window;
/* S-PLAT-302: makes the application of pid frontmost without focusing a
 * window, with the message named by applicationActivationMessage. */
- (BOOL)activateApplicationWithPid:(int)pid;
/* S-PLAT-303: the X11 part of activating an application: an activate-window
 * request on a window of pid or of a process in started, else the raise by
 * process id above. */
- (BOOL)activateApplicationWithPid:(int)pid startedProcesses:(NSSet *)started;

/* S-PLAT-304 */
- (BOOL)setFullScreen:(BOOL)fullScreen forWindow:(GWWindowID)window;
- (BOOL)isFullScreen:(GWWindowID)window;

/* S-PLAT-305 */
- (BOOL)minimizeWindow:(GWWindowID)window;
/* Brings a minimized window back without making it active: mapping an
 * iconic window is the ICCCM way back to the normal state, so the program
 * that asked for Show All keeps the focus. */
- (BOOL)restoreWindow:(GWWindowID)window;
/* The graceful close request: WM_DELETE_WINDOW where the window takes it,
 * else the window manager's close request. */
- (BOOL)closeWindow:(GWWindowID)window;
/* Ends the client connection that owns window, for a program that will not
 * quit; no process id is needed. */
- (BOOL)killClientOfWindow:(GWWindowID)window;

/* S-PLAT-306 */
- (BOOL)setIconGeometry:(NSRect)rect forWindow:(GWWindowID)window;

/* S-PLAT-307: the folder path of a viewer window, in the property named
 * by spatialPathProperty, and the navigation request read back. */
- (BOOL)setSpatialPath:(NSString *)path forWindow:(GWWindowID)window;
- (NSString *)takeNavigationRequestOfWindow:(GWWindowID)window;

/* S-PLAT-308: the window manager lists both animation atoms. */
- (BOOL)supportsWindowAnimations;
/* S-PLAT-309: writes the property and synchronises; call before mapping. */
- (BOOL)requestBirthAnimationFrom:(NSRect)source
                               to:(NSRect)target
                             type:(long)type
                        forWindow:(GWWindowID)window;
/* S-PLAT-310: sent while the window is mapped, synchronised before the
 * caller unmaps it.  An empty target asks for a plain fade. */
- (BOOL)requestCloseAnimationOfWindow:(GWWindowID)window to:(NSRect)target;

/* S-PLAT-402: the pointer in root coordinates (a round trip). */
- (BOOL)getPointerLocation:(NSPoint *)location;
/* S-PLAT-403: whether the Option key is down on the keyboard right now,
 * read from the keyboard state (a round trip).  The global menu sends a
 * choice without modifier flags, so the key itself is asked.  Option is
 * the right Alt key, or the key that stands in for it when that one is on
 * no key.  NO whenever it cannot tell. */
- (BOOL)optionKeyIsDown;
/* S-PLAT-403: the same for Command (the keys the toolkit's settings name,
 * else the left Alt) and for Escape, which a drag session never delivers. */
- (BOOL)commandKeyIsDown;
- (BOOL)escapeKeyIsDown;
/* The character the key with this code types without Shift, nil when it is
 * no plain Latin-1 character or the window system cannot tell: a Shift
 * key equivalent on a symbol key (Command-Shift-period) names the key, and
 * what Shift makes of it depends on the keyboard layout. */
- (NSString *)unshiftedCharacterOfKeyCode:(unsigned short)keyCode;
/* The same for Space, which springs a folder open during a drag. */
- (BOOL)spaceKeyIsDown;
/* S-PLAT-401: whether the pointer is over a window that a process other
 * than pid owns.  ownWindows are this process's pointer-transparent
 * windows, skipped by hand.  NO whenever it cannot tell. */
- (BOOL)pointerIsOverForeignWindowOfPid:(int)pid skipping:(NSArray *)ownWindows;

/* S-PLAT-404 to S-PLAT-406: global key grabs, the GWKeyGrabbing protocol.
 * For a connection of its own: the keys arrive on its socket, which the
 * run loop watches, and the toolkit's own connection is left alone. */

/* S-PLAT-501: one reading of _NET_CLIENT_LIST.  taskbarOnly leaves out the
 * windows that skip the taskbar; otherwise only mapped windows count. */
- (NSArray *)clientWindowsForTaskbar:(BOOL)taskbarOnly;

/* Vendor names the window manager defines (S-PLAT-302, S-PLAT-307); a
 * call that needs an unset one answers NO. */
@property (nonatomic, copy) NSString *applicationActivationMessage;
@property (nonatomic, copy) NSString *spatialPathProperty;
@property (nonatomic, copy) NSString *navigationRequestProperty;

@end

#endif
