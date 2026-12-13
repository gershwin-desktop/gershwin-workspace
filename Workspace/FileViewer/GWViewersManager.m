/* GWViewersManager.m
 *  
 * Copyright (C) 2004-2016 Free Software Foundation, Inc.
 *
 * Author: Enrico Sersale <enrico@imago.ro>
 * Date: June 2004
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

#import <AppKit/AppKit.h>
#include <GNUstepGUI/GSDisplayServer.h>
/* X11 window-property access for the birth animation.  Kept unconditional:
 * the Workspace app already links against X11 unconditionally and
 * X11AppSupport.m includes these headers without any platform guard, so
 * guarding this file with __linux__ alone silently disabled the birth
 * animation on FreeBSD/NextBSD/OpenBSD while the X11-based close animation
 * (which lives in X11AppSupport.m) kept working.
 */
#ifndef _WIN32
#include <X11/Xlib.h>
#include <X11/Xatom.h>
#endif
#include <stdint.h>
#import "DSStoreInfo.h"
#import "GWViewSettingsManager.h"
#import "GWRecentFolders.h"
#import "GWFolderViewOptions.h"
#import "GWViewersManager.h"
#import "GWKeyHandover.h"
#import "GWViewer.h"
#import "GWSpatialViewer.h"
#import "GWViewerWindow.h"
#import "GWViewerPrefs.h"
#import "History.h"
#import "GWNavigationHistory.h"
#import "FSNFunctions.h"
#import "FSNListView.h"
#import "FSNBrowser.h"
#import "FSNBrowserCell.h"
#import "Workspace.h"
#import "GWDesktopManager.h"
#import "NetworkVolumeManager.h"
#import "X11AppSupport.h"
#import "GWOpenItemAnimation.h"
#import "GWOpenAnimationGate.h"
#import "FSNIcon.h"
#import "GWWindowAnimationGeometry.h"
#ifndef _WIN32
#import "PrimaryMonitor.h"
#endif


static GWViewersManager *vwrsmanager = nil;

/* How long the WindowManager shows a frozen picture of a window whose sheet
 * was just dismissed: the slide-out (0.25 s, URSAttachmentSlideEffect) and
 * 0.25 s more (URSAttachmentController holdWindow:acrossUnmapForDuration:).
 * Whatever the window draws meanwhile never reaches the screen, so an open
 * animation played right after a question asked in a sheet ("Trust This
 * Application?") would be over unseen. */
static const NSTimeInterval GWSheetSlideOutDuration = 0.5;

/* The screen rect of the picture a node rep shows (an icon, or a thumbnail
 * with its own aspect), not of the rep with its name, highlight and
 * padding: animations start from what the user saw and clicked.  Also the
 * window it is in and the image itself.  List rows and browser cells are
 * not views; their window is the node view's. */
static NSRect GWIconRepScreenRect(id rep, id nodeView,
                                  NSWindow **window, NSImage **image)
{
  NSRect result = NSZeroRect;
  NSImage *shown = nil;
  NSWindow *win = nil;

  if ([rep isKindOfClass: [FSNListViewNodeRep class]]) {
    result = [(FSNListViewNodeRep *)rep screenRect];
    shown = [(FSNListViewNodeRep *)rep icon];
    win = [nodeView window];
  } else if ([rep isKindOfClass: [FSNBrowserCell class]]) {
    if ([nodeView respondsToSelector: @selector(screenRectForCell:)]) {
      result = [(FSNBrowser *)nodeView screenRectForCell: (FSNBrowserCell *)rep];
    }
    shown = [(FSNBrowserCell *)rep icon];
    win = [nodeView window];
  } else if ([rep isKindOfClass: [FSNIcon class]]) {
    NSRect rectInWindow = [rep convertRect: [(FSNIcon *)rep iconImageRect] toView: nil];

    win = [rep window];
    result = [win convertRectToScreen: rectInWindow];
    shown = [(FSNIcon *)rep iconImage];
  } else if ([rep respondsToSelector: @selector(window)]) {
    NSRect rectInWindow = [rep convertRect: [rep bounds] toView: nil];

    win = [rep window];
    result = [win convertRectToScreen: rectInWindow];
  }
  if (window != NULL) {
    *window = win;
  }
  if (image != NULL) {
    *image = shown;
  }
  return result;
}

/* The viewers to walk for a change notification, each kept alive until the
 * notification is handled. A viewer can call out to another process while
 * it updates, and the next file system message is handled meanwhile: when
 * that one closes the viewer, the manager's array, its only owner, would
 * free it in the middle of the update. */
static NSArray *
GWViewersKeptAlive(NSArray *viewers)
{
  return [NSArray arrayWithArray: viewers];
}

@implementation GWViewersManager
{
  NSRect pendingOpenAnimationRect;
  BOOL hasPendingOpenAnimationRect;
  /* The viewer whose window gives way to one of the other kind: the same
   * folder in the same place, so neither window animates. */
  id viewerReplacedInPlace;
  GWOpenAnimationGate *openAnimationGate;
  BOOL openAnimationFollowsSheet;
}

+ (GWViewersManager *)viewersManager
{
  if (vwrsmanager == nil)
    {
      vwrsmanager = [[GWViewersManager alloc] init];
    }	
  return vwrsmanager;
}

- (void)dealloc
{
  [[NSDistributedNotificationCenter defaultCenter] removeObserver: self];
  [nc removeObserver: self];
  RELEASE (viewers);
  RELEASE (bviewerHelp);
  RELEASE (openAnimationGate);
    
  [super dealloc];
}

- (id)init
{
  self = [super init];
  
  if (self)
    {
      NSNotificationCenter *wsnc;
      
      gworkspace = [Workspace gworkspace];
      helpManager = [NSHelpManager sharedHelpManager];
      wsnc = [[NSWorkspace sharedWorkspace] notificationCenter];
      
      viewers = [NSMutableArray new];
      orderingViewers = NO;
      
      historyWindow = [gworkspace historyWindow]; 
      nc = [NSNotificationCenter defaultCenter];
      
      [nc addObserver: self 
             selector: @selector(fileSystemWillChange:) 
                 name: @"GWFileSystemWillChangeNotification"
               object: nil];
      
      [nc addObserver: self 
             selector: @selector(fileSystemDidChange:) 
                 name: @"GWFileSystemDidChangeNotification"
               object: nil];
      
      [nc addObserver: self 
             selector: @selector(watcherNotification:) 
                 name: @"GWFileWatcherFileDidChangeNotification"
               object: nil];

      [nc addObserver:self
             selector:@selector(volumeNameDidChange:)
                 name:FSNVolumeNameDidChangeNotification
               object:nil];

      [[NSDistributedNotificationCenter defaultCenter] addObserver: self 
                                                          selector: @selector(sortTypeDidChange:) 
                                                              name: @"GWSortTypeDidChangeNotification"
                                                            object: nil];

      // should perhaps volume notification be distributed?
      [wsnc addObserver: self 
               selector: @selector(newVolumeMounted:) 
                   name: NSWorkspaceDidMountNotification
                 object: nil];
      
      
      [wsnc addObserver: self 
               selector: @selector(mountedVolumeWillUnmount:) 
                   name: NSWorkspaceWillUnmountNotification
                 object: nil];

      [wsnc addObserver: self 
               selector: @selector(mountedVolumeDidUnmount:) 
                   name: NSWorkspaceDidUnmountNotification
                 object: nil];
      
      [[FSNodeRep sharedInstance] setLabelWFactor: 9.0];
    }
  
  return self;
}


- (void)showViewers
{
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];  
  NSArray *viewersInfo = [defaults objectForKey: @"viewersinfo"];

  if (viewersInfo && [viewersInfo count])
    {
      NSUInteger i;
    
      for (i = 0; i < [viewersInfo count]; i++)
        {
          NSDictionary *dict = [viewersInfo objectAtIndex: i];
          NSString *path = [dict objectForKey: @"path"];
          FSNode *node = [FSNode nodeWithPath: path];
	  NSString *key = [dict objectForKey: @"key"];
    
          if (node && [node isValid])
            {
              [self viewerForNode: node
                         showType: 0
                    showSelection: YES
                         forceNew: YES
		          withKey: key];
            }
        }

    }
  else
    {
      [self showRootViewer];
  }
}

- (id)showRootViewer
{
  NSString *path = path_separator();
  FSNode *node = [FSNode nodeWithPath: path];
  id viewer = [self rootViewer];
  
  if (viewer == nil)
    {
  
      viewer = [self viewerForNode: node
		     showType: 0
                     showSelection: YES
		     forceNew: NO
		     withKey: nil];
    }
  else
    {
      if ([[viewer win] isVisible] == NO)
        {
          [viewer activate];
        }
      else
        {
          viewer = [self viewerForNode: node
                              showType: 0
                         showSelection: YES
                              forceNew: YES
			       withKey: nil];
        }
    }
  
  return viewer;
}

- (void)selectRepOfNode:(FSNode *)node
   inViewerWithBaseNode:(FSNode *)base
{
  [self selectRepsOfNodes: [NSArray arrayWithObject: node]
     inViewerWithBaseNode: base];
}

- (void)selectRepsOfNodes:(NSArray *)nodes
   inViewerWithBaseNode:(FSNode *)base
{
  BOOL inRootViewer = [[base path] isEqual: path_separator()];
  id viewer = nil;
  NSMutableArray *selection = [NSMutableArray array];
  NSUInteger i;
  
  for (i = 0; i < [nodes count]; i++) {
    FSNode *node = [nodes objectAtIndex: i];
    if ([base isEqual: node] || ([node isSubnodeOfNode: base] == NO)) {
      continue;
    }
    [selection addObject: node];
  }
  
  if (inRootViewer)
    {  
      viewer = [self rootViewer];
    
      if (viewer == nil)
        {
          viewer = [self showRootViewer];
        }  
    }
  else
    {
      viewer = [self viewerForNode : base
                           showType: 0
                      showSelection: NO
                           forceNew: NO
		            withKey: nil];
    } 
  
  if ([selection count] > 0)
    {
      id nodeView = [viewer nodeView];

      [nodeView selectRepsOfSubnodes: selection];

      /* Selecting alone leaves the scroll position untouched, so a reveal
       * into an already-open viewer (a browser's "Show in folder" on a
       * download, say) would land on an item nobody can see.  The browser
       * scrolls its own matrix, hence the respondsToSelector guard. */
      if ([nodeView respondsToSelector: @selector(scrollSelectionToVisible)])
        [nodeView scrollSelectionToVisible];
    }

  /* A reveal is asked for by another application (an app store showing what
   * it just downloaded, a browser's "Show in folder"), so Workspace is not
   * the active application, and ordering a window that is already on screen
   * to the front does not lift it above that application's windows: libs-back
   * only asks the window manager for focus when a window becomes key, and
   * this one already is.  A window that had to be created got in front by
   * being mapped; one that was already open stayed where it was.  Asking the
   * window manager to activate it makes both cases the same, and activating
   * the viewer first restores a minimized window. */
  if (viewer != nil)
    {
      [NSApp activateIgnoringOtherApps: YES];
      [viewer activate];
#ifndef _WIN32
      GSDisplayServer *server = GSServerForWindow([viewer win]);
      void *winptr = [server windowDevice: [[viewer win] windowNumber]];
      if (winptr != NULL)
        [[GWX11WindowManager sharedManager] activateWindow: (unsigned long)(uintptr_t)winptr];
#endif
    }
}

/* Single creation path for both viewer kinds.  Owns, in one place: window
 * alloc, the class-specific init, replace-in-place frame inheritance (applied
 * BEFORE any display, so a replacement never flashes at the init-chosen
 * position), the pending birth-animation handoff, ownership transfer to
 * `viewers` (the sole owner), help-context registration, and activation.
 * inheritedFrame = NSZeroRect means "no frame to inherit". */
- (id)createViewerOfType:(unsigned)vtype
                 forNode:(FSNode *)node
         browserShowType:(GWViewType)btype
         spatialShowType:(NSString *)sstype
           showSelection:(BOOL)showsel
                 withKey:(NSString *)key
          inheritedFrame:(NSRect)inheritedFrame
{
  GWViewerWindow *win = [GWViewerWindow new];
  id viewer;

  [win setReleasedWhenClosed: NO];

  if (vtype == SPATIAL)
    {
      viewer = [[GWSpatialViewer alloc] initForNode: node
                                           inWindow: win
                                           showType: sstype
                                      showSelection: showsel];
    }
  else
    {
      viewer = [[GWViewer alloc] initForNode: node
                                    inWindow: win
                                    showType: btype
                               showSelection: showsel
                                     withKey: key];
    }

  if (viewer == nil)
    {
      /* Consume the pending animation rect even on failure, so it can't leak
       * into the next window creation as a stale birth-animation source. */
      hasPendingOpenAnimationRect = NO;
      [win release];
      return nil;
    }

  if (!NSIsEmptyRect(inheritedFrame))
    [win setFrame: inheritedFrame display: NO];

  if (hasPendingOpenAnimationRect)
    {
      NSRect endFrame = [win frame];
      NSRect startFrame = pendingOpenAnimationRect;

      hasPendingOpenAnimationRect = NO;

      if (startFrame.size.width < 16) startFrame.size.width = 16;
      if (startFrame.size.height < 16) startFrame.size.height = 16;

      [win setFrame: endFrame display: NO];

      /* X property the WindowManager reads to run the birth animation when
       * -activate below maps the window. */
      [self setWindowBirthRect: startFrame
                    targetRect: endFrame
                 animationType: 0   // WindowBirthAnimationOpen
                     forWindow: win];
    }

  [viewers addObject: viewer];
  [win release];
  [viewer release];

  /* bviewerHelp is browser-window help; spatial windows have none (yet). */
  if (vtype != SPATIAL)
    {
      /* Read when the first browser viewer opens, not at launch: the
         parsed RTFD keeps about 2 MB, and a session that only uses
         spatial windows never needs it. */
      if (bviewerHelp == nil)
        {
          ASSIGN (bviewerHelp, [gworkspace contextHelpFromName: @"BViewer.rtfd"]);
        }
      [helpManager setContextHelp: bviewerHelp
                        forObject: [[viewer win] contentView]];
    }

  [viewer activate];

  return viewer;
}

- (id)viewerForNode:(FSNode *)node
          showType:(GWViewType)stype
     showSelection:(BOOL)showsel
          forceNew:(BOOL)force
	   withKey:(NSString *)key
{
  id viewer = [self viewerWithBaseNode: node];

  if ((viewer == nil) || force)
    {
      viewer = [self createViewerOfType: BROWSING
                                forNode: node
                        browserShowType: stype
                        spatialShowType: nil
                          showSelection: showsel
                                withKey: key
                         inheritedFrame: NSZeroRect];
    }
  else
    {
      [viewer activate];
    }

  return viewer;
}

- (void)setPendingOpenAnimationRect:(NSRect)rect
{
  pendingOpenAnimationRect = rect;
  hasPendingOpenAnimationRect = !NSEqualRects(rect, NSZeroRect);
}

// When opening a folder from a viewer (icon view, list view, path view, a
// spatial viewer, or the columns/browser view), derive the birth-animation
// source rectangle from the on-screen position of the icon the user
// activated, so the new window visibly grows from it.  This mirrors what the
// desktop does for desktop icons.  The node view may not expose the rep for
// every node type, so the rect is only set when one is found.
- (void)setPendingOpenAnimationRectFromViewer:(id)viewer forNode:(FSNode *)node
{
  NSWindow *window = nil;
  NSRect rectOnScreen = [self iconScreenRectFromViewer: viewer
                                               forNode: node
                                                window: &window
                                                 image: NULL];

  if (!NSEqualRects(rectOnScreen, NSZeroRect)) {
    [self setPendingOpenAnimationRect: rectOnScreen];
  }
}

/* Resolve the folder's CURRENT on-screen representation by identity: scan the
 * key/focused viewer, then all viewers, then the desktop, for an icon, list
 * cell, or browser cell showing the node.  Returns NSZeroRect when no visible
 * representation can be found.  Used by the close animation so the window
 * shrinks into wherever the folder icon is right now - even if the icon has
 * moved, the view was recreated, or the user navigated away and back. */
- (NSRect)resolveIconScreenRectForNode:(FSNode *)node
{
  NSRect result = NSZeroRect;

  [self windowShowingIconOfNode: node screenRect: &result];
  return result;
}

- (NSWindow *)windowShowingIconOfNode:(FSNode *)node screenRect:(NSRect *)screenRect
{
  return [self windowShowingIconOfNode: node screenRect: screenRect image: NULL];
}

- (NSWindow *)windowShowingIconOfNode:(FSNode *)node
                           screenRect:(NSRect *)screenRect
                                image:(NSImage **)image
{
  NSRect result = NSZeroRect;
  NSWindow *window = nil;

  *screenRect = NSZeroRect;
  if (image != NULL) {
    *image = nil;
  }
  if (node == nil) {
    return nil;
  }

  /* The desktop may show the node regardless of which key window (e.g.
   * when closing a folder window whose icon lives on the desktop). */
  {
    id desktopManager = [gworkspace desktopManager];
    if (desktopManager && [desktopManager respondsToSelector: @selector(desktopView)]) {
      id nodeView = [desktopManager desktopView];
      if (nodeView && [nodeView respondsToSelector: @selector(repOfSubnodePath:)]) {
        id icon = [nodeView repOfSubnodePath: [node path]];
        if (icon && [icon respondsToSelector: @selector(window)]) {
          result = GWIconRepScreenRect(icon, nodeView, &window, image);
          if (window == nil || ![window isVisible] || [window isMiniaturized]) {
            result = NSZeroRect;
            window = nil;
          }
        }
      }
    }
  }

  id keyWin = [NSApp keyWindow];
  id viewer = (keyWin != nil) ? [self viewerWithWindow: keyWin] : nil;
  if (viewer == nil) {
    viewer = ([viewers count] > 0) ? [viewers lastObject] : nil;
  }
  if (viewer != nil && NSEqualRects(result, NSZeroRect)) {
    /* Only fall back to a viewer if the desktop did not already resolve the
     * node's icon (the desktop may show the folder even when a viewer
     * window is key, e.g. while closing that viewer). */
    result = [self iconScreenRectFromViewer: viewer forNode: node window: &window image: image];
  }
  if (NSEqualRects(result, NSZeroRect)) {
    /* The focused (or last) viewer didn't show the node: scan all viewers so
     * the icon can be found even if it lives in a non-focused window. */
    NSUInteger i;
    for (i = 0; i < [viewers count] && NSEqualRects(result, NSZeroRect); i++) {
      id v = [viewers objectAtIndex: i];
      if (v != viewer) {
        result = [self iconScreenRectFromViewer: v forNode: node window: &window image: image];
      }
    }
  }
  *screenRect = result;
  return NSEqualRects(result, NSZeroRect) ? nil : window;
}

- (NSRect)iconScreenRectFromViewer:(id)viewer
                           forNode:(FSNode *)node
                            window:(NSWindow **)window
                             image:(NSImage **)image
{
  *window = nil;
  id nodeView = [viewer nodeView];
  if (nodeView && [nodeView respondsToSelector: @selector(repOfSubnodePath:)]) {
    id icon = [nodeView repOfSubnodePath: [node path]];
    NSWindow *win = nil;
    NSImage *shown = nil;
    if (icon == nil) {
      return NSZeroRect;
    }
    NSRect result = GWIconRepScreenRect(icon, nodeView, &win, &shown);
    /* Only an icon on a visible, unminimized window is a valid animation
     * target; otherwise the animation would point at a hidden window. */
    if (!NSEqualRects(result, NSZeroRect)) {
      if (win == nil || ![win isVisible] || [win isMiniaturized]) {
        return NSZeroRect;
      }
      *window = win;
      if (image != NULL) {
        *image = shown;
      }
    }
    return result;
  }
  return NSZeroRect;
}

// Set the pending birth-animation rect from the currently focused viewer
// window, provided it shows (or has selected) the given node.  Used by open
// paths that only know the target path (e.g. Workspace newViewerAtPath:) so
// the new window still grows from the icon the user activated.  The desktop
// window is treated as a viewer here too (its icons are NSViews).
- (void)setPendingOpenAnimationRectFromFocusedViewerForNode:(FSNode *)node
{
  if (node == nil) {
    return;
  }
  /* A caller (e.g. the desktop) may already have set a pending rect for the
   * activated icon; don't override it. */
  if (hasPendingOpenAnimationRect) {
    return;
  }
  NSRect rect = [self resolveIconScreenRectForNode: node];
  if (!NSEqualRects(rect, NSZeroRect)) {
    [self setPendingOpenAnimationRect: rect];
  }
}

- (NSArray *)viewersForBaseNode:(FSNode *)node
{
  NSMutableArray *vwrs = [NSMutableArray array];
  NSUInteger i;
  
  for (i = 0; i < [viewers count]; i++) {
    id viewer = [viewers objectAtIndex: i];
    
    if ([[viewer baseNode] isEqual: node]) {
      [vwrs addObject: viewer];
    }
  }
  
  return vwrs;
}

- (id)viewerWithBaseNode:(FSNode *)node
{
  NSUInteger i;

  for (i = 0; i < [viewers count]; i++)
    {
      id viewer = [viewers objectAtIndex: i];

      if ([[viewer baseNode] isEqual: node])
        {
          return viewer;
        }
    }

  return nil;
}

- (id)viewerShowingNode:(FSNode *)node
{
  NSUInteger i;
  
  for (i = 0; i < [viewers count]; i++)
    {
      id viewer = [viewers objectAtIndex: i];

      if ([viewer isShowingNode: node])
        {
          return viewer;
        }
    }
  
  return nil;
}

- (id)rootViewer
{
  NSUInteger i;

  for (i = 0; i < [viewers count]; i++)
    {
      id viewer = [viewers objectAtIndex: i];

      if ([viewer isFirstRootViewer])
	{
	  return viewer;
	}
    }

  return nil;
}


- (void)viewerWillClose:(id)aviewer
{
  FSNode *node = [aviewer baseNode];
  NSArray *watchedNodes = [aviewer watchedNodes];
  NSUInteger i;

  
  if ([node isValid] == NO)
    {
      NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];  
      NSString *prefsname;
      NSDictionary *vwrprefs;

      prefsname = [aviewer defaultsKey];

      vwrprefs = [defaults dictionaryForKey: prefsname];
      if (vwrprefs)
        {
          [defaults removeObjectForKey: prefsname];
        } 
    
      [NSWindow removeFrameUsingName: prefsname]; 
    }
  
  for (i = 0; i < [watchedNodes count]; i++)
    [gworkspace removeWatcherForPath: [[watchedNodes objectAtIndex: i] path]];

  if (aviewer == [historyWindow viewer])
    [self changeHistoryOwner: nil];

  [helpManager removeContextHelpForObject: [[aviewer win] contentView]];
  if ([viewers containsObject: aviewer]) {
    [viewers removeObject: aviewer];
  }
}

- (void)closeInvalidViewers:(NSArray *)vwrs
{
  [self closeViewers: vwrs forgetSettings: YES];
}

/* A folder that is gone takes its window settings with it. One on a volume
 * that was ejected keeps them for when the volume comes back: a read-only
 * disk has them nowhere else. */
- (void)closeViewers:(NSArray *)vwrs forgetSettings:(BOOL)forget
{
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  NSUInteger i, j;

  for (i = 0; i < [vwrs count]; i++)
    {
      id viewer = [vwrs objectAtIndex: i];
      NSString *vpath = [[viewer baseNode] path];
      NSArray *watchedNodes = [viewer watchedNodes];
      /* Both window kinds' prefs for the path (browser and spatial keys are
       * separate since the key split). */
      NSString *keys[2] = { GWViewerPrefsKey(vpath, NO, nil, NO),
                            GWViewerPrefsKey(vpath, YES, nil, NO) };
      NSUInteger k;

      for (k = 0; forget && k < 2; k++)
        {
          if ([defaults dictionaryForKey: keys[k]])
            [defaults removeObjectForKey: keys[k]];

          [NSWindow removeFrameUsingName: keys[k]];
        }
    
      for (j = 0; j < [watchedNodes count]; j++)
        [gworkspace removeWatcherForPath: [[watchedNodes objectAtIndex: j] path]];
    }
      
  for (i = 0; i < [vwrs count]; i++)
    {
      id viewer = [vwrs objectAtIndex: i];

      if (viewer == [historyWindow viewer])
        [self changeHistoryOwner: nil];

      [viewer deactivate];
      [helpManager removeContextHelpForObject: [[viewer win] contentView]];
    }

  /* Remove all viewers at once after the loop, to avoid re-entrancy
   * issues from run loop events triggered by deactivate. */
  for (i = 0; i < [vwrs count]; i++)
    {
      id viewer = [vwrs objectAtIndex: i];
      [viewers removeObject: viewer];
    }
}

- (void)selectionChanged:(NSArray *)selection
{
  if (orderingViewers == NO) {
    [gworkspace selectionChanged: selection];
  }
}

- (void)armOpenAnimationForNode:(FSNode *)node fromViewer:(id)viewer
{
  NSRect iconRect = NSZeroRect;
  NSWindow *iconWindow = nil;
  NSImage *image = nil;

  if (openAnimationGate == nil) {
    openAnimationGate = [GWOpenAnimationGate new];
  }
  /* The viewer the user acted in shows the very icon that was clicked;
   * the desktop, which windowShowingIconOfNode: asks first, may show the
   * same item elsewhere.  Taken now: a question asked before the open may
   * go ahead, and the icon may change meanwhile. */
  if (viewer != nil) {
    iconRect = [self iconScreenRectFromViewer: viewer
                                      forNode: node
                                       window: &iconWindow
                                        image: &image];
  }
  if (iconWindow == nil) {
    iconWindow = [self windowShowingIconOfNode: node
                                    screenRect: &iconRect
                                         image: &image];
  }
  if (node == nil || iconWindow == nil) {
    [openAnimationGate disarm];
    return;
  }
  [openAnimationGate arm: [NSDictionary dictionaryWithObjectsAndKeys:
                             node, @"node",
                             iconWindow, @"window",
                             [NSValue valueWithRect: iconRect], @"rect",
                             image, @"image",   /* last: may be nil */
                             nil]];
}

- (void)fireOpenAnimation
{
  NSDictionary *request = [openAnimationGate fire];

  if (request == nil) {
    return;
  }
  [GWOpenItemAnimation playImage: [request objectForKey: @"image"]
                          ofNode: [request objectForKey: @"node"]
                        inWindow: [request objectForKey: @"window"]
                    atScreenRect: [[request objectForKey: @"rect"] rectValue]
                      afterDelay: (openAnimationFollowsSheet ? GWSheetSlideOutDuration : 0)];
  openAnimationFollowsSheet = NO;
}

- (void)openAnimationFollowsSheet
{
  openAnimationFollowsSheet = YES;
}

- (void)disarmOpenAnimation
{
  openAnimationFollowsSheet = NO;
  [openAnimationGate disarm];
}

// Open a viewer for the given folder node, growing from the source viewer's
// icon when available.  Shared by openNode:fromViewer:asFolder: for both
// regular folders and packages opened "as folder".
- (void)openViewerForNode:(FSNode *)node fromViewer:(id)viewer
{
  if (viewer) {
    [self setPendingOpenAnimationRectFromViewer: viewer forNode: node];
  } else {
    [self setPendingOpenAnimationRectFromFocusedViewerForNode: node];
  }
  /* A folder Finder (or this Workspace) kept without a toolbar opens as a
   * spatial window, one kept with a toolbar as a browsing window, whatever
   * kind of window folders open in otherwise. */
  DSStoreInfo *info =
    [[GWViewSettingsManager managerForDirectoryPath: [node path]] readSettings];
  if ([GWFolderViewOptions opensSpatially: info
                                byDefault: ([gworkspace defaultViewerType] == SPATIAL)]) {
    [self viewerOfType: SPATIAL
              showType: nil
               forNode: node
         showSelection: NO
        closeOldViewer: nil
              forceNew: NO];
  } else {
    [self viewerForNode: node
               showType: 0
          showSelection: NO
               forceNew: NO
                withKey: nil];
  }
}

// Canonical "open one item" entry point.  Every open action (double-click,
// Cmd-O, Open, Open as Folder, dock, desktop, Finder, DBus) funnels here.
// The item opens itself: a folder opens a viewer (growing from the source
// viewer's icon when available), everything else is handed to the system.
- (void)openNode:(FSNode *)node fromViewer:(id)viewer
{
  [self openNode: node fromViewer: viewer asFolder: NO];
}

- (void)openNode:(FSNode *)node fromViewer:(id)viewer asFolder:(BOOL)asFolder
{
  if (node == nil || [node hasValidPath] == NO)
    {
      FSNShowCannotOpenAlert([node name]);
      return;
    }

  /* Network services: mount instead of treating as directory */
  if ([node respondsToSelector: @selector(isNetworkService)]
      && [node performSelector: @selector(isNetworkService)])
    {
      NSString *mountPoint = [node performSelector: @selector(openNetworkService)];
      if (mountPoint) {
        FSNode *target = [FSNode nodeWithPath: mountPoint];
        if (target && [target isValid]) {
          [self openViewerForNode: target fromViewer: viewer];
        }
      }
      return;
    }

  if ([node isDirectory])
    {
      if ([node isPackage] && (asFolder == NO))
        {
          /* Workspace fires it once the open is committed (after any
           * question it asks first); an application launches at once. */
          [self armOpenAnimationForNode: node fromViewer: viewer];
          if ([node isApplication] == NO)
            [gworkspace openFile: [node path]];
          else
            {
              [self fireOpenAnimation];
              [[NSWorkspace sharedWorkspace] launchApplication: [node path]];
            }
          [self disarmOpenAnimation];
        }
      else
        {
          /* Folder (or package opened as folder): open a viewer.  The default
           * viewer type setting decides between a spatial window and a
           * browsing window. */
          [self openViewerForNode: node fromViewer: viewer];
        }
      return;
    }

  /* Plain file, application, or executable: hand to the system. */
  [self armOpenAnimationForNode: node fromViewer: viewer];
  if ([node isApplication]) {
    [self fireOpenAnimation];
    [[NSWorkspace sharedWorkspace] launchApplication: [node path]];
  } else {
    [gworkspace openFile: [node path]];
  }
  [self disarmOpenAnimation];
}

- (void)openSelectionInViewer:(id)viewer
                  closeSender:(BOOL)close
{
  NSArray *selreps = [[viewer nodeView] selectedReps];
  NSUInteger count = [selreps count];
    
  if (count > MAX_FILES_TO_OPEN_DIALOG)
    {
      NSString *msg1 = NSLocalizedString(@"Are you sure you want to open", @"");
      NSString *msg2 = NSLocalizedString(@"items?", @"");

      if (NSRunAlertPanel(nil,
                          @"%@ %"PRIuPTR" %@",
                          NSLocalizedString(@"Cancel", @""),
                          NSLocalizedString(@"Yes", @""),
                          nil, msg1, count, msg2))
        {
          return;
        }
    }
    
  [self openNodes: [selreps valueForKey: @"node"]
       fromViewer: viewer
         asFolder: NO];
  
  if (close)
    {
      [[viewer win] close]; 
    }
}

- (void)openAsFolderSelectionInViewer:(id)viewer
{
  NSArray *selnodes = [[viewer nodeView] selectedNodes];

  if ((selnodes == nil) || ([selnodes count] == 0))
    {
      selnodes = [NSArray arrayWithObject: [[viewer nodeView] shownNode]];
    }

  [self openNodes: selnodes fromViewer: viewer asFolder: YES];
}

- (void)openNodes:(NSArray *)nodes
       fromViewer:(id)viewer
         asFolder:(BOOL)asFolder
{
  NSUInteger i;

  for (i = 0; i < [nodes count]; i++)
    {
      FSNode *node = [nodes objectAtIndex: i];

      if ([node hasValidPath] == NO)
        {
          FSNShowCannotOpenAlert([node name]);
          continue;
        }

      NS_DURING
        {
          if (asFolder)
            {
              [self openNode: node fromViewer: viewer asFolder: YES];
            }
          else
            {
              [self openNode: node fromViewer: viewer];
            }
        }
      NS_HANDLER
        {
          FSNShowCannotOpenAlert([node name]);
        }
      NS_ENDHANDLER
    }
}

- (void)openWithSelectionInViewer:(id)viewer
{
  [gworkspace openSelectedPathsWith];
}

- (void)sortTypeDidChange:(NSNotification *)notif
{
  NSString *notifPath = [notif object];
  NSUInteger i;

  for (i = 0; i < [viewers count]; i++)
    {
      [[[viewers objectAtIndex: i] nodeView] sortTypeChangedAtPath: notifPath];
    }
}

- (void)fileSystemWillChange:(NSNotification *)notif
{
  NSDictionary *opinfo = (NSDictionary *)[notif object];  
  NSMutableArray *viewersToClose = [NSMutableArray array];
  NSString *operation = [opinfo objectForKey: @"operation"];
  NSArray *current = GWViewersKeptAlive(viewers);
  NSUInteger i;

  /* Handle unmount operations: close all viewers on the unmounted volume */
  if ([operation isEqual: @"UnmountOperation"]) {
    NSString *unmountedPath = [opinfo objectForKey: @"unmounted"];
    if (unmountedPath) {
      for (i = 0; i < [current count]; i++) {
        id viewer = [current objectAtIndex: i];
        if ([viewer invalidated] == NO) {
          NSString *viewerPath = [[viewer baseNode] path];
          if ([viewerPath isEqual: unmountedPath] || isSubpathOfPath(unmountedPath, viewerPath)) {
            [viewer invalidate];
            [viewersToClose addObject: viewer];
          }
        }
      }
      [self closeViewers: viewersToClose forgetSettings: NO];
      return;
    }
  }

  for (i = 0; i < [current count]; i++) {
    id viewer = [current objectAtIndex: i];
    
    if ([viewer involvedByFileOperation: opinfo]) {
      if ([[viewer baseNode] willBeValidAfterFileOperation: opinfo] == NO) {
        [viewer invalidate];
        [viewersToClose addObject: viewer];
        
      } else { 
        [viewer nodeContentsWillChange: opinfo];
      }
    }
  }
  
  [self closeInvalidViewers: viewersToClose];
}

- (void)fileSystemDidChange:(NSNotification *)notif
{
  NSDictionary *opinfo = (NSDictionary *)[notif object];  
  NSMutableArray *viewersToClose = [NSMutableArray array];
  NSString *operation = [opinfo objectForKey: @"operation"];
  NSArray *current;
  NSUInteger i;

  /* Handle unmount operations: close all viewers on the unmounted volume. */
  if ([operation isEqual: @"UnmountOperation"]) {
    NSString *unmountedPath = [opinfo objectForKey: @"unmounted"];
    if (unmountedPath) {
      [self closeViewersForUnmountedPath: unmountedPath];
      return;
    }
  }
    
  current = GWViewersKeptAlive(viewers);
  for (i = 0; i < [current count]; i++) {
    id viewer = [current objectAtIndex: i];
    FSNode *vnode = [viewer baseNode];

    if (([vnode isValid] == NO) && ([viewer invalidated] == NO)) {
      [viewer invalidate];
      [viewersToClose addObject: viewer];
      
    } else {
      if ([viewer involvedByFileOperation: opinfo]) {
        [viewer nodeContentsDidChange: opinfo];
      }
    }
  }

  [self closeInvalidViewers: viewersToClose]; 
}

- (void)watcherNotification:(NSNotification *)notif
{
  NSDictionary *info = (NSDictionary *)[notif object];
  NSString *event = [info objectForKey: @"event"];
  NSString *path = [info objectForKey: @"path"];
  NSMutableArray *viewersToClose = [NSMutableArray array];
  NSArray *current = GWViewersKeptAlive(viewers);
  NSUInteger i, j;

  for (i = 0; i < [current count]; i++) {
    id viewer = [current objectAtIndex: i];
    FSNode *node = [viewer baseNode];
    NSArray *watchedNodes = [viewer watchedNodes];
    
    if ([event isEqual: @"GWWatchedPathDeleted"]) {  
      if (([[node path] isEqual: path]) || [node isSubnodeOfPath: path]) { 
        if ([viewer invalidated] == NO) {
          [viewer invalidate];
          [viewersToClose addObject: viewer];
        }
      }
    }
    
    for (j = 0; j < [watchedNodes count]; j++) {
      if ([[[watchedNodes objectAtIndex: j] path] isEqual: path]) {
        [viewer watchedPathChanged: info];
        break;
      }
    }
  }

  [self closeInvalidViewers: viewersToClose]; 
}

/* A disk was renamed: its name is in window titles and among the items of
 * any window, wherever it is shown. */
- (void)volumeNameDidChange:(NSNotification *)notif
{
  for (id viewer in [NSArray arrayWithArray:viewers]) {
    if ([viewer invalidated] == NO) {
      [viewer updateWindowTitle];
      /* Reloading keeps the selection; the list and column views
         have no lighter way to show a new name. */
      [viewer reloadNodeContents];
    }
  }
}

- (void)thumbnailsDidChangeInPaths:(NSArray *)paths
{
  NSUInteger i;  

  for (i = 0; i < [viewers count]; i++) {
    id viewer = [viewers objectAtIndex: i];
    
    if ([viewer invalidated] == NO) {
      if (paths == nil) {
        [viewer reloadFromNode: [viewer baseNode]];
      } else {
        NSUInteger j;
      
        for (j = 0; j < [paths count]; j++) {
          NSString *path = [paths objectAtIndex: j];

          if ([viewer isShowingPath: path]) {
            FSNode *node = [FSNode nodeWithPath: path];
            
            [viewer reloadFromNode: node];
            
            if ([viewer respondsToSelector: @selector(updateShownSelection)]) {
              [viewer updateShownSelection];
            }
          }
        }
      }
    }
  }
}

- (void)hideDotsFileDidChange:(BOOL)hide
{
  NSMutableArray *viewersToClose = [NSMutableArray array];
  NSUInteger i;  

  for (i = 0; i < [viewers count]; i++) {
    id viewer = [viewers objectAtIndex: i];
        
    if ([viewer invalidated] == NO) {
      if (hide) {
        /* Only a folder that itself becomes hidden closes: one hidden
         * component anywhere in its path, not a dot anywhere in the name
         * ("/home/john.doe" stays open). */
        for (NSString *component in [[[viewer baseNode] path] pathComponents]) {
          if ([component hasPrefix: @"."]) {
            [viewer invalidate];
            [viewersToClose addObject: viewer];
            break;
          }
        }
      }
      
      if ([viewersToClose containsObject: viewer] == NO) {
        [viewer hideDotsFileChanged: hide];
      }
    }
  }

  [self closeInvalidViewers: viewersToClose]; 
}

- (void)hiddenFilesDidChange:(NSArray *)paths
{
  NSMutableArray *viewersToClose = [NSMutableArray array];
  NSUInteger i, j;  

  for (i = 0; i < [viewers count]; i++) {
    id viewer = [viewers objectAtIndex: i];
    NSString *vwrpath = [[viewer baseNode] path];

    for (j = 0; j < [paths count]; j++) {
      NSString *path = [paths objectAtIndex: j];
      
      if (isSubpathOfPath(path, vwrpath) || [path isEqual: vwrpath]) {
        [viewer invalidate];
        [viewersToClose addObject: viewer];
      }
    }
    
    if ([viewersToClose containsObject: viewer] == NO) {
      [viewer hiddenFilesChanged: paths];
    }
  }

  [self closeInvalidViewers: viewersToClose]; 
}


- (BOOL)hasViewerWithWindow:(id)awindow
{
  NSUInteger i;  

  for (i = 0; i < [viewers count]; i++) {
    id viewer = [viewers objectAtIndex: i];
    
    if ([viewer win] == awindow) {
      return YES;
    }
  }
  
  return NO;
}

- (id)viewerWithWindow:(id)awindow
{
  NSUInteger i;  

  for (i = 0; i < [viewers count]; i++) {
    id viewer = [viewers objectAtIndex: i];
    
    if ([viewer win] == awindow) {
      return viewer;
    }
  }
  
  return nil;
}

- (NSArray *)viewerWindows
{
  NSMutableArray *wins = [NSMutableArray array];
  NSUInteger i;  

  for (i = 0; i < [viewers count]; i++) {
    id viewer = [viewers objectAtIndex: i];
    
    if ([viewer invalidated] == NO) {
      [wins addObject: [viewer win]];
    }
  }

  return wins;
}

- (NSArray *)allViewers
{
  return [NSArray arrayWithArray: viewers];
}

- (BOOL)orderingViewers
{
  return orderingViewers;
}

- (void)updateDefaults
{
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];  
  NSMutableArray *viewersInfo = [NSMutableArray array];
  NSUInteger i;  

  for (i = 0; i < [viewers count]; i++)
    {
      id viewer = [viewers objectAtIndex: i];

      if ([viewer invalidated] == NO)
        {
          NSMutableDictionary *dict = [NSMutableDictionary dictionary];
      
          [dict setObject: [[viewer baseNode] path] forKey: @"path"];

          if ([viewer defaultsKey])
            [dict setObject: [viewer defaultsKey] forKey: @"key"];
               
          [viewersInfo addObject: dict];
        }
    }
  
  [defaults setObject: viewersInfo forKey: @"viewersinfo"];
}

- (void)closeViewersForUnmountedPath:(NSString *)unmountedPath
{
  if (unmountedPath == nil)
    return;

  NSMutableArray *viewersToClose = [NSMutableArray array];


  NSArray *vwCopy = [viewers copy];
  for (id viewer in vwCopy)
    {
      if ([viewer invalidated] == NO)
        {
          NSString *viewerPath = [[viewer baseNode] path];
          BOOL shouldClose = NO;


          /* Check 1: baseNode is the unmounted path or a subdirectory of it.
           * This catches viewers opened directly at the volume path (spatial
           * mode) or viewers for subdirectories on the volume. */
          if ([viewerPath isEqual: unmountedPath] || isSubpathOfPath(unmountedPath, viewerPath))
            {
              shouldClose = YES;
            }

          /* Check 2: the viewer is currently showing the unmounted path or a
           * subdirectory inside it.  In the default browsing mode, all viewers
           * are created with baseNode = @"/" and then navigated to the target
           * path, so baseNode alone is never the volume path.  We must also
           * check the shownNode via isShowingPath:. */
          if (!shouldClose && [viewer isShowingPath: unmountedPath])
            {
              shouldClose = YES;
            }

          if (shouldClose)
            {
              [viewer invalidate];
              [viewersToClose addObject: viewer];
            }
        }
    }

  if ([viewersToClose count] > 0)
    {
      [self closeViewers: viewersToClose forgetSettings: NO];
    }

  [vwCopy release];
}

- (void)mountedVolumesDidChange
{
  /* Called by GWDesktopManager when the MPointWatcher detects a volume
     change.  This is the most reliable notification path — it polls
     mount roots every 1.5s and fires after the mount is complete,
     unlike GWFileWatcherFileDidChangeNotification which may arrive
     before the filesystem is fully mounted. */
  NSWorkspace *ws = [NSWorkspace sharedWorkspace];
  NSArray *mountRoots = [Workspace volumeMountRoots];
  NSMutableArray *viewersToClose = [NSMutableArray array];
  NSMutableSet *currentVolumeSet = [NSMutableSet set];

  /* Build a set of all currently mounted removable/media volume paths. */
  [currentVolumeSet addObjectsFromArray: [ws mountedRemovableMedia]];
  {
    NSArray *allLocal = [ws mountedLocalVolumePaths];
    for (NSString *vol in allLocal)
      {
        for (NSString *root in mountRoots)
          {
            if ([vol hasPrefix: [root stringByAppendingString: @"/"]]
                && ![vol isEqualToString: @"/"])
              {
                [currentVolumeSet addObject: vol];
                break;
              }
          }
      }
  }

  /* Iterate a copy of the viewers array to avoid crashes if
   * closeInvalidViewers: removes entries from the original array
   * during iteration (e.g. via closeViewersForUnmountedPath: called
   * from within showMountedVolumes). */
  NSArray *viewersCopy = [viewers copy];
  for (id viewer in viewersCopy)
    {
      if ([viewer invalidated] == NO)
        {
          FSNode *node = [viewer baseNode];
          if (node == nil) continue;
          NSString *vpath = [node path];
          if (vpath == nil) continue;


          if ([node isValid] == NO)
            {
              /* Path no longer exists at all (subdirectories on an unmounted
               * volume, or the volume itself on platforms where the mountpoint
               * directory disappears). */
              [viewer invalidate];
              [viewersToClose addObject: viewer];
            }
          else
            {
              /* On Linux, mountpoint directories persist as empty dirs after
               * unmount, so isValid returns YES even though the volume is gone.
               * Check if this path is under a known mount root but NOT under
               * any currently mounted volume — if so, the volume was unmounted. */
              BOOL underMountRoot = NO;
              for (NSString *root in mountRoots)
                {
                  if ([vpath isEqual: root] || [vpath hasPrefix: [root stringByAppendingString: @"/"]])
                    {
                      underMountRoot = YES;
                      break;
                    }
                }

              if (underMountRoot)
                {
                  BOOL onMountedVolume = NO;
                  for (NSString *vol in currentVolumeSet)
                    {
                      if ([vpath isEqual: vol] || [vpath hasPrefix: [vol stringByAppendingString: @"/"]])
                        {
                          onMountedVolume = YES;
                          break;
                        }
                    }

                  /* Also check NetworkVolumeManager for FUSE mounts (sshfs etc.)
                     that NSWorkspace may not report.  Check not only for an
                     exact match (viewer showing the root of the network volume)
                     but also for subdirectories (viewer showing a path under
                     the network volume). */
                  if (onMountedVolume == NO)
                    {
                      NSSet *netPaths = [[NetworkVolumeManager sharedManager] allMountedPaths];
                      if ([netPaths containsObject: vpath])
                        {
                          onMountedVolume = YES;
                        }
                      else
                        {
                          /* Check if vpath is a subdirectory of any network mount */
                          for (NSString *np in netPaths)
                            {
                              NSString *npSlash = [np stringByAppendingString: @"/"];
                              if ([vpath hasPrefix: npSlash])
                                {
                                  onMountedVolume = YES;
                                  break;
                                }
                            }
                        }
                    }

                  if (onMountedVolume == NO)
                    {
                      /* Before closing, check if this path is a PARENT of any
                       * currently mounted volume (e.g. viewer shows /media/devuan/
                       * while /media/devuan/Asterisk is mounted).  Such paths are
                       * still valid and should NOT be closed — only the volume
                       * path itself or its subdirectories should trigger a close.
                       *
                       * Normalize: strip trailing slash if present (some viewer
                       * base nodes include it), then append a single slash. */
                      NSString *vpn = vpath;
                      if ([vpn hasSuffix: @"/"]) {
                        vpn = [vpn substringToIndex: [vpn length] - 1];
                      }
                      vpn = [vpn stringByAppendingString: @"/"];
                      BOOL isParentOfMounted = NO;
                      for (NSString *vol in currentVolumeSet)
                        {
                          if ([vol hasPrefix: vpn])
                            {
                              isParentOfMounted = YES;
                              break;
                            }
                        }
                      /* Same check for network volumes */
                      if (isParentOfMounted == NO)
                        {
                          NSSet *netPaths = [[NetworkVolumeManager sharedManager] allMountedPaths];
                          for (NSString *np in netPaths)
                            {
                              if ([np hasPrefix: vpn])
                                {
                                  isParentOfMounted = YES;
                                  break;
                                }
                            }
                        }

                      if (isParentOfMounted == NO)
                        {
                          [viewer invalidate];
                          [viewersToClose addObject: viewer];
                        }
                      else
                        {
                          /* Keep the viewer open — it is showing a parent of a
                           * mounted volume, which is still a valid location. */
                        }
                    }
                }
            }
        }
    }

  [self closeViewers: viewersToClose forgetSettings: NO];

  /* Then reload sidebars for remaining viewers (use the same copy) */
  for (id viewer in viewersCopy)
    {
      if ([viewer invalidated] == NO)
        {
          [viewer reloadSidebar];
        }
    }

  [viewersCopy release];
}

- (void)newVolumeMounted:(NSNotification *)notif
{
  NSDictionary *dict = [notif userInfo];  
  NSString *volpath = [dict objectForKey: @"NSDevicePath"];
  FSNodeRep *fnr = [FSNodeRep sharedInstance];

  if (volpath)
    [fnr addVolumeAt:volpath];
}
- (void)mountedVolumeWillUnmount:(NSNotification *)notif
{
  NSDictionary *dict = [notif userInfo];
  NSString *volpath = [dict objectForKey:@"NSDevicePath"];

  if (!volpath) {
    return;
  }

  /* Notify viewers that an unmount is about to occur so they can prepare */
  NSString *parent = [volpath stringByDeletingLastPathComponent];
  NSString *name = [volpath lastPathComponent];
  NSDictionary *willInfo = @{ @"operation": @"UnmountOperation",
                              @"source": parent,
                              @"destination": parent,
                              @"files": @[name],
                              @"unmounted": volpath };

  /* Post a GWFileSystemWillChangeNotification which viewers already listen to */
  [[NSNotificationCenter defaultCenter] postNotificationName:@"GWFileSystemWillChangeNotification" object:willInfo];
}
- (void)mountedVolumeDidUnmount:(NSNotification *)notif
{
  NSDictionary *dict = [notif userInfo];  
  NSString *volpath = [dict objectForKey: @"NSDevicePath"];
  FSNodeRep *fnr = [FSNodeRep sharedInstance];

  if (volpath) {
    [fnr removeVolumeAt:volpath];
    
    /* Send final unmount notification to complete the operation */
    NSString *parent = [volpath stringByDeletingLastPathComponent];
    NSString *name = [volpath lastPathComponent];
    NSDictionary *didInfo = @{ @"operation": @"UnmountOperation",
                               @"source": parent,
                               @"destination": parent,
                               @"files": @[name],
                               @"unmounted": volpath };
    
    /* The sidebars take the ejected disk out on this notification. */
    [[NSNotificationCenter defaultCenter] postNotificationName:@"GWFileSystemDidChangeNotification" object:didInfo];
  }
}

// Stub implementations for missing methods to prevent build warnings and crashes

- (id)viewerOfType:(unsigned)vtype
          showType:(NSString *)stype
           forNode:(FSNode *)node
     showSelection:(BOOL)showsel
    closeOldViewer:(id)oldvwr
          forceNew:(BOOL)force
{

  id viewer = nil;
  NSRect inheritedFrame = NSZeroRect;
  /* Read before the successor is made: it is made key as it is shown,
   * which takes the key from the predecessor at once. */
  BOOL oldWasFront = NO;

  /* Replace semantics: hand the predecessor's identity over BEFORE the
   * successor is created.  Removing it from `viewers` up front (kept alive by
   * the retain) makes root-viewer detection, dedup and window placement see
   * the array exactly as under a close-first ordering, while the actual close
   * happens LAST so the object is never deallocated mid-close (`viewers` is
   * its sole owner).  viewerWillClose: guards its own removal with
   * containsObject:. */
  if (oldvwr) {
    NSWindow *ow;

    RETAIN (oldvwr);
    [viewers removeObject: oldvwr];

    ow = [oldvwr win];
    if (ow) {
      inheritedFrame = [ow frame];
      oldWasFront = [ow isKeyWindow] || [ow isMainWindow];
    }
  }

  if (vtype == SPATIAL) {
    if (!force)
      viewer = [self viewerOfType: SPATIAL withBaseNode: node];

    if (viewer) {
      [viewer activate];
    } else {
      viewer = [self createViewerOfType: SPATIAL
                                forNode: node
                        browserShowType: 0
                        spatialShowType: stype
                          showSelection: showsel
                                withKey: nil
                         inheritedFrame: inheritedFrame];
    }
  } else {
    /* showType:0 = "no explicit inner view"; choosing Browsing selects window
     * chrome, so let the folder's remembered .DS_Store style win.  Callers
     * that want a specific inner view still pass a concrete GWViewType. */
    if (!force)
      viewer = [self viewerOfType: BROWSING withBaseNode: node];

    if (viewer) {
      [viewer activate];
    } else {
      viewer = [self createViewerOfType: BROWSING
                                forNode: node
                        browserShowType: 0
                        spatialShowType: nil
                          showSelection: showsel
                                withKey: nil
                         inheritedFrame: inheritedFrame];
    }
  }

  /* Close the predecessor only now that its replacement exists and is
   * shown, so focus hands over cleanly. */
  if (oldvwr) {
    [oldvwr deactivate];
    RELEASE (oldvwr);
    /* The old window takes the keyboard focus away with it: the new one
     * asked for it before it was on screen, which the X server refuses.  The
     * window manager then passes the focus to a window of its choosing (the
     * Desktop), at times after the new window has had it. */
    if (oldWasFront && [[viewer win] isKeyWindow]) {
      GWHandKeyTo([viewer win]);
    }
  }

  return viewer;
}

/* First-class mode switch: replace a viewer window with one of the other
 * kind for the same folder.  Owns the whole sequence — identity handoff,
 * frame inheritance, create-then-close ordering — via
 * viewerOfType:…closeOldViewer:forceNew: (that selector is kept as the
 * workhorse because GWX11SpatialPath invokes it by runtime lookup). */
- (id)replaceViewer:(id)oldvwr withViewerType:(unsigned)vtype
{
  if (oldvwr == nil)
    return nil;

  id viewer;

  viewerReplacedInPlace = oldvwr;
  hasPendingOpenAnimationRect = NO;
  viewer = [self viewerOfType: vtype
                     showType: nil
                      forNode: [oldvwr baseNode]
                showSelection: YES
               closeOldViewer: oldvwr
                     forceNew: YES];
  viewerReplacedInPlace = nil;

  return viewer;
}

- (void)setBehaviour:(NSString *)behaviour forViewer:(id)aviewer
{
  // Set viewer behavior - for now just accept the change
  // In a full implementation, this would update viewer preferences
}

- (id)viewerOfType:(unsigned)type withBaseNode:(FSNode *)node
{
  /* Return an existing viewer for this node *of the requested kind* — a
   * browser window must not satisfy a request for a spatial one (or vice
   * versa), or a mode switch / WM navigation would activate the wrong kind. */
  NSUInteger i;
  BOOL wantSpatial = (type == SPATIAL);

  for (i = 0; i < [viewers count]; i++)
    {
      id viewer = [viewers objectAtIndex: i];

      if ([[viewer baseNode] isEqual: node]
          && ([viewer isSpatial] == wantSpatial))
        return viewer;
    }

  return nil;
}

- (id)viewerOfType:(unsigned)type showingNode:(FSNode *)node
{
  // Return existing viewer if any
  return [self viewerShowingNode:node];
}

- (NSNumber *)nextRootViewerKey
{
  // Return a unique key for root viewers
  return [NSNumber numberWithUnsignedLong:(unsigned long)[[NSDate date] timeIntervalSince1970]];
}

- (int)typeOfViewerForNode:(FSNode *)node
{
  // Default to browsing behavior
  return BROWSING;
}

- (id)parentOfSpatialViewer:(id)aviewer
{
  // Spatial viewers don't have parents in browsing mode
  return nil;
}

- (void)selectedSpatialViewerChanged:(id)aviewer
{
  // Handle spatial viewer selection change
  // In browsing mode, this is typically a no-op
}

- (void)synchronizeSelectionInParentOfViewer:(id)aviewer
{
  // Synchronize selection with parent viewer
  // In browsing mode, this is typically a no-op
}

- (void)viewer:(id)aviewer didShowNode:(FSNode *)node
{
  // Notification that viewer showed a node
  // Can be used for history tracking or other features
}

#pragma mark - Window Animation Support

- (void)setWindowBirthRect:(NSRect)sourceRect
               targetRect:(NSRect)targetRect
            animationType:(int32_t)animationType
                  forWindow:(NSWindow *)window {
  // Set X11 window property _WINDOW_BIRTH_ANIMATION
  // This will be read by WindowManager to perform the spatial birth animation.
  // Format: 9 x 32-bit integers (source x,y,w,h, target x,y,w,h, animationType)

  if (!window) {
    return;
  }

  /* Only use the birth property when the running WindowManager implements the
   * protocol (advertises it in _NET_SUPPORTED); otherwise the property would
   * linger unread. */
  if (![[GWX11WindowManager sharedManager] windowManagerSupportsWindowAnimation]) {
    return;
  }

  // Check Reduce Motion preference.
  // GSWindowAnimationEnabled only disables animation when explicitly set to NO.
  id animEnabled = [[NSUserDefaults standardUserDefaults] objectForKey:@"GSWindowAnimationEnabled"];
  if (animEnabled && [animEnabled boolValue] == NO) {
    return;
  }
  // Also respect the macOS-style Reduce Motion key
  if ([[NSUserDefaults standardUserDefaults] boolForKey:@"GSReduceMotion"] == YES) {
    animationType = 1; // NoAnimation
  }

#ifndef _WIN32
  GSDisplayServer *server = GSServerForWindow(window);
  if (!server) {
    server = GSCurrentServer();
  }
  if (!server) {
    return;
  }

  Display *display = (Display *)[server serverDevice];
  if (!display) {
    return;
  }

  // windowDevice returns a Window ID (cast to void*), not a pointer to Window
  void *winptr = [server windowDevice:[window windowNumber]];
  if (!winptr) {
    return;
  }
  Window xwindow = (Window)(uintptr_t)winptr;  // Cast directly, don't dereference
  if (xwindow == 0) {
    return;
  }

  /* Both rects are already global (convertRectToScreen:), measured from
   * the bottom of the whole X screen, which is taller than the window's
   * monitor when the monitors are not level: flip against the root, and do
   * not add the monitor's origin a second time. */
  CGFloat rootHeight = PrimaryMonitorRootSize(display).height;
  NSRect src = GWX11RootRectForScreenRect(sourceRect, rootHeight);
  NSRect dst = GWX11RootRectForScreenRect(targetRect, rootHeight);
  int32_t srcX = (int32_t)NSMinX(src);
  int32_t srcY = (int32_t)NSMinY(src);
  int32_t srcW = (int32_t)NSWidth(src);
  int32_t srcH = (int32_t)NSHeight(src);
  int32_t dstX = (int32_t)NSMinX(dst);
  int32_t dstY = (int32_t)NSMinY(dst);
  int32_t dstW = (int32_t)NSWidth(dst);
  int32_t dstH = (int32_t)NSHeight(dst);

  // Build the 9-value data array: source(x,y,w,h), target(x,y,w,h), animationType
  //
  // XChangeProperty with format=32 reads the data as C `long` elements (8
  // bytes on LP64), not int32.  Passing an int32 array here would make Xlib
  // pick up every other 4-byte word, corrupting the property.  The X server
  // stores the values as 32-bit, and the WindowManager reads them back as
  // 32-bit - so a long[] source is correct on both sides.
  long data[9] = {srcX, srcY, srcW, srcH, dstX, dstY, dstW, dstH, animationType};

  // Error checking: validate parameters before calling X11
  if (!display || xwindow == 0) {
    return;
  }

  // Set error handler to catch X11 errors gracefully
  int (*oldHandler)(Display *, XErrorEvent *) = XSetErrorHandler(NULL);

  Atom birthAtom = XInternAtom(display, "_WINDOW_BIRTH_ANIMATION", False);
  if (birthAtom == None) {
    XSetErrorHandler(oldHandler);
    return;
  }

  int status = XChangeProperty(display, xwindow, birthAtom, XA_CARDINAL, 32,
                               PropModeReplace, (unsigned char *)data, 9);
  if (status == BadWindow) {
    XSetErrorHandler(oldHandler);
    return;
  }

  XFlush(display);

  // Sync to ensure the property is committed to the X server before
  // makeKeyAndOrderFront: sends the MapRequest (which goes through a
  // separate X connection via GNUstep's display server).  Without this
  // sync the MapRequest can arrive at the X server before the property
  // change is visible, and the WindowManager will not see the birth data.
  XSync(display, False);
  XSetErrorHandler(oldHandler);
#endif

}

/* Called from windowWillClose: before the window is ordered out.  Resolves the
 * folder's CURRENT on-screen representation by identity (not by a stored view,
 * which may have been recycled) and tells the WindowManager where to shrink
 * the window toward.  If the folder can no longer be seen - parent closed,
 * minimized, scrolled out of view, filtered, or on another Space - the zero
 * rect makes the WindowManager fall back to a plain fade. */
- (void)prepareCloseAnimationForViewer:(id)aviewer
{
  if (aviewer == nil || aviewer == viewerReplacedInPlace) {
    return;
  }
  FSNode *node = [aviewer baseNode];
  if (node == nil) {
    return;
  }
  NSWindow *window = [aviewer win];
  if (window == nil) {
    return;
  }

  /* Resolve the folder's current icon position by identity (the original view
   * may have been recycled); fall back to a plain fade when the folder is no
   * longer visible anywhere. */
  NSRect target = [self resolveIconScreenRectForNode: node];

  /* Ask the WindowManager to shrink+fade the window into the icon, or do a
   * plain fade when no target is available.  Sent while the window is still
   * mapped; the WM unmaps it when the animation completes.  Only sent when
   * the running WM implements the protocol. */
  if (![[GWX11WindowManager sharedManager] windowManagerSupportsWindowAnimation]) {
    return;
  }
  GSDisplayServer *server = GSServerForWindow(window);
  if (!server) {
    server = GSCurrentServer();
  }
  if (!server) {
    return;
  }
  void *winptr = [server windowDevice:[window windowNumber]];
  if (!winptr) {
    return;
  }
  unsigned long windowID = (unsigned long)(uintptr_t)winptr;
  if (windowID != 0) {
    [[GWX11WindowManager sharedManager] animateWindowClose: windowID
                                                targetRect: target];
  }
}

@end


@implementation GWViewersManager (History)

/* The rules live in GWNavigationHistory; this side only adds what needs the
 * app: the history cache size, Recent Folders and the History panel. */
- (void)addNode:(FSNode *)node toHistoryOfViewer:(id)viewer
{
  if ([node isValid] && (settingHistoryPath == NO))
    {
      GWNavigationHistory *history = [viewer navigationHistory];

      [[GWRecentFolders sharedRecentFolders] noteFolderAtPath: [node path]];
      [history addItem: node maxCount: [gworkspace maxHistoryCache]];

      if (viewer == [historyWindow viewer])
        {
          [historyWindow setHistoryNodes: [history items]
                                position: (int)[history position]];
        }
    }
}

- (void)changeHistoryOwner:(id)viewer
{
  if (viewer && (viewer != [historyWindow viewer]))
    {
      NSMutableArray *history = [viewer history];
      int position = [viewer historyPosition];
  
      [historyWindow setHistoryNodes: history position: position];

    } else if (viewer == nil)
    {
      [historyWindow setHistoryNodes: nil];
    }

  [historyWindow setViewer: viewer];  
}

- (void)goToHistoryPosition:(int)pos 
                   ofViewer:(id)viewer
{
  if (viewer)
    {
      GWNavigationHistory *history = [viewer navigationHistory];

      [history compact];
      if ((pos >= 0) && (pos < (int)[[history items] count]))
        {
          [self setPosition: pos inHistory: [history items] ofViewer: viewer];
        }
    }
}

- (void)stepInHistoryOfViewer:(id)viewer by:(NSInteger)step
{
  GWNavigationHistory *history = [viewer navigationHistory];
  NSInteger position = [history positionAfterStep: step];

  if (position != NSNotFound)
    {
      [self setPosition: (int)position inHistory: [history items] ofViewer: viewer];
    }
}

- (void)goBackwardInHistoryOfViewer:(id)viewer
{
  [self stepInHistoryOfViewer: viewer by: -1];
}

- (void)goForwardInHistoryOfViewer:(id)viewer
{
  [self stepInHistoryOfViewer: viewer by: 1];
}

- (void)setPosition:(int)position
          inHistory:(NSMutableArray *)history
           ofViewer:(id)viewer
{
  FSNode *node = [history objectAtIndex: position];
  id nodeView;
  
  settingHistoryPath = YES;

  /* A sidebar click re-bases the window, so its history can hold folders
   * outside the current base, which the node views cannot show. */
  if ([viewer respondsToSelector: @selector(rebaseOnNode:)]
      && [node isEqual: [viewer baseNode]] == NO
      && [node isSubnodeOfNode: [viewer baseNode]] == NO)
    {
      [viewer rebaseOnNode: node];
    }
  nodeView = [viewer nodeView];

  if ([node isEqual: [viewer baseNode]]
      && [viewer respondsToSelector: @selector(showNodeWithoutHistory:)])
    {
      /* Shown by the re-base, or already the base. */
      [viewer showNodeWithoutHistory: node];
    }
  else if ([viewer viewType] != GWViewTypeBrowser
      && [viewer respondsToSelector: @selector(showNodeWithoutHistory:)])
    {
      /* Like opening the folder: title, folder settings and selection
       * follow, which showing the contents alone left stale. */
      [viewer showNodeWithoutHistory: node];
    }
  else if ([viewer viewType] != GWViewTypeBrowser)
    {
      [nodeView showContentsOfNode: node];
    }
  else
    {
      [nodeView showContentsOfNode: [FSNode nodeWithPath: [node parentPath]]];
      [nodeView selectRepsOfSubnodes: [NSArray arrayWithObject: node]];
    }

  if ([nodeView respondsToSelector: @selector(scrollSelectionToVisible)])
    [nodeView scrollSelectionToVisible];

  [viewer setHistoryPosition: position];

  [historyWindow setHistoryPosition: position];

  settingHistoryPath = NO;
}

@end


/* What springing a folder open did for a drag, so it can be undone. */
typedef enum
{
  GWSpringOpenedWindow,   /* a new window, closed again */
  GWSpringMovedWindow,    /* a browsing window moved in place, moved back */
  GWSpringRaisedWindow    /* an open window brought to the front, left alone */
} GWSpringKind;

@interface GWSpringToken : NSObject
{
@public
  GWSpringKind kind;
  id viewer;
  FSNode *previousNode;
}
@end

@implementation GWSpringToken

- (void)dealloc
{
  RELEASE (viewer);
  RELEASE (previousNode);
  [super dealloc];
}

@end


@implementation GWViewersManager (SpringLoading)

- (BOOL)springLoader:(FSNSpringLoader *)loader
         mayOpenNode:(FSNode *)node
              inView:(NSView *)view
{
  NSString *trash = [gworkspace trashPath];
  NSString *path = [node path];
  id shownBy = [self viewerWithWindow: [view window]];

  /* The Trash only ever takes drops; neither it nor anything in it opens
   * under a drag. */
  if (trash != nil
      && ([path isEqual: trash]
          || [path hasPrefix: [trash stringByAppendingString: @"/"]]))
    return NO;

  /* A network entry is a service to mount, not a folder to look into. */
  if ([node respondsToSelector: @selector(isNetworkService)]
      && [node performSelector: @selector(isNetworkService)])
    return NO;

  /* The folder the window shows already - the last part of its path bar,
   * its own entry in the sidebar - would only flash. */
  if ([[[shownBy shownNode] path] isEqual: path])
    return NO;

  return YES;
}

- (id)springLoader:(FSNSpringLoader *)loader
          openNode:(FSNode *)node
          fromView:(NSView *)view
{
  GWSpringToken *token = AUTORELEASE ([GWSpringToken new]);
  id source = [self viewerWithWindow: [view window]];
  id viewer;

  /* A browsing window follows the drag in place, as it does when the
   * folder is opened in it. */
  if (source != nil && [source isSpatial] == NO)
    {
      token->kind = GWSpringMovedWindow;
      ASSIGN (token->viewer, source);
      ASSIGN (token->previousNode, [source shownNode]);
      [source showNodeWithoutHistory: node];
      return token;
    }

  viewer = [self viewerWithBaseNode: node];
  if (viewer != nil)
    {
      token->kind = GWSpringRaisedWindow;
      ASSIGN (token->viewer, viewer);
      [[viewer win] orderFront: nil];
      return token;
    }

  /* From a spatial window the folder gets its own spatial window; from the
   * Desktop, the kind of window the user opens folders in. */
  if (source != nil || [gworkspace defaultViewerType] == SPATIAL)
    {
      viewer = [self viewerOfType: SPATIAL
                         showType: nil
                          forNode: node
                    showSelection: NO
                   closeOldViewer: nil
                         forceNew: NO];
    }
  else
    {
      viewer = [self viewerForNode: node
                          showType: 0
                     showSelection: NO
                          forceNew: NO
                           withKey: nil];
    }

  if (viewer == nil)
    return nil;

  /* The drag loop only runs the event tracking mode, so the new window
   * would stay blank until the drag ends unless it draws now. */
  [[viewer win] display];

  token->kind = GWSpringOpenedWindow;
  ASSIGN (token->viewer, viewer);
  return token;
}

- (void)springLoader:(FSNSpringLoader *)loader undo:(id)token
{
  GWSpringToken *spring = token;

  /* The user may have closed the window meanwhile. */
  if ([viewers containsObject: spring->viewer] == NO)
    return;

  switch (spring->kind)
    {
      case GWSpringMovedWindow:
        [spring->viewer showNodeWithoutHistory: spring->previousNode];
        break;

      case GWSpringOpenedWindow:
        [[spring->viewer win] close];
        break;

      case GWSpringRaisedWindow:
        break;
    }
}

- (NSWindow *)springLoader:(FSNSpringLoader *)loader windowForToken:(id)token
{
  return [((GWSpringToken *)token)->viewer win];
}

@end
