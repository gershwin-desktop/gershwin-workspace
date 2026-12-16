/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* WTP.h - Workspace Test Protocol, version 1.
 *
 * The black-box interface that contract tests drive.  Both the current
 * Workspace and the rewrite implement it, so one test suite can run against
 * either (Documentation/rewrite/PLAN.md, section 4.2).  It deliberately
 * names no class of either implementation: everything crosses as property
 * list values (NSString, NSNumber, NSArray, NSDictionary).
 *
 * The app vends an object conforming to WTP under the Distributed Objects
 * name WTPConnectionName, only when it was started with -d.  Tests connect
 * with +[NSConnection rootProxyForConnectionWithRegisteredName:host:].
 *
 * Conventions
 * - A window is named by its window number (NSNumber), stable while it is
 *   open.
 * - Frames are strings as NSStringFromRect writes them, in screen
 *   coordinates (origin bottom left).
 * - Every command answers a dictionary with WTPKeyOK (BOOL) and, when it is
 *   NO, WTPKeyError (a short English reason).  Extra keys are named per
 *   method.
 * - Menu paths use the English titles joined by " > ", for example
 *   "View > as List"; the app maps them to the localized menu.
 * - Commands return once the action was performed, not once its effects
 *   settled; call -waitForIdle: before inspecting the result.
 */

#import <Foundation/Foundation.h>

#define WTPConnectionName @"WorkspaceTestProtocol"
#define WTPProtocolVersion 1

/* Keys of every answer. */
#define WTPKeyOK @"ok"
#define WTPKeyError @"error"
#define WTPKeyWindow @"window"   /* -openFolder:newBrowser: window number */
#define WTPKeyEnabled @"enabled" /* -performMenuItem: validation result */

/* Window description keys (-windows). */
#define WTPWindowNumber @"number"         /* NSNumber */
#define WTPWindowKind @"kind"             /* see WTPKind* */
#define WTPWindowTitle @"title"           /* NSString */
#define WTPWindowFrame @"frame"           /* NSString */
#define WTPWindowPath @"path"             /* folder shown, viewers only */
#define WTPWindowViewType @"viewType"     /* see WTPViewType*, viewers only */
#define WTPWindowSpatial @"spatial"       /* BOOL: spatial (no toolbar) window */
#define WTPWindowKey @"key"               /* BOOL */
#define WTPWindowMain @"main"             /* BOOL */
#define WTPWindowModal @"modal"           /* BOOL: the window a modal session runs for */
#define WTPWindowVisible @"visible"       /* BOOL */
#define WTPWindowFullScreen @"fullScreen" /* BOOL */
#define WTPWindowToolbar @"toolbar"       /* BOOL: toolbar shown */
#define WTPWindowSidebar @"sidebar"       /* BOOL */
#define WTPWindowPathBar @"pathBar"       /* BOOL */
#define WTPWindowStatusBar @"statusBar"   /* BOOL */
#define WTPWindowHasVScroller @"vScroller" /* BOOL: vertical scroller shown */
#define WTPWindowHasHScroller @"hScroller" /* BOOL: horizontal scroller shown */

#define WTPKindViewer @"viewer"
#define WTPKindDesktop @"desktop"
#define WTPKindDock @"dock"
#define WTPKindPanel @"panel"   /* Get Info, Inspector, operation progress... */
#define WTPKindOther @"other"

#define WTPViewTypeIcon @"icon"
#define WTPViewTypeList @"list"
#define WTPViewTypeColumn @"column"
#define WTPViewTypeFlow @"flow"

/* Item description keys (-itemsInWindow:). */
#define WTPItemName @"name"           /* displayed name */
#define WTPItemPath @"path"           /* full path */
#define WTPItemFrame @"frame"         /* whole item, screen coordinates */
#define WTPItemIconFrame @"iconFrame" /* icon image, if the view draws one */
#define WTPItemLabelFrame @"labelFrame" /* name text or plate */
#define WTPItemSelected @"selected"   /* BOOL */
#define WTPItemDimmed @"dimmed"       /* BOOL: drawn dimmed (cut, hidden) */
#define WTPItemLabel @"label"         /* NSNumber 0-7, Finder label index */
#define WTPItemEditing @"editing"     /* BOOL: name editor open */
#define WTPItemVisible @"visible"     /* BOOL: inside the visible rect */

/* Menu item description keys (-menuItemsUnder:). */
#define WTPMenuPath @"path"           /* English path */
#define WTPMenuTitle @"title"         /* as shown, localized */
#define WTPMenuEnabled @"enabled"     /* BOOL, after validation */
#define WTPMenuState @"state"         /* NSNumber: NSOffState, NSOnState, NSMixedState */
#define WTPMenuKey @"keyEquivalent"   /* NSString */
#define WTPMenuModifiers @"modifiers" /* NSNumber: NSEvent modifier mask */

/* Dock tile description keys (-dockTiles). */
#define WTPTileName @"name"
#define WTPTilePath @"path"
#define WTPTileRunning @"running"     /* BOOL */
#define WTPTileFrame @"frame"

/* Operation description keys (-operations). */
#define WTPOperationID @"id"          /* NSNumber */
#define WTPOperationType @"type"      /* "copy", "move", "link", "trash", "delete", ... */
#define WTPOperationState @"state"    /* "running", "paused", "waiting", "done", "failed" */
#define WTPOperationProgress @"progress" /* NSNumber 0.0-1.0 */

@protocol WTP

/* WTPProtocolVersion of the implementation. */
- (NSUInteger)wtpVersion;

/* Answers once the run loop has no pending work: no queued display, no
 * pending timers due within the next 50 ms, no file operation running, no
 * directory still loading.  WTPKeyOK is NO when timeout elapsed first. */
- (NSDictionary *)waitForIdle:(NSTimeInterval)timeout;

/* Queries. */
- (NSArray *)windows;                              /* of window dictionaries */
- (NSArray *)itemsInWindow:(NSNumber *)window;     /* of item dictionaries, in display order */
- (NSArray *)menuItemsUnder:(NSString *)menuPath;  /* "" for the top level */
- (NSArray *)dockTiles;
- (NSArray *)operations;

/* Commands. */

/* Opens a folder window as a double-click on it would ("window" key: the
 * window number), or in a browsing window when newBrowser is YES. */
- (NSDictionary *)openFolder:(NSString *)path newBrowser:(BOOL)newBrowser;

/* Makes the window key and selects exactly the named items in it. */
- (NSDictionary *)selectItems:(NSArray *)names inWindow:(NSNumber *)window;

/* Validates the menu item as the menu would, then performs it if enabled
 * ("enabled" key: the validation result). */
- (NSDictionary *)performMenuItem:(NSString *)menuPath;

/* Delivers key events to the window as typed: plain characters, and
 * named keys in braces, with modifiers, e.g. "{cmd+shift+n}", "{return}",
 * "{escape}", "{down}". */
- (NSDictionary *)typeKeys:(NSString *)keys inWindow:(NSNumber *)window;

/* Drags the named items of a window and drops them on a destination path,
 * as a mouse drag would; modifiers as in -typeKeys: ("cmd", "alt", "ctrl",
 * "shift"), comma separated, or "" for none. */
- (NSDictionary *)dragItems:(NSArray *)names
                   inWindow:(NSNumber *)window
                     toPath:(NSString *)destination
                  modifiers:(NSString *)modifiers;

- (NSDictionary *)setFrame:(NSString *)frame ofWindow:(NSNumber *)window;
- (NSDictionary *)setViewType:(NSString *)viewType ofWindow:(NSNumber *)window;
- (NSDictionary *)closeWindow:(NSNumber *)window;

/* Presses the button titled title (as shown, localized) in a window, a
 * modal panel included: the server answers while a modal session runs, and
 * the press happens after the answer is sent. */
- (NSDictionary *)pressButton:(NSString *)title inWindow:(NSNumber *)window;

@end
