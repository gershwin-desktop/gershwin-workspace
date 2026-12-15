/*
 * GSGlobalShortcutsManager.h
 *
 * Global shortcuts manager for GNUstep Workspace
 * Handles system-wide keyboard shortcuts and their associated commands
 */

#ifndef GS_GLOBAL_SHORTCUTS_MANAGER_H
#define GS_GLOBAL_SHORTCUTS_MANAGER_H

#import <Foundation/Foundation.h>
#import <Foundation/NSRunLoop.h>
#import "GSGlobalShortcutsState.h"
#ifndef _WIN32
#include <X11/Xlib.h>
#endif

// Conforms to RunLoopEvents so the shortcuts X connection can wake the
// run loop only when it actually has data, instead of being polled.
@interface GSGlobalShortcutsManager : NSObject <RunLoopEvents>
{
    NSMutableDictionary *shortcuts;
#ifndef _WIN32
    Display *display;
    Window rootWindow;
#else
    void *display;
    unsigned long rootWindow;
#endif
    unsigned int numlock_mask;
    unsigned int capslock_mask;
    unsigned int scrolllock_mask;
    GSGlobalShortcutsState state;
    BOOL verbose;
    time_t lastDefaultsModTime;
    NSString *defaultsDomain;

    // fd of the shortcuts' own X connection, registered with the run loop
    // (ET_RDESC) so events are drained only when the socket is readable
    int xEventQueueFd;
    BOOL runLoopSourceAdded;

    // Close window shortcut (Alt+W / Cmd+W in Gershwin)
    // Keycode for 'w' (0 if not available/initialized)
    int closeWindowKeyCode;
    // Modifier mask for Alt (Mod1Mask)
    unsigned int closeWindowModifier;
}

/**
 * Get the shared global shortcuts manager instance
 */
+ (GSGlobalShortcutsManager *)sharedManager;

/**
 * Initialize and start the global shortcuts manager
 * This should be called during application startup
 */
- (BOOL)startWithVerbose:(BOOL)verboseLogging;

/**
 * Stop the global shortcuts manager
 */
- (void)stop;

/**
 * Whether the shortcuts are in force (GSGlobalShortcutsState.h)
 */
- (GSGlobalShortcutsState)state;

/**
 * Load shortcuts from GNUstep defaults
 */
- (BOOL)loadShortcuts;

/**
 * Show alert when a global shortcut command fails to execute
 */
- (void)showCommandFailureAlert:(NSString *)command shortcut:(NSString *)shortcut;

/**
 * Process shortcuts data directly from IPC notification
 */
- (void)processShortcutsData:(NSArray *)shortcutsArray;

/**
 * Reload shortcuts if the configuration has changed
 */
- (void)reloadShortcutsIfChanged;

/**
 * Notification handler for GlobalShortcuts configuration changes
 */
- (void)globalShortcutsConfigurationChanged:(NSNotification *)notification;

/**
 * Grab the Alt+W (Cmd+W) close window shortcut at the X11 level
 */
- (void)grabCloseWindowShortcut;

/**
 * Ungrab the Alt+W (Cmd+W) close window shortcut
 */
- (void)ungrabCloseWindowShortcut;

/**
 * Ungrab a specific key combination
 */
- (void)ungrabKeyCombo:(NSString *)keyCombo;

/**
 * Ungrab all currently grabbed keys
 */
- (void)ungrabAllKeys;

/**
 * Temporarily disable all shortcuts (for key capture)
 */
- (void)temporarilyDisableAllShortcuts:(NSNotification *)notification;

/**
 * Re-enable all shortcuts after key capture
 */
- (void)reEnableAllShortcuts:(NSNotification *)notification;

@end

#endif
