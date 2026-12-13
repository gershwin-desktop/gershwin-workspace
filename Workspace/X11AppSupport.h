/* X11AppSupport.h
 *
 * Author: Gershwin Team
 * Date: December 2025
 */

#ifndef X11_APP_SUPPORT_H
#define X11_APP_SUPPORT_H

#import <Foundation/Foundation.h>

/* GWNativeWindowID is the native window id type used by the frame extent
 * helpers below (the X11 Window id on X11; unused on Windows). */
typedef unsigned long GWNativeWindowID;

#ifndef _WIN32
#include <X11/Xlib.h>
#else
/* No X server on Windows: the snapshot's display handle is a placeholder. */
typedef void Display;
#endif

/**
 * X11AppSupport provides native X11 window management for non-GNUstep
 * applications in the Dock.
 *
 * This uses Xlib directly for window operations and simple timer-based
 * polling (250ms) to monitor process lifecycle.
 */

@class GWLaunchedApp;
@class GWWindowOwnership;

/* The window ownership rules (GWWindowOwnership.h) for one application,
 * with the installed bundles' WM_CLASS claims and this system's process
 * tree.  launchedPID is 0 when the application's process is not known. */
GWWindowOwnership *GWX11OwnershipForApplication(NSString *name, NSString *path,
                                                pid_t launchedPID);

#pragma mark - X11 Window Information

/**
 * Represents an X11 window with associated metadata.
 */
@interface GWX11WindowInfo : NSObject
{
    unsigned long windowID;
    NSString *windowName;
    NSString *windowClass;
    NSString *windowInstance;
    pid_t ownerPID;
    BOOL isHidden;
    BOOL isIconified;
    BOOL skipsTaskbar;
}

@property (nonatomic, assign) unsigned long windowID;
@property (nonatomic, copy) NSString *windowName;
@property (nonatomic, copy) NSString *windowClass;
/** WM_CLASS res_name, the program's own name for itself. */
@property (nonatomic, copy) NSString *windowInstance;
@property (nonatomic, assign) pid_t ownerPID;
@property (nonatomic, assign) BOOL isHidden;
@property (nonatomic, assign) BOOL isIconified;
@property (nonatomic, assign) BOOL skipsTaskbar;

+ (instancetype)infoWithWindowID:(unsigned long)wid;

@end

#pragma mark - X11 Client Snapshot

@class GWX11WindowManager;

/**
 * One reading of the X server's client list, taken on the first question
 * asked of it.  Every question about the same moment (the Dock refreshing
 * all of its icons, the app monitor checking every registered app) is
 * answered from that one reading instead of walking the whole client list
 * again per question, which cost a round trip per window per question.
 *
 * The reading is bound to the X connection of the thread that asks first:
 * keep a snapshot on one thread and drop it before that thread's
 * -closeThreadDisplay.  Answers describe the moment of the first question.
 */
@interface GWX11ClientSnapshot : NSObject
{
    GWX11WindowManager *manager;
    Display *display;
    NSMutableArray *clients;
    BOOL loaded;
}

- (id)initWithManager:(GWX11WindowManager *)aManager;

/** YES if the process owns a mapped window that is not marked to skip the
 * taskbar. */
- (BOOL)hasVisibleWindowsForPID:(pid_t)pid;

/** GWX11WindowInfo for every window of the process that is not marked to
 * skip the taskbar. */
- (NSArray *)windowsForPID:(pid_t)pid;

/** GWX11WindowInfo for every taskbar window of another process of this
 * user that belongs to the application (GWWindowOwnership). */
- (NSArray *)windowsOfApplication:(GWWindowOwnership *)app;

/** Like -windowsOfApplication:, but every mapped window counts, whether or
 * not it skips the taskbar - utility windows and panels included. */
- (NSArray *)mappedWindowsOfApplication:(GWWindowOwnership *)app;

/** GWX11WindowInfo for every client window of another process of this
 * session (same user, same display), in client list order, whatever its
 * type: what the Dock adopts when Workspace starts. */
- (NSArray *)sessionWindows;

@end

#pragma mark - X11 Window Operations

/**
 * Provides direct X11 window management operations.
 * All methods are thread-safe and handle X11 display connections internally.
 */
@interface GWX11WindowManager : NSObject

/**
 * Returns the shared window manager instance.
 */
+ (instancetype)sharedManager;

/**
 * Closes the X11 connection this thread has been using, if any.
 * A thread that runs window queries and then ends must call this, or the
 * X server keeps one client per thread that ever ran.
 */
- (void)closeThreadDisplay;

#pragma mark Window Discovery

/**
 * A fresh, unread snapshot of the client list for the calling thread.
 * Ask it several questions where each would otherwise walk the client list.
 */
- (GWX11ClientSnapshot *)clientSnapshot;

/**
 * Returns all client windows from the window manager's client list.
 * @return Array of GWX11WindowInfo objects
 */
- (NSArray *)allClientWindows;

/**
 * Finds windows owned by a specific process.
 * @param pid The process ID to search for
 * @return Array of GWX11WindowInfo objects
 */
- (NSArray *)windowsForPID:(pid_t)pid;

/**
 * Finds the taskbar windows that belong to an application.
 * @param app The application (GWX11OwnershipForApplication)
 * @return Array of GWX11WindowInfo objects
 */
- (NSArray *)windowsOfApplication:(GWWindowOwnership *)app;

/**
 * Finds the first window owned by a specific process.
 * @param pid The process ID
 * @return Window ID or 0 if not found
 */
- (unsigned long)findWindowByPID:(pid_t)pid;

#pragma mark Window Activation

/**
 * Activates (raises and focuses) a window by ID.
 * Uses _NET_ACTIVE_WINDOW for EWMH-compliant window managers.
 * @param windowID The X11 window ID
 * @return YES if successful
 */
- (BOOL)activateWindow:(unsigned long)windowID;

/**
 * Activates all windows owned by a process.
 * @param pid The process ID
 * @return YES if at least one window was activated
 */
- (BOOL)activateWindowsForPID:(pid_t)pid;

/**
 * Makes an application the frontmost one without focusing a window of it
 * (it has none, or its desktop was clicked), so that the global menu bar
 * shows its menu: asks the window manager with a _ACTIVATE_APPLICATION
 * client message.
 * @param pid The process ID
 * @return YES if the request was sent
 */
- (BOOL)makeApplicationFrontmostWithPID:(pid_t)pid;

/**
 * Called when a process has exited: if it was the frontmost application
 * (one without a window, which leaves no window for the focus to move
 * from), the calling application becomes the frontmost one, so the menu bar
 * does not keep showing the menu of an application that is gone.
 * @param pid The process ID that exited
 */
- (void)frontmostApplicationExited:(pid_t)pid;

/**
 * Activates the windows that belong to an application.
 * @param app The application
 * @return YES if at least one window was activated
 */
- (BOOL)activateWindowsOfApplication:(GWWindowOwnership *)app;

#pragma mark Window Hide/Show (Iconify)

/**
 * Iconifies (minimizes) a window.
 * @param windowID The X11 window ID
 * @return YES if successful
 */
- (BOOL)iconifyWindow:(unsigned long)windowID;

/**
 * Iconifies all windows owned by a process.
 * @param pid The process ID
 * @return YES if at least one window was iconified
 */
- (BOOL)iconifyWindowsForPID:(pid_t)pid;

/**
 * Iconifies the windows that belong to an application.
 * @param app The application
 * @return YES if at least one window was iconified
 */
- (BOOL)iconifyWindowsOfApplication:(GWWindowOwnership *)app;

/**
 * Iconifies every window that no GNUstep application owns, apart from those
 * of one process.
 * @param pid The process whose windows stay, or 0
 * @return YES if at least one window was iconified
 */
- (BOOL)iconifyNonGNUstepWindowsExceptPID:(pid_t)pid;

/**
 * Restores every iconified window, whichever application owns it.
 * @return YES if at least one window was restored
 */
- (BOOL)restoreIconifiedWindows;

/**
 * Restores (de-iconifies) a window.
 * @param windowID The X11 window ID
 * @return YES if successful
 */
- (BOOL)restoreWindow:(unsigned long)windowID;

/**
 * Restores all windows owned by a process.
 * @param pid The process ID
 * @return YES if at least one window was restored
 */
- (BOOL)restoreWindowsForPID:(pid_t)pid;

/**
 * Restores the windows that belong to an application.
 * @param app The application
 * @return YES if at least one window was restored
 */
- (BOOL)restoreWindowsOfApplication:(GWWindowOwnership *)app;

#pragma mark Window Icon Geometry

/**
 * Updates _NET_WM_ICON_GEOMETRY for all windows owned by a process.
 * @param rect The icon rectangle in root window coordinates
 * @param pid The process ID
 * @return YES if at least one window was updated
 */
- (BOOL)setIconGeometry:(NSRect)rect forPID:(pid_t)pid;

/**
 * Updates _NET_WM_ICON_GEOMETRY for the windows of an application.
 * @param rect The icon rectangle in root window coordinates
 * @param app The application
 * @return YES if at least one window was updated
 */
- (BOOL)setIconGeometry:(NSRect)rect forApplication:(GWWindowOwnership *)app;

#pragma mark Window State Queries

/**
 * Checks if a window is currently iconified (minimized).
 * @param windowID The X11 window ID
 * @return YES if iconified
 */
- (BOOL)isWindowIconified:(unsigned long)windowID;

/**
 * Checks if a window is currently visible (mapped and not iconified).
 * @param windowID The X11 window ID
 * @return YES if visible
 */
- (BOOL)isWindowVisible:(unsigned long)windowID;

/**
 * Checks if any window exists for a process.
 * @param pid The process ID
 * @return YES if at least one window exists
 */
- (BOOL)hasWindowsForPID:(pid_t)pid;

/**
 * Checks if any window of an application exists.
 * @param app The application
 * @return YES if at least one window exists
 */
- (BOOL)hasWindowsOfApplication:(GWWindowOwnership *)app;

#pragma mark Window Closing

/**
 * Requests a window to close gracefully using WM_DELETE_WINDOW.
 * @param windowID The X11 window ID
 * @return YES if the request was sent
 */
- (BOOL)closeWindow:(unsigned long)windowID;

/**
 * Requests all windows for a process to close gracefully.
 * @param pid The process ID
 * @return YES if at least one close request was sent
 */
- (BOOL)closeWindowsForPID:(pid_t)pid;

/**
 * Ask the WindowManager to play the close animation for a window:
 * shrink+fade toward the folder icon's target rect, or a plain fade
 * when no target is available.  Sends a _WINDOW_CLOSE_ANIMATION client
 * message to the WM while the window is still mapped (the message name is
 * deliberately vendor-neutral, like the _WINDOW_BIRTH_ANIMATION atoms, so the
 * protocol could be standardized).
 * @param windowID The X11 window ID
 * @param targetRect Target screen rect in Cocoa (bottom-left origin), or
 *                   NSZeroRect for a plain fade
 * @return YES if the request was sent
 */
- (BOOL)animateWindowClose:(unsigned long)windowID
               targetRect:(NSRect)targetRect;

/**
 * Whether the running WindowManager implements the window-animation protocol
 * (it advertises _WINDOW_BIRTH_ANIMATION and _WINDOW_CLOSE_ANIMATION in its
 * _NET_SUPPORTED property).  Workspace only sets the birth property / sends
 * the close-animation message when this is true; otherwise it relies on its
 * own plain fade so the window closes normally under a WM that does not
 * consume these atoms.
 */
- (BOOL)windowManagerSupportsWindowAnimation;

/* Measure the CONTENT rect of a window in GNUstep screen coords (bottom-left
 * origin) from its actual X11 client geometry (the client window is the
 * content area; the WM wraps it in a frame).  This is exact where GNUstep's
 * own frame tracking can be a couple of px off.  See X11AppSupport.m. */
- (BOOL)contentRectFromXGeometry:(GWNativeWindowID)xwindow
                    screenHeight:(CGFloat)screenHeight
                        outRect:(NSRect *)outRect;
/* The work area the WM keeps windows in (_NET_WORKAREA: the screen less
 * the menu bar, the Dock and any other panel's strut) in GNUstep screen
 * coords (bottom-left origin).  NO when the WM does not publish one.  See
 * X11AppSupport.m. */
- (BOOL)workAreaForScreenHeight:(CGFloat)screenHeight outRect:(NSRect *)outRect;
/* Read the WM's real _NET_FRAME_EXTENTS for a client window.  The extents are
 * absent until the WM has framed the window, so callers must retry until this
 * returns YES.  See X11AppSupport.m. */
- (BOOL)frameExtentsForWindow:(GWNativeWindowID)xwindow
                      outLeft:(unsigned long *)l
                     outRight:(unsigned long *)r
                      outTop:(unsigned long *)t
                   outBottom:(unsigned long *)b;

/* Whether a client window currently has a settled, persisted geometry: it
 * must be mapped (IsViewable) and framed by the WM (_NET_FRAME_EXTENTS with a
 * positive top).  An unmapped ghost window or one caught mid-framing (extents
 * not yet set) sits at a transient/bogus position; callers should not persist
 * geometry from such a window.  See X11AppSupport.m. */
- (BOOL)windowIsMappedAndFramed:(GWNativeWindowID)xwindow;

@end

#pragma mark - X11 Application Manager

/**
 * Delegate protocol for X11 application events.
 */
@protocol GWX11AppManagerDelegate <NSObject>

- (void)x11AppDidLaunch:(NSString *)appName path:(NSString *)appPath pid:(pid_t)pid;
- (void)x11AppDidTerminate:(NSString *)appName path:(NSString *)appPath;
- (void)x11AppWindowsDidAppear:(NSString *)appName path:(NSString *)appPath;

@end

/**
 * Manages X11 (non-GNUstep) applications for dock integration,
 * window management, and process lifecycle monitoring.
 *
 * Uses simple 250ms timer polling to check process status - efficient
 * and portable across all Unix-like systems.
 */
@interface GWX11AppManager : NSObject
{
    NSMutableDictionary *x11Apps;
    NSTimer *monitorTimer;
    id<GWX11AppManagerDelegate> delegate;
    /* One worker thread lives for as long as any app still needs its
     * windows looked for, so the X connection it opens (see
     * -[GWX11WindowManager openDisplay]'s per-thread cache) is paid for once
     * per monitoring session rather than once per 0.5s tick.  See
     * -ensureScanThreadRunning / -stopScanThread in X11AppSupport.m. */
    NSThread *scanThread;
    volatile BOOL scanThreadShouldStop;
}

@property (nonatomic, assign) id<GWX11AppManagerDelegate> delegate;

/**
 * Returns the shared X11 app manager instance.
 */
+ (instancetype)sharedManager;

/**
 * Registers an X11 application for monitoring.  Its windows are those of
 * the process and the processes it starts (GWWindowOwnership).
 * @param appName The application name
 * @param appPath The full path to the application
 * @param pid The process ID of the launched application
 */
- (void)registerX11App:(NSString *)appName
                  path:(NSString *)appPath
                   pid:(pid_t)pid;

/**
 * Unregisters an X11 application.
 * @param appName The application name
 */
- (void)unregisterX11App:(NSString *)appName;

/**
 * Checks if an application is registered as X11.
 * @param appName The application name
 * @return YES if registered
 */
- (BOOL)isX11App:(NSString *)appName;

/**
 * Activates an X11 application's windows.
 * @param appName The application name
 * @return YES if windows were activated
 */
- (BOOL)activateX11App:(NSString *)appName;

/**
 * Hides (iconifies) an X11 application's windows.
 * @param appName The application name
 * @return YES if windows were hidden
 */
- (BOOL)hideX11App:(NSString *)appName;

/**
 * Unhides (restores) an X11 application's windows.
 * @param appName The application name
 * @return YES if windows were restored
 */
- (BOOL)unhideX11App:(NSString *)appName;

/**
 * Checks if an X11 application has visible windows.
 * @param appName The application name
 * @return YES if the app has visible windows
 */
- (BOOL)x11AppHasVisibleWindows:(NSString *)appName;

/**
 * Gets the PID of a registered X11 application.
 * @param appName The application name
 * @return The PID or 0 if not registered
 */
- (pid_t)pidForX11App:(NSString *)appName;

/**
 * Requests an X11 application to quit gracefully.
 * @param appName The application name
 * @param timeout Seconds to wait before force-killing
 * @return YES if the quit was initiated
 */
- (BOOL)quitX11App:(NSString *)appName timeout:(NSTimeInterval)timeout;

/**
 * Checks if a process exists and is running.
 * @param pid The process ID
 * @return YES if the process exists
 */
- (BOOL)processExists:(pid_t)pid;

@end

/* Log which X connection broke and why before Xlib exits the process.  Call
 * once, after the AppKit display is open.  See X11AppSupport.m. */
void GWInstallX11IOErrorLogger(void);

/* Whether the window under the pointer belongs to another application.
 *
 * AppKit cannot tell: [NSApp windows] knows only our own windows, and the
 * X11 backend leaves +[NSWindow windowNumberAtPoint:...] and
 * -[GSDisplayServer findWindowAt:...] as stubs that answer 0.  A
 * free-position icon move needs the answer to become a file drag when the
 * pointer reaches a window of another application: the Desktop view lies
 * behind every window at NSDesktopWindowLevel, so the pointer never leaves
 * it, and a viewer window can be covered just the same.
 *
 * Answers NO whenever it cannot tell, because the cost of a wrong YES is an
 * icon move cancelled in the middle for no visible reason. */
BOOL GWForeignWindowIsUnderPointer(void);

#endif /* X11_APP_SUPPORT_H */
