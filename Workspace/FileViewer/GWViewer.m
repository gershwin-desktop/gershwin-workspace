/* GWViewer.m
 *  
 * Copyright (C) 2004-2015 Free Software Foundation, Inc.
 *
 * Author: Enrico Sersale <enrico@imago.ro>
 *         Riccardo Mottola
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

#include <math.h>
#ifndef _WIN32
#include <sys/statvfs.h>
#endif
#include <string.h>

#import <AppKit/AppKit.h>
#import "GWViewer.h"
#import "GWViewersManager.h"
#import "GWViewerBrowser.h"
#import "GWViewerBrowserPreview.h"
#import "GWViewerIconsView.h"
#import "GWViewerListView.h"
#import "GWViewerWindow.h"
#import "GWViewerScrollView.h"
#import "GWViewerSplit.h"
#import "GWViewerShelf.h"
#import "GWViewerSidebar.h"
#import "GWViewerIconsPath.h"
#import "GWViewerToolbar.h"
#import "Workspace.h"
#import "GWFunctions.h"
#import "GWAlignLogically.h"
#include <GNUstepGUI/GSDisplayServer.h>
#import "X11AppSupport.h"
#import "FSNBrowser.h"
#import "FSNIconsView.h"
#import "FSNodeRep.h"
#import "FSNIcon.h"
#import "FSNFunctions.h"
#import "Thumbnailer/GWThumbnailer.h"
#import "NetworkServiceManager.h"
#import "NetworkFSNode.h"
#import "DSStoreInfo.h"
#import "FSNListView.h"
#import "GWViewerChrome.h"
#import "GWViewerGeometry.h"
#import "GWViewSettingsManager.h"
#import "GSFileMetadata.h"
#import "GWViewerPrefs.h"

#define DEFAULT_INCR 150
#define MIN_WIN_H 300

#define MIN_SIDEBAR_WIDTH 120.0
#define DEFAULT_SIDEBAR_WIDTH 160.0
#define MAX_SIDEBAR_WIDTH 400.0

/* Height of the path bar's icon row; the frame is derived from it. */
#define PATHBAR_CONTENT_H 28

/* About a title bar, so the title of the window behind stays readable. */
static const CGFloat GWCascadeStep = 22.0;


/* Helper function to get volume information using statvfs */
#ifdef _WIN32
static BOOL getVolumeInfo(const char *path, unsigned long long *total,
                          unsigned long long *free_space,
                          unsigned long long *available_space)
{
  NSString *nspath = (path != NULL) ? [NSString stringWithUTF8String: path] : nil;
  NSDictionary *attrs = (nspath != nil)
    ? [[NSFileManager defaultManager] fileSystemAttributesAtPath: nspath] : nil;
  NSNumber *sizeNum = [attrs objectForKey: NSFileSystemSize];
  NSNumber *freeNum = [attrs objectForKey: NSFileSystemFreeSize];

  if (sizeNum == nil || freeNum == nil) {
    return NO;
  }
  if (total) {
    *total = [sizeNum unsignedLongLongValue];
  }
  if (free_space) {
    *free_space = [freeNum unsignedLongLongValue];
  }
  if (available_space) {
    *available_space = [freeNum unsignedLongLongValue];
  }
  return YES;
}
#else
static BOOL getVolumeInfo(const char *path, unsigned long long *total, 
                          unsigned long long *free_space, 
                          unsigned long long *available_space)
{
  struct statvfs buf;
  
  if (statvfs(path, &buf) == 0) {
    if (total) {
      *total = (unsigned long long)buf.f_blocks * (unsigned long long)buf.f_frsize;
    }
    if (free_space) {
      *free_space = (unsigned long long)buf.f_bfree * (unsigned long long)buf.f_frsize;
    }
    if (available_space) {
      *available_space = (unsigned long long)buf.f_bavail * (unsigned long long)buf.f_frsize;
    }
    return YES;
  }
  return NO;
}
#endif


@implementation GWViewer

/* Last-known window decoration extents (left/right/top/bottom), learned from
 * the first window the WM framed, so later windows are corrected to the same
 * frame even when the WM is slow to set _NET_FRAME_EXTENTS. */
static unsigned long lastExtents_[4];
static BOOL hasLastExtents_ = NO;

/* Accessor for lastSelection used by GWViewerWindow Look Inside guard */

- (void)dealloc
{
  [nc removeObserver: self];
  /* The window keeps the sidebar alive past this point, and a queued
     notification (network services arrive from a background thread) would
     otherwise make it message this freed viewer. */
  [sidebar viewerWillDeallocate];
  [toolbarController invalidate];
  RELEASE (toolbarController);

  RELEASE (baseNode);
  RELEASE (baseNodeArray);
  RELEASE (lastSelection);
  RELEASE (defaultsKeyStr);
  RELEASE (watchedNodes);
  RELEASE (previewPane);
  RELEASE (vwrwin);
  RELEASE (viewerPrefs);
  
  [super dealloc];
}

- (id)initForNode:(FSNode *)node
         inWindow:(GWViewerWindow *)win
         showType:(GWViewType)stype
    showSelection:(BOOL)showsel
	  withKey:(NSString *)key
{
  self = [super init];
  
  if (self) {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];	
    NSString *prefsname;
    id defEntry;
    NSRect r;
    NSString *viewTypeStr;
    
    /* For virtual nodes (like NetworkFSNode), keep the original node.
       For regular paths, create a fresh FSNode from the path. */
    if ([node isKindOfClass:NSClassFromString(@"NetworkFSNode")]) {
      ASSIGN(baseNode, node);
    } else {
      ASSIGN(baseNode, [FSNode nodeWithPath: [node path]]);
    }
    ASSIGN (baseNodeArray, [NSArray arrayWithObject: baseNode]);
    fsnodeRep = [FSNodeRep sharedInstance];
    lastSelection = nil;
    watchedNodes = [NSMutableArray new];
    manager = [GWViewersManager viewersManager];
    gworkspace = [Workspace gworkspace];
    nc = [NSNotificationCenter defaultCenter];
    
    defEntry = [defaults objectForKey: @"browserColsWidth"];
    if (defEntry) {
      resizeIncrement = [defEntry intValue];
    } else {
      resizeIncrement = DEFAULT_INCR;
    }
    
    rootViewer = [[baseNode path] isEqual: path_separator()];
    firstRootViewer = (rootViewer && ([[manager viewersForBaseNode: baseNode] count] == 0));
    
    if (rootViewer == YES)
      {
	if (firstRootViewer)
	  {
	    prefsname = GWViewerPrefsKey([node path], NO, nil, YES);
	  }
	else
	  {
	    if (key == nil)
	      {
		NSNumber *rootViewerKey;

		rootViewerKey = [NSNumber numberWithUnsignedLong: (unsigned long)self];

		prefsname = GWViewerPrefsKey([node path], NO, rootViewerKey, NO);
	      }
	    else
	      {
		/* Non-owning like the sibling branches (which assign an
		 * autoreleased string); defaultsKeyStr takes the sole retain
		 * below.  A [key retain] here would leak — dealloc balances
		 * only defaultsKeyStr. */
		prefsname = key;
	      }
	  }
      }
    else
      {
	prefsname = GWViewerPrefsKey([node path], NO, nil, NO);
      }

    defaultsKeyStr = [prefsname retain];
    if (viewerPrefs == nil) {
      defEntry = [defaults dictionaryForKey: defaultsKeyStr];
      if (defEntry) {
        viewerPrefs = [defEntry copy];
      } else {
        viewerPrefs = [NSDictionary new];
      }
    }
    
    /* View settings come from .DS_Store (tiered via the settings manager,
     * the single store shared with the spatial viewer) as primary, with the
     * user-defaults viewerPrefs as fallback.  This matches -updateDefaults,
     * which already writes these settings to .DS_Store. */
    DSStoreInfo *dsInfo =
      [[GWViewSettingsManager managerForDirectoryPath: [baseNode path]] readSettings];
    if (dsInfo == nil) {
      dsInfo = [DSStoreInfo infoForDirectoryPath: [baseNode path]];
    }

    /* Precedence: an explicit caller-supplied type (stype != 0) wins; then the
     * folder's remembered .DS_Store style; then the user-defaults viewerPrefs;
     * else Icon.  (The enum starts at GWViewTypeBrowser = 1, so 0 means "no
     * preference".) */
    viewType = GWViewTypeIcon;
    if (stype != 0)
      {
        viewType = stype;
      }
    else
      {
        /* DS_Store style (decoded through the shared name helper) is primary,
         * viewerPrefs the fallback; both reduce to a canonical view-type name
         * decoded once below. */
        if (dsInfo.loaded && dsInfo.hasViewStyle)
          viewTypeStr = [DSStoreInfo viewTypeNameForViewStyle: dsInfo.viewStyle];
        else
          viewTypeStr = [viewerPrefs objectForKey: @"viewtype"];

        if ([viewTypeStr isEqual: @"Browser"])
          viewType = GWViewTypeBrowser;
        else if ([viewTypeStr isEqual: @"List"])
          viewType = GWViewTypeList;
        else if ([viewTypeStr isEqual: @"Icon"])
          viewType = GWViewTypeIcon;
      }

    /* The "Show Inspector" toggle and selected pane are remembered per view
     * type (Icon/List/Columns), so e.g. columns view can show the inspector
     * while icon view does not.  Keys are <key>_Icon / _List / _Browser. */
    {
      NSString *vtKey = [self _viewTypeKey];
      NSString *shownKey = [@"showInspector_" stringByAppendingString: vtKey];
      NSString *paneKey = [@"inspectorPane_" stringByAppendingString: vtKey];

      showInspector = [defaults boolForKey: shownKey];
      if ((defEntry = [viewerPrefs objectForKey: shownKey])) {
        showInspector = [defEntry boolValue];
      }
      inspectorPane = 0;
      if ((defEntry = [viewerPrefs objectForKey: paneKey])) {
        inspectorPane = [defEntry intValue];
      }
    }

    /* The sidebar toggle is remembered per view type, like the inspector,
     * unless the folder carries its own (bwsp ShowSidebar). */
    showSidebar = YES;
    {
      NSString *vtKey = [self _viewTypeKey];
      NSString *sbKey = [@"showSidebar_" stringByAppendingString: vtKey];
      if ((defEntry = [viewerPrefs objectForKey: sbKey])) {
        showSidebar = [defEntry boolValue];
      }
    }
    showPathbar = [GWViewerChrome showsPathBar];

    if (dsInfo.loaded && dsInfo.hasSidebarWidth)
      {
        sidebarWidth = dsInfo.sidebarWidth;
      }
    else
      {
        defEntry = [viewerPrefs objectForKey: @"sidebarwidth"];
        sidebarWidth = defEntry ? [defEntry floatValue] : DEFAULT_SIDEBAR_WIDTH;
      }
    if (sidebarWidth < MIN_SIDEBAR_WIDTH) sidebarWidth = MIN_SIDEBAR_WIDTH;
    if (sidebarWidth > MAX_SIDEBAR_WIDTH) sidebarWidth = MAX_SIDEBAR_WIDTH;
       
    ASSIGN (vwrwin, win);
    [vwrwin setDelegate: self];

    // ================================================================
    // DS_Store Integration - window geometry (dsInfo loaded above)
    // ================================================================
    BOOL geometryApplied = NO;

    if (dsInfo.loaded && dsInfo.hasWindowFrame) {
      NSRect dsGeometry = [dsInfo gnustepWindowFrameForScreen:[NSScreen mainScreen]];
      /* The stored place belongs to the folder, so a further window onto it
       * steps down and to the right instead of hiding the one open there. */
      CGFloat step = GWCascadeStep * [vwrwin userSpaceScaleFactor];
      NSUInteger open = 0;

      for (id other in [manager viewersForBaseNode: node]) {
        if ([[other win] isVisible]) {
          open++;
        }
      }
      dsGeometry = NSOffsetRect(dsGeometry, step * open, -step * open);

      if (dsGeometry.size.width > 0 && dsGeometry.size.height > 0) {
        
        /* dsGeometry is the CONTENT rect (DS_Store stores content area
         * excluding the title bar; gnustepWindowFrameForScreen: flips to
         * GNUstep bottom-left coords but stays content-sized).  Set the full
         * frame now, BEFORE the window is mapped: the WindowManager reads the
         * window geometry when it frames the window and plays the birth
         * animation, so mapping a placeholder would grow the animation toward
         * the wrong spot (bottom-left) and lay the content out for the wrong
         * size.  frameRectForContentRect: uses the cached decoration offsets,
         * which are exact once the compositor state has settled; activate
         * later re-applies the frame with the WM's live _NET_FRAME_EXTENTS
         * (exact), correcting any residual offset error mid-animation so it
         * never drifts on repeated open/close cycles. */
        pendingRestoreFrame = dsGeometry;
        hasPendingRestoreFrame = YES;
        [vwrwin setFrame: frameRectForScreenContentRect(vwrwin, dsGeometry)
                 display: NO];
        geometryApplied = YES;
      }
    }
    
    if (!geometryApplied) {
      /* The default size is in points; the viewer's geometry is in pixels. */
      r = NSMakeRect(200, 200, resizeIncrement * 5 * [vwrwin userSpaceScaleFactor],
                     600 * [vwrwin userSpaceScaleFactor]);
      NSRect content = rectForWindow([manager viewerWindows], r, YES);
      /* Route the default through the same exact restore path: activate:
       * reads the WM's live _NET_FRAME_EXTENTS and adds them to the content
       * rect, so the frame includes the title bar exactly.  A bare
       * frameRectForContentRect: cannot do this here - it relies on the
       * cached decoration offsets, which are not populated before the first
       * window of a session has been framed, so the first open would lack the
       * title while every reopen had it (a 22px frame-constant failure). */
      pendingRestoreFrame = content;
      hasPendingRestoreFrame = YES;
      [vwrwin setFrame: frameRectForScreenContentRect(vwrwin, content)
               display: NO];
    }

    /* Nothing stored about this window yet, so it is opened for the first
     * time; activate arranges it before it appears. */
    arrangeLogicallyPending = (geometryApplied == NO);
    
    r = [vwrwin frame];
    
    if (r.size.height < MIN_WIN_H) {
      r.origin.y -= (MIN_WIN_H - r.size.height);
      r.size.height = MIN_WIN_H;
    
      if (r.origin.y < 0) {
        r.origin.y = 5;
      }
      
      [vwrwin setFrame: r display: NO];
    }

    [vwrwin setResizeIncrements: GWViewerResizeIncrements(viewType, resizeIncrement)];

    [self setWindowTitleForNode: baseNode];

    /* The stored and default geometry is that of the whole client window,
     * toolbar included, but adding a toolbar grows the window by its height
     * to keep the content size; put the frame back so the toolbar takes its
     * room from the content, as it does in a window that is already open.
     * Added once the window has its size, or the toolbar lays out its
     * items for an empty window and hides them. */
    {
      NSRect frame = [vwrwin frame];

      toolbarController = [[GWViewerToolbar alloc] initForViewer: self];
      [vwrwin setToolbar: [toolbarController toolbar]];
      [vwrwin setFrame: frame display: NO];
    }

    /* Set only now: adding the toolbar raises a minimum size set before
     * by the toolbar's height, and putting the frame back then enlarged
     * every stored window lower than MIN_WIN_H plus the toolbar, so a
     * folder never reopened at the size it was closed at.  MIN_WIN_H is
     * meant for the whole window, toolbar included. */
    [vwrwin setMinSize: NSMakeSize(resizeIncrement * 2, MIN_WIN_H)];

    [self createSubviews];

    if (viewType == GWViewTypeIcon) {
      nodeView = [[GWViewerIconsView alloc] initForViewer: self];
      
      [pathsScroll setDelegate: pathsView];
      
    } else if (viewType == GWViewTypeList) { 
      NSRect r = [[nviewScroll contentView] bounds];
      
      nodeView = [[GWViewerListView alloc] initWithFrame: r forViewer: self];
       
      [pathsScroll setDelegate: pathsView];
       
    } else if (viewType == GWViewTypeBrowser ) {
      [nviewScroll setAutohidesScrollers: NO];
      [nviewScroll setHasHorizontalScroller: YES];
      [nviewScroll setHasVerticalScroller: YES];
      nodeView = [[GWViewerBrowser alloc] initWithBaseNode: baseNode
                                      inViewer: self
		                            visibleColumns: GWViewerBrowserInitialColumns
                                      scroller: [nviewScroll horizontalScroller]
                                    cellsIcons: NO
                                    acceptsDnd: YES
                                 editableCells: YES
                               selectionColumn: YES];
    }

    [nviewScroll setDocumentView: nodeView];
    RELEASE (nodeView);
    [self applyContentBackgroundColor];
    [nodeView showContentsOfNode: baseNode];
    /* After the node view has loaded its own prefs, so the folder's wins. */
    [self applyFolderViewOptions: dsInfo includingScrollPosition: YES];

    if ([[NSUserDefaults standardUserDefaults] boolForKey: @"use_thumbnails"])
      {
        Thumbnailer *t = [Thumbnailer sharedThumbnailer];
        if (t) [t makeThumbnails: [baseNode path]];
      }
    
    if (showsel) {
      defEntry = [viewerPrefs objectForKey: @"lastselection"];
    
      if (defEntry) {
        NSFileManager *fm = [NSFileManager defaultManager];
        NSMutableArray *selection = [defEntry mutableCopy];
        int count = [selection count];
        int i;

        for (i = 0; i < count; i++) {
          NSString *s = [selection objectAtIndex: i];

          if ([fm fileExistsAtPath: s] == NO) {
            [selection removeObject: s];
            count--;
            i--;
          }
        }

        if ([selection count]) {
          if ([nodeView isSingleNode]) {
            NSString *base = [selection objectAtIndex: 0];
            FSNode *basenode = [FSNode nodeWithPath: base];
          
            if (([basenode isDirectory] == NO) || [basenode isPackage]) {
              base = [base stringByDeletingLastPathComponent];
              basenode = [FSNode nodeWithPath: base];
            }
            
            [nodeView showContentsOfNode: basenode];
            [nodeView selectRepsOfPaths: selection];
          
          } else {
            [nodeView selectRepsOfPaths: selection];
          }
        }

        RELEASE (selection);
      }
    }
        
    [nc addObserver: self 
           selector: @selector(columnsWidthChanged:) 
               name: @"GWBrowserColumnWidthChangedNotification"
             object: nil];

    [nc addObserver: self
           selector: @selector(windowChromeDidChange:)
               name: GWViewerChromeDidChangeNotification
             object: nil];

    [nc addObserver: self
           selector: @selector(listViewOptionsDidChange:)
               name: FSNListViewOptionsDidChangeNotification
             object: nil];

    /* If this viewer is showing the Network node, observe service changes */
    if ([baseNode isKindOfClass:[NetworkFSNode class]]) {
      [nc addObserver: self
             selector: @selector(networkServicesDidChange:)
                 name: NetworkServicesDidChangeNotification
               object: nil];
    }

    invalidated = NO;
    closing = NO;    
  }
  
  return self;
}

- (void)createSubviews
{
  NSRect r = [[vwrwin contentView] bounds];
  CGFloat w = r.size.width;
  CGFloat h = r.size.height;
  CGFloat d = 0.0;
  CGFloat pathscrh;
  NSUInteger resizeMask;

  split = [[GWViewerSplit alloc] initWithFrame: r];
  [split setVertical: YES];
  [split setAutoresizingMask: (NSViewWidthSizable | NSViewHeightSizable)];
  [split setDelegate: self];

  d = [split dividerThickness];

  if (sidebarWidth + d > w - MIN_SIDEBAR_WIDTH) {
    sidebarWidth = DEFAULT_SIDEBAR_WIDTH;
  }

  r = NSMakeRect(0, 0, sidebarWidth, h);
  sidebar = [[GWViewerSidebar alloc] initWithFrame: r forViewer: self];
  [sidebar setAutoresizingMask: NSViewHeightSizable];
  [split addSubview: sidebar];
  RELEASE (sidebar);

  r = NSMakeRect(sidebarWidth + d, 0, w - sidebarWidth - d, h);
  lowBox = [[NSView alloc] initWithFrame: r];
  resizeMask = NSViewWidthSizable | NSViewHeightSizable;
  [lowBox setAutoresizingMask: resizeMask];
  [lowBox setAutoresizesSubviews: YES];
  [split addSubview: lowBox];
  RELEASE (lowBox);

  r = [lowBox bounds];
  w = r.size.width;
  h = r.size.height;
  
  pathscrh = [self pathBarHeight];
  r = NSMakeRect(0, 0, w, pathscrh);
  pathsScroll = [[GWViewerPathsScroll alloc] initWithFrame: r];
  [pathsScroll setBorderType: NSBezelBorder];
  /* No scroller of its own: it sat below the path bar, while the
   * content's horizontal scroller belongs right above it.  A path longer
   * than the bar still shows its last components. */
  [pathsScroll setHasHorizontalScroller: NO];
  [pathsScroll setHasVerticalScroller: NO];
  [pathsScroll setDelegate: nil];
  [pathsScroll setBackgroundColor: [NSColor windowBackgroundColor]];
  [pathsScroll setDrawsBackground: YES];
  resizeMask = NSViewNotSizable | NSViewWidthSizable | NSViewMaxYMargin;
  [pathsScroll setAutoresizingMask: resizeMask];
  [lowBox addSubview: pathsScroll];
  RELEASE (pathsScroll);

  /* The path bar's icons still step by the configured width; the column
   * view's 205 point columns lay themselves out. */
  visibleCols = myrintf(r.size.width / resizeIncrement);

  r = [[pathsScroll contentView] bounds];
  pathsView = [[GWViewerIconsPath alloc] initWithFrame: r
                   visibleIcons: visibleCols forViewer: self
                   ownsScroller: (viewType != GWViewTypeBrowser)];
  resizeMask = NSViewNotSizable;
  [pathsView setAutoresizingMask: resizeMask];
  [pathsScroll setDocumentView: pathsView];
  /* Lion-style compact path bar: small icon directly to the left of the
     name, with a chevron drawn between path components. */
  [pathsView setCompactPathBarMode: YES iconSize: 20 labelFontSize: 12];
  RELEASE (pathsView);

  r = NSMakeRect(0, pathscrh, w, h - pathscrh);
  nviewScroll = [[GWViewerScrollView alloc] initWithFrame: r inViewer: self];
  if (viewType == GWViewTypeIcon)
    {
      [nviewScroll setBorderType: NSNoBorder];
    }
  else
    {
      [nviewScroll setBorderType: NSBezelBorder];
    }
  [nviewScroll setHasHorizontalScroller: YES];
  [nviewScroll setHasVerticalScroller: YES];
  /* Only the column view always shows its scroller; the icon and list
   * view show one just when their content is wider than the window. */
  [nviewScroll setAutohidesScrollers: (viewType != GWViewTypeBrowser)];
  resizeMask = NSViewNotSizable | NSViewWidthSizable | NSViewHeightSizable;
  [nviewScroll setAutoresizingMask: resizeMask];
  [lowBox addSubview: nviewScroll];
  RELEASE (nviewScroll);

  [self updatePreviewPaneForCurrentType];

  [vwrwin setContentView: split];
  RELEASE (split);
}

/* Adds or removes the rightmost "Contents" preview pane according to the
 * "Show Inspector" toggle, and resizes the node view accordingly.  When the
 * toggle is on, the fixed GW_PREVIEW_PANE_WIDTH on the right is reserved for
 * the pane in every view type; when off, the node view uses the full width.
 * Called both at setup and whenever the toggle or view type changes, so the
 * layout always stays consistent.
 *
 * While the inspector is shown, the node-view scroll view is NOT
 * width-sizable: GNUstep autoresizing would make it absorb the whole window
 * width change and grow over the pane.  Instead windowDidResize: lays it out
 * explicitly at width - GW_PREVIEW_PANE_WIDTH, then asks the browser to
 * re-tile its columns.  When the inspector is hidden the scroll view is
 * width-sizable again to fill the window. */
- (void)updatePreviewPaneForCurrentType
{
  GWViewerBoxLayout l = GWViewerBoxLayoutForSize([lowBox bounds].size,
                                                 showPathbar,
                                                 [self pathBarHeight],
                                                 showInspector,
                                                 GW_PREVIEW_PANE_WIDTH);

  [pathsScroll setHidden: !showPathbar];
  if (showPathbar)
    {
      [pathsScroll setFrame: l.pathBar];
    }

  if (showInspector)
    {
      if (previewPane == nil)
        {
          previewPane = [[GWViewerBrowserPreview alloc]
                          initWithFrame: l.inspector];
          [previewPane setViewer: self];
          [previewPane setAutoresizingMask: NSViewHeightSizable | NSViewMinXMargin];
          [lowBox addSubview: previewPane];
        }
      /* Apply the remembered pane for the current view type (the pane may
       * persist across view-type switches). */
      [previewPane selectInspectorAtIndex: inspectorPane];
      [previewPane setFrame: l.inspector];
      [nviewScroll setAutoresizingMask: NSViewNotSizable | NSViewHeightSizable];
    }
  else
    {
      if (previewPane)
        {
          [previewPane removeFromSuperview];
          DESTROY (previewPane);
        }
      [nviewScroll setAutoresizingMask: NSViewNotSizable | NSViewWidthSizable | NSViewHeightSizable];
    }

  [nviewScroll setFrame: l.content];
  [nviewScroll setNeedsDisplay: YES];
}

/* The path bar's frame height: its icon row plus the border.  It has no
 * scroller row, so the content's scroller is the one right above it. */
- (CGFloat)pathBarHeight
{
  return [NSScrollView frameSizeForContentSize: NSMakeSize(100, PATHBAR_CONTENT_H)
                         hasHorizontalScroller: NO
                           hasVerticalScroller: NO
                                    borderType: NSBezelBorder].height;
}


/* Canonical suffix for per-view-type inspector preferences. */
- (NSString *)_viewTypeKey
{
  switch (viewType)
    {
      case GWViewTypeList:    return @"List";
      case GWViewTypeBrowser: return @"Browser";
      case GWViewTypeIcon:
      default:                return @"Icon";
    }
}






- (FSNode *)baseNode
{
  return baseNode;
}

- (BOOL)isShowingNode:(FSNode *)anode
{
  NSArray *comps = [FSNode nodeComponentsFromNode: baseNode 
                                           toNode: [nodeView shownNode]];
  return [comps containsObject: anode];
}

- (BOOL)isShowingPath:(NSString *)apath
{
  FSNode *node = [FSNode nodeWithPath: apath];
  return [self isShowingNode: node];
}


- (void)reloadFromNode:(FSNode *)anode
{
  [nodeView reloadFromNode: anode];
  [self updeateInfoLabels];
}

- (void)unloadFromNode:(FSNode *)anode
{
  if ([baseNode isEqual: anode] || [baseNode isSubnodeOfNode: anode]) {
    [self deactivate];
  } else {
    [nodeView unloadFromNode: anode];
  }
}

- (void)updateShownSelection
{
  [pathsView updateLastIcon];
}

- (GWViewerWindow *)win
{
  return vwrwin;
}


- (id)shelf
{
  /* Browsing-mode viewers no longer have a shelf; the sidebar replaces it. */
  return nil;
}

- (GWViewType)viewType
{
  return viewType;
}

- (BOOL)isSpatial
{
  return NO;
}

- (int)vtype
{
  return BROWSING;
}

- (BOOL)isFirstRootViewer
{
  return firstRootViewer;
}

- (NSString *)defaultsKey
{
  return defaultsKeyStr;
}

- (void)activate
{
  if ([vwrwin isMiniaturized]) {
    [vwrwin deminiaturize: nil];
  }

  /* Arranged before the window is on screen, so it looks as though it had
   * been arranged all along. */
  if (arrangeLogicallyPending) {
    arrangeLogicallyPending = NO;
    [[GWAlignLogically sharedAligner] arrangeUnarrangedIconView: (FSNIconsView *)nodeView
                                                      forFolder: [baseNode path]];
  }

  [vwrwin makeKeyAndOrderFront: nil];

  /* Draw the content into the mapped window NOW, synchronously.  The
   * WindowManager starts the birth animation zoom as soon as the window is
   * mapped and scales the client window's live drawable; without an immediate
   * display the backing is still empty (the transparency/grey of an
   * undrawn window) for the whole zoom, and the frame-extents retry below
   * blocks the main thread so the regular deferred draw would only happen
   * after the animation has already finished.  Drawing right after the map
   * populates the X drawable within milliseconds - far sooner than the first
   * animation frame is composited - so the zoom shows the fully rendered
   * window, exactly as it does in spatial mode.  A draw issued before the
   * window is mapped is useless: XGetImage on an unmapped window fails, so
   * the WindowManager can never see it. */
  [vwrwin display];

  /* Re-apply the saved content rect through GNUstep's own setFrame: now that
   * the WM has framed the window and set _NET_FRAME_EXTENTS on it, GNUstep's
   * frame math (styleoffsets: reads _NET_FRAME_EXTENTS first) is exact.  The
   * frame set in init used the cached decoration offsets (correct position,
   * size within a px) so the window maps and animates at its real geometry;
   * this second pass corrects any residual offset error so the restore is
   * pixel-exact, and because it happens while the birth animation is still
   * playing the tiny correction is not visible.  setFrame: also keeps
   * GNUstep's internal frame in sync with the real X client - a raw X
   * placement would leave the two disagreeing.  The WM sets the extents
   * asynchronously after mapping, so retry briefly until they appear; if they
   * never do we hard-fail (report loudly) instead of placing at a guess. */
  if (hasPendingRestoreFrame) {
#ifndef _WIN32
    Window xwin = 0;
    GSDisplayServer *gsrv = GSServerForWindow(vwrwin);
    if (!gsrv) gsrv = GSCurrentServer();
    if (gsrv) {
      void *winptr = [gsrv windowDevice:[vwrwin windowNumber]];
      xwin = (Window)(uintptr_t)winptr;
    }
#else
    GWNativeWindowID xwin = 0;
#endif
    unsigned long l = 0, r = 0, t = 0, b = 0;
    int attempts = 0;
    /* The WM sets _NET_FRAME_EXTENTS asynchronously after framing the window.
     * It can transiently exist with all-zero values (borders and titlebar not
     * yet applied); treat zero top extents as "not framed yet" so the retry
     * keeps polling instead of snapping to a title-bar-less frame - which on a
     * quick reopen made the frame-constant uitest see a 22px jump between the
     * first open (with title bar) and the second (without). */
    while (xwin != 0 && attempts < 20
           && !([[GWX11WindowManager sharedManager] frameExtentsForWindow:xwin
                                                                    outLeft:&l
                                                                   outRight:&r
                                                                     outTop:&t
                                                                  outBottom:&b]
                && t > 0)) {
      [NSThread sleepForTimeInterval: 0.05];
      attempts++;
    }
    if (xwin != 0 && attempts < 20 && t > 0) {
      NSRect full = pendingRestoreFrame;
      full.origin.x -= (CGFloat)l;
      full.origin.y -= (CGFloat)b;
      full.size.width += (CGFloat)l + (CGFloat)r;
      full.size.height += (CGFloat)t + (CGFloat)b;
      [vwrwin setFrame: full display: YES];
      /* Remember the decoration extents so later windows can be corrected
       * deterministically even when the WM is slow to set them. */
      lastExtents_[0] = l; lastExtents_[1] = r; lastExtents_[2] = t; lastExtents_[3] = b;
      hasLastExtents_ = YES;
    } else {
      /* The WM did not set _NET_FRAME_EXTENTS within the retry window.  Fall
       * back to the extents learned from an earlier framed window (they only
       * change on a theme change) so the frame is corrected to the same value
       * on every open - leaving the init frame made it vary by the title bar
       * between opens, which the frame-constant uitest caught as a 22px
       * placement change. */
      if (hasLastExtents_) {
        NSRect full = pendingRestoreFrame;
        full.origin.x -= (CGFloat)lastExtents_[0];
        full.origin.y -= (CGFloat)lastExtents_[3];
        full.size.width += (CGFloat)lastExtents_[0] + (CGFloat)lastExtents_[1];
        full.size.height += (CGFloat)lastExtents_[2] + (CGFloat)lastExtents_[3];
        [vwrwin setFrame: full display: YES];
      } else {
        NSLog(@"WARNING: [GWViewer] frame extents missing for viewer window %@: "
              @"xwin=%lu attempts=%d - restore not placed exactly",
              vwrwin, (unsigned long)xwin, attempts);
      }
    }
    hasPendingRestoreFrame = NO;
  }

  [self tileViews];
  [self scrollToBeginning];
}


- (void)tileViews
{
  NSRect r = [split bounds];
  CGFloat w = r.size.width;
  CGFloat h = r.size.height;
  CGFloat d = [split dividerThickness];

  if (!showSidebar)
    {
      /* Sidebar hidden: hide the pane and let the content box fill the
       * whole split.  The sidebar object stays alive so showing it again is
       * instant (no reload). */
      [sidebar setHidden: YES];
      [lowBox setFrame: r];
      return;
    }

  [sidebar setHidden: NO];

  if (sidebarWidth < MIN_SIDEBAR_WIDTH) sidebarWidth = MIN_SIDEBAR_WIDTH;
  if (sidebarWidth > MAX_SIDEBAR_WIDTH) sidebarWidth = MAX_SIDEBAR_WIDTH;
  if (sidebarWidth + d > w - MIN_SIDEBAR_WIDTH) {
    sidebarWidth = w - MIN_SIDEBAR_WIDTH - d;
    if (sidebarWidth < MIN_SIDEBAR_WIDTH) sidebarWidth = MIN_SIDEBAR_WIDTH;
  }

  [sidebar setFrame: NSMakeRect(0, 0, sidebarWidth, h)];
  [lowBox setFrame: NSMakeRect(sidebarWidth + d, 0, w - sidebarWidth - d, h)];
}

- (CGFloat)defaultSidebarWidth
{
  return DEFAULT_SIDEBAR_WIDTH;
}

- (void)setSidebarWidth:(CGFloat)w
{
  if (w < DEFAULT_SIDEBAR_WIDTH) w = DEFAULT_SIDEBAR_WIDTH;
  if (w > MAX_SIDEBAR_WIDTH) w = MAX_SIDEBAR_WIDTH;
  if (w == sidebarWidth) return;
  sidebarWidth = w;
  [self tileViews];
}

- (BOOL)isSidebarShown
{
  return showSidebar;
}

- (void)toggleSidebar:(id)sender
{
  [self setSidebarShown: !showSidebar];
}

- (void)setSidebarShown:(BOOL)shown
{
  if (showSidebar == shown) return;
  showSidebar = shown;
  [self tileViews];
  [vwrwin display];
  [self updateDefaults];
}

- (BOOL)isPathBarShown
{
  return showPathbar;
}

- (void)setPathBarShown:(BOOL)shown
{
  if (showPathbar == shown) return;
  showPathbar = shown;
  [self updatePreviewPaneForCurrentType];
  [nodeView resizeWithOldSuperviewSize: [nodeView bounds].size];
  [vwrwin display];
}

- (void)windowChromeDidChange:(NSNotification *)notification
{
  [self setPathBarShown: [GWViewerChrome showsPathBar]];
}

/* The browsing window has a sidebar and a path bar, no toolbar or status
 * bar of the kind Finder's ShowToolbar / ShowStatusBar mean, so those keys
 * are left as stored. */
- (void)takeWindowChromeInto:(DSStoreInfo *)info
{
  [info setShowSidebar: showSidebar];
  [info setHasShowSidebar: YES];
  [info setShowPathbar: showPathbar];
  [info setHasShowPathbar: YES];
}

/* A folder shown in place gets its own options, like a window opened on it. */
- (void)applySettingsOfShownFolder
{
  NSString *path = [[nodeView shownNode] path];

  if (path == nil)
    return;
  [self applyFolderViewOptions:
          [[GWViewSettingsManager managerForDirectoryPath: path] readSettings]
       includingScrollPosition: YES];
}

- (void)reloadSidebar
{
  [sidebar rebuildVolumesSection];
}

- (void)applyContentBackgroundColor
{
  NSColor *bg = [NSColor controlBackgroundColor];

  if (nviewScroll) {
    [nviewScroll setBackgroundColor: bg];
    [nviewScroll setDrawsBackground: YES];
  }

  if (nodeView && [nodeView respondsToSelector: @selector(setBackgroundColor:)]) {
    [(id)nodeView setBackgroundColor: bg];
  }
}


- (void)invalidate
{
  invalidated = YES;
}




- (void)unselectAllReps
{
  [nodeView unselectOtherReps: nil];
  [nodeView selectionDidChange];
}

- (void)selectionChanged:(NSArray *)newsel
{
  FSNode *node;
  NSArray *components;

  if (closing)
    return;

  [manager selectionChanged: newsel];

  /* Opening a folder in place, going back or forward, and every other way
   * the view switches folders ends here, so this is where the window learns
   * which folder it shows now. */
  if ([nodeView isSingleNode]) {
    [self setWindowTitleForNode: [nodeView shownNode]];
  }

  if (lastSelection && [newsel isEqual: lastSelection]) {
    if ([[newsel objectAtIndex: 0] isEqual: [nodeView shownNode]] == NO) {
      return;
    }
  }

  ASSIGN (lastSelection, newsel);
  [self updeateInfoLabels]; 

  /* Show the Contents inspector for the newly selected file in the
   * rightmost browser preview pane.  Guarded: the inspector machinery must
   * never break selection or opening of files. */
  if (previewPane) {
    NS_DURING
      {
        [previewPane showSelection: newsel];
      }
    NS_HANDLER
      {
        NSLog(@"[GWViewer] preview showSelection exception: %@", localException);
      }
    NS_ENDHANDLER
  }

  node = [newsel objectAtIndex: 0];   
     
  if (([node isDirectory] == NO) || [node isPackage] || ([newsel count] > 1)) {
    if ([node isEqual: baseNode] == NO) { // if baseNode is a package 
      node = [FSNode nodeWithPath: [node parentPath]];
    }
  }
    
  components = [FSNode nodeComponentsFromNode: baseNode toNode: node];
  
  [pathsView showPathComponents: components selection: newsel];

  if ([node isDirectory] && ([newsel count] == 1)) {
    if ([nodeView isSingleNode] && ([node isEqual: [nodeView shownNode]] == NO)) {
      node = [FSNode nodeWithPath: [node parentPath]];
      components = [FSNode nodeComponentsFromNode: baseNode toNode: node];
    }
  }

  if ([components isEqual: watchedNodes] == NO) {
    NSUInteger count = [components count];
    unsigned pos = 0;
    NSUInteger i;
  
    for (i = 0; i < [watchedNodes count]; i++) { 
      FSNode *nd = [watchedNodes objectAtIndex: i];
      
      if (i < count) {
        FSNode *ndcomp = [components objectAtIndex: i];

        if ([nd isEqual: ndcomp] == NO) {
          [gworkspace removeWatcherForPath: [nd path]];
        } else {
          pos = i + 1;
        }

      } else {
        [gworkspace removeWatcherForPath: [nd path]];
      }
    }

    for (i = pos; i < count; i++) {   
      [gworkspace addWatcherForPath: [[components objectAtIndex: i] path]];
    }

    [watchedNodes removeAllObjects];
    [watchedNodes addObjectsFromArray: components];
  }  
  
  [manager addNode: node toHistoryOfViewer: self];
  /* Changes that come without an event in this window (a menu bar item,
   * a history step) would otherwise leave the toolbar showing the old
   * state until the next event. */
  [[vwrwin toolbar] validateVisibleItems];
}

- (void)multipleNodeViewDidSelectSubNode:(FSNode *)node
{
}

- (void)pathsViewDidSelectIcon:(id)icon
{
  FSNode *node = [icon node];
  int index = [icon gridIndex];
  
  if ([node isDirectory] && (([node isPackage] == NO) || (index == 0))) {
    if ([nodeView isSingleNode]) {
      [nodeView showContentsOfNode: node];
      [self scrollToBeginning];
      [self selectionChanged: [NSArray arrayWithObject: node]];
      
    } else {
      [nodeView setLastShownNode: node];
    }
  }
}

- (void)shelfDidSelectIcon:(id)icon
{
  FSNode *node = [icon node];
  NSArray *selection = [icon selection];
  FSNode *nodetoshow;
  
  if (selection && ([selection count] > 1)) {
    nodetoshow = [FSNode nodeWithPath: [node parentPath]];
  } else {
    if ([node isDirectory] && ([node isPackage] == NO)) {
      nodetoshow = node;
      
      if (viewType != GWViewTypeBrowser) {
        selection = nil;
      } else {
        selection = [NSArray arrayWithObject: node];
      }
    
    } else {
      nodetoshow = [FSNode nodeWithPath: [node parentPath]];
      selection = [NSArray arrayWithObject: node];
    }
  }

  [nodeView showContentsOfNode: nodetoshow];
  
  if (selection) {
    [nodeView selectRepsOfSubnodes: selection];
  }

  if ([nodeView respondsToSelector: @selector(scrollSelectionToVisible)]) {
    [nodeView scrollSelectionToVisible];
  }
}

- (void)setSelectableNodesRange:(NSRange)range
{
  visibleCols = range.length;
  [pathsView setSelectableIconsRange: range];
}

- (void)updeateInfoLabels
{
  FSNode *shownNode = [nodeView shownNode];
  const char *path = [[shownNode path] UTF8String];
  unsigned long long totalSize = 0;
  unsigned long long freeSize = 0;
  unsigned long long availableSize = 0;
  NSString *labelstr;
  
  /* Try to get volume information using statvfs */
  if (getVolumeInfo(path, &totalSize, &freeSize, &availableSize)) {
    NSUInteger systemType = [[NSProcessInfo processInfo] operatingSystem];
    
    /* Adjust for MACH systems if needed */
    if (systemType == NSMACHOperatingSystem) {
      totalSize = (totalSize >> 8);
      freeSize = (freeSize >> 8);
      availableSize = (availableSize >> 8);
    }
    
    /* Format the label with total, available, and free space */
    labelstr = [NSString stringWithFormat: @"%@ %@ | %@ %@ | %@ %@",
               sizeDescription(totalSize),
               NSLocalizedString(@"total", @""),
               sizeDescription(availableSize),
               NSLocalizedString(@"available", @""),
               sizeDescription(freeSize),
               NSLocalizedString(@"free", @"")];
  } else {
    /* Fallback to the old method if statvfs fails */
    NSFileManager *fm = [NSFileManager defaultManager];
    NSDictionary *attributes = [fm fileSystemAttributesAtPath: [shownNode path]];
    NSNumber *freefs = [attributes objectForKey: NSFileSystemFreeSize];
    
    if (freefs == nil) {
      labelstr = NSLocalizedString(@"unknown volume size", @"");
    } else {
      unsigned long long fallbackFreeSize = [freefs unsignedLongLongValue];
      NSUInteger systemType = [[NSProcessInfo processInfo] operatingSystem];
      
      if (systemType == NSMACHOperatingSystem) {
        fallbackFreeSize = (fallbackFreeSize >> 8);
      }
      labelstr = [NSString stringWithFormat: @"%@ %@",
                 sizeDescription(fallbackFreeSize),
                 NSLocalizedString(@"free", @"")];
    }
  }
  
  [split updateDiskSpaceInfo: labelstr];
}

- (BOOL)involvedByFileOperation:(NSDictionary *)opinfo
{
  FSNode *lastNode = [nodeView shownNode];
  NSArray *comps = [FSNode nodeComponentsFromNode: baseNode toNode: lastNode];
  int i;    

  for (i = 0; i < [comps count]; i++) {
    if ([[comps objectAtIndex: i] involvedByFileOperation: opinfo]) {
      return YES;
    }
  }

  return NO;
}


- (void)nodeContentsDidChange:(NSDictionary *)info
{
  NSString *operation = [info objectForKey: @"operation"];
  
  if ([nodeView isSingleNode]) {  
    NSString *source = [info objectForKey: @"source"];
    NSString *destination = [info objectForKey: @"destination"];
  
    if ([operation isEqual: @"WorkspaceRenameOperation"]) {
      destination = [destination stringByDeletingLastPathComponent]; 
    }

    if ([operation isEqual: NSWorkspaceMoveOperation]
          || [operation isEqual: NSWorkspaceCopyOperation]
          || [operation isEqual: NSWorkspaceLinkOperation]
          || [operation isEqual: NSWorkspaceDuplicateOperation]
          || [operation isEqual: @"WorkspaceCreateDirOperation"]
          || [operation isEqual: @"WorkspaceCreateFileOperation"]
          || [operation isEqual: NSWorkspaceRecycleOperation]
          || [operation isEqual: @"WorkspaceRenameOperation"]
			    || [operation isEqual: @"WorkspaceRecycleOutOperation"]) { 
      [nodeView reloadFromNode: [FSNode nodeWithPath: destination]];
    }

    if ([operation isEqual: NSWorkspaceMoveOperation]
          || [operation isEqual: NSWorkspaceDestroyOperation]
				  || [operation isEqual: NSWorkspaceRecycleOperation]
				  || [operation isEqual: @"WorkspaceRecycleOutOperation"]
				  || [operation isEqual: @"WorkspaceemptyTrashOperation"]) {
      [nodeView reloadFromNode: [FSNode nodeWithPath: source]];
    }
    
  } else {
    [nodeView nodeContentsDidChange: info];
  }
}

- (void)watchedPathChanged:(NSDictionary *)info
{
  if (invalidated == NO) {
    if ([nodeView isSingleNode]) {
      NSString *path = [info objectForKey: @"path"];
      NSString *event = [info objectForKey: @"event"];
  
      if ([event isEqual: @"GWWatchedPathDeleted"]) {
        NSString *s = [path stringByDeletingLastPathComponent];

        if ([self isShowingPath: s]) {
          FSNode *node = [FSNode nodeWithPath: s];
          [nodeView reloadFromNode: node];
        }

      } else if ([nodeView isShowingPath: path]) {
        [nodeView watchedPathChanged: info];
      }
  
    } else {
      [nodeView watchedPathChanged: info];
    }
  }
}







- (void)columnsWidthChanged:(NSNotification *)notification
{
  NSRect r = [vwrwin frame];
  NSRange range;
    
  RETAIN (nodeView);  
  [nodeView removeFromSuperviewWithoutNeedingDisplay];
  [nviewScroll setDocumentView: nil];	

  RETAIN (pathsView);  
  [pathsView removeFromSuperviewWithoutNeedingDisplay];
  [pathsScroll setDocumentView: nil];	  

  resizeIncrement = [(NSNumber *)[notification object] intValue];
  /* A column view keeps its size: its columns no longer follow this width.
   * When the Inspector toggle is on, it occupies a fixed width of window
   * space regardless of view type. */
  if (viewType != GWViewTypeBrowser)
    {
      r.size.width = ((visibleCols * resizeIncrement)
                      + (showInspector ? GW_PREVIEW_PANE_WIDTH : 0));
      [vwrwin setFrame: r display: YES];
    }
  [vwrwin setMinSize: NSMakeSize(resizeIncrement * 2, MIN_WIN_H)];    
  [vwrwin setResizeIncrements: GWViewerResizeIncrements(viewType, resizeIncrement)];

  [pathsScroll setDocumentView: pathsView];
  RELEASE (pathsView);
  {
    /* setSelectableIconsRange: wants a COUNT of visible icons in
     * range.length, not the index of the last one - passing the index
     * inflated the count by firstVisibleIcon and corrupted the icon
     * path's tiling (see GWViewerIconsPath.m setSelectableIconsRange:). */
    int first = [pathsView firstVisibleIcon];
    int last = [pathsView lastVisibleIcon];
    range = NSMakeRange(first, last - first + 1);
  }
  [pathsView setSelectableIconsRange: range];

  [nviewScroll setDocumentView: nodeView];
  RELEASE (nodeView);
  [self applyContentBackgroundColor];
  [nodeView resizeWithOldSuperviewSize: [nodeView bounds].size];

  [self windowDidResize: nil];
}

- (void)networkServicesDidChange:(NSNotification *)notification
{
  /* Refresh the network node's subnodes and reload the view */
  if ([baseNode isKindOfClass:[NetworkFSNode class]]) {
    [self reloadNodeContents];
  }
}

- (void)updateDefaults
{
  if ([baseNode isValid])
    {
      NSMutableDictionary *updatedprefs = [nodeView updateNodeInfo: NO];
      id defEntry;
      NSString *viewTypeStr;

      if (viewType == GWViewTypeIcon)
        viewTypeStr = @"Icon";
      else if (viewType == GWViewTypeList)
        viewTypeStr = @"List";
      else
        viewTypeStr = @"Browser";

    if (updatedprefs == nil) {
      updatedprefs = [NSMutableDictionary dictionary];
    }

    [updatedprefs setObject: [NSNumber numberWithBool: [nodeView isSingleNode]]
                     forKey: @"singlenode"];

    [updatedprefs setObject: viewTypeStr forKey: @"viewtype"];

    [updatedprefs setObject: [NSNumber numberWithFloat: sidebarWidth]
                     forKey: @"sidebarwidth"];

    /* Remember the inspector toggle and selected pane per view type. */
    {
      NSString *vtKey = [self _viewTypeKey];
      [updatedprefs setObject: [NSNumber numberWithBool: showInspector]
                       forKey: [@"showInspector_" stringByAppendingString: vtKey]];
      [updatedprefs setObject: [NSNumber numberWithBool: showSidebar]
                       forKey: [@"showSidebar_" stringByAppendingString: vtKey]];
      [updatedprefs setObject: [NSNumber numberWithInt: inspectorPane]
                       forKey: [@"inspectorPane_" stringByAppendingString: vtKey]];
    }

    defEntry = [nodeView selectedPaths];
    if (defEntry) {
      if ([defEntry count] == 0) {
        defEntry = [NSArray arrayWithObject: [[nodeView shownNode] path]];
      }
      [updatedprefs setObject: defEntry forKey: @"lastselection"];
    }
    
    /* Persist the window's CONTENT rect, not the full frame: .DS_Store
     * fwi0/bwsp stores the content area (excluding title bar/border), per
     * the MozillaWiki DS_Store format notes and Finder behavior.  Storing
     * stringWithSavedFrame (the full frame) would make restore add the
     * decoration height again, so the window would grow and drift upward on
     * every open/close cycle.  We measure the content rect from the ACTUAL
     * X geometry of the client window (EWMH §5.17), because GNUstep's
     * tracked frame can include a stale clientBorder and be a couple of px
     * wider/taller than the WM's real frame - using it would make the saved
     * rect grow on every cycle.  The content rect is in GNUstep screen
     * coords (bottom-left origin); the DS_Store coordinate conversion
     * happens in dsStoreWindowFrameForScreen:. */
    NSRect contentRect = NSZeroRect;
    {
#ifndef _WIN32
      Window xwin = 0;
      GSDisplayServer *gsrv = GSServerForWindow(vwrwin);
      if (!gsrv) gsrv = GSCurrentServer();
      if (gsrv) {
        void *winptr = [gsrv windowDevice:[vwrwin windowNumber]];
        xwin = (Window)(uintptr_t)winptr;
      }
#else
      GWNativeWindowID xwin = 0;
#endif
      if (xwin != 0
          && [[GWX11WindowManager sharedManager] windowIsMappedAndFramed:xwin]
          && [[GWX11WindowManager sharedManager] contentRectFromXGeometry:xwin
                                                      screenHeight:[[NSScreen mainScreen] frame].size.height
                                                          outRect:&contentRect]) {
        /* Measured from a mapped, WM-framed client window - exact.  Only such
         * a window has a settled position worth persisting: a ghost (never
         * mapped) window or one caught mid-framing (extents not yet set)
         * would otherwise be saved and poison the .DS_Store for every later
         * open of the folder. */
        [updatedprefs setObject: NSStringFromRect(contentRect)
                         forKey: @"geometry"];
      } else {
        /* Window not in a persisting state: leave "geometry" out so the write
         * below keeps the previously stored frame (takeValuesFromViewerPrefs:
         * only sets the frame when "geometry" is present). */
      }
    }

    [self saveFolderSettingsWithPrefs: updatedprefs];

    [baseNode checkWritable];

    /* Window geometry lives in .DS_Store (interoperable), not in the
     * user-defaults viewerPrefs; the .DS_Store write above already used it. */
    {
      NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
      [updatedprefs removeObjectForKey: @"geometry"];
      [defaults setObject: updatedprefs forKey: defaultsKeyStr];
    }
    
    ASSIGN (viewerPrefs, [updatedprefs makeImmutableCopyOnFail: NO]);
  }
}


- (FSNode *)shownNode
{
  return [nodeView shownNode];
}

/* Spring-loaded folders move a browsing window along with a drag and back
 * again afterwards; none of that belongs in its history. */
- (void)showNodeWithoutHistory:(FSNode *)node
{
  if (node == nil || [node isValid] == NO)
    return;

  [nodeView showContentsOfNode: node];
  [self scrollToBeginning];
  [self applySettingsOfShownFolder];
  [self selectionChanged: [NSArray arrayWithObject: node]];
  [self setWindowTitleForNode: node];
}

/* A browsing window goes up in place, like opening a folder does, so Back
 * returns to the folder it came from; the folder left is selected in the
 * parent.  The columns already have their own way to step left. */
- (void)openEnclosingFolderClosingViewer:(BOOL)close
{
  FSNode *child = [self shownFolderNode];
  FSNode *parentNode = [self enclosingFolderNode];

  if (viewType == GWViewTypeBrowser)
    {
      [nodeView moveLeft];
      return;
    }

  if (parentNode == nil)
    {
      return;
    }

  [self navigateToNode: parentNode];
  [nodeView selectRepsOfSubnodes: [NSArray arrayWithObject: child]];
  if ([nodeView respondsToSelector: @selector(scrollSelectionToVisible)])
    {
      [nodeView scrollSelectionToVisible];
    }
}

- (void)navigateToNode:(FSNode *)node
{
  if (node == nil || [node isValid] == NO)
    return;

  [self showNodeWithoutHistory: node];
  [manager addNode: node toHistoryOfViewer: self];
}

- (void)openNodeInPlace:(FSNode *)newBase
{
  if (newBase == nil) {
    return;
  }
  if ([baseNode isEqual: newBase]) {
    [self activate];
    return;
  }
  [self rebaseOnNode: newBase];
  /* A sidebar click is one more step in the window's history, as any
   * other way of opening a folder in it. */
  [manager addNode: baseNode toHistoryOfViewer: self];
}

- (void)rebaseOnNode:(FSNode *)newBase
{

  /* Tear down watchers for the old base */
  NSUInteger i;
  for (i = 0; i < [watchedNodes count]; i++) {
    [gworkspace removeWatcherForPath: [[watchedNodes objectAtIndex: i] path]];
  }
  [watchedNodes removeAllObjects];
  DESTROY (lastSelection);

  /* Switch the base node. NetworkFSNode is virtual, keep it as-is. */
  if ([newBase isKindOfClass: [NetworkFSNode class]]) {
    ASSIGN (baseNode, newBase);
  } else {
    ASSIGN (baseNode, [FSNode nodeWithPath: [newBase path]]);
  }
  ASSIGN (baseNodeArray, [NSArray arrayWithObject: baseNode]);

  /* Recreate the node view bound to the new base. Match the safe
     pattern used in setViewerType:: tearing the documentView down via
     setDocumentView:nil drops the only retain held by the scroller. */
  [nviewScroll setDocumentView: nil];
  nodeView = nil;

  if (viewType == GWViewTypeIcon) {
    nodeView = [[GWViewerIconsView alloc] initForViewer: self];
  } else if (viewType == GWViewTypeList) {
    NSRect r = [[nviewScroll contentView] bounds];
    nodeView = [[GWViewerListView alloc] initWithFrame: r forViewer: self];
  } else if (viewType == GWViewTypeBrowser) {
    nodeView = [[GWViewerBrowser alloc] initWithBaseNode: baseNode
                                                inViewer: self
                                          visibleColumns: GWViewerBrowserInitialColumns
                                                scroller: [nviewScroll horizontalScroller]
                                              cellsIcons: NO
                                              acceptsDnd: NO
                                           editableCells: YES
                                         selectionColumn: YES];
  }

  [nviewScroll setDocumentView: nodeView];
  RELEASE (nodeView);
  [self applyContentBackgroundColor];
  [nodeView showContentsOfNode: baseNode];

  [self setWindowTitleForNode: baseNode];

  /* Reset the path bar to show only the new base */
  [pathsView showPathComponents: baseNodeArray selection: baseNodeArray];

  /* Network observer follows the current base */
  [nc removeObserver: self
                name: NetworkServicesDidChangeNotification
              object: nil];
  if ([baseNode isKindOfClass: [NetworkFSNode class]]) {
    [nc addObserver: self
           selector: @selector(networkServicesDidChange:)
               name: NetworkServicesDidChangeNotification
             object: nil];
  }

  [self scrollToBeginning];
  /* After the scroll to the top, which would drop a restored position. */
  [self applySettingsOfShownFolder];
  [self activate];
}

//
// splitView delegate methods
//
- (void)splitView:(NSSplitView *)sender 
                      resizeSubviewsWithOldSize:(NSSize)oldSize
{
  [self tileViews];
}

- (void)splitViewDidResizeSubviews:(NSNotification *)aNotification
{
	[self tileViews];
}

- (CGFloat)splitView:(NSSplitView *)sender
constrainSplitPosition:(CGFloat)proposedPosition
         ofSubviewAt:(NSInteger)offset
{
  CGFloat pos = proposedPosition;

  if (pos < MIN_SIDEBAR_WIDTH) {
    pos = MIN_SIDEBAR_WIDTH;
  } else if (pos > MAX_SIDEBAR_WIDTH) {
    pos = MAX_SIDEBAR_WIDTH;
  }

  sidebarWidth = pos;
  return pos;
}

- (CGFloat)splitView:(NSSplitView *)sender
constrainMaxCoordinate:(CGFloat)proposedMax
         ofSubviewAt:(NSInteger)offset
{
  if (proposedMax >= MAX_SIDEBAR_WIDTH) {
    return MAX_SIDEBAR_WIDTH;
  }
  return proposedMax;
}

- (CGFloat)splitView:(NSSplitView *)sender
constrainMinCoordinate:(CGFloat)proposedMin
         ofSubviewAt:(NSInteger)offset
{
  if (proposedMin <= MIN_SIDEBAR_WIDTH) {
    return MIN_SIDEBAR_WIDTH;
  }
  return proposedMin;
}

@end


//
// GWViewerWindow Delegate Methods
//
@implementation GWViewer (GWViewerWindowDelegateMethods)

- (void)windowDidExpose:(NSNotification *)aNotification
{
  [self updeateInfoLabels];
}

- (void)windowDidBecomeKey:(NSNotification *)aNotification
{
  NSArray *selection = [nodeView selectedNodes];

  if ([selection count] == 0)
    {
      selection = [NSArray arrayWithObject: [nodeView shownNode]];
    }
  [self selectionChanged: selection];
  
  [manager changeHistoryOwner: self];
}

- (void)windowDidResize:(NSNotification *)aNotification
{
  if (nodeView) {
    [nodeView stopRepNameEditing];  
    [pathsView stopRepNameEditing];  

    /* Keep the rightmost preview pane sized to the new window width.  The
     * scroll view is not width-sizable while the inspector is shown (see
     * updatePreviewPaneForCurrentType), so resize it here and then let the
     * browser re-tile its columns against the new clip view width. */
    if (showInspector) {
      [self updatePreviewPaneForCurrentType];
      [nodeView resizeWithOldSuperviewSize: [nodeView bounds].size];
    }

    if ([nodeView isSingleNode]) {
      NSRect r = [[vwrwin contentView] bounds];
      int cols = myrintf(r.size.width / resizeIncrement);

      if (cols != visibleCols) {
        [self setSelectableNodesRange: NSMakeRange(0, cols)];
      }
    }
  }
}


- (void)windowWillClose:(NSNotification *)aNotification
{
  if (invalidated == NO) {
    closing = YES;
    /* Resolve the folder's current icon position and tell the WindowManager
     * to shrink the window into it as it closes (or fade when the folder is
     * no longer visible). */
    [manager prepareCloseAnimationForViewer: self];
    [self updateDefaults];
    [toolbarController invalidate];
    [vwrwin setDelegate: nil];
    [manager viewerWillClose: self];
  }
}


- (void)openSelectionInNewViewer:(BOOL)newv
{
  if ([[baseNode path] isEqual: [gworkspace trashPath]] == NO) {
    NSArray *selection = [nodeView selectedNodes]; 
    NSUInteger count = (selection ? [selection count] : 0);

    if (count) {
      if (count > MAX_FILES_TO_OPEN_DIALOG) {
        NSString *msg1 = NSLocalizedString(@"Are you sure you want to open", @"");
        NSString *msg2 = NSLocalizedString(@"items?", @"");

        if (NSRunAlertPanel(nil,
                            [NSString stringWithFormat: @"%@ %lu %@", msg1, (unsigned long)count, msg2],
                    NSLocalizedString(@"Cancel", @""),
                    NSLocalizedString(@"Yes", @""),
                    nil)) {
          return;
        }
      }

      /* Single selected folder with no modifier: navigate in place (no new
       * window, no birth animation).  Works for single-node icon/list views
       * and the columns (browser) view, which shows the folder's contents in
       * the same window. */
      if ((count == 1) && (newv == NO)) {
        FSNode *node = [selection objectAtIndex: 0];
        if ([node isDirectory] && ([node isPackage] == NO)
            && [nodeView respondsToSelector: @selector(showContentsOfNode:)]) {
          [nodeView showContentsOfNode: node];
          [self scrollToBeginning];
          [self applySettingsOfShownFolder];
          return;
        }
      }

      /* Everything else: let each item open itself (folders open a viewer
       * growing from the activated icon, other items launch their app). */
      [manager openNodes: selection fromViewer: self asFolder: NO];
    } else if (newv) {
      [manager openAsFolderSelectionInViewer: self];
    }

  } else {
    NSRunAlertPanel(nil,
                  NSLocalizedString(@"You can't open a document that is in the Recycler!", @""),
					        NSLocalizedString(@"OK", @""),
                  nil,
                  nil);
  }
}











- (void)setViewerBehaviour:(id)sender
{
  // For now, this is a placeholder for spatial/browsing mode selection
  // The actual implementation would switch between viewer types
}

- (void)setViewerType:(id)sender
{
  [self showViewType: (GWViewType)[sender tag]];
}

- (void)showViewType:(GWViewType)tag
{
  if (tag > 0)
    {
      NSArray *selection = [nodeView selectedNodes];
      NSUInteger i;
    
      [nodeView updateNodeInfo: YES];
      if ([nodeView isSingleNode] && ([selection count] == 0))
        selection = [NSArray arrayWithObject: [nodeView shownNode]];
 
      RETAIN (selection);
    
      if ([nodeView respondsToSelector: @selector(releaseScroller)])
        [nodeView releaseScroller];
      [nviewScroll setDocumentView: nil];	
    
      if (tag == GWViewTypeBrowser)
        {
          [pathsScroll setDelegate: nil];
          [pathsView setOwnsScroller: NO];

          [nviewScroll setAutohidesScrollers: NO];
          [nviewScroll setHasHorizontalScroller: YES];
          [nviewScroll setHasVerticalScroller: YES];
          [nviewScroll setBorderType: NSBezelBorder];
          [nviewScroll setDrawsTopSeparator: NO];

          nodeView = [[GWViewerBrowser alloc] initWithBaseNode: baseNode
                                                      inViewer: self
                                                visibleColumns: GWViewerBrowserInitialColumns
                                                      scroller: [nviewScroll horizontalScroller]
                                                    cellsIcons: NO
                                                    acceptsDnd: YES
                                                 editableCells: YES
                                               selectionColumn: YES];
      
          viewType = GWViewTypeBrowser;
        }
      else if (tag == GWViewTypeIcon)
        {
          [pathsView setOwnsScroller: YES];
          [pathsScroll setDelegate: pathsView];

          [nviewScroll setAutohidesScrollers: YES];
          [nviewScroll setHasVerticalScroller: YES];
          [nviewScroll setHasHorizontalScroller: YES];
          [nviewScroll setBorderType: NSNoBorder];

          nodeView = [[GWViewerIconsView alloc] initForViewer: self];
      
          viewType = GWViewTypeIcon;     
        }
      else if (tag == GWViewTypeList)
        {
          NSRect r = [[nviewScroll contentView] bounds];

          [pathsView setOwnsScroller: YES];
          [pathsScroll setDelegate: pathsView];

          [nviewScroll setAutohidesScrollers: YES];
          [nviewScroll setHasVerticalScroller: YES];
          [nviewScroll setHasHorizontalScroller: YES];
          [nviewScroll setBorderType: NSBezelBorder];
          [nviewScroll setDrawsTopSeparator: NO];

          nodeView = [[GWViewerListView alloc] initWithFrame: r forViewer: self];

          viewType = GWViewTypeList;
        }
    
      viewTypeChosenByUser = YES;
      [[vwrwin toolbar] validateVisibleItems];
      [vwrwin setResizeIncrements: GWViewerResizeIncrements(viewType, resizeIncrement)];
      [nviewScroll setDocumentView: nodeView];
      RELEASE (nodeView);
      [self applyContentBackgroundColor];
      [nodeView showContentsOfNode: baseNode];
                    
      if ([selection count])
        {
          if ([nodeView isSingleNode])
            {
              FSNode *basend = [selection objectAtIndex: 0];
        
              if ([basend isEqual: baseNode] == NO)
                {
                  if (([selection count] > 1) || (([basend isDirectory] == NO) || ([basend isPackage])))
                    {
                      basend = [FSNode nodeWithPath: [basend parentPath]];
                    }
                }
              
              [nodeView showContentsOfNode: basend];
              [nodeView selectRepsOfSubnodes: selection];
              
            }
          else
            {
              [nodeView selectRepsOfSubnodes: selection];
            }
        }
      
      DESTROY (selection);
    
      [self scrollToBeginning];
      [self applySettingsOfShownFolder];

      [vwrwin makeFirstResponder: nodeView]; 

      for (i = 0; i < [watchedNodes count]; i++)
        {  
          [gworkspace removeWatcherForPath: [[watchedNodes objectAtIndex: i] path]];
        }
      [watchedNodes removeAllObjects];
      
      DESTROY (lastSelection);
      selection = [nodeView selectedNodes];
      
      if ([selection count] == 0)
        {
          selection = [NSArray arrayWithObject: [nodeView shownNode]];
        }
      
      [self selectionChanged: selection];
      
      [self updateDefaults];

      /* Re-read the per-view-type inspector preference for the new view
       * type, then ensure the rightmost preview pane matches it. */
      {
        NSString *vtKey = [self _viewTypeKey];
        NSString *shownKey = [@"showInspector_" stringByAppendingString: vtKey];
        NSString *paneKey = [@"inspectorPane_" stringByAppendingString: vtKey];
        id entry;

        showInspector = [[NSUserDefaults standardUserDefaults] boolForKey: shownKey];
        if ((entry = [viewerPrefs objectForKey: shownKey])) {
          showInspector = [entry boolValue];
        }
        inspectorPane = 0;
        if ((entry = [viewerPrefs objectForKey: paneKey])) {
          inspectorPane = [entry intValue];
        }
      }
      [self updatePreviewPaneForCurrentType];
      [nodeView resizeWithOldSuperviewSize: [nodeView bounds].size];
      [vwrwin display];
    }
}

- (void)setShownType:(id)sender
{
  NSString *title = [sender title];
  FSNInfoType type = FSNInfoNameType;

  if ([title isEqual: NSLocalizedString(@"Name", @"")]) {
    type = FSNInfoNameType;
  } else if ([title isEqual: NSLocalizedString(@"Type", @"")]) {
    type = FSNInfoKindType;
  } else if ([title isEqual: NSLocalizedString(@"Size", @"")]) {
    type = FSNInfoSizeType;
  } else if ([title isEqual: NSLocalizedString(@"Modification date", @"")]) {
    type = FSNInfoDateType;
  } else if ([title isEqual: NSLocalizedString(@"Owner", @"")]) {
    type = FSNInfoOwnerType;
  } else {
    type = FSNInfoNameType;
  } 

  [(id <FSNodeRepContainer>)nodeView setShowType: type]; 
  [self scrollToBeginning]; 
  [nodeView updateNodeInfo: YES];
}

- (void)setExtendedShownType:(id)sender
{
  [(id <FSNodeRepContainer>)nodeView setExtendedShowType: [sender title]];  
  [self scrollToBeginning];
  [nodeView updateNodeInfo: YES];
}




- (void)chooseLabelColor:(id)sender
{
  NSInteger tag = [sender tag];
  if (tag < 0 || tag > 7) return;

  DSStoreLabelColor labelColor = (DSStoreLabelColor)tag;

  NSArray *selection = [nodeView selectedNodes];
  if (!selection || [selection count] == 0)
    return;

  NSString *basePath = [baseNode path];
  if (![basePath hasSuffix: @"/"])
    {
      basePath = [basePath stringByAppendingString: @"/"];
    }

  /* Create a DSStoreInfo to hold the labels */
  DSStoreInfo *dsInfo = [DSStoreInfo infoForDirectoryPath: [baseNode path]
                                           loadImmediately: NO];
  NSMutableDictionary *tagColors = [NSMutableDictionary dictionary];

  for (FSNode *node in selection)
    {
      if ([node isEqual: baseNode]) continue;

      NSString *nodePath = [node path];
      NSString *filename = [node lastPathComponent];  /* on-disk name */

      if ([nodePath hasPrefix: basePath])
        {
          filename = [nodePath substringFromIndex: [basePath length]];
        }

      /* Also write the per-file FinderInfo label + _kMDItemUserTags tag, as
       * the canonical setLabelForNodes: path does. */
      {
        GSFileMetadata *md = [GSFileMetadata metadataForFileAtPath: nodePath];
        if (md == nil)
          {
            md = [[[GSFileMetadata alloc] init] autorelease];
          }
        [md setLabelNumber: (GSFileLabel)labelColor];
        [md writeToFileAtPath: nodePath error: NULL];
      }

      DSStoreIconInfo *info = [dsInfo iconInfoForFilename: filename];
      if (!info)
        {
          info = [DSStoreIconInfo infoForFilename: filename];
        }
      [info setLabelColor: labelColor];
      [info setHasLabelColor: YES];
      [dsInfo setIconInfo: info forFilename: filename];

      if (labelColor != DSStoreLabelColorNone)
        {
          NSColor *color = [DSStoreIconInfo colorForLabelColor: labelColor];
          if (color)
            {
              [tagColors setObject: color forKey: filename];
            }
        }
    }

  /* Visual feedback */
  if ([nodeView respondsToSelector: @selector(setTagColorsFromDictionary:)])
    {
      [(FSNIconsView *)nodeView setTagColorsFromDictionary: tagColors];
    }

  /* Persist via settings manager */
  GWViewSettingsManager *sm;
  sm = [GWViewSettingsManager managerForDirectoryPath: [baseNode path]];
  [sm writeSettings: dsInfo];
}

- (void)chooseBackColor:(id)sender
{
  if ([nodeView respondsToSelector: @selector(setBackgroundColor:)]) {

  }
}

- (void)selectAllInViewer
{
  [nodeView selectAll];
}

- (void)showTerminal
{
  NSString *path;

  if ([nodeView isSingleNode])
    {
      path = [[nodeView shownNode] path];
    }
  else
    {
      NSArray *selection = [nodeView selectedNodes];

      if (selection)
	{
	  FSNode *node = [selection objectAtIndex: 0];

	  if ([selection count] > 1)
	    {
	      path = [node parentPath];
	    }
	  else
	    {
	      if ([node isDirectory] && ([node isPackage] == NO))
		{
		  path = [node path];
		}
	      else
		{
		  path = [node parentPath];
		}
	    }
	}
      else
	{
	  path = [[nodeView shownNode] path];
	}
    }

  [gworkspace startXTermOnDirectory: path];
}


- (BOOL)validateItem:(id)menuItem
{
  SEL action = [menuItem action];

  // Always enable view type/behaviour items regardless of key window
  if (sel_isEqual(action, @selector(setViewerType:)))
    {
      GWViewType vtype = [self viewType];
      [menuItem setState: ([menuItem tag] == vtype) ? NSOnState : NSOffState];
      return YES;
    }
  if (sel_isEqual(action, @selector(setViewerBehaviour:)))
    {
      int vt = [self vtype];
      [menuItem setState: ([menuItem tag] == vt) ? NSOnState : NSOffState];
      return YES;
    }

  if ([self isMenuTarget]) {
    SEL action = [menuItem action];
    NSString *itemTitle = [menuItem title];
    NSString *menuTitle = [[menuItem menu] title];

    if ([menuTitle isEqual: NSLocalizedString(@"Icon Size", @"")]) {
      return [nodeView respondsToSelector: @selector(setIconSize:)];
    } else if ([menuTitle isEqual: NSLocalizedString(@"Icon Position", @"")]) {
      return [nodeView respondsToSelector: @selector(setIconPosition:)];
    } else if ([menuTitle isEqual: NSLocalizedString(@"Label Size", @"")]) {
      return [nodeView respondsToSelector: @selector(setLabelTextSize:)];
    } else if ([itemTitle isEqual: NSLocalizedString(@"Label Color...", @"")]) {
      return [nodeView respondsToSelector: @selector(setTextColor:)];
    } else if ([itemTitle isEqual: NSLocalizedString(@"Background Color...", @"")]) {
      return [nodeView respondsToSelector: @selector(setBackgroundColor:)];

    } else if (sel_isEqual(action, @selector(duplicateFiles:))
                    || sel_isEqual(action, @selector(makeAliasFiles:))
                    || sel_isEqual(action, @selector(recycleFiles:))
                        || sel_isEqual(action, @selector(deleteFiles:))) {
      if (lastSelection && [lastSelection count]
              && ([lastSelection isEqual: baseNodeArray] == NO)) {
        return ([[baseNode path] isEqual: [gworkspace trashPath]] == NO);
      }

      return NO;
    } else if (sel_isEqual(action, @selector(makeThumbnails:)) || sel_isEqual(action, @selector(removeThumbnails:)))
      {
        /* Make or Remove Thumbnails */
        return YES;
    } else if (sel_isEqual(action, @selector(openSelection:))) {
      if ([[baseNode path] isEqual: [gworkspace trashPath]] == NO) {
        if (lastSelection && [lastSelection count]
                && ([lastSelection isEqual: baseNodeArray] == NO)) {
          /* A single folder can be opened in place (navigate); anything else
           * opens in a new viewer/launches.  Multiple folders open several
           * viewers. */
          return YES;
        }
        return NO;
      }

      return NO;

    } else if (sel_isEqual(action, @selector(openSelectionAsFolder:))) {
      if (lastSelection && ([lastSelection count] == 1)) {  
        return [[lastSelection objectAtIndex: 0] isDirectory];
      }

      return NO;

    } else if (sel_isEqual(action, @selector(openWith:))) {
      BOOL canopen = YES;
      int i;

      if (lastSelection && [lastSelection count]
            && ([lastSelection isEqual: baseNodeArray] == NO)) {
        for (i = 0; i < [lastSelection count]; i++) {
          FSNode *node = [lastSelection objectAtIndex: i];

          if (([node isPlain] == NO) 
                && (([node isPackage] == NO) || [node isApplication])) {
            canopen = NO;
            break;
          }
        }
      } else {
        canopen = NO;
      }

      return canopen;

    } else if (sel_isEqual(action, @selector(newFolder:))
                                  || sel_isEqual(action, @selector(newFile:))) {
      if ([[baseNode path] isEqual: [gworkspace trashPath]] == NO) {
        return [[nodeView shownNode] isWritable];
      }

      return NO;

    } else if (sel_isEqual(action, @selector(setLabelForNodes:))) {
      // Label menu items are enabled when there's a valid selection
      if (lastSelection && [lastSelection count]
            && ([lastSelection isEqual: baseNodeArray] == NO)) {
        return YES;
      }
      return NO;
    }

    return YES;
  } else {
    SEL action = [menuItem action];
    if (sel_isEqual(action, @selector(makeKeyAndOrderFront:))) {
      return YES;
    }
  }
  
  return NO;
}

- (void)makeThumbnails:(id)sender
{
  NSString *path;

  path = [[nodeView shownNode] path];
  path = [path stringByResolvingSymlinksInPath];
  if (path)
    {
      Thumbnailer *t;
      
      t = [Thumbnailer sharedThumbnailer];
      [t makeThumbnails:path];
      [t release];
    }
}

- (void)removeThumbnails:(id)sender
{
  NSString *path;

  path = [[nodeView shownNode] path];
  path = [path stringByResolvingSymlinksInPath];
  if (path)
    {
      Thumbnailer *t;
      
      t = [Thumbnailer sharedThumbnailer];
      [t removeThumbnails:path];
      [t release];
    }
}

@end
