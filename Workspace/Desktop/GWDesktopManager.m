/* GWDesktopManager.m
 *  
 * Copyright (C) 2005-2021 Free Software Foundation, Inc.
 *
 * Authors: Enrico Sersale <enrico@imago.ro>
 *          Riccardo Mottola <rm@gnu.org>
 *
 * Date: January 2005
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
#import "GWDesktopManager.h"
#import "GWDesktopWindow.h"
#import "GWDesktopView.h"
#import "Dock.h"
#import "DockStartup.h"
#import "GWDockWindow.h"
#import "FSNFunctions.h"
#import "Workspace.h"
#import "GWViewersManager.h"
#import "Thumbnailer/GWThumbnailer.h"
#import "GWMountWatchState.h"
#import "../FileViewer/GWVolumeID.h"
#import "GWUnmountHelper.h"
#import "GWVolumeNaming.h"
#ifndef _WIN32
#include <X11/Xlib.h>
#include <X11/Xatom.h>
#endif
#include <math.h>
#include <unistd.h>
#include <fcntl.h>
#ifndef _WIN32
#include <poll.h>
#endif
#include <errno.h>
#include <string.h>
#if !defined(__linux__) && !defined(__OpenBSD__) && !defined(_WIN32)
#include <sys/types.h>
#include <sys/event.h>
#endif

#define RESV_MARGIN 10

static GWDesktopManager *desktopManager = nil;

NSString * const GWDockSettingsDidChangeNotification =
  @"GWDockSettingsDidChangeNotification";

@implementation GWDesktopManager

+ (GWDesktopManager *)desktopManager
{
  if (desktopManager == nil)
    {
      desktopManager = [[GWDesktopManager alloc] init];
    }
  return desktopManager;
}

- (void)dealloc
{
  [[NSNotificationCenter defaultCenter] removeObserver: self
                                                  name: NSUserDefaultsDidChangeNotification
                                                object: nil];
  [[ws notificationCenter] removeObserver: self];
  [nc removeObserver: self];
  RELEASE (dskNode);
  RELEASE (win);
  [dock invalidate];
  RELEASE (dock);
  [dockStartupTimer invalidate];
  RELEASE (dockWindow);
  RELEASE (mpointWatcher);

  [super dealloc];
}

- (id)init
{
  self = [super init];
  
  if (self) {
    NSUserDefaults *defaults;
    id defentry;
    NSString *path;
    id window = nil;

    fm = [NSFileManager defaultManager];
    nc = [NSNotificationCenter defaultCenter];
    ws = [NSWorkspace sharedWorkspace];
    gworkspace = [Workspace gworkspace];
    fsnodeRep = [FSNodeRep sharedInstance];
    mpointWatcher = [[MPointWatcher alloc] initForManager: self];
    
    [self checkDesktopDirs];

    path = [NSHomeDirectory() stringByAppendingPathComponent: @"Desktop"];  
    ASSIGN (dskNode, [FSNode nodeWithPath: path]);

    defaults = [NSUserDefaults standardUserDefaults];	

    singleClickLaunch = [defaults boolForKey: @"singleclicklaunch"];
    defentry = [defaults objectForKey: @"dockposition"];
    dockPosition = defentry ? [defentry intValue] : DockPositionRight;

    [self setReservedFrames];
    
    usexbundle = [defaults boolForKey: @"xbundle"];

    if (usexbundle) {
      window = [self loadXWinBundle];
      [window retain];
    }

    if (window == nil) {
      usexbundle = NO;
      window = [GWDesktopWindow new];
    }

    [window setDelegate: self];

    desktopView = [[GWDesktopView alloc] initForManager: self];
    [(NSWindow *)window setContentView: desktopView];
    RELEASE (desktopView);

    win = RETAIN (window);
    RELEASE (window);
    desktopLaidOutFactor = [GWDesktopWindow desktopScaleFactor];

    hidedock = [defaults boolForKey: @"hidedock"];
    
    NS_DURING
      {
        dock = [[Dock alloc] initForManager: self];
      }
    NS_HANDLER
      {
        dock = [[Dock alloc] initForManager: self];
      }
    NS_ENDHANDLER
        
    [nc addObserver: self
           selector: @selector(screenParametersDidChange:)
               name: NSApplicationDidChangeScreenParametersNotification
             object: nil];

    /* Other tools (System Preferences, defaults write) change the Dock
     * settings in the file while Workspace runs. */
    [nc addObserver: self
           selector: @selector(dockDefaultsDidChange:)
               name: NSUserDefaultsDidChangeNotification
             object: nil];

    /* The desktop window takes GSScaleFactor as its factor (GWDesktopWindow
     * -userSpaceScaleFactor), so a new value has to be laid out at once,
     * or its views keep bounds of the old factor while every size Workspace
     * computes uses the new one. */
    [nc addObserver: self
           selector: @selector(scaleFactorDefaultDidChange:)
               name: NSUserDefaultsDidChangeNotification
             object: nil];

    [nc addObserver: self 
           selector: @selector(fileSystemWillChange:) 
               name: @"GWFileSystemWillChangeNotification"
             object: nil];

    [nc addObserver:self
           selector:@selector(volumeNameDidChange:)
               name:FSNVolumeNameDidChangeNotification
             object:nil];

    [nc addObserver: self 
           selector: @selector(fileSystemDidChange:) 
               name: @"GWFileSystemDidChangeNotification"
             object: nil];

    [nc addObserver: self 
           selector: @selector(watcherNotification:) 
               name: @"GWFileWatcherFileDidChangeNotification"
             object: nil];    
    
    [[ws notificationCenter] addObserver: self 
				selector: @selector(newVolumeMounted:)
				    name: NSWorkspaceDidMountNotification
				  object: nil];

    [[ws notificationCenter] addObserver: self 
				selector: @selector(mountedVolumeWillUnmount:)
				    name: NSWorkspaceWillUnmountNotification
				  object: nil];

    [[ws notificationCenter] addObserver: self 
				selector: @selector(mountedVolumeDidUnmount:)
				    name: NSWorkspaceDidUnmountNotification
				  object: nil];

    [self setContextHelp];
  }
  
  return self;
}

- (void)activateDesktop
{
  [win activate];
  
  // Set the menu for the desktop window so it gets exported via DBus/AppMenu
  // This ensures Menu.app can find the menus when the desktop is active
  // We do this after activation to avoid triggering the Menu.app scan loop
  [self takeMainMenu];
  
  // Set the desktop window as the X11 active window so Menu.app shows its menus
  // This is needed because the desktop is the first window and should show menus on startup
#ifndef _WIN32
  Display *display = XOpenDisplay(NULL);
  if (display)
    {
      Window root = DefaultRootWindow(display);
      Atom netActiveWindow = XInternAtom(display, "_NET_ACTIVE_WINDOW", False);
      
      // Get the X11 window ID for the desktop window
      GSDisplayServer *srv = GSServerForWindow(win);
      if (srv)
        {
          Window desktopXWindow = (Window)(uintptr_t)[srv windowDevice: [win windowNumber]];
          
          if (desktopXWindow)
            {
              XChangeProperty(display, root, netActiveWindow, XA_WINDOW, 32,
                             PropModeReplace, (unsigned char*)&desktopXWindow, 1);
              XFlush(display);
            }
        }
      XCloseDisplay(display);
    }
#endif
  
  [desktopView showMountedVolumes];
  [desktopView showContentsOfNode: dskNode];
  [self addWatcherForPath: [dskNode path]];
    
  if (hidedock == NO) {
    /* Create the dock window on first activation; on a later reactivation
     * it already exists but was ordered out by deactivateDesktop, so it
     * must be shown again here (the previous code only showed it when
     * dockWindow == nil, leaving the dock hidden after reactivation). */
    if (dockWindow == nil) {
      dockWindow = [[GWDockWindow alloc] initWithDockView: dock];
      /* Built from its saved items, but the applications that were running
       * are only added once Workspace restores them: until then the Dock
       * would appear short of items and fill up in front of the user. */
      [self awaitDockItems];
    } else {
      [dock tile];
      [dockWindow showDock];
    }
  }
  
  [mpointWatcher startWatching];  
}

- (void)awaitDockItems
{
  dockAwaiting = YES;
  dockPending = DockStartupAwaitedSources;
  dockBuiltAt = [NSDate timeIntervalSinceReferenceDate];
  /* A source that never reports must not keep the Dock off the screen. */
  dockStartupTimer = [NSTimer scheduledTimerWithTimeInterval:
                                DockStartupRemainingWait(0)
                                                      target: self
                                                    selector: @selector(dockStartupBoundReached:)
                                                    userInfo: nil
                                                     repeats: NO];
}

- (void)cancelAwaitingDockItems
{
  [dockStartupTimer invalidate];
  dockStartupTimer = nil;
  dockAwaiting = NO;
  dockPending = 0;
}

- (void)dockSourceDidFinish:(NSUInteger)source
{
  if (dockAwaiting == NO)
    return;

  dockPending = DockStartupSourceDone(dockPending, source);
  if (DockStartupIsReady(dockPending, [NSDate timeIntervalSinceReferenceDate]
                                        - dockBuiltAt))
    [self showAwaitedDock];
}

- (void)dockStartupBoundReached:(NSTimer *)timer
{
  dockStartupTimer = nil;
  if (dockAwaiting == NO)
    return;

  NSLog(@"Dock: not every source of its first items reported within %.1f s, "
        @"showing it with what it has", DOCK_STARTUP_MAX_WAIT);
  [self showAwaitedDock];
}

- (void)showAwaitedDock
{
  [self cancelAwaitingDockItems];
  [dock tile];
  [dockWindow showDock];
}

- (void)takeMainMenu
{
  /* At launch the desktop is activated before the menu exists; a nil menu
   * would take the desktop window off the menu bar instead. */
  if ([NSApp mainMenu] != nil)
    {
      [win setMenu: [NSApp mainMenu]];
    }
}

- (void)deactivateDesktop
{
  [win deactivate];
  [self cancelAwaitingDockItems];
  if (dockWindow)
    {
      [dockWindow hideDock];
    }
  [self removeWatcherForPath: [dskNode path]];
  [mpointWatcher stopWatching];
}

- (BOOL)isActive
{
  return [win isVisible];
}

- (void)checkDesktopDirs
{
  NSString *path;
  BOOL isdir;

  path = [NSHomeDirectory() stringByAppendingPathComponent: @"Desktop"]; 

  if (([fm fileExistsAtPath: path isDirectory: &isdir] && isdir) == NO) {
    NSString *hiddenNames = @".gwsort\n.hidden\n";

    if ([fm createDirectoryAtPath: path attributes: nil] == NO) {
      NSRunAlertPanel(NSLocalizedString(@"error", @""), 
             NSLocalizedString(@"Can't create the Desktop directory!", @""), 
                                        NSLocalizedString(@"OK", @""), nil, nil);                                     
      [NSApp terminate: self];
    }

    [hiddenNames writeToFile: [path stringByAppendingPathComponent: @".hidden"]
                  atomically: YES];
  }

  path = [NSHomeDirectory() stringByAppendingPathComponent: @".Trash"]; 

  if ([fm fileExistsAtPath: path isDirectory: &isdir] == NO) {
    if ([fm createDirectoryAtPath: path attributes: nil] == NO) {
      [NSApp terminate: self];
    }
  }
}

- (void)setUsesXBundle:(BOOL)value
{
  usexbundle = value;
  
  if ([self isActive]) { 
    id window = nil;  
    BOOL changed = NO;
    
    if (usexbundle) {
      if ([win isKindOfClass: [GWDesktopWindow class]]) {
        window = [self loadXWinBundle];
        changed = (window != nil);
      }
    } else {
      if ([win isKindOfClass: [GWDesktopWindow class]] == NO) {
        window = [GWDesktopWindow new];
        changed = YES;
      }
    }
    
    if (changed) {
      RETAIN (desktopView);
      [desktopView removeFromSuperview];

      [win close];
      DESTROY (win);
      
      [window setDelegate: self];
      [(NSWindow *)window setContentView: desktopView];
      RELEASE (desktopView);

      win = RETAIN (window);
      RELEASE (window);
      
      [win activate];
    }
  }
}

- (BOOL)usesXBundle
{
  return usexbundle;
}

- (id)loadXWinBundle
{
  NSEnumerator	*enumerator;
  NSString *bpath;
  NSBundle *bundle;
  
  enumerator = [NSSearchPathForDirectoriesInDomains
    (NSLibraryDirectory, NSAllDomainsMask, YES) objectEnumerator];
  while ((bpath = [enumerator nextObject]) != nil)
    {
      bpath = [bpath stringByAppendingPathComponent: @"Bundles"];
      bpath = [bpath stringByAppendingPathComponent: @"XDesktopWindow.bundle"];

      bundle = [NSBundle bundleWithPath: bpath];
  
      if (bundle) {
        id pC;

        pC = [[[bundle principalClass] alloc] init];
        [pC autorelease];
	return pC;
      }
    }

  return nil;
}

- (BOOL)hasWindow:(id)awindow
{
  return (win && (win == awindow));
}

- (id)desktopView
{
  return desktopView;
}


- (FSNode *)desktopNode
{
  return dskNode;
}


- (BOOL)singleClickLaunch
{
  return singleClickLaunch;
}

- (void)setSingleClickLaunch:(BOOL)value
{
  singleClickLaunch = value;
  [dock setSingleClickLaunch:singleClickLaunch];
}

- (Dock *)dock
{
  return dock;
}

- (DockPosition)dockPosition
{
  return dockPosition;
}

- (void)setDockPosition:(DockPosition)pos
{
  dockPosition = pos;
  [dock setPosition: pos];
  [self setReservedFrames];
  [desktopView dockPositionDidChange];
  [dockWindow updateX11Strut];
}

- (void)setDockActive:(BOOL)value
{
  hidedock = !value;
  /* Switched by the user: the Dock has what it is going to have. */
  [self cancelAwaitingDockItems];

  if (hidedock && dockWindow)
    {
      [dockWindow hideDock];

    }
  else if (!hidedock)
    {
      if (dockWindow == nil)
        {
          dockWindow = [[GWDockWindow alloc] initWithDockView: dock];
        }
      [dock tile];
      [dockWindow showDock];
    }
}

- (BOOL)dockActive
{
  return !hidedock;
}

- (void)dockDefaultsDidChange:(NSNotification *)notif
{
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  id entry;
  int value;
  BOOL changed = NO;

  /* Each write of -saveDockDefaults posts this at once, before the keys
   * after it are written: reading them then would find the old values
   * and undo the change being saved (a style picked in Preferences
   * snapped straight back when the position key was written first). */
  if (savingDockDefaults)
    return;

  /* Each setter is only called for a real change: the notification also
   * fires for our own writes and for unrelated keys. */
  entry = [defaults objectForKey: @"dockposition"];
  value = entry ? [entry intValue] : DockPositionRight;
  if ((value == DockPositionLeft || value == DockPositionRight
       || value == DockPositionBottom) && (DockPosition)value != dockPosition)
    {
      [self setDockPosition: (DockPosition)value];
      changed = YES;
    }

  if ([defaults boolForKey: @"hidedock"] != hidedock)
    {
      [self setDockActive: hidedock];
      changed = YES;
    }

  entry = [defaults objectForKey: @"dockstyle"];
  value = DockStyleFromValue([entry intValue]);
  if (dock && (DockStyle)value != [dock style])
    {
      [dock setStyle: (DockStyle)value];
      changed = YES;
    }

  /* Posted here, after the Dock was changed, and not by the panel listening
   * to the defaults notification itself: its observer may run before ours
   * and would then read the old state. */
  if (changed)
    {
      [[NSNotificationCenter defaultCenter]
        postNotificationName: GWDockSettingsDidChangeNotification
                      object: self];
    }
}

- (void)changeDockPosition:(DockPosition)pos
{
  if (pos == dockPosition)
    return;
  [self setDockPosition: pos];
  [self saveDockDefaults];
  [nc postNotificationName: GWDockSettingsDidChangeNotification object: self];
}

- (void)changeDockMagnification:(BOOL)value
{
  if (value == [dock isMagnificationEnabled])
    return;
  [dock setMagnificationEnabled: value];
  /* Written only here, when the user changes it, and not with the other
   * keys in -saveDockDefaults: "dockmagnification" is also set with
   * defaults write, and writing it along with an unrelated change would
   * undo that. */
  [[NSUserDefaults standardUserDefaults] setBool: value
                                          forKey: @"dockmagnification"];
  [nc postNotificationName: GWDockSettingsDidChangeNotification object: self];
}

- (void)saveDockDefaults
{
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];

  /* Written when Workspace's own preferences change them, not at quit:
   * a quit-time write would undo what another tool stored meanwhile. */
  savingDockDefaults = YES;
  [defaults setObject: [NSNumber numberWithInt: dockPosition]
               forKey: @"dockposition"];
  [defaults setBool: hidedock forKey: @"hidedock"];
  [defaults setObject: [NSNumber numberWithInt: [dock style]]
               forKey: @"dockstyle"];
  savingDockDefaults = NO;
}

- (NSRect)desktopWindowFrame
{
  return [GWDesktopWindow desktopPixelFrame];
}

- (void)scaleFactorDefaultDidChange:(NSNotification *)notif
{
  CGFloat factor = [GWDesktopWindow desktopScaleFactor];

  if (fabs(factor - desktopLaidOutFactor) < 0.001)
    return;
  desktopLaidOutFactor = factor;
  /* Same frame in pixels, so the reframe it schedules is what lays the
   * window's views out again: its nudge resizes the window. */
  [self screenParametersDidChange: nil];
}

- (void)screenParametersDidChange:(NSNotification *)notif
{
  [win setFrame: [self desktopWindowFrame] display: YES];
  [desktopView screenParametersDidChange];
  [self setReservedFrames];

  if (dock && hidedock == NO) {
    [dock tile];
  }

  /* The GNUstep backend may still convert GNUstep -> X11 coordinates with the
   * previous screen height right after a resolution change, misplacing the
   * dock.  Re-tile once the backend has settled.  The Workspace's main run
   * loop is frequently blocked in DO calls, so perform a delayed hop via a
   * background thread instead of a run-loop timer. */
  [self scheduleDockReTile];

  [self scheduleDesktopReframe];
}

- (void)scheduleDockReTile
{
  [NSThread detachNewThreadSelector: @selector(dockReTileThread:)
                           toTarget: self
                         withObject: nil];
}

- (void)dockReTileThread:(id)arg
{
  CREATE_AUTORELEASE_POOL (pool);
  [NSThread sleepForTimeInterval: 0.6];
  [self performSelectorOnMainThread: @selector(dockReTileOnMainThread)
                        withObject: nil
                     waitUntilDone: NO];
  RELEASE (pool);
}

- (void)dockReTileOnMainThread
{
  if (dock && hidedock == NO) {
    [dock tile];
    /* The Dock may now sit on another monitor (the primary changed) or at
     * another height; the space it reserves has to go with it. */
    [dockWindow updateX11Strut];
  }
}

/* Deferred desktop reframe.  The X11 backend regenerates NSScreens before
 * posting NSApplicationDidChangeScreenParametersNotification (XGServerEvent.m),
 * yet window geometry applied right away still comes out stale after a live
 * RandR resize: observed on Xvfb, the desktop window shrank to the OLD screen
 * size divided by GSScaleFactor and landed at a misplaced origin, exposing the
 * root window (streamed desktops resize the screen on every client reconnect).
 * So re-apply the frame once the backend has settled, and skip it when the
 * frame already matches.  Debounced: each notification invalidates the pending
 * pass, so a burst of resize events ends in a single reframe. */
static int desktopReframeGeneration = 0;

- (void)scheduleDesktopReframe
{
  desktopReframeGeneration++;
  [NSThread detachNewThreadSelector: @selector(desktopReframeThread:)
                           toTarget: self
                           withObject: [NSNumber numberWithInt: desktopReframeGeneration]];
}

- (void)desktopReframeThread:(NSNumber *)generation
{
  CREATE_AUTORELEASE_POOL (pool);
  [NSThread sleepForTimeInterval: 1.0];
  [self performSelectorOnMainThread: @selector(desktopReframeOnMainThread:)
                          withObject: generation
                       waitUntilDone: NO];
  RELEASE (pool);
}

- (void)desktopReframeOnMainThread:(NSNumber *)generation
{
  NSRect want, nudge;

  if ([generation intValue] != desktopReframeGeneration)
    return;   /* superseded by a newer resize */

  want = [self desktopWindowFrame];

  /* setFrame:display: skips a frame identical to the current one, but the
   * backend can still hold a stale origin/scale after the RandR churn
   * (AppKit's own notification handler adjusts frames using deltas taken
   * from the stale screen list).  Nudge by a pixel and settle back to
   * force the geometry and a full redraw through. */
  nudge = want;
  nudge.size.height += 1;
  [win setFrame: nudge display: NO];
  [win setFrame: want display: YES];

  [desktopView screenParametersDidChange];
  [self setReservedFrames];

  if (dock && hidedock == NO) {
    [dock tile];
  }
  [self scheduleDockReTile];
}

- (void)setReservedFrames
{
  /* The menu bar and the Dock live on the primary monitor. */
  NSRect screenFrame = [GWDesktopWindow primaryMonitorFrame];
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];	
  NSString *menuStyle = [defaults objectForKey: @"NSMenuInterfaceStyle"];
  
  macmenuReservedFrame = NSZeroRect;

  if (menuStyle && [menuStyle isEqual: @"NSMacintoshInterfaceStyle"]) {
    macmenuReservedFrame.size.width = screenFrame.size.width;
    macmenuReservedFrame.size.height = 25;
    macmenuReservedFrame.origin.x = screenFrame.origin.x;
    macmenuReservedFrame.origin.y = screenFrame.origin.y + screenFrame.size.height - 25;
  }

  if (dockPosition == DockPositionBottom)
    {
      dockReservedFrame.size.width = screenFrame.size.width;
      dockReservedFrame.size.height = 64 + RESV_MARGIN;
      dockReservedFrame.origin.x = screenFrame.origin.x;
      dockReservedFrame.origin.y = screenFrame.origin.y;
    }
  else
    {
      dockReservedFrame.size.height = screenFrame.size.height;
      dockReservedFrame.size.width = 64 + RESV_MARGIN;
      dockReservedFrame.origin.x = screenFrame.origin.x;
      dockReservedFrame.origin.y = screenFrame.origin.y;

      if (dockPosition == DockPositionRight) {
        dockReservedFrame.origin.x = screenFrame.origin.x + screenFrame.size.width - 64 - RESV_MARGIN;
      }
    }
}

- (NSRect)macmenuReservedFrame
{
  return macmenuReservedFrame;
}

- (NSRect)dockReservedFrame
{
  return dockReservedFrame;
}

- (void)deselectAllIcons
{
  [desktopView unselectOtherReps: nil];
  [desktopView selectionDidChange];
  [desktopView stopRepNameEditing];
}

- (void)deselectInSpatialViewers
{
  [[gworkspace viewersManager] selectedSpatialViewerChanged: nil];
}

- (void)addWatcherForPath:(NSString *)path
{
  [gworkspace addWatcherForPath: path];
}

- (void)removeWatcherForPath:(NSString *)path
{
  [gworkspace removeWatcherForPath: path];
}

- (void)showRootViewer
{
  [gworkspace newViewerAtPath: path_separator()];
}

- (BOOL)selectFile:(NSString *)fullPath
inFileViewerRootedAtPath:(NSString *)rootFullpath
{
  return [gworkspace selectFile: fullPath inFileViewerRootedAtPath: rootFullpath];
}

- (void)performFileOperation:(NSDictionary *)opinfo
{
  [gworkspace performFileOperation: opinfo];
}
                      
- (NSString *)trashPath
{
  return [gworkspace trashPath];
}

- (void)moveToTrash
{
  [gworkspace moveToTrash];
}

- (void)checkNewRemovableMedia
{
  NS_DURING
  {
    /* GNUstep thread, not libdispatch - see AppImageIconProvider. */
    [NSThread detachNewThreadSelector: @selector(mountRemovableMedia)
                             toTarget: [GWMounter class]
                           withObject: nil];
  }
  NS_HANDLER
  {
  }
  NS_ENDHANDLER
}

- (void)fileSystemWillChange:(NSNotification *)notif
{
  NSDictionary *opinfo = (NSDictionary *)[notif object];  

  if ([dskNode involvedByFileOperation: opinfo]) {
    [[self desktopView] nodeContentsWillChange: opinfo];
  }
}

- (void)fileSystemDidChange:(NSNotification *)notif
{
  NSDictionary *opinfo = (NSDictionary *)[notif object];  

  if ([dskNode isValid] == NO) {
    NSRunAlertPanel(nil, 
                    NSLocalizedString(@"The Desktop directory has been deleted! Quitting now!", @""),
                    NSLocalizedString(@"OK", @""), 
                    nil, 
                    nil);                                     
    [NSApp terminate: self];
  }

  /* update the desktop view, but only if it is visible */
  if ([self isActive] && [dskNode involvedByFileOperation: opinfo])
    {
      [[self desktopView] nodeContentsDidChange: opinfo];  
    }
  
  if ([self dockActive])
    {
      [dock nodeContentsDidChange: opinfo];
    }
}

- (void)watcherNotification:(NSNotification *)notif
{
  NSDictionary *info = (NSDictionary *)[notif object];
  NSString *path = [info objectForKey: @"path"];
  NSString *event = [info objectForKey: @"event"];
  
  
  /* Check if this is a change in one of our watched mount root directories */
  if ([mpointWatcher isWatchingPath: path]) {
    /* Verify the mount is ready before showing it on desktop */
    [self verifyAndShowVolumeAtPath: path];
    return;
  }
  
  if ([path isEqual: [dskNode path]])
    {
      if ([event isEqual: @"GWWatchedPathDeleted"])
        {
          NSRunAlertPanel(nil, 
                          NSLocalizedString(@"The Desktop directory has been deleted! Quitting now!", @""),
                          NSLocalizedString(@"OK", @""), 
                          nil, 
                          nil);                                     
          [NSApp terminate: self];
        }
      /* update the desktop view, but only if active */
      else if ([self isActive]) 
        {
          [[self desktopView] watchedPathChanged: info];
        }
    }
  /* update the dock, if active */
  if ([self dockActive])
    {
      [dock watchedPathChanged: info];
    }
}

- (void)thumbnailsDidChangeInPaths:(NSArray *)paths
{
  /* Only reload when the desktop's own folder is affected.  The thumbnailer
   * reports every directory it generated thumbnails for (e.g. ~/Downloads
   * while a large download folder is being processed, one notification per
   * batch); reloading the desktop icons for those repaints the whole
   * desktop for nothing.  nil means "everything changed". */
  if (paths == nil || [paths containsObject: [dskNode path]])
    {
      [[self desktopView] updateIcons];
    }
}

- (void)removableMediaPathsDidChange
{
  [[GWVolumeNaming sharedNaming] mountTableDidChange];
  [[self desktopView] showMountedVolumes];
  [mpointWatcher startWatching];
}

- (void)verifyAndShowVolumeAtPath:(NSString *)mountRootPath
{
  /* Spawn a background task to perform verification so we don't block the
   * main thread (GNUstep thread, not libdispatch). */
  [NSThread detachNewThreadSelector: @selector(verifyAndShowVolumeWorker:)
                           toTarget: self
                         withObject: mountRootPath];
}

- (void)verifyAndShowVolumeWorker:(NSString *)mountRootPath
{
  NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
  NSFileManager *localFM = [NSFileManager defaultManager];
  NSWorkspace *workspace = [NSWorkspace sharedWorkspace];
  int maxAttempts = 5;
  int attempt = 0;
  BOOL verified = NO;

  /* Try to verify the mount with exponential backoff */
  while (attempt < maxAttempts && !verified) {
    attempt++;

    /* Wait with exponential backoff: 0.1s, 0.2s, 0.4s, 0.8s, 1.6s */
    if (attempt > 1) {
      usleep((useconds_t)(100000 * pow(2, attempt - 2)));
    }


    @autoreleasepool {
      NSError *contentsError = nil;
      NSArray *contents = [localFM contentsOfDirectoryAtPath:mountRootPath error:&contentsError];

      if (contents && [contents count] > 0) {
        for (NSString *item in contents) {
          NSString *itemPath = [mountRootPath stringByAppendingPathComponent:item];
          BOOL isDir = NO;

          if ([localFM fileExistsAtPath:itemPath isDirectory:&isDir] && isDir) {
            NSArray *mountedPaths = [workspace mountedLocalVolumePaths];
            if ([mountedPaths containsObject:itemPath]) {
              verified = YES;
              break;
            }

            NSError *readError = nil;
            NSArray *subContents = [localFM contentsOfDirectoryAtPath:itemPath error:&readError];
            if (subContents) {
              verified = YES;
              break;
            }
          }
        }
      }
    }
  }

  if (verified) {
    [self performSelectorOnMainThread: @selector(removableMediaPathsDidChange)
                           withObject: nil
                        waitUntilDone: NO];
  }

  [pool release];
}

- (void)hideDotsFileDidChange:(BOOL)hide
{
  [[self desktopView] reloadFromNode: dskNode];
}

- (void)hiddenFilesDidChange:(NSArray *)paths
{
  [[self desktopView] reloadFromNode: dskNode];
}

- (void)volumeNameDidChange:(NSNotification *)notif
{
  [[self desktopView] updateIcons];
}

- (void)newVolumeMounted:(NSNotification *)notif
{
  /* Before the new icon asks for the disk's name. */
  [[GWVolumeNaming sharedNaming] mountTableDidChange];
  if (win && [win isVisible]) {
    NSDictionary *dict = [notif userInfo];  
    NSString *volpath = [dict objectForKey: @"NSDevicePath"];

    [[self desktopView] newVolumeMountedAtPath: volpath];
  }
}

- (void)mountedVolumeWillUnmount:(NSNotification *)notif
{
  NSString *volpath = [[notif userInfo] objectForKey: @"NSDevicePath"];

  if (volpath == nil) {
    return;
  }

  /* The announcement is what tells a proper unmount by another app (Disk
   * Utility, NSWorkspace -unmountAndEjectDeviceAtPath:) apart from a yank,
   * and the mount watcher judges removals whether or not the desktop
   * window is on screen, so it is recorded in either case. */
  [[self desktopView] workspaceWillUnmountVolumeAtPath: volpath];

  if (win && [win isVisible]) {
    [fsnodeRep lockPaths: [NSArray arrayWithObject: volpath]];
  }
}

- (void)mountedVolumeDidUnmount:(NSNotification *)notif
{
  [[GWVolumeNaming sharedNaming] mountTableDidChange];
  if (win && [win isVisible]) {
    NSDictionary *dict = [notif userInfo];  
    NSString *volpath = [dict objectForKey: @"NSDevicePath"];

    [fsnodeRep unlockPaths: [NSArray arrayWithObject: volpath]];
    [[self desktopView] workspaceDidUnmountVolumeAtPath: volpath];
    
    /* Also send unmount notification to viewers so they can close windows */
    if (volpath) {
      NSString *parent = [volpath stringByDeletingLastPathComponent];
      NSString *name = [volpath lastPathComponent];
      NSDictionary *opinfo = @{ @"operation": @"UnmountOperation",
                                @"source": parent,
                                @"destination": parent,
                                @"files": @[name],
                                @"unmounted": volpath };
      
      [[NSNotificationCenter defaultCenter] postNotificationName:@"GWFileSystemDidChangeNotification" object:opinfo];
    }
  }
}

- (void)unlockVolumeAtPath:(NSString *)volpath
{
  [fsnodeRep unlockPaths: [NSArray arrayWithObject: volpath]];
  [[self desktopView] unlockVolumeAtPath: volpath];
}

- (void)mountedVolumesDidChange
{
  /* Before the icons of new disks ask for their names. */
  [[GWVolumeNaming sharedNaming] mountTableDidChange];
  [[self desktopView] showMountedVolumes];
  [[gworkspace viewersManager] mountedVolumesDidChange];
}

- (void)updateDefaults
{
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];

  [defaults setBool: singleClickLaunch forKey: @"singleclicklaunch"];

  [defaults setBool: usexbundle forKey: @"xbundle"];

  [dock updateDefaults];
}

- (void)setContextHelp
{
  NSHelpManager *manager = [NSHelpManager sharedHelpManager];
  NSString *help;

  help = @"Desktop.rtfd";
  [manager setContextHelp: (NSAttributedString *)help 
               withObject: [self desktopView]];

  help = @"Dock.rtfd";
  [manager setContextHelp: (NSAttributedString *)help withObject: dock];
  
  help = @"Recycler.rtfd";
  [manager setContextHelp: (NSAttributedString *)help 
               withObject: [dock trashIcon]];
}

@end


//
// GWDesktopWindow Delegate Methods
//
@implementation GWDesktopManager (GWDesktopWindowDelegateMethods)

- (BOOL)validateItem:(id)menuItem
{
  if ([self isActive]) {
    SEL action = [menuItem action];

    if (sel_isEqual(action, @selector(duplicateFiles:))
                || sel_isEqual(action, @selector(makeAliasFiles:))
                || sel_isEqual(action, @selector(recycleFiles:))
                      || sel_isEqual(action, @selector(deleteFiles:))) {
      return ([[desktopView selectedNodes] count] > 0);

    } else if (sel_isEqual(action, @selector(openSelection:))) {
      NSArray *selection = [desktopView selectedNodes];
     
      return (selection && [selection count] 
            && ([selection isEqual: [NSArray arrayWithObject: dskNode]] == NO));
    
    } else if (sel_isEqual(action, @selector(openWith:))) {
      NSArray *selection = [desktopView selectedNodes];
      BOOL canopen = YES;
      int i;

      if (selection && [selection count]
            && ([selection isEqual: [NSArray arrayWithObject: dskNode]] == NO)) {
        for (i = 0; i < [selection count]; i++) {
          FSNode *node = [selection objectAtIndex: i];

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
      
    } else if (sel_isEqual(action, @selector(openSelectionAsFolder:))) {
      NSArray *selection = [desktopView selectedNodes];
    
      if (selection && ([selection count] == 1)) {  
        return [[selection objectAtIndex: 0] isDirectory];
      }
    
      return NO;
    }
         
    return YES;
  }
  
  return NO;
}

- (void)openSelectionInNewViewer:(BOOL)newv
{
  /* No viewer: the desktop window is key, so the birth rect of the new
   * window is derived from the desktop icon automatically. */
  [[gworkspace viewersManager] openNodes: [[desktopView selectedReps] valueForKey: @"node"]
                              fromViewer: nil
                                asFolder: NO];
}

- (void)openSelectionAsFolder
{
  /* Packages are opened as folders. */
  [[gworkspace viewersManager] openNodes: [desktopView selectedNodes]
                              fromViewer: nil
                                asFolder: YES];
}

- (void)openSelectionWith
{
  [gworkspace openSelectedPathsWith];
}

- (void)newFolder
{
  [gworkspace newObjectAtPath: [dskNode path] isDirectory: YES];
}

- (void)newFile
{
  [gworkspace newObjectAtPath: [dskNode path] isDirectory: NO];
}

- (void)duplicateFiles
{
  if ([[desktopView selectedNodes] count]) {
    [gworkspace duplicateFiles];
  }
}

- (void)makeAliasFiles
{
  if ([[desktopView selectedNodes] count]) {
    [gworkspace makeAliasFiles:nil];
  }
}

- (void)recycleFiles
{
  if ([[desktopView selectedNodes] count]) {
    [gworkspace moveToTrash];
  }
}

- (void)emptyTrash
{
  [gworkspace emptyTrash: nil];
}

- (void)deleteFiles
{
  if ([[desktopView selectedNodes] count]) {
    [gworkspace deleteFiles];
  }
}

- (void)setExtendedShownType:(id)sender
{
  [desktopView setExtendedShowType: [sender title]]; 
}

- (void)selectAllInViewer
{
  [desktopView selectAll];
}

- (void)showTerminal
{
  [gworkspace startXTermOnDirectory: [dskNode path]];
}

@end


#if !defined(__OpenBSD__) && !defined(_WIN32)
@interface MPointWatcher (GWMountWatcherThread)
- (void)startWatcherThreadIfNeeded;
- (void)stopWatcherThread;
- (void)watcherThreadMain:(NSNumber *)stopFd;
@end
#endif

@interface MPointWatcher (GWMountWatcherApply)
- (void)applyWatcherVolumes:(NSArray *)newVolumes;
@end

#if !defined(__OpenBSD__) && !defined(_WIN32)
/* The modes the watcher thread hands its result over in. The plain
 * -performSelectorOnMainThread: covers only the default and connection
 * modes here (NSApplication offers no +allRunLoopModes to libs-base), so
 * while a modal alert such as "Volume Removed Unexpectedly" was open, a
 * disk plugged in or mounted got no desktop icon until the alert closed. */
static NSArray *GWMountWatcherModes(void)
{
  return [NSArray arrayWithObjects: NSDefaultRunLoopMode,
		  NSModalPanelRunLoopMode, NSEventTrackingRunLoopMode, nil];
}
#endif

@implementation MPointWatcher

- (void)dealloc
{
#if defined(__OpenBSD__) || defined(_WIN32)
  if (timer && [timer isValid])
    {
      [timer invalidate];
    }
#else
  [self stopWatcherThread];
  RELEASE (watcherDoneCondition);
#endif

  RELEASE (mountedRemovableVolumes);
  RELEASE (watchedMountRoots);
  [super dealloc];
}

- (id)initForManager:(GWDesktopManager *)mngr
{
  self = [super init];

  if (self)
    {
      manager = mngr;
      active = NO;
      fm = [NSFileManager defaultManager];
      watchedMountRoots = [[NSMutableSet alloc] init];

#if defined(__OpenBSD__) || defined(_WIN32)
      /* No mount-change event exists here (no /proc, no EVFILT_FS): fall
       * back to a timer, but at 5s instead of the 1.5s this fix removes
       * everywhere else - reacting within 5s to a plugged-in drive is
       * good enough for a human, at a third as many wakeups as before. */
      timer = [NSTimer scheduledTimerWithTimeInterval: 5.0
					       target: self
					     selector: @selector(watchMountPoints:)
					     userInfo: nil
					      repeats: YES];
#else
      watcherStopPipe[0] = -1;
      watcherStopPipe[1] = -1;
      watcherThreadRunning = NO;
      watcherDoneCondition = [[NSCondition alloc] init];
#endif
    }

  return self;
}

- (void)startWatching
{
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  NSArray *configuredPaths = [[defaults persistentDomainForName: NSGlobalDomain] objectForKey: @"GSRemovableMediaPaths"];
  NSMutableSet *pathsToWatch = [NSMutableSet set];

  /* Add configured removable media paths from preferences */
  if (configuredPaths && [configuredPaths count] > 0) {
    for (NSString *path in configuredPaths) {
      [pathsToWatch addObject: path];
      /* Also watch the parent directory to catch siblings */
      NSString *parent = [path stringByDeletingLastPathComponent];
      if (parent && [parent length] > 1) {
        [pathsToWatch addObject: parent];
      }
    }
  }

  /* Add the shared volume mount roots (/media, /Volumes, per-user dirs). */
  [pathsToWatch addObjectsFromArray: [Workspace volumeMountRoots]];

  /* Register watchers for paths that aren't already watched */
  for (NSString *path in pathsToWatch) {
    BOOL isDir = NO;
    if ([fm fileExistsAtPath: path isDirectory: &isDir] && isDir) {
      if (![watchedMountRoots containsObject: path]) {
        [manager addWatcherForPath: path];
        [watchedMountRoots addObject: path];
      }
    }
  }

  [mountedRemovableVolumes release];
  mountedRemovableVolumes = [[MPointWatcher effectiveDesktopVolumes] retain];
  active = YES;

#if !defined(__OpenBSD__) && !defined(_WIN32)
  [self startWatcherThreadIfNeeded];
#endif
}

- (void)stopWatching
{
  /* Remove all watchers we registered */
  for (NSString *path in watchedMountRoots) {
    [manager removeWatcherForPath: path];
  }
  [watchedMountRoots removeAllObjects];

  active = NO;
  [mountedRemovableVolumes release];
  mountedRemovableVolumes = nil;

#if !defined(__OpenBSD__) && !defined(_WIN32)
  [self stopWatcherThread];
#endif
}

- (void)watchMountPoints:(id)sender
{
  if (active)
    {
      [self applyWatcherVolumes: [MPointWatcher effectiveDesktopVolumes]];
    }
}

- (void)applyWatcherVolumes:(NSArray *)newVolumes
{
  /* Always runs on the main thread: the watcher thread hands its result
   * here through -performSelectorOnMainThread: (Linux/kqueue paths below),
   * and the OpenBSD timer calls it directly since it already fires on the
   * main run loop via -watchMountPoints:. */
  NSArray *added = nil, *removed = nil;

  if (!active) return;

  GWMountWatchStateDiff(mountedRemovableVolumes, newVolumes, &added, &removed);

  if ([added count] > 0 || [removed count] > 0)
    [manager mountedVolumesDidChange];

  [mountedRemovableVolumes release];
  mountedRemovableVolumes = [newVolumes retain];
}

#if !defined(__OpenBSD__) && !defined(_WIN32)

- (void)startWatcherThreadIfNeeded
{
  if (watcherThreadRunning) return;   /* e.g. -removableMediaPathsDidChange
                                        * calling -startWatching again while
                                        * the desktop is still active */

  if (pipe(watcherStopPipe) != 0)
    {
      NSLog(@"MPointWatcher: pipe() failed (%s); mount changes will only "
            @"be noticed the next time something else triggers a rescan",
            strerror(errno));
      watcherStopPipe[0] = -1;
      watcherStopPipe[1] = -1;
      return;
    }

  watcherThreadDone = NO;
  watcherThreadRunning = YES;
  /* The thread gets the read end and closes it itself; see
   * -stopWatcherThread. */
  [NSThread detachNewThreadSelector: @selector(watcherThreadMain:)
                           toTarget: self
                         withObject: [NSNumber numberWithInt: watcherStopPipe[0]]];
}

- (void)stopWatcherThread
{
  if (!watcherThreadRunning) return;

  /* Closing the write end wakes poll()/kevent() in -watcherThreadMain:
   * out of its indefinite wait, however busy the thread is now: the read
   * end reports end of file from then on. The read end is the thread's to
   * close. Closing it here, after a wait that timed out because the thread
   * was still scanning the mount table, left the thread polling a closed
   * descriptor, which returns at once: it spun at full speed for the rest
   * of the session, or listened on an unrelated file that reused the
   * number. */
  if (watcherStopPipe[1] >= 0)
    {
      close(watcherStopPipe[1]);
    }

  [watcherDoneCondition lock];
  while (!watcherThreadDone)
    {
      /* Bounded wait: -deactivateDesktop runs on the main thread and must
       * not hang if the watcher thread is ever slow to notice the pipe. */
      if (![watcherDoneCondition waitUntilDate:
              [NSDate dateWithTimeIntervalSinceNow: 1.0]])
        break;
    }
  [watcherDoneCondition unlock];

  watcherStopPipe[0] = -1;
  watcherStopPipe[1] = -1;
  watcherThreadRunning = NO;
}

- (void)watcherThreadMain:(NSNumber *)stopFd
{
  /* Everything here runs off the main thread. Its only job is to block
   * until the kernel says the mount table changed, so the main thread
   * never again pays for statfs()'ing every mount on a fixed timer - the
   * bug this replaces (see the commit message for before/after syscall
   * counts, including a hung FUSE helper that put every Workspace into
   * uninterruptible sleep from its very first tick). */
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  int stopRead = [stopFd intValue];

#if defined(__linux__)
  int fd = open("/proc/self/mounts", O_RDONLY);
  if (fd < 0)
    {
      NSLog(@"MPointWatcher: cannot open /proc/self/mounts (%s); mount "
            @"changes will not be detected", strerror(errno));
    }
  else
    {
      struct pollfd fds[2];
      fds[1].fd = stopRead;
      fds[1].events = POLLIN;

      for (;;)
	{
	  fds[0].fd = fd;
	  fds[0].events = POLLERR | POLLPRI;
	  fds[0].revents = 0;
	  fds[1].revents = 0;

	  /* The kernel raises POLLPRI/POLLERR on this fd on every change to
	   * the mount table as a whole - never on a per-mount-point basis,
	   * and with no statfs involved at all. */
	  int rc = poll(fds, 2, -1);
	  if (rc < 0)
	    {
	      if (errno == EINTR) continue;
	      break;
	    }
	  /* Any event on the stop pipe, end of file included, asks us to
	   * exit; so does a mount-table descriptor the kernel calls invalid,
	   * which poll() would otherwise report again at once, forever. */
	  if (fds[1].revents != 0 || (fds[0].revents & POLLNVAL))
	    {
	      break;
	    }
	  if (fds[0].revents & (POLLPRI | POLLERR))
	    {
	      NSArray *newVolumes = [MPointWatcher effectiveDesktopVolumes];
	      [self performSelectorOnMainThread: @selector(applyWatcherVolumes:)
				     withObject: newVolumes
				  waitUntilDone: NO
					  modes: GWMountWatcherModes()];
	    }
	}

      close(fd);
    }
#elif defined(GW_HAVE_DISKARBITRATION)
  /* NextBSD delivers no EVFILT_FS to user processes, so a plugged stick
   * never showed up. Its diskarbitrationd does the mounting and reports
   * each disk and mount change to a client session, which gw-diskarb
   * holds (its library cannot be loaded into a GNUstep process) and turns
   * into one line per change. */
  NSString *tool = [GWUnmountHelper pathOfHelperTool: @"gw-diskarb"];
  NSTask *task = nil;
  NSPipe *input = [NSPipe pipe];
  NSPipe *output = [NSPipe pipe];

  if (tool == nil)
    {
      NSLog(@"MPointWatcher: gw-diskarb is not installed; mount changes "
            @"will not be detected");
    }
  else
    {
      task = [NSTask new];
      [task setLaunchPath: tool];
      [task setArguments: [NSArray arrayWithObject: @"watch"]];
      /* Its end of file, when this thread closes it or Workspace dies,
       * is what makes gw-diskarb exit. */
      [task setStandardInput: input];
      [task setStandardOutput: output];
      NS_DURING
	{
	  [task launch];
	}
      NS_HANDLER
	{
	  NSLog(@"MPointWatcher: cannot run %@ (%@); mount changes will "
		@"not be detected", tool, [localException reason]);
	  DESTROY(task);
	}
      NS_ENDHANDLER
    }

  if (task != nil)
    {
      struct pollfd fds[2];
      char buffer[512];

      fds[0].fd = [[output fileHandleForReading] fileDescriptor];
      fds[0].events = POLLIN;
      fds[1].fd = stopRead;
      fds[1].events = POLLIN;

      for (;;)
	{
	  fds[0].revents = 0;
	  fds[1].revents = 0;
	  int rc = poll(fds, 2, -1);
	  if (rc < 0)
	    {
	      if (errno == EINTR) continue;
	      break;
	    }
	  if (fds[1].revents != 0)
	    {
	      break;
	    }
	  if (fds[0].revents != 0)
	    {
	      /* The lines only say that something changed; the mount
	       * table says what. */
	      if (read(fds[0].fd, buffer, sizeof(buffer)) <= 0)
		{
		  NSLog(@"MPointWatcher: gw-diskarb exited; mount changes "
			@"will not be detected");
		  break;
		}
	      NSArray *newVolumes = [MPointWatcher effectiveDesktopVolumes];
	      [self performSelectorOnMainThread: @selector(applyWatcherVolumes:)
				     withObject: newVolumes
				  waitUntilDone: NO
					  modes: GWMountWatcherModes()];
	    }
	}

      [[input fileHandleForWriting] closeFile];
      [task waitUntilExit];
      RELEASE(task);
    }
#else
  /* FreeBSD, NetBSD, DragonFly: EVFILT_FS wakes on any mount-table change,
   * the same event class libc's own getmntinfo() callers rely on. */
  int kq = kqueue();
  if (kq < 0)
    {
      NSLog(@"MPointWatcher: kqueue() failed (%s); mount changes will not "
            @"be detected", strerror(errno));
    }
  else
    {
      struct kevent changes[2];
      EV_SET(&changes[0], 0, EVFILT_FS, EV_ADD | EV_CLEAR, 0, 0, NULL);
      EV_SET(&changes[1], stopRead, EVFILT_READ, EV_ADD, 0, 0, NULL);

      if (kevent(kq, changes, 2, NULL, 0, NULL) < 0)
	{
	  NSLog(@"MPointWatcher: kevent(EVFILT_FS) registration failed (%s)",
		strerror(errno));
	}
      else
	{
	  for (;;)
	    {
	      struct kevent ev;
	      int rc = kevent(kq, NULL, 0, &ev, 1, NULL);
	      if (rc < 0)
		{
		  if (errno == EINTR) continue;
		  break;
		}
	      if (rc == 0) continue;
	      if (ev.filter == EVFILT_READ && (int)ev.ident == stopRead)
		{
		  break;   /* stop requested, by end of file on the pipe */
		}

	      NSArray *newVolumes = [MPointWatcher effectiveDesktopVolumes];
	      [self performSelectorOnMainThread: @selector(applyWatcherVolumes:)
				     withObject: newVolumes
				  waitUntilDone: NO
					  modes: GWMountWatcherModes()];
	    }
	}

      close(kq);
    }
#endif

  close(stopRead);
  [watcherDoneCondition lock];
  watcherThreadDone = YES;
  [watcherDoneCondition signal];
  [watcherDoneCondition unlock];

  [pool release];
}

#endif /* !__OpenBSD__ && !_WIN32 */

- (BOOL)isWatchingPath:(NSString *)path
{
  return [watchedMountRoots containsObject: path];
}

/**
 * Returns the effective list of desktop volumes: mount points that are
 * either configured/removable media, or fall under one of Workspace's
 * mount root directories (/media, /Volumes, per-user dirs).  Built from
 * +[GWVolumeID mountedFilesystems] - the mount TABLE, read with
 * getmntent()/getmntinfo() - rather than NSWorkspace's
 * mountedRemovableMedia/mountedLocalVolumePaths, which statfs()/statvfs()
 * every single mount point to answer "removable"/"writable": exactly the
 * per-mount syscall this watcher must never make (a wedged network share
 * or FUSE helper hangs statfs() forever, and there was one such call per
 * mount point on every 1.5s tick).
 */
+ (NSArray *)effectiveDesktopVolumes
{
  NSArray *entries = [GWVolumeID mountedFilesystems];
  NSArray *mountRoots = [Workspace volumeMountRoots];
  NSArray *removableMediaPaths = [[[NSUserDefaults standardUserDefaults]
    persistentDomainForName: NSGlobalDomain] objectForKey: @"GSRemovableMediaPaths"];
  NSArray *reservedTypes = [[NSUserDefaults standardUserDefaults]
    objectForKey: @"GSReservedMountNames"];

  if (reservedTypes == nil)
    {
      /* Same pseudo-filesystem list NSWorkspace's mountedLocalVolumePaths
       * uses, kept in sync so a mount that used to be excluded there is
       * still excluded here. */
      reservedTypes = [NSArray arrayWithObjects:
        @"proc", @"devpts", @"shm", @"usbdevfs", @"devtmpfs", @"sysfs",
        @"tmpfs", @"procbususb", @"udev", @"pstore", @"cgroup", nil];
    }

  NSMutableSet *volumeSet = [NSMutableSet set];

  for (NSDictionary *entry in entries)
    {
      NSString *mp = [entry objectForKey: @"mountPoint"];
      NSString *src = [entry objectForKey: @"source"];
      NSString *fsType = [entry objectForKey: @"fsType"];

      if (mp == nil) continue;

      BOOL removable = (removableMediaPaths != nil
                         && [removableMediaPaths containsObject: mp]);

      if (!removable && [src length] > 0 && [src hasPrefix: @"/dev/"])
	{
	  /* Same crude "strip the partition number" heuristic NSWorkspace
	   * used (e.g. /dev/sdb1 -> /sys/block/sdb): reading this file is a
	   * device query, never a stat/statfs of the mount point itself. */
	  NSString *devName = [src lastPathComponent];
	  if ([devName length] > 3)
	    devName = [devName substringToIndex: 3];

	  NSString *sysPath = [[@"/sys/block" stringByAppendingPathComponent: devName]
				 stringByAppendingPathComponent: @"removable"];
	  NSString *flag = [NSString stringWithContentsOfFile: sysPath
						      encoding: NSUTF8StringEncoding
							 error: NULL];
	  if ([flag hasPrefix: @"1"])
	    removable = YES;
	}

      if (removable)
	{
	  [volumeSet addObject: mp];
	  continue;
	}

      if (fsType != nil && [reservedTypes containsObject: fsType])
	continue;   /* a pseudo filesystem is never a desktop volume */

      for (NSString *root in mountRoots)
	{
	  if ([mp hasPrefix: [root stringByAppendingString: @"/"]]
	      && ![mp isEqualToString: @"/"])
	    {
	      [volumeSet addObject: mp];
	      break;
	    }
	}
    }

  return [volumeSet allObjects];
}

@end


@implementation GWMounter

+ (void)mountRemovableMedia
{
  CREATE_AUTORELEASE_POOL(pool);
  [[NSWorkspace sharedWorkspace] mountNewRemovableMedia];
  RELEASE (pool);  
}

@end
