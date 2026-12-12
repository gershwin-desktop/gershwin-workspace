/* GWViewer.h
 *  
 * Copyright (C) 2004-2013 Free Software Foundation, Inc.
 *
 * Author: Enrico Sersale <enrico@imago.ro>
 * Date: July 2004
 *
 * This file is part of the GNUstep Workspace application
 *
 * This program is free software; you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation; either version 2 of the License, or
 * (at your option) any later version.
 * 
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 * 
 * You should have received a copy of the GNU General Public License
 * along with this program; if not, write to the Free Software
 * Foundation, Inc., 31 Milk Street #960789 Boston, MA 02196 USA.
 */



#import "GWViewerBase.h"

@class GWViewersManager;
@class FSNode;
@class FSNodeRep;
@class GWViewerWindow;
@class GWViewerSplit;
#import "GWViewerBase.h"

@class GWViewerSidebar;
@class GWViewerScrollView;
@class GWViewerIconsPath;
@class GWViewerPathsScroll;
@class GWViewerStatusBar;
@class GWViewerBrowserPreview;
@class GWViewerToolbar;
@class GWViewerItemFlow;
@class GWSearchController;
@class GWTrashBar;
@class GWSearchQuery;
@class NSView;
@class Workspace;

@interface GWViewer : GWViewerBase {
  GWViewerSplit *split;
  GWViewerSidebar *sidebar;
  float sidebarWidth;
  BOOL showSidebar; /* sidebar visible in this browsing viewer */
  BOOL showPathbar; /* path bar under the contents (bwsp ShowPathbar) */
  BOOL showStatusBar; /* item count and room left, under the path bar */
  NSView *lowBox;
  GWViewerPathsScroll *pathsScroll;
  GWViewerStatusBar *statusBar;
  GWViewerIconsPath *pathsView;
  GWViewerScrollView *nviewScroll;
  GWViewerToolbar *toolbarController;
  /* The carousel above the list in Item Flow view, nil in other views. */
  GWViewerItemFlow *itemFlow;

  GWViewType viewType;

  BOOL rootViewer; /* base path = root */
  BOOL firstRootViewer; /* special first viewer */
  NSString *defaultsKeyStr;

  /* CONTENT rect (GNUstep bottom-left coords) to re-apply after the window is
   * mapped.  The setFrame: in init runs before the WM has framed the window,
   * when _NET_FRAME_EXTENTS is not yet available, so GNUstep guesses the
   * decoration size; activate waits for the WM's real extents, converts to the
   * full frame with them, and calls setFrame: - which is then exact and keeps
   * GNUstep's frame bookkeeping in sync with the real X client. */
  NSRect pendingRestoreFrame;
  BOOL hasPendingRestoreFrame;

  /* Set when the folder opened without stored geometry: it is then arranged
   * once, before it is first shown. */
  BOOL arrangeLogicallyPending;
  /* Set while the window shows search results in place of a folder; the
   * folder and its view come back when the search ends. */
  GWSearchController *search;
  /* Over the items while the window shows the Trash; lowBox holds it. */
  GWTrashBar *trashBar;
  FSNode *folderBeforeSearch;
  GWViewType viewTypeBeforeSearch;
}

- (id)initForNode:(FSNode *)node
         inWindow:(GWViewerWindow *)win
         showType:(GWViewType)stype
    showSelection:(BOOL)showsel
	  withKey:(NSString *)key;

- (FSNode *)baseNode;
- (BOOL)isShowingNode:(FSNode *)anode;
- (BOOL)isShowingPath:(NSString *)apath;
- (void)createSubviews;

- (CGFloat)pathBarHeight;
- (void)unloadFromNode:(FSNode *)anode;
- (void)updateShownSelection;
- (FSNode *)shownNode;
- (void)showNodeWithoutHistory:(FSNode *)node;
- (void)navigateToNode:(FSNode *)node;

/* Re-base the viewer window to a new node (sidebar navigation).
   Recreates the node view, updates the window title and path bar,
   and adds the new base to the window's history. */
- (void)openNodeInPlace:(FSNode *)newBase;

/* The same without a history entry: Back and Forward use it to return to a
 * folder outside the window's current base. */
- (void)rebaseOnNode:(FSNode *)newBase;

- (GWViewerWindow *)win;
- (GWViewType)viewType;
- (BOOL)isSpatial;
- (int)vtype;

/* the first among root viewers, the default Viewer */
- (BOOL)isFirstRootViewer;

/* returns the key used in the defaults (prefsname) */
- (NSString *)defaultsKey;

- (void)activate;
- (void)tileViews;
- (CGFloat)defaultSidebarWidth;
- (void)setSidebarWidth:(CGFloat)w;
- (BOOL)isSidebarShown;
- (void)toggleSidebar:(id)sender;
- (void)setSidebarShown:(BOOL)shown;
- (BOOL)isPathBarShown;
- (void)setPathBarShown:(BOOL)shown;
- (void)setStatusBarShown:(BOOL)shown;
- (void)reloadSidebar;
- (void)invalidate;
- (void)unselectAllReps;
- (void)selectionChanged:(NSArray *)newsel;
- (void)multipleNodeViewDidSelectSubNode:(FSNode *)node;
- (void)pathsViewDidSelectIcon:(id)icon;
- (void)setSelectableNodesRange:(NSRange)range;
- (void)updeateInfoLabels;
- (BOOL)involvedByFileOperation:(NSDictionary *)opinfo;
- (void)nodeContentsDidChange:(NSDictionary *)info;
- (void)watchedPathChanged:(NSDictionary *)info;
- (void)columnsWidthChanged:(NSNotification *)notification;

- (void)updateDefaults;

/* Search in the window: the results take the folder's place under a
 * search bar until the search ends. */
- (BOOL)isSearching;
- (GWSearchController *)searchController;
/* Shows the results of a query, in place of the folder or the search the
 * window shows. */
- (void)showSearchQuery:(GWSearchQuery *)query;
/* What File > Find does: a search in the shown folder, typed in the
 * window's search field. */
- (void)beginFind;
/* The text typed in the window's search field. */
- (void)searchForText:(NSString *)text;
/* Shows the folder the window showed before the search. */
- (void)endSearch;
/* Shows one of the searches the sidebar lists under Search For. */
- (void)showBuiltInSearch:(int)which;
/* Shows what a smart folder finds; NO, after telling why, for one that
 * cannot be shown. */
- (BOOL)showSmartFolderAtPath:(NSString *)path;
/* Back ends the search rather than stepping in the history. */
- (BOOL)canLeaveSearchBackward;

@end


//
// GWViewerWindow Delegate Methods
//
@interface GWViewer (GWViewerWindowDelegateMethods)

- (void)openSelectionInNewViewer:(BOOL)newv;
- (void)setViewerBehaviour:(id)sender;
- (void)setViewerType:(id)sender;
/* The view type picked in the window (menu or toolbar), kept for the
 * folder like any choice the user makes. */
- (void)showViewType:(GWViewType)type;
- (void)setExtendedShownType:(id)sender;
- (void)selectAllInViewer;
- (void)showTerminal;
- (BOOL)validateItem:(id)menuItem;

@end

/* Shared view-type helpers used by both the browsing GWViewer and the
 * spatial GWSpatialViewer.  The GWViewType enum is the canonical
 * representation; the string names ("Icon"/"List"/"Browser") are only a
 * legacy form used by GWSpatialViewer's defaults and DS_Store, so the
 * conversion lives here once. */
@interface NSObject (GWViewTypeHelpers)

/* Converts a GWViewType enum to its legacy string name, or nil. */
- (NSString *)GWViewTypeName:(GWViewType)type;

/* Converts a legacy string name to a GWViewType, or 0 if unknown. */
- (GWViewType)GWViewTypeFromName:(NSString *)name;

/* Resolves the requested view type from a menu sender, preferring its tag
 * (which carries the GWViewType) and falling back to parsing the localized
 * title for senders that only provide a title.  Returns 0 if it cannot be
 * determined. */
- (GWViewType)GWViewTypeFromSender:(id)sender;

@end

