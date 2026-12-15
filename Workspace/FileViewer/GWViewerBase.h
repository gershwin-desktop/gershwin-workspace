/* GWViewerBase.h
 *
 * Shared implementation for the browsing (GWViewer) and spatial
 * (GWSpatialViewer) viewer kinds.  Both viewers are windows showing a
 * folder; they differ only in their chrome (sidebar/paths bar vs.
 * popup/labels) and a few mode-specific behaviours.  Everything that is
 * identical between them lives here, so the two concrete classes only
 * contain their own layout and mode-specific logic.
 *
 * Copyright (C) 2004-2026 Free Software Foundation, Inc.
 *
 * This file is part of the GNUstep Workspace application
 *
 * This program is free software; you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation; either version 2 of the License, or
 * (at your option) any later version.
 */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import "FSNodeRep.h"

typedef enum
  {
    GWViewTypeBrowser = 1,
    GWViewTypeIcon,
    GWViewTypeList,
    /* Only in a build configured with --enable-itemflow. */
    GWViewTypeItemFlow
  } GWViewType;

@class GWViewerWindow;
@class GWViewerBrowserPreview;
@class FSNode;
@class GWViewersManager;
@class GWNavigationHistory;
@class Workspace;
@class DSStoreInfo;

typedef enum {
  GWViewerOpen = 0,
  GWViewerInvalidated,
  GWViewerClosing
} GWViewerPhase;

@interface GWViewerBase : NSObject
{
  GWViewerWindow *vwrwin;
  id nodeView;

  /* Rightmost "Contents" preview pane, shown when the user enables the
   * "Show Inspector" toggle, in any view type. */
  GWViewerBrowserPreview *previewPane;
  BOOL showInspector;

  NSDictionary *viewerPrefs;

  int visibleCols;
  int resizeIncrement;

  FSNode *baseNode;
  NSArray *baseNodeArray;
  NSArray *lastSelection;
  NSMutableArray *watchedNodes;

  FSNodeRep *fsnodeRep;

  GWNavigationHistory *navigationHistory;

  /* Open; Invalidated when its folder went away (it closes without
   * saving or telling the manager, which already let it go); Closing
   * once its window is closing. Neither of the last two goes back to
   * Open. */
  GWViewerPhase phase;

  GWViewersManager *manager;
  Workspace *gworkspace;

  NSNotificationCenter *nc;

  /* The user picked the view type in this window; only then is it kept
   * per folder (vstl), as Finder keeps it only for "Always open in". */
  BOOL viewTypeChosenByUser;

  /* A folder's stored scroll position (icon or list view), waiting for the
   * scroll to the top that opening and navigating end with, which would
   * otherwise drop it. */
  NSValue *pendingScrollPosition;

  /* The node view's options right after the folder's were applied; the
   * folder's icvp / lsvp is written on close only when they changed. */
  NSDictionary *appliedViewState;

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
}

/* Finder's per-folder options (.DS_Store icvp/lsvp) onto the node view. */
- (void)applyFolderViewOptions:(DSStoreInfo *)info includingScrollPosition:(BOOL)scroll;

/* The bars a viewer kind has, into bwsp.  Finder 10.6 keeps them per
 * folder only as a snapshot of its global settings and ignores them on read
 * [O:E13], so they are written, never applied; the base has none. */
- (void)takeWindowChromeInto:(DSStoreInfo *)info;

/* Implemented by the concrete viewers. */
- (BOOL)isSpatial;

- (FSNode *)baseNode;
- (GWViewerWindow *)win;
/* The X window of the viewer window, as GWX11WindowManager takes it
 * (GWNativeWindowID); 0 before it exists and on Windows. */
- (unsigned long)nativeWindowID;
- (void)setExtendedShownType:(id)sender;
- (void)selectAllInViewer;
/* A network folder shows the services found, which just changed. */
- (void)networkServicesDidChange:(NSNotification *)notification;

/* SPATIAL or BROWSING, as the viewers manager names the two kinds. */
- (int)vtype;

/* Search in the window: the results take the folder's place under a
 * search bar until the search ends.  Only browsing windows search. */
- (BOOL)isSearching;

/* Enables and checks the viewer's menu items (GWViewerWindow asks). */
- (BOOL)validateItem:(id)menuItem;

/* Whether the window can show its folder in a view type: every type this
 * build has, by default. */
- (BOOL)showsViewType:(GWViewType)type;

/* Whether the application menu's commands are for this window. */
- (BOOL)isMenuTarget;

/* "Always open in" was unticked: the view type is no longer kept for the
 * folder, until the user picks one again. */
- (void)forgetChosenViewType;

/* Writes the folder's settings: the stored ones, overlaid with the viewer
 * prefs, the live view options, the chrome and the live icon layout.
 * Returns what was written. */
- (DSStoreInfo *)saveFolderSettingsWithPrefs:(NSDictionary *)prefs;

/* FSNListViewOptionsDidChangeNotification: the user sorted or moved a
 * column, so the list options of the folder shown are written. */
- (void)listViewOptionsDidChange:(NSNotification *)notification;

/* Sent by the window's list view after it reloaded its rows, for a view
 * that follows them.  Nothing follows them by default. */
- (void)listViewDidReloadData;

/* Mode-specific hooks called from shared base methods; implemented by the
 * concrete viewer classes. */
- (void)updateDefaults;
- (void)updatePreviewPaneForCurrentType;
- (void)reloadFromNode:(FSNode *)anode;

- (void)deactivate;
/* The window shows the Recycler, where nothing is made, opened or copied. */
- (BOOL)showsTrash;
/* In the Recycler, shows the refusal and answers YES. */
- (BOOL)refusesInTrash:(NSString *)refusal;
- (void)deleteFiles;
- (void)duplicateFiles;
- (void)makeAliasFiles;
- (void)emptyTrash;
- (void)goBackwardInHistory;
- (void)goForwardInHistory;
- (void)hiddenFilesChanged:(NSArray *)paths;
- (void)hideDotsFileChanged:(BOOL)hide;
- (GWNavigationHistory *)navigationHistory;
- (NSMutableArray *)history;
- (int)historyPosition;
- (BOOL)invalidated;
- (GWViewerPhase)phase;
- (BOOL)isInspectorShown;
- (NSArray *)lastSelection;
- (void)newFile;
- (void)newFolder;
- (void)nodeContentsWillChange:(NSDictionary *)info;
- (id)nodeView;
/* The folder or file the node view shows; spatial and browsing windows
 * alike. */
- (FSNode *)shownNode;
- (FSNode *)shownFolderNode;
- (FSNode *)enclosingFolderNode;
- (void)openEnclosingFolderClosingViewer:(BOOL)close;
/* The name a folder goes by in the window title and the toolbar's Path
 * menu. */
- (NSString *)titleForNode:(FSNode *)node;
- (void)setWindowTitleForNode:(FSNode *)node;
- (void)openSelectionAsFolder;

- (void)takeBaseNode:(FSNode *)node;

- (void)observeViewerNotifications;

- (void)watchComponents:(NSArray *)components;

- (BOOL)performOpeningKey:(NSEvent *)theEvent hasSelection:(BOOL)hasSelection;
- (void)openSelectionWith;
- (void)recycleFiles;
- (void)reloadNodeContents;
- (void)scrollToBeginning;
- (void)setHistoryPosition:(int)pos;
- (void)setInspectorShown:(BOOL)shown;
- (void)setOpened:(BOOL)opened repOfNode:(FSNode *)anode;
- (void)showAttributesInspector:(id)sender;
- (void)toggleInspector:(id)sender;
/* The status bar's line: how many items the folder shown holds, or how
 * many of them are selected, and the room left on its disk. */
- (NSString *)statusBarText;
/* The room left on the disk of the folder shown, as the status bar words
 * it; nil when no one disk holds what the window shows. */
- (NSString *)statusBarRoomLeft;
/* Hide Toolbar turns a browsing window into a spatial one for the same
 * folder, Show Toolbar a spatial window into a browsing one: the windows
 * without a toolbar are the spatial ones. */
- (void)toggleToolbarShown:(id)sender;
- (void)ejectSelectedVolumes;
- (void)updateWindowTitle;
- (NSArray *)watchedNodes;
- (BOOL)windowShouldClose:(id)sender;
/* Subclass hook: what has to wind down before the window's settings are
 * saved on close. */
- (void)prepareToCloseWindow;
- (void)windowWillClose:(NSNotification *)aNotification;
- (void)windowWillMiniaturize:(NSNotification *)aNotification;

/* The selection stored when the window last closed, without the items
 * that have gone since. */
- (NSArray *)storedSelection;
/* Places the window at a content rect: roughly now, before it is mapped,
 * and exactly once the window manager has framed it (see activate). */
- (void)setPendingRestoreFrame:(NSRect)content;
/* What every viewer does to come on screen: deminiaturize, arrange a
 * folder opened for the first time, order front and draw at once, then
 * place the window exactly at its pending restore frame. */
- (void)showWindowAtRestoredFrame;
/* The window's content rect measured from the mapped, framed X window;
 * NO while the window is not in a state worth persisting. */
- (BOOL)getMeasuredContentRect:(NSRect *)rect;
/* Adds that content rect to the prefs a viewer saves, as "geometry". */
- (void)takeMeasuredGeometryInto:(NSMutableDictionary *)prefs;
/* Paints the node view and the scroll view it was just put in with the
 * content background. */
- (void)applyContentBackgroundColor;

@end

/* Each kind of viewer keeps its view type, and opens what is selected,
 * in its own way. */
@interface GWViewerBase (ViewType)
- (GWViewType)viewType;
- (void)openSelectionInNewViewer:(BOOL)newv;
@end
