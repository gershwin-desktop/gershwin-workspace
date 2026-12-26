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
#define WTPErrorNested @"nested" /* -waitForIdle: served inside a wait */
#define WTPKeyWindow @"window"   /* -openFolder:newBrowser: window number */
#define WTPKeyEnabled @"enabled" /* -performMenuItem: validation result */

/* Window description keys (-windows). */
#define WTPWindowNumber @"number"         /* NSNumber */
#define WTPWindowKind @"kind"             /* see WTPKind* */
#define WTPWindowTitle @"title"           /* NSString */
#define WTPWindowFrame @"frame"           /* NSString */
#define WTPWindowContentRect @"contentRect" /* NSString: the frame without title bar and border;
                                                 absent in the old application */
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
#define WTPWindowScrollOffset @"scrollOffset" /* NSStringFromPoint: top left of the visible
                                                 part of the items, in the items' own
                                                 coordinates with y down; viewers only */
#define WTPWindowSelectedPaths @"selectedPaths" /* NSArray of paths, viewers and desktop */
#define WTPWindowFlowFrame @"flowFrame" /* NSString: the Item Flow pane over the list, screen
                                           coordinates; viewers in flow view only, absent in
                                           the old application */
#define WTPWindowFlowFront @"flowFront" /* path of the item in front of the Item Flow; viewers
                                           in flow view with items only, absent in the old
                                           application */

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
#define WTPItemName @"name"           /* file name with extension; a volume root by its volume name */
#define WTPItemPath @"path"           /* full path */
#define WTPItemFrame @"frame"         /* whole item, screen coordinates */
#define WTPItemIconFrame @"iconFrame" /* icon image, if the view draws one */
#define WTPItemLabelFrame @"labelFrame" /* name text or plate */
#define WTPItemSelected @"selected"   /* BOOL */
#define WTPItemDimmed @"dimmed"       /* BOOL: drawn dimmed (cut, hidden) */
#define WTPItemLabel @"label"         /* NSNumber 0-7, Finder label index */
#define WTPItemEditing @"editing"     /* BOOL: name editor open */
#define WTPItemVisible @"visible"     /* BOOL: inside the visible rect */
/* List views only (an addition, see below): */
#define WTPItemLevel @"level"         /* NSNumber: 0 for the folder's own items, 1 for the
                                         rows of an expanded folder among them, ... */
#define WTPItemCells @"cells"         /* NSDictionary: list column name (as -setViewOption:
                                         names it, plus "name") -> the text shown */

/* Network window items only (an addition): the picture an entry wears,
 * "computer", "fileServer", "printer", "networkFolder" (a workgroup) or
 * "sharePoint" (a share). */
#define WTPItemIconKind @"iconKind"

/* Control description keys (-controlsInWindow:, an addition). */
#define WTPControlKind @"kind"        /* "content" (one entry, the content view itself),
                                         "button", "popUpButton", "radioButton",
                                         "checkbox", "textField", "label", "table",
                                         "image", "segmentedControl" */
#define WTPControlTitle @"title"      /* a button's title, a field's or a label's text,
                                         a segmented control's labels joined by "|" */
#define WTPControlFrame @"frame"      /* NSStringFromRect in points, in the content
                                         view, origin at its top left, y down */
#define WTPControlDefault @"default"  /* BOOL: Return presses it */
#define WTPControlEnabled @"enabled"  /* BOOL */

/* Sidebar row description keys (-sidebarRowsInWindow:, an addition). */
#define WTPSidebarSection @"section"  /* title of the section the row is in, as shown */
#define WTPSidebarTitle @"title"      /* as shown */
#define WTPSidebarPath @"path"        /* the place it shows, absent for a search */
#define WTPSidebarEject @"eject"      /* BOOL: has an eject button */

/* Column description keys (-columnsInWindow:). */
#define WTPColumnPath @"path"         /* folder listed, or the item previewed */
#define WTPColumnPreview @"preview"   /* BOOL: a preview of one item, not a listing */
#define WTPColumnFrame @"frame"       /* screen coordinates */
#define WTPColumnScrollOffset @"scrollOffset" /* as WTPWindowScrollOffset, per column */

/* Toolbar item description keys (-toolbarItemsInWindow:). */
#define WTPToolbarLabel @"label"      /* as shown, localized */
#define WTPToolbarEnabled @"enabled"  /* BOOL, after validation */
#define WTPToolbarFrame @"frame"      /* screen coordinates, zero when not shown */
#define WTPToolbarSelected @"selected" /* BOOL: the item drawn selected, as the pane shown */

/* Keys of a drop payload (-dropPayload:inWindow:atPoint:). */
#define WTPDropText @"text"           /* NSString: plain text, as dragged from another program */
#define WTPDropURL @"url"             /* NSString: a link, as a browser's address would drag it */
#define WTPDropPaths @"paths"         /* NSArray: full paths of files, as another window drags them */
#define WTPDropOperation @"operation" /* "move", "copy" or "link"; default as the drop would pick */

/* Mouse action keys (-mouse:inWindow:). */
#define WTPMouseKind @"kind"          /* "click" or "drag" */
#define WTPMousePoint @"point"        /* NSStringFromPoint, screen coordinates */
#define WTPMouseToPoint @"toPoint"    /* "drag": where the button is released */
#define WTPMouseClicks @"clicks"      /* NSNumber, default 1: rapid clicks ("click"), or the
                                         click count of the press ("drag") */
#define WTPMouseModifiers @"modifiers" /* as -typeKeys: ("cmd", "alt", "ctrl", "shift") */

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
 * directory still loading.  WTPKeyOK is NO when timeout elapsed first, or
 * with WTPKeyError WTPErrorNested at once when the request was served
 * inside a wait of the application's own (for the answer to a call it
 * made, or a modal session already answered): what it waits for goes on
 * only after this request returns, so the caller asks again. */
- (NSDictionary *)waitForIdle:(NSTimeInterval)timeout;

/* Queries. */
- (NSArray *)windows;                              /* of window dictionaries */
/* Of item dictionaries, in display order: the items of a viewer window
 * and of the desktop (the disks first, then the files on it). */
- (NSArray *)itemsInWindow:(NSNumber *)window;
- (NSArray *)menuItemsUnder:(NSString *)menuPath;  /* "" for the top level */
- (NSArray *)dockTiles;
- (NSArray *)operations;

/* Commands. */

/* Opens a folder window as a double-click on it would ("window" key: the
 * window number), or in a browsing window when newBrowser is YES. */
- (NSDictionary *)openFolder:(NSString *)path newBrowser:(BOOL)newBrowser;

/* Makes the window key and selects exactly the named items in it (a viewer
 * or the desktop; on the desktop an item is named as -itemsInWindow: shows
 * it). */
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

/* Additions (version 1 stays; an app that lacks one answers a failure). */

/* The columns of a column view, left to right, as dictionaries with the
 * WTPColumn* keys; empty for any other window.  -itemsInWindow: answers the
 * items of the last listing column, with frames, as the other views do. */
- (NSArray *)columnsInWindow:(NSNumber *)window;

/* The toolbar of a viewer window, or of another window that has one (the
 * Preferences window's panes), left to right, as dictionaries with the
 * WTPToolbar* keys; empty when the window has none.  Items are validated
 * first, as the window would before showing them. */
- (NSArray *)toolbarItemsInWindow:(NSNumber *)window;

/* Types text into the toolbar's search field and starts the search, as a
 * user typing it would.  An empty string clears the field. */
- (NSDictionary *)typeIntoSearchField:(NSString *)text inWindow:(NSNumber *)window;

/* One mouse gesture in a window, built from WTPMouse* keys.  "click" is
 * a press and release at point, repeated clicks times in a row (2 is a
 * double click: the presses count 1 and 2);
 * "drag" presses at point, moves to toPoint and releases there.  A drag that
 * starts on an item would begin a drag-and-drop session, which cannot run
 * without a pointer grab, so it is answered as an error; use -dragItems:... or
 * -dropPayload:... for those.  A right click or control-click is no mouse
 * action: use -contextMenuItemsAtPoint:inWindow:. */
- (NSDictionary *)mouse:(bycopy NSDictionary *)action inWindow:(NSNumber *)window;

/* The items (WTPMenu* keys, path is the title) of the context menu a right
 * click at point would open, built the way the click builds it: the click
 * changes the selection as it would, observable through -itemsInWindow:.  An
 * empty array when no menu would open. */
- (NSArray *)contextMenuItemsAtPoint:(NSString *)point inWindow:(NSNumber *)window;

/* Chooses the item titled title (as shown) of that context menu, as a click
 * on it would.  The command runs after the answer is sent, as it may raise a
 * modal question. */
- (NSDictionary *)performContextMenuItem:(NSString *)title
                                 atPoint:(NSString *)point
                                inWindow:(NSNumber *)window;

/* Scrolls the items of a viewer so the visible part starts at offset (a
 * point string as WTPWindowScrollOffset). */
- (NSDictionary *)scrollWindow:(NSNumber *)window toOffset:(NSString *)offset;

/* Drops something that arrives from outside the window onto the window at
 * point (screen coordinates; "" means the middle of the visible items, an
 * item's frame hits that item).  The payload has WTPDrop* keys.  Answers
 * the drop's result: ok NO when the target refused it. */
- (NSDictionary *)dropPayload:(bycopy NSDictionary *)payload
                     inWindow:(NSNumber *)window
                      atPoint:(NSString *)point;

/* Sets one view option of a folder window as the view options panel would:
 * "backgroundPicture" (path of an image, "" for the default background),
 * "listColumns" (array of the optional list columns shown, by name:
 * "dateModified", "dateCreated", "size", "kind", "label", "version",
 * "comments", "dateLastOpened"; the others are hidden, the name column is
 * always shown), "sortColumn" (a list column name, as a click on its
 * header would choose it the first time, in its own default direction).  Answers an error when the window shows another kind of
 * view. */
- (NSDictionary *)setViewOption:(NSString *)option toValue:(bycopy id)value ofWindow:(NSNumber *)window;

/* The additions below are answered by WorkspaceNext only; the shipping
 * application leaves them out, and a test that needs one dashes there. */
@optional

/* An addition: the controls of any window (a panel, a dialog, a sheet), as
 * WTPControl* dictionaries, first the content view, then its controls in
 * view order; the controls of a table's rows and of a toolbar are left out. */
- (NSArray *)controlsInWindow:(NSNumber *)window;

/* An addition: the rows of a viewer's sidebar, unfolded sections only, as
 * WTPSidebar* dictionaries; empty without a sidebar. */
- (NSArray *)sidebarRowsInWindow:(NSNumber *)window;

/* An addition: servers the Network window and the sidebar show beside the
 * ones the application discovers, as if they had answered on the network.
 * Each a dictionary of "name", "address" (IPv4), "protocols" (array of
 * "smb", "sftp", "printing"), and optionally "model" (what the server says
 * it is) and "workgroup". */
- (NSDictionary *)addNetworkHosts:(bycopy NSArray *)hosts;

@end
