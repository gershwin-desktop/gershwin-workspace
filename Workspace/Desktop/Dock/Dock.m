/* Dock.m
 *  
 * Copyright (C) 2005-2021 Free Software Foundation, Inc.
 *
 * Authors: Enrico Sersale <enrico@imago.ro>
 *          Riccardo Mottola <rm@gnu.org>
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

#include <math.h>
#include "config.h"

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import "DockPrivate.h"
#import "DockIcon.h"
#import "DockService.h"
#import "GWDesktopView.h"
#import "GWDesktopWindow.h"
#import "Workspace.h"
#import "GWFunctions.h"
#import "X11AppSupport.h"
#import "GWDockWindow.h"
#import "DockStack.h"
#import "DockMiniatures.h"
#import "DockInsertion.h"
#import "DockMiniatureWatcher.h"
#import "DockMiniatureTile.h"
#import "DockSeparatorMenu.h"
#import <GNUstepGUI/GSDisplayServer.h>

#if HAVE_DBUS
#import "DockServiceDBus.h"
#endif

/* Room for the line between the applications and the folders and Trash. */
#define DIVIDER_SIZE 12
/* Between the bar and the menu of the line between its sections. */
#define SEPARATOR_MENU_GAP 8
#define MAX_ICN_SIZE 48
#define MIN_ICN_SIZE 16
#define ICN_INCR 4
/* The share of the screen's length along the Dock that the icons may use,
 * before they are made smaller to fit. */
#define MAX_DOCK_SCREEN_SHARE 0.95

/* The magnification of the expired patent US7434177: how large the icon
 * under the pointer is drawn by default, how large it may be asked to be,
 * and how far to either side of the pointer the effect reaches, counted in
 * tiles. */
#define LARGE_ICN_SIZE 96.0
#define MAX_LARGE_ICN_SIZE 128.0
#define MAGNIFY_CELLS 3.0

/* How long the effect takes to come up once the pointer is on the Dock,
 * and to go back down once it has left. */
#define MAGNIFY_DURATION 0.2

/* MAGNIFY_FRAME_INTERVAL, MAGNIFY_IDLE_INTERVAL, MAGNIFY_POINTER_SPEED and
 * DockMagnifyPollInterval() live in Dock.h: Foundation-only, so the polling
 * rule can be proven headless in Tests/Dock without building a Dock. */

/* Returns GSScaleFactor for scaling dock cell frames. Factors below 1.0 are
 * honored (UI is scaled down); an unset or non-positive value means 1.0. */
static inline CGFloat _dockScaleFactor(void)
{
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  id val = [defaults objectForKey: @"GSScaleFactor"];
  if (val == nil) {
    return 1.0;
  }
  CGFloat sf = [val floatValue];
  return (sf > 0.0) ? sf : 1.0;
}

/* small category to access NSNUmericSearch through a selector */

@interface NSString (NumericSort)
- (NSComparisonResult)numericCompare:(NSString *)s;
@end

@implementation NSString (NumericSort)
- (NSComparisonResult)numericCompare:(NSString *)s
{
  return [self compare:s options:NSNumericSearch];
}
@end

@implementation Dock

- (void)dealloc
{
  /* A Dock freed without -invalidate (one that never ran) has its
   * observers and services to stop all the same. */
  [self invalidate];
  RELEASE (insertions);
  RELEASE (miniatureWatcher);
  RELEASE (miniatureTiles);
  RELEASE (refusedMiniatures);
  RELEASE (icons);
  RELEASE (backColor);
  
  [super dealloc];
}

- (void)invalidate
{
  [[NSNotificationCenter defaultCenter] removeObserver: self];
  [launchRefreshTimer invalidate];
  launchRefreshTimer = nil;
  [launchScanTimer invalidate];
  launchScanTimer = nil;
  [magnifyTimer invalidate];
  magnifyTimer = nil;
  [insertionTimer invalidate];
  insertionTimer = nil;
  [self stopLaunchRefreshThread];
  [miniatureWatcher stop];
  DockServiceStop();
#if HAVE_DBUS
  DockServiceDBusStop();
#endif
}

- (id)initForManager:(id)mngr
{
  self = [super initWithFrame: NSMakeRect(0, 0, 64, 64)];
  
  if (self)
    {
      NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];	
      NSDictionary *appsdict;
      NSArray *pbTypes;
      int i;
      id defEntry;

      manager = mngr;
      position = [manager dockPosition];

      defEntry = [defaults objectForKey: @"dockstyle"];
      style = DockStyleFromValue([defEntry intValue]);

      singleClickLaunch = [defaults boolForKey: @"singleclicklaunch"];
 
      gw = [Workspace gworkspace];
      fm = [NSFileManager defaultManager];
      ws = [NSWorkspace sharedWorkspace];

      icons = [NSMutableArray new];
      iconSize = MAX_ICN_SIZE;
      baseCell = ceil(iconSize / 3 * 4);

      magnifyEnabled = [self magnificationEnabledDefault];
      largeIconSize = [self largeIconSizeDefault];
      /* Read again whenever the defaults change, so that writing one takes
       * effect on a Dock that is already running. */
      [[NSNotificationCenter defaultCenter]
        addObserver: self
           selector: @selector(magnificationDefaultsDidChange:)
               name: NSUserDefaultsDidChangeNotification
             object: nil];
      magnification = DockMagnificationMake(baseCell, baseCell,
                                            MAGNIFY_CELLS * baseCell);
      magnifyPhase = 0.0;
      magnifyFraction = 0.0;
      magnifyPos = 0.0;
      magnifyArmed = NO;
      magnifyTimer = nil;
      magnifyInterval = 0.0;
      magnifyTime = 0.0;
      barRect = NSZeroRect;
                                
      dndSourceIcon = nil;
      isDragTarget = NO;
      dragdelay = 0;
      targetIndex = -1;
      targetRect = NSZeroRect;
      folderTargetIndex = -1;
    
      pbTypes = [NSArray arrayWithObjects: NSFilenamesPboardType,
			 @"DockIconPboardType",
			 nil];
      [self registerForDraggedTypes: pbTypes];

      [self setBackColor: [self backColorForStyle: style]];
      
      [self createWorkspaceIcon];

      appsdict = [defaults objectForKey: @"applications"];
      
      if (appsdict)
	{
	  NSArray *indexes = [appsdict allKeys];
	  NSMutableDictionary *updatedDict = [NSMutableDictionary dictionary];
    
	  indexes = [indexes sortedArrayUsingSelector: @selector(numericCompare:)];
    
	  for (i = 0; i < [indexes count]; i++)
	    {
	      NSNumber *index = [indexes objectAtIndex: i];
	      id appEntry = [appsdict objectForKey: index];
	      NSString *name = nil;
	      NSString *path = nil;
              
              /* Handle both old format (string) and new format (dictionary) */
              if ([appEntry isKindOfClass: [NSDictionary class]]) {
                name = [appEntry objectForKey: @"name"];
                path = [appEntry objectForKey: @"path"];
              } else if ([appEntry isKindOfClass: [NSString class]]) {
                name = [appEntry stringByDeletingPathExtension];
                path = nil;
              }
              
              /* Validate name exists */
              if (name == nil || [name length] == 0) {
                continue;
              }
              
              /* Try to get path from workspace first, then use saved path as fallback */
              if (path == nil || ![fm fileExistsAtPath: path]) {
                path = [ws fullPathForApplication: name];
              }
        
	      if (path && [fm fileExistsAtPath: path])
		{
		  NS_DURING
		    {
		      DockIcon *icon = [self addIconForApplicationAtPath: path
						        withName: name
						         atIndex: [index intValue]];
		      if (icon) {
		        [icon setDocked: YES];
		        /* Keep this entry in the updated dict */
		        [updatedDict setObject: appEntry forKey: index];
		      }
		    }
		  NS_HANDLER
		    {
		    }
		  NS_ENDHANDLER
		}
	    }
	  
	  /* Update preferences with only the valid applications */
	  if ([updatedDict count] > 0) {
	    [defaults setObject: updatedDict forKey: @"applications"];
	  } else {
	    [defaults removeObjectForKey: @"applications"];
	  }
	}

      [self loadDockedFolders];
      [self createTrashIcon];
      [self startMiniatures];

      /* Register for drag notifications */
      [[NSNotificationCenter defaultCenter] addObserver: self
                                               selector: @selector(dragMountpointStarted:)
                                                   name: @"GWDragMountpointStarted"
                                                 object: nil];
      [[NSNotificationCenter defaultCenter] addObserver: self
                                               selector: @selector(dragMountpointEnded:)
                                                   name: @"GWDragMountpointEnded"
                                                  object: nil];
     
      DockServiceStart(self);
#if HAVE_DBUS
      DockServiceDBusStart(self);
#endif

      launchRefreshTimer = [NSTimer scheduledTimerWithTimeInterval: 2.0
                                                            target: self
                                                          selector: @selector(_launchRefreshTimerFired:)
                                                          userInfo: nil
                                                           repeats: YES];
    }

  return self;  
}

- (void)createWorkspaceIcon;
{
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];	  
  NSString *wsname = [defaults stringForKey: @"GSWorkspaceApplication"];
  NSString *path;
  FSNode *node;
  DockIcon *icon;
  
  if (wsname == nil) {
    wsname = [gw gworkspaceProcessName];
  }

  path = [ws fullPathForApplication: wsname];
  if (path == nil) {
    path = [[NSBundle mainBundle] bundlePath];
  }
  node = [FSNode nodeWithPath: path];
  
  icon = [[DockIcon alloc] initForNode: node
                               appName: wsname
                              iconSize: iconSize];
  [icon setHighlightColor: backColor];
  [icon setWsIcon: YES];
  [icon setDocked: YES];
  [icon setSingleClickLaunch: singleClickLaunch];
  [icons insertObject: icon atIndex: 0];
  [self addSubview: icon];
  RELEASE (icon);
}

- (void)createTrashIcon
{
  NSString *path = [manager trashPath];
  FSNode *node = [FSNode nodeWithPath: path];
  DockIcon *icon = [[DockIcon alloc] initForNode: node
                                         appName: NSLocalizedString(@"Recycler", @"")
                                        iconSize: iconSize];

  [icon setHighlightColor: backColor];
  [icon setTrashIcon: YES];  
  [icon setSingleClickLaunch: singleClickLaunch];
  [icon setDocked: YES];                         
  [icons insertObject: icon atIndex: [icons count]];
  [self addSubview: icon];
  RELEASE (icon);
  
  [manager addWatcherForPath: path];
}

- (DockIcon *)addIconForApplicationAtPath:(NSString *)path
                                 withName:(NSString *)name
                                  atIndex:(NSInteger)index
{
  if (path == nil || [path length] == 0) {
    return nil;
  }
  
  if ([fm fileExistsAtPath: path]) {
    FSNode *node = [FSNode nodeWithPath: path];
    
    if (node == nil) {
      return nil;
    }
    
    if ([node isApplication]) {
      int icnindex;
      DockIcon *icon = [[DockIcon alloc] initForNode: node
                                             appName: name
                                            iconSize: iconSize];
      
      if (icon == nil) {
        return nil;
      }

      /* Creating the icon can wait on Distributed Objects, and while it
       * waits the run loop delivers other launch notifications for the same
       * application, which add its icon.  Inserting this one as well left a
       * second icon that bounced forever, since the launch only ever
       * completed on the other one. */
      DockIcon *existing = [self iconForApplicationPath: path name: name];
      if (existing != nil) {
        RELEASE (icon);
        return existing;
      }

      /* Applications stay before the divider, whatever index they are
       * given: past it are the folders and the Trash. */
      if (index == -1) {
        icnindex = [self firstDocumentIndex];
      } else {
        icnindex = (index < [icons count]) ? (index + 1) : [icons count];
        icnindex = MIN (icnindex, [self firstDocumentIndex]);
      }

      [icon setHighlightColor: backColor];
      [icons insertObject: icon atIndex: icnindex];
      [icon setSingleClickLaunch: singleClickLaunch];
      [self addSubview: icon];
      [self growIn: icon];
      RELEASE (icon);
      
      [manager addWatcherForPath: [node path]];
      
      return icon;
    }
  }
  
  return nil;
}

/* Where the section of folders and the Trash begins. */
- (NSUInteger)firstDocumentIndex
{
  NSUInteger i;

  for (i = 0; i < [icons count]; i++)
    {
      DockIcon *icon = [icons objectAtIndex: i];

      if ([icon isFolderIcon] || [icon isTrashIcon])
        return i;
    }

  return [icons count];
}

- (NSUInteger)trashIndex
{
  NSUInteger i = [icons indexOfObjectIdenticalTo: [self trashIcon]];

  return (i == NSNotFound) ? [icons count] : i;
}

- (DockIcon *)folderIconForPath:(NSString *)path
{
  NSUInteger i;

  for (i = 0; i < [icons count]; i++)
    {
      DockIcon *icon = [icons objectAtIndex: i];

      if ([icon isFolderIcon] && [[icon path] isEqual: path])
        return icon;
    }

  return nil;
}

- (DockIcon *)addFolderIconAtPath:(NSString *)path
                          atIndex:(NSUInteger)index
{
  FSNode *node = [FSNode nodeWithPath: path];
  NSUInteger first = [self firstDocumentIndex];
  NSUInteger last = [self trashIndex];
  DockIcon *icon;

  if (node == nil || [node isValid] == NO
      || [node isDirectory] == NO || [node isPackage])
    return nil;

  /* The name as it is, extension and all: it is not an application's. */
  icon = [[DockIcon alloc] initForNode: node
                               appName: [node name]
                              iconSize: iconSize];
  if (icon == nil)
    return nil;

  index = MAX (first, MIN (index, last));

  [icon setHighlightColor: backColor];
  [icon setSingleClickLaunch: singleClickLaunch];
  [icon setDocked: YES];
  [icons insertObject: icon atIndex: index];
  [self addSubview: icon];
  [self growIn: icon];
  RELEASE (icon);

  /* Told when the folder is deleted or moved away, like an application. */
  [manager addWatcherForPath: path];

  return icon;
}

- (void)loadDockedFolders
{
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  NSArray *paths = [defaults arrayForKey: @"folders"];
  NSDictionary *stacks = [defaults dictionaryForKey: @"folderstacks"];
  NSUInteger i;

  for (i = 0; i < [paths count]; i++)
    {
      NSString *path = [paths objectAtIndex: i];
      NSDictionary *stack;
      DockIcon *icon;

      if ([path isKindOfClass: [NSString class]] == NO
          || [self folderIconForPath: path] != nil)
        continue;

      icon = [self addFolderIconAtPath: path atIndex: [icons count]];
      stack = [stacks objectForKey: path];
      if (icon != nil && [stack isKindOfClass: [NSDictionary class]])
        {
          [icon setStackViewStyle: [[stack objectForKey: @"view"] intValue]];
          [icon setStackSort: [[stack objectForKey: @"sort"] intValue]];
        }
    }
}

- (void)addDraggedIcon:(NSData *)icondata
               atIndex:(NSInteger)index
{
  NSDictionary *dict = [NSUnarchiver unarchiveObjectWithData: icondata];
  NSString *name = [dict objectForKey: @"name"];
  NSString *path = [dict objectForKey: @"path"];
  DockIcon *icon = [self addIconForApplicationAtPath: path 
                                            withName: name 
                                             atIndex: index];

  [icon setDocked: [[dict objectForKey: @"docked"] boolValue]];
  [icon setLaunched: [[dict objectForKey: @"launched"] boolValue]];
  [icon setHidden: [[dict objectForKey: @"hidden"] boolValue]];
}

- (void)removeIcon:(DockIcon *)icon
{
  if (icon == nil) return;
  /* Hold a strong reference for the whole removal.  An app-termination DO
   * notification can otherwise arrive while the icon is being torn down and
   * the object be deallocated under us (use-after-free in objc_msgSend - the
   * Workspace crash that made menu_follows_app/window_placement flaky). */
  [icon retain];
  /* Idempotency: a duplicate app-terminated: (e.g. both the NSTask-exit and
   * the DO-invalidation paths) must not re-remove an icon already gone. */
  if ([icons indexOfObjectIdenticalTo: icon] == NSNotFound) {
    [icon release];
    return;
  }
  [manager removeWatcherForPath: [[icon node] path]];
  [DockStack closeForIcon: icon];
  
  if ([icon superview]) {
    [icon removeFromSuperview];
  }
  if ([icon isLaunched]) {
    [icon setLaunched: NO];
  }
  [icons removeObject: icon];
  [self tile];
  
  /* Persist the removal immediately */
  [self saveDockConfiguration];
  [icon release];
}

- (DockIcon *)iconForApplicationPath:(NSString *)path
{
  NSUInteger i;

  for (i = 0; i < [icons count]; i++) {
    DockIcon *icon = [icons objectAtIndex: i];

    /* A kept folder is never an application, whatever it is called. */
    if ([icon isFolderIcon]) {
      continue;
    }
    if ([[icon path] isEqual: path]) {
      return icon;
    }
    if ([[[icon path] stringByResolvingSymlinksInPath] isEqual: path]) {
      return icon;
    }
  }

  return nil;
}

- (DockIcon *)iconForApplicationName:(NSString *)name
{
  NSUInteger i;

  for (i = 0; i < [icons count]; i++) {
    DockIcon *icon = [icons objectAtIndex: i];

    if ([icon isFolderIcon] == NO && [[icon appName] isEqual: name]) {
      return icon;
    }
  }

  return nil;
}

- (DockIcon *)iconForApplicationPath:(NSString *)path
                                name:(NSString *)name
{
  DockIcon *icon = (path != nil) ? [self iconForApplicationPath: path] : nil;

  if (icon == nil && name != nil) {
    icon = [self iconForApplicationName: name];
  }
  return icon;
}

- (void)setAppIsX11Only:(BOOL)value
                forPath:(NSString *)path
                   name:(NSString *)name
{
  [[self iconForApplicationPath: path name: name] setIsX11OnlyApp: value];
}

- (DockIcon *)workspaceAppIcon
{
  NSUInteger i;
  
  for (i = 0; i < [icons count]; i++) {
    DockIcon *icon = [icons objectAtIndex: i];
    
    if ([icon isWsIcon]) {
      return icon;
    }
  }
  
  return nil;
}

- (DockIcon *)trashIcon
{
  NSUInteger i;
  
  for (i = 0; i < [icons count]; i++) {
    DockIcon *icon = [icons objectAtIndex: i];
    
    if ([icon isTrashIcon]) {
      return icon;
    }
  }
  
  return nil;
}

/* AppKit screen coordinates (origin bottom-left) - the same convention the
 * icon/list/browser views' -flightSourcesForSelectedReps use for their own
 * rects, so a flight's start and end rects are directly comparable. */
- (NSRect)trashIconScreenRect
{
  DockIcon *icon = [self trashIcon];
  NSRect rectInWindow;

  if (icon == nil || [icon window] == nil)
    return NSZeroRect;

  rectInWindow = [icon convertRect: [icon bounds] toView: nil];
  return [[icon window] convertRectToScreen: rectInWindow];
}

- (DockIcon *)iconContainingPoint:(NSPoint)p
{
  NSUInteger i;
  
  for (i = 0; i < [icons count]; i++) {
    DockIcon *icon = [icons objectAtIndex: i];
    NSRect r = [icon frame];
    
    if (NSPointInRect(p, NSInsetRect(r, 0.0, 2.0))) {
      return icon;
    }
  }
  
  return nil;
}

- (void)setDndSourceIcon:(DockIcon *)icon
{
  dndSourceIcon = icon;
}

/* Wherever the drag of one of my icons ended - back on the Dock, on the
 * desktop, on the Trash or out on nothing - the icon stays where the Dock
 * has it: an item leaves the Dock only by "Remove from Dock" in its menu,
 * because a drag that slips over the edge of the Dock must never cost the
 * user an item. */
- (void)iconDragEnded:(DockIcon *)icon
{
  [icon setIsDndSourceIcon: NO];
  [self setDndSourceIcon: nil];
  [self tile];
  /* The drag may have moved the icon along the Dock; saved now, a new
   * order outlives a Workspace that is killed rather than quit. */
  [self saveDockConfiguration];
}

- (void)appWillLaunch:(NSString *)appPath
              appName:(NSString *)appName
{
  [self appWillLaunch: appPath appName: appName pid: 0];
}

- (void)appWillLaunch:(NSString *)appPath
              appName:(NSString *)appName
                  pid:(pid_t)pid
{
  if (appName == nil) return;
  if ([appName isEqual: [gw gworkspaceProcessName]] == NO) {
    /* Honor GSSuppressAppIcon — skip apps that declare they should not
     * appear in the Dock (e.g. WindowManager). */
    NSBundle *bundle = [NSBundle bundleWithPath: appPath];
    if ([[bundle objectForInfoDictionaryKey: @"GSSuppressAppIcon"] boolValue]) {
      DockIcon *icon = [self iconForApplicationPath: appPath];
      if (icon) {
        [self removeIcon: icon];
      }
      return;
    }

    DockIcon *icon = [self iconForApplicationPath: appPath name: appName];

    if (icon == nil) {
      icon = [self addIconForApplicationAtPath: appPath
                                      withName: appName
                                       atIndex: -1];
    }
    
    if (icon && pid > 0) {
      [icon setAppPID: pid];
      [self updateIconGeometryForDockIcon: icon];
    }
  
    [self tile];
    if (icon && ([icon isLaunched] == NO)) {
      [icon animateLaunch];
    }
  }
}

- (void)appDidLaunch:(NSString *)appPath
             appName:(NSString *)appName
{
  [self appDidLaunch: appPath appName: appName pid: 0];
}

- (void)appDidLaunch:(NSString *)appPath
             appName:(NSString *)appName
                 pid:(pid_t)pid
{
  if (appName == nil) {
    return;
  }
  if ([appName isEqual: [gw gworkspaceProcessName]] == NO) {
    /* Honor GSSuppressAppIcon — skip apps that declare they should not
     * appear in the Dock (e.g. WindowManager). */
    NSBundle *bundle = [NSBundle bundleWithPath: appPath];
    if ([[bundle objectForInfoDictionaryKey: @"GSSuppressAppIcon"] boolValue]) {
      DockIcon *icon = [self iconForApplicationPath: appPath];
      if (icon) {
        [self removeIcon: icon];
      }
      return;
    }

    DockIcon *icon = [self iconForApplicationPath: appPath name: appName];

    if (icon == nil) {
      icon = [self addIconForApplicationAtPath: appPath
                                      withName: appName
                                       atIndex: -1];
      [self tile];
    }
    
    if (icon) {
      if (pid > 0) {
        [icon setAppPID: pid];
        [self updateIconGeometryForDockIcon: icon];
      }
      [icon setLaunched: YES];
    }
  }
}

- (DockIcon *)iconForApplicationPID:(pid_t)pid
{
  NSUInteger i;
  
  if (pid <= 0) return nil;
  
  for (i = 0; i < [icons count]; i++) {
    DockIcon *icon = [icons objectAtIndex: i];
    
    if ([icon appPID] == pid) {
      return icon;
    }
  }
  
  return nil;
}

- (void)appTerminated:(NSString *)appPath
             appName:(NSString *)appName
{
  if (appName == nil) return;
  if ([appName isEqual: [gw gworkspaceProcessName]] == NO) {
    DockIcon *icon = [self iconForApplicationPath: appPath name: appName];

    if (icon) {
      [icon setAppPID: 0]; /* Clear PID on termination */
      if (([icon isDocked] == NO) && ([icon isSpecialIcon] == NO)) {
        [self removeIcon: icon];
      } else {
        [icon setAppHidden: NO];
        [icon setLaunched: NO];
      }
    }
  }
}

- (void)appDidHide:(NSString *)appPath
          appName:(NSString *)appName
{
  if (appName == nil) return;
  if ([appName isEqual: [gw gworkspaceProcessName]] == NO) {
    DockIcon *icon = [self iconForApplicationPath: appPath];

    if (icon) {
      [icon setAppHidden: YES];
    }
  }
}

- (void)appDidUnhide:(NSString *)appPath
            appName:(NSString *)appName
{
  if (appName == nil) return;
  if ([appName isEqual: [gw gworkspaceProcessName]] == NO) {
    DockIcon *icon = [self iconForApplicationPath: appPath];

    if (icon) {
      [icon setAppHidden: NO];
    }
  }
}

#pragma mark - separator menu

/* The line between the applications and the folders has a menu of the
 * Dock settings, which the empty bar around it does not. */
- (void)rightMouseDown:(NSEvent *)theEvent
{
  NSPoint p = [self convertPoint: [theEvent locationInWindow] fromView: nil];

  if (NSPointInRect(p, dividerRect) == NO)
    {
      [super rightMouseDown: theEvent];
      return;
    }
  [self popUpSeparatorMenu: [self separatorMenu] withEvent: theEvent];
}

/* A context menu opens at the pointer, and against the screen edge the
 * Dock sits on it is pushed back over the pointer: the item under it was
 * then chosen by merely releasing the button of a short click.  So the
 * menu is placed beside the bar instead, towards the middle of the screen,
 * clear of the pointer, the way the theme's own context menus are shown
 * otherwise (display transient, track, close). */
- (void)popUpSeparatorMenu:(NSMenu *)menu withEvent:(NSEvent *)theEvent
{
  NSMenuView *menuView = [menu menuRepresentation];
  NSWindow *menuWindow;
  NSRect line, frame, screen;
  NSPoint origin;

  [menu displayTransient];
  menuWindow = [menuView window];
  frame = [menuWindow frame];
  screen = [[[self window] screen] frame];
  line = [[self window] convertRectToScreen:
                          [self convertRect: dividerRect toView: nil]];

  switch (position)
    {
      case DockPositionLeft:
        origin = NSMakePoint(NSMaxX(line) + SEPARATOR_MENU_GAP,
                             NSMidY(line) - NSHeight(frame) / 2);
        break;
      case DockPositionRight:
        origin = NSMakePoint(NSMinX(line) - SEPARATOR_MENU_GAP
                               - NSWidth(frame),
                             NSMidY(line) - NSHeight(frame) / 2);
        break;
      default:
        origin = NSMakePoint(NSMidX(line) - NSWidth(frame) / 2,
                             NSMaxY(line) + SEPARATOR_MENU_GAP);
        break;
    }
  origin.x = MAX(NSMinX(screen), MIN(origin.x, NSMaxX(screen) - NSWidth(frame)));
  origin.y = MAX(NSMinY(screen), MIN(origin.y, NSMaxY(screen) - NSHeight(frame)));
  [menuWindow setFrameOrigin: origin];

  [menuView mouseDown: theEvent];
  [menu closeTransient];
}

- (DockSeparatorSettings)separatorSettings
{
  DockSeparatorSettings s;

  s.magnification = magnifyEnabled;
  s.position = position;
  return s;
}

static NSMenu *
separatorMenuFromEntries(NSArray *entries, NSString *title, id target)
{
  NSMenu *menu = AUTORELEASE ([[NSMenu alloc] initWithTitle: title]);
  NSEnumerator *e = [entries objectEnumerator];
  DockSeparatorMenuEntry *entry;

  /* The checkmarks come from the entries, not from validation. */
  [menu setAutoenablesItems: NO];
  while ((entry = [e nextObject]) != nil)
    {
      NSMenuItem *item;

      if ([entry isSeparator])
        {
          [menu addItem: [NSMenuItem separatorItem]];
          continue;
        }
      item = AUTORELEASE ([[NSMenuItem alloc] initWithTitle: [entry title]
                                                     action: NULL
                                              keyEquivalent: @""]);
      if ([entry submenu])
        {
          [item setSubmenu: separatorMenuFromEntries([entry submenu],
                                                     [entry title], target)];
        }
      else
        {
          [item setTarget: target];
          [item setAction: @selector(separatorMenuAction:)];
          [item setTag: [entry tag]];
          [item setState: [entry isChecked] ? NSOnState : NSOffState];
        }
      [menu addItem: item];
    }
  return menu;
}

- (NSMenu *)separatorMenu
{
  return separatorMenuFromEntries(
           DockSeparatorMenuEntries([self separatorSettings]), @"Dock", self);
}

- (void)separatorMenuAction:(id)sender
{
  DockSeparatorSettings now = [self separatorSettings];
  DockSeparatorSettings next;

  if (DockSeparatorChoiceOpensPreferences([sender tag]))
    {
      [gw showDockPreferences: self];
      return;
    }
  next = DockSeparatorSettingsAfterChoice(now, [sender tag]);
  /* Through the desktop manager, as the preferences do, so that the
   * defaults and an open preferences window follow. */
  if (next.magnification != now.magnification)
    [manager changeDockMagnification: next.magnification];
  if (next.position != now.position)
    [manager changeDockPosition: next.position];
}

- (void)iconMenuAction:(id)sender
{
  NSString *title = [(NSMenuItem *)sender title];
  id representedObject = [(NSMenuItem *)sender representedObject];
  
  if ([title isEqual: NSLocalizedString(@"Show In File Viewer", @"")]) {
    NSString *path = representedObject;
    NSString *basePath = [path stringByDeletingLastPathComponent];
  
    [gw selectFile: path inFileViewerRootedAtPath: basePath];

  } else if ([title isEqual: NSLocalizedString(@"Open", @"")]) {
    [gw newViewerAtPath: representedObject];
  
  } else if ([title isEqual: NSLocalizedString(@"Keep in Dock", @"")]) {
    DockIcon *icon = (DockIcon *)representedObject;
    [icon setDocked: YES];
    [self saveDockConfiguration];
    [self tile];
    
  } else if ([title isEqual: NSLocalizedString(@"Remove from Dock", @"")]) {
    DockIcon *icon = (DockIcon *)representedObject;
    [icon setDocked: NO];
    /* Save immediately - remove from plist right away */
    [self saveDockConfiguration];
    /* Only remove the icon if it's NOT currently showing a dot (not running) */
    if (([icon isLaunched] == NO) && ([icon isSpecialIcon] == NO)) {
      [self removeIcon: icon];
    } else {
      [self tile];
    }
    
  } else {
    GWLaunchedApp *app = (GWLaunchedApp *)representedObject;
  
    if ([app isRunning] == NO) {
      /* terminated while the icon menu is open */
      return;
    }
  
    if ([title isEqual: NSLocalizedString(@"Hide", @"")]) {
      [app hideApplication];
    } else if ([title isEqual: NSLocalizedString(@"Unhide", @"")]) {
      [app unhideApplication];
    } else if ([title isEqual: NSLocalizedString(@"Bring to Front", @"")]) {
      if ([app isHidden]) {
        [app unhideApplication];
      }
      [app activateApplication];
    } else if ([title isEqual: NSLocalizedString(@"Quit", @"")]) {
      [app terminateApplication];
    }  
  }
}

- (void)setSingleClickLaunch:(BOOL)value
{
  NSUInteger i;

  singleClickLaunch = value;
  for (i = 0; i < [icons count]; i++)
    {
      DockIcon *icon = [icons objectAtIndex: i];
      [icon setSingleClickLaunch: singleClickLaunch];
    }
}

- (void)setPosition:(DockPosition)pos
{
  position = pos;
  [self tile];
}

- (DockPosition)position
{
  return position;
}

/* The colour the icons' highlight is derived from (see -setBackColor:),
 * and the fill of the Classic bar. */
- (NSColor *)backColorForStyle:(DockStyle)s
{
  if (s == DockStyleModern)
    return [[NSColor grayColor] colorWithAlphaComponent: 0.33];
  return [NSColor grayColor];
}

- (void)setStyle:(DockStyle)s
{
  if (style == s)
    return;

  /* Assigned first: -setBackColor: lays the Dock out again, and the
   * layout and the redraw it asks for must already see the new style. */
  style = s;
  [self setBackColor: [self backColorForStyle: s]];
  [self tile];
  /* Every icon draws its highlight from the new colour: redraw the whole
   * window now rather than when something else next touches it. */
  [self setNeedsDisplay: YES];
  [[self window] display];
}

- (DockStyle)style
{
  return style;
}

- (void)setBackColor:(NSColor *)color
{
  NSColor *hlgtcolor = [color highlightWithLevel: 0.2];
  int i;
  
  for (i = 0; i < [icons count]; i++) {
    [[icons objectAtIndex: i] setHighlightColor: hlgtcolor];
  }
  
  ASSIGN (backColor, hlgtcolor);
  if ([self superview]) {
    [self tile];
  }
}

/* The Dock lays out along one axis: from the left when it is at the bottom
 * of the screen, from the top when it is at a side.  This turns a span
 * along that axis into a tile of the given thickness, kept against the edge
 * of the screen the Dock sits on so that magnified icons grow away from it. */
- (NSRect)rectForSpanStart:(CGFloat)start
                    length:(CGFloat)length
                 thickness:(CGFloat)thickness
{
  NSRect bounds = [self bounds];

  if (position == DockPositionBottom)
    return NSMakeRect(start, 0, length, thickness);

  if (position == DockPositionLeft)
    return NSMakeRect(0, bounds.size.height - start - length,
                      thickness, length);

  return NSMakeRect(bounds.size.width - thickness,
                    bounds.size.height - start - length,
                    thickness, length);
}

/* Places the icons, the line between the sections and the gaps a drag opens
 * one after another along the Dock, and works out how far the bar itself
 * reaches once the icons around the pointer have pushed it apart. */
- (void)layoutIcons
{
  /* As much of the effect as is showing; at rest this spreads nothing and
   * every tile is laid out where it lies. */
  DockMagnification shown = DockMagnificationScale(magnification,
                                                   magnifyFraction);
  NSUInteger docs = [self firstDocumentIndex];
  BOOL divided = (docs > 0) && (docs < [icons count]);
  CGFloat dividerLength = divided ? DIVIDER_SIZE : 0;
  /* Armed, the bar lies in the middle of the room kept for the whole
   * effect, so that no tile ever needs more of it than there is. */
  CGFloat lead = [self keepsMagnificationRoom] ? magnification.spread : 0.0;
  CGFloat pos = lead + DockInsertionLead([self missingLength]);
  CGFloat barStart, barEnd, start, size, cell;
  NSUInteger trash = [self trashIndex];
  NSUInteger i;

  dividerRect = NSZeroRect;
  folderGapRect = NSZeroRect;

  DockMagnificationSpan(shown, magnifyPos, pos, 0, &barStart, &size);

  for (i = 0; i < [icons count]; i++)
    {
      DockIcon *icon = [icons objectAtIndex: i];

      if (divided && (i == docs))
        {
          DockMagnificationSpan(shown, magnifyPos, pos, dividerLength,
                                &start, &size);
          dividerRect = [self rectForSpanStart: start
                                        length: size
                                     thickness: baseCell];
          pos += dividerLength;
        }

      if (i == trash)
        [self layoutMiniaturesFrom: &pos magnified: shown];

      if ((NSInteger)i == folderTargetIndex)
        {
          DockMagnificationSpan(shown, magnifyPos, pos, baseCell,
                                &start, &size);
          folderGapRect = [self rectForSpanStart: start
                                          length: size
                                       thickness: size];
          pos += baseCell;
        }

      cell = baseCell * [self presenceOf: icon];
      DockMagnificationSpan(shown, magnifyPos, pos, cell, &start, &size);
      /* A growing icon is drawn at the size of its cell, like a magnified
       * one, instead of at its own size cut off by the cell. */
      [icon setMagnifiedIconSize:
              ((magnifyFraction > 0.0 || cell < baseCell)
               ? (iconSize * size / baseCell) : 0.0)
                           frame: [self rectForSpanStart: start
                                                  length: size
                                               thickness: size]];
      pos += cell;

      if ((targetIndex != -1) && ((NSInteger)i == targetIndex))
        pos += baseCell;
    }
  if (trash >= [icons count])
    [self layoutMiniaturesFrom: &pos magnified: shown];

  /* The bar runs from where the first tile begins to where the last one
   * ends, so it grows with the icons instead of leaving them hanging over
   * its ends. */
  DockMagnificationSpan(shown, magnifyPos, pos, 0, &barEnd, &size);
  barRect = [self rectForSpanStart: barStart
                            length: barEnd - barStart
                         thickness: baseCell];

  [self setNeedsDisplay: YES];
  /* The window manager paints each miniature where its tile is now, so it
   * follows the magnification too. */
  [self placeMiniatures];
}

- (void)tile
{
  NSView *view = [self superview];
  /* The Dock stays on the primary monitor, with the menu bar, and moves
   * when another monitor becomes the primary. */
  NSRect scrrect = [GWDesktopWindow primaryMonitorFrame];
  int oldIcnSize = iconSize;
  /* The length of the screen along the Dock: its width for a Dock at the
   * bottom, its height for one at the side. */
  CGFloat maxLength = ((position == DockPositionBottom)
                       ? scrrect.size.width : scrrect.size.height)
                      * MAX_DOCK_SCREEN_SHARE;
  NSRect rect = NSZeroRect;
  NSUInteger i;
  NSUInteger docs = [self firstDocumentIndex];
  /* Only a Dock with something on both sides is divided. */
  BOOL divided = (docs > 0) && (docs < [icons count]);
  CGFloat dividerLength = divided ? DIVIDER_SIZE : 0;
  /* The icons, and the gaps opened where a dragged item would go. */
  CGFloat slots = [icons count] + [miniatureTiles count]
                                + ((targetIndex != -1) ? 1 : 0)
                                + ((folderTargetIndex != -1) ? 1 : 0);
  CGFloat sf = _dockScaleFactor();
  CGFloat cell, scaledCell, barLength, viewLength, viewThickness, screenLength;
  CGFloat large;
  BOOL inOwnDockWindow;

  iconSize = MAX_ICN_SIZE;

  /* Compute unscaled cell size (used for icon subview layout inside the view,
   * where the backend's HiDPI transform is already active). */
  cell = ceil(iconSize / 3 * 4);

  /* Use SCALED cell for the dock window frame (screen pixel coordinates). */
  scaledCell = cell * sf;

  while ((slots * scaledCell + dividerLength * sf) > maxLength) {
    iconSize -= ICN_INCR;
    cell = ceil(iconSize / 3 * 4);
    scaledCell = cell * sf;

    if (iconSize <= MIN_ICN_SIZE) {
      break;
    }
  }

  baseCell = cell;
  barLength = slots * cell + dividerLength;

  /* The tiles grow along the curve of the expired patent US7434177, over an
   * effect region a few tiles wide to either side of the pointer, and only
   * as far apart as the screen beside the bar allows. */
  screenLength = ((position == DockPositionBottom)
                  ? scrrect.size.width : scrrect.size.height) / sf;
  /* An icon larger than the tile it sits in is what makes the effect; below
   * that there is nothing to show, and the largest is kept within reach of
   * the sizes the icons are drawn at. */
  large = MIN(largeIconSize, MAX_LARGE_ICN_SIZE);
  magnification = DockMagnificationMake(cell,
                                        magnifyEnabled
                                          ? (cell * large / iconSize) : cell,
                                        MAGNIFY_CELLS * cell);
  /* The bar keeps the same distance from the ends of the screen that it is
   * laid out with, magnified or not. */
  magnification = DockMagnificationFit(magnification,
                                       screenLength - 2 * cell - barLength);

  /* With magnification on, the Dock keeps the room the icons can grow
   * into all the time: as tall as the largest tile, and long enough for
   * the spread to either side.  Resizing the window when the pointer
   * comes and goes made the bar flicker: Workspace drew the new layout
   * before the window manager had moved the window, so for a frame the
   * bar and the miniatures showed shifted.  Outside the bar the window
   * is transparent and, at rest, takes no input (-updateInputShape). */
  viewLength = [self keepsMagnificationRoom]
    ? (barLength + 2 * magnification.spread) : barLength;
  viewThickness = [self keepsMagnificationRoom]
    ? magnification.magnifiedSize : cell;

  if (position == DockPositionBottom)
  {
    rect.size.width = viewLength * sf;
    rect.size.height = viewThickness * sf;
  }
  else
  {
    rect.size.width = viewThickness * sf;
    rect.size.height = viewLength * sf;
  }

  // Offset by the primary screen's origin so the dock lands on the correct
  // monitor when the desktop window spans the full virtual desktop.
  CGFloat scrOriginX = scrrect.origin.x;
  CGFloat scrOriginY = scrrect.origin.y;

  if (position == DockPositionBottom)
    {
      rect.origin.x = scrOriginX + ceil((scrrect.size.width - rect.size.width) / 2);
      rect.origin.y = scrOriginY;
    }
  else if (position == DockPositionLeft)
    {
      rect.origin.x = scrOriginX;
      rect.origin.y = scrOriginY + ceil((scrrect.size.height - rect.size.height) / 2);
    }
  else // DockPositionRight
    {
      rect.origin.x = scrOriginX + scrrect.size.width - rect.size.width;
      rect.origin.y = scrOriginY + ceil((scrrect.size.height - rect.size.height) / 2);
    }

  
  /*
   * When the dock lives in its own GWDockWindow, resize the window to the
   * computed screen-coordinate rect instead of setting this view's frame
   * (the window's content view is expected to stay at {0,0} within the
   * window content area).
   */
  inOwnDockWindow = [[self window] isKindOfClass: [GWDockWindow class]];

  if (inOwnDockWindow)
    {
      if (NSEqualRects(rect, [[self window] frame]) == NO)
        [[self window] setFrame: rect display: YES];
      [self setNeedsDisplay: YES];
    }
  else
    {
      if (view)
        {
          [view setNeedsDisplayInRect: [self frame]];
        }
      [self setFrame: rect];
    }

  /* Icon image size stays unscaled (48pt at most); only the pointer
   * magnifies it. */
  if (oldIcnSize != iconSize)
    {
      for (i = 0; i < [icons count]; i++)
        [[icons objectAtIndex: i] setIconSize: iconSize];
    }

  [self layoutIcons];

  if (view && (inOwnDockWindow == NO)) {
    [view setNeedsDisplayInRect: [self frame]];
  }

  [self updateIconGeometries];
  [self updateInputShape];
}

/* The icon images load lazily, a moment after the icons exist.  A Dock put on
 * the screen before that shows its bar with empty places where the icons
 * come a few frames later. */
- (void)decorateIcons
{
  NSUInteger i;

  for (i = 0; i < [icons count]; i++)
    [[icons objectAtIndex: i] decorate];
}

- (NSRect)barFrame
{
  NSRect wframe;
  CGFloat sf;

  if (([self window] == nil) || NSIsEmptyRect(barRect))
    return NSZeroRect;

  /* The Dock places its icons in unscaled points and sizes its window in
   * screen pixels, so the bar is converted the same way. */
  wframe = [[self window] frame];
  sf = _dockScaleFactor();

  return NSMakeRect(wframe.origin.x + barRect.origin.x * sf,
                    wframe.origin.y + barRect.origin.y * sf,
                    barRect.size.width * sf,
                    barRect.size.height * sf);
}

- (NSRect)x11IconRectForDockIcon:(DockIcon *)icon
{
  return [self x11RectForRect: [icon bounds] inView: icon];
}


- (void)updateIconGeometryForDockIcon:(DockIcon *)icon
{
  if (!icon) return;

  pid_t pid = [icon appPID];
  NSRect x11Rect = [self x11IconRectForDockIcon: icon];
  if (NSEqualRects(x11Rect, NSZeroRect)) return;

  GWX11WindowManager *wm = [GWX11WindowManager sharedManager];
  if (pid > 0) {
    [wm setIconGeometry: x11Rect forPID: pid];
  } else if ([icon appName] && [[icon appName] length] > 0) {
    [wm setIconGeometry: x11Rect
         forApplication: GWX11OwnershipForApplication([icon appName],
                                                      [[icon node] path], 0)];
  }
}

- (void)updateIconGeometries
{
  NSUInteger i;
  for (i = 0; i < [icons count]; i++) {
    DockIcon *icon = [icons objectAtIndex: i];
    if ([icon isSpecialIcon]) continue;
    if ([icon appPID] <= 0) continue;
    [self updateIconGeometryForDockIcon: icon];
  }
}

/* Applications by their place in the Dock, as they have always been kept;
 * folders in their own list, in order. */
- (NSDictionary *)dockedApplicationEntries
{
  NSMutableDictionary *dict = [NSMutableDictionary dictionary];
  NSUInteger i;

  for (i = 0; i < [icons count]; i++)
    {
      DockIcon *icon = [icons objectAtIndex: i];

      if ([icon isApplicationIcon] && [icon isDocked])
	{
	  /* Save both name and path so non-GNUstep apps can be restored */
	  NSMutableDictionary *appEntry = [NSMutableDictionary dictionary];
	  [appEntry setObject: [icon appName] forKey: @"name"];
	  [appEntry setObject: [[icon node] path] forKey: @"path"];
	  [dict setObject: appEntry forKey: [[NSNumber numberWithInt: i] stringValue]];
	}
    }

  return dict;
}

- (NSArray *)dockedFolderPaths
{
  NSMutableArray *paths = [NSMutableArray array];
  NSUInteger i;

  for (i = 0; i < [icons count]; i++)
    {
      DockIcon *icon = [icons objectAtIndex: i];

      if ([icon isFolderIcon] && [icon isDocked])
        [paths addObject: [icon path]];
    }

  return paths;
}

/* How each kept folder shows its stack, by path; beside "folders", which
 * keeps the plain list of paths it always had. */
- (NSDictionary *)dockedFolderStacks
{
  NSMutableDictionary *stacks = [NSMutableDictionary dictionary];
  NSUInteger i;

  for (i = 0; i < [icons count]; i++)
    {
      DockIcon *icon = [icons objectAtIndex: i];

      if ([icon isFolderIcon] && [icon isDocked])
        {
          [stacks setObject: [NSDictionary dictionaryWithObjectsAndKeys:
                               [NSNumber numberWithInt: [icon stackViewStyle]], @"view",
                               [NSNumber numberWithInt: [icon stackSort]], @"sort", nil]
                     forKey: [icon path]];
        }
    }

  return stacks;
}

- (void)saveDockConfiguration
{
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];	

  [defaults setObject: [self dockedApplicationEntries] forKey: @"applications"];
  [defaults setObject: [self dockedFolderPaths] forKey: @"folders"];
  [defaults setObject: [self dockedFolderStacks] forKey: @"folderstacks"];
  [defaults synchronize];
}

- (void)updateDefaults
{
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];	
  NSUInteger i;  

  [defaults setBool: singleClickLaunch forKey: @"singleclicklaunch"];
  /* The magnification settings are not written back: the Dock never changes
   * them itself, and saving them over what is on disk would undo a
   * "defaults write" the moment the Dock is next shut down. */
  [defaults removeObjectForKey: @"dockmagnifiedsize"];
  [defaults setObject: [self dockedApplicationEntries] forKey: @"applications"];
  [defaults setObject: [self dockedFolderPaths] forKey: @"folders"];
  [defaults setObject: [self dockedFolderStacks] forKey: @"folderstacks"];

  for (i = 0; i < [icons count]; i++)
    {
      DockIcon *icon = [icons objectAtIndex: i];    

      if (([icon isSpecialIcon] == NO) && [icon isDocked])
	{
	  [manager removeWatcherForPath: [[icon node] path]];
	}

      [icon setSingleClickLaunch: singleClickLaunch];
    }

  [manager removeWatcherForPath: [manager trashPath]];
}

- (void)checkRemovedApp:(id)sender
{
  DockIcon *icon = (DockIcon *)[sender userInfo];
  
  if ([[icon node] isValid] == NO) {
    [self removeIcon: icon];
  }
}

#pragma mark - magnification

- (BOOL)magnificationEnabledDefault
{
  id defEntry = [[NSUserDefaults standardUserDefaults]
                  objectForKey: @"dockmagnification"];

  return (defEntry == nil) ? YES : [defEntry boolValue];
}

- (CGFloat)largeIconSizeDefault
{
  id defEntry = [[NSUserDefaults standardUserDefaults]
                  objectForKey: @"docklargesize"];

  return (defEntry == nil) ? LARGE_ICN_SIZE : [defEntry floatValue];
}

- (void)magnificationDefaultsDidChange:(NSNotification *)notif
{
  [self setMagnificationEnabled: [self magnificationEnabledDefault]];
  [self setLargeIconSize: [self largeIconSizeDefault]];
}

- (void)setMagnificationEnabled:(BOOL)value
{
  if (value == magnifyEnabled)
    return;

  magnifyEnabled = value;
  magnifyPhase = 0.0;
  magnifyFraction = 0.0;
  magnifyArmed = NO;
  [self tile];
  [self setMagnificationTracking: ([self window] != nil)];
}

- (BOOL)isMagnificationEnabled
{
  return magnifyEnabled;
}

- (void)setLargeIconSize:(CGFloat)size
{
  if (size == largeIconSize)
    return;

  largeIconSize = size;
  magnifyPhase = 0.0;
  magnifyFraction = 0.0;
  magnifyArmed = NO;
  /* Laying the Dock out again works out how far the new size can go. */
  [self tile];
}

- (CGFloat)largeIconSize
{
  return largeIconSize;
}

/* How long the Dock can wait before looking at the pointer again: the pure
 * rule lives in Dock.h as DockMagnifyPollInterval() so it can be tested
 * without a Dock; this just supplies the one piece of state the rule needs
 * that is not already a parameter. */
- (NSTimeInterval)magnifyIntervalForDistance:(CGFloat)distance
                                        near:(CGFloat)nearDistance
{
  return DockMagnifyPollInterval(distance, nearDistance, magnifyArmed);
}

- (void)setMagnifyInterval:(NSTimeInterval)interval
{
  NSRunLoop *loop = [NSRunLoop currentRunLoop];

  /* Putting up a new timer for every small change would cost more than
   * looking a little too often. */
  if (magnifyTimer
      && (fabs(interval - magnifyInterval) < magnifyInterval / 4.0))
    return;

  [magnifyTimer invalidate];
  magnifyInterval = interval;
  magnifyTimer = [NSTimer timerWithTimeInterval: interval
                                         target: self
                                       selector: @selector(magnifyTick:)
                                       userInfo: nil
                                        repeats: YES];
  /* Also while a menu or a drag is being tracked, or a modal alert of
   * Workspace (a cancelled copy, a replace question) runs: the pointer goes
   * on moving there, and a Dock left half grown would stay that way. */
  [loop addTimer: magnifyTimer forMode: NSDefaultRunLoopMode];
  [loop addTimer: magnifyTimer forMode: NSEventTrackingRunLoopMode];
  [loop addTimer: magnifyTimer forMode: NSModalPanelRunLoopMode];
}

- (void)setMagnificationTracking:(BOOL)value
{
  if (value == NO)
    {
      [magnifyTimer invalidate];
      magnifyTimer = nil;
      magnifyInterval = 0.0;
      [self endMagnification];
      return;
    }

  if (magnifyEnabled == NO)
    return;

  magnifyTime = 0.0;
  [self setMagnifyInterval: MAGNIFY_IDLE_INTERVAL];
}

- (void)viewDidMoveToWindow
{
  [super viewDidMoveToWindow];
  [self setMagnificationTracking: ([self window] != nil)];
}

/* Where the pointer is along the Dock: from the left when it is at the
 * bottom of the screen, from the top when it is at a side.
 *
 * Taken from the pointer itself and the window as the Dock has just placed
 * it: the Dock follows the pointer on a timer, and there is no event whose
 * coordinates it could use instead. */
- (CGFloat)axisPositionForPointer:(NSPoint)p
{
  NSRect wframe = [[self window] frame];
  NSRect bounds = [self bounds];
  CGFloat sf = _dockScaleFactor();
  CGFloat lead = [self keepsMagnificationRoom] ? magnification.spread : 0.0;
  CGFloat length = (position == DockPositionBottom)
    ? bounds.size.width : bounds.size.height;
  CGFloat pos = (position == DockPositionBottom)
    ? ((p.x - NSMinX(wframe)) / sf)
    : ((NSMaxY(wframe) - p.y) / sf);

  /* A pointer past the end of the bar would push every tile away from
   * itself, so that the icons walk off as it comes nearer.  It is taken as
   * being at the end it is coming for, which keeps that end where it is and
   * lets the Dock spread the other way. */
  if (pos < lead)
    return lead;
  if (pos > length - lead)
    return length - lead;

  return pos;
}

/* How far the pointer is from the bar, which is nothing while it is on it. */
- (CGFloat)distanceFromBarToPointer:(NSPoint)p
{
  NSRect bar = [self barFrame];
  CGFloat dx = 0.0;
  CGFloat dy = 0.0;

  if (NSIsEmptyRect(bar))
    return CGFLOAT_MAX;

  if (p.x < NSMinX(bar))
    dx = NSMinX(bar) - p.x;
  else if (p.x > NSMaxX(bar))
    dx = p.x - NSMaxX(bar);

  if (p.y < NSMinY(bar))
    dy = NSMinY(bar) - p.y;
  else if (p.y > NSMaxY(bar))
    dy = p.y - NSMaxY(bar);

  return sqrt(dx * dx + dy * dy) / _dockScaleFactor();
}

/* Follows the pointer: the nearer it comes, the more of the effect is
 * shown, and the effect eases towards that rather than jumping to it.  The
 * room for it is taken while there is still nothing to see, and given back
 * once there is nothing left. */
- (void)magnifyTick:(NSTimer *)timer
{
  NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
  CGFloat elapsed = (magnifyTime > 0.0) ? (now - magnifyTime)
                                        : MAGNIFY_FRAME_INTERVAL;
  CGFloat distance, rise, target, phase, fraction, pos;
  BOOL dragging = (isDragTarget || (dndSourceIcon != nil));
  /* Asked for once a frame: every one of these is a question to the X
   * server, and the Dock is the only one that has to keep asking. */
  NSPoint pointer;

  magnifyTime = now;

  if ((magnifyEnabled == NO) || ([self window] == nil)
      || ([[self window] isVisible] == NO) || (magnification.spread <= 0.0))
    return;

  pointer = [NSEvent mouseLocation];
  distance = [self distanceFromBarToPointer: pointer];
  /* How far the tiles stand out beyond the bar at the moment: the pointer
   * is on the Dock while it is on one of them. */
  rise = magnifyFraction * (magnification.magnifiedSize - baseCell);
  target = dragging ? 0.0 : DockMagnificationTarget(distance, rise);
  phase = DockMagnificationPhase(magnifyPhase, target, elapsed,
                                 MAGNIFY_DURATION);
  fraction = DockMagnificationSmooth(phase);

  /* The room for the effect is taken while there is still nothing to see,
   * and given back a little after the pointer has gone, so that a pointer
   * resting on the edge of the Dock does not do both every frame. */
  if ((phase > 0.0) && (magnifyArmed == NO))
    {
      /* The window already has the room; only the input it takes grows. */
      magnifyArmed = YES;
      [self updateInputShape];
    }
  else if ((phase == 0.0) && magnifyArmed && (distance > baseCell / 2))
    {
      magnifyPhase = 0.0;
      magnifyFraction = 0.0;
      magnifyArmed = NO;
      [self layoutIcons];
      [self updateInputShape];
    }

  magnifyPhase = phase;

  if (magnifyArmed)
    {
      pos = [self axisPositionForPointer: pointer];

      if ((fraction != magnifyFraction) || (pos != magnifyPos))
        {
          magnifyFraction = fraction;
          magnifyPos = pos;
          [self layoutIcons];
        }
    }

  [self setMagnifyInterval: [self magnifyIntervalForDistance: distance
                                                        near: rise + baseCell]];
}

- (void)endMagnification
{
  if ((magnifyArmed == NO) && (magnifyFraction == 0.0))
    return;

  magnifyPhase = 0.0;
  magnifyFraction = 0.0;
  magnifyArmed = NO;
  [self tile];
}

- (BOOL)isOpaque
{
  /* Modern and 3D are translucent, and the shelf does not even fill its
   * bar; Classic is not opaque either while it holds room for the
   * magnification, of which it only fills the bar. */
  return (style == DockStyleClassic) && ([self keepsMagnificationRoom] == NO);
}

/* Whether the window holds the room for the magnification around the bar,
 * armed or not. */
- (BOOL)keepsMagnificationRoom
{
  return magnifyEnabled && (magnification.spread > 0.0);
}

/* At rest only the bar takes the pointer, so that clicks above and beside
 * it reach the windows and the desktop below; armed, the whole room does,
 * as the magnified icons reach into it. */
- (void)updateInputShape
{
  NSWindow *win = [self window];

  if ([win isKindOfClass: [GWDockWindow class]] == NO)
    return;
  if ([self keepsMagnificationRoom] && (magnifyArmed == NO))
    [(GWDockWindow *)win setInputRect: barRect];
  else
    [(GWDockWindow *)win setInputRect: NSZeroRect];
}

- (DockEdge)edge
{
  switch (position)
    {
      case DockPositionLeft:
        return DockEdgeLeft;
      case DockPositionRight:
        return DockEdgeRight;
      case DockPositionBottom:
      default:
        return DockEdgeBottom;
    }
}

/* NSRectFill copies its colour into the window, alpha and all; the lines
 * drawn over the glass must blend with it instead. */
static void
DockBlendRect(NSRect r, NSColor *color)
{
  [color set];
  NSRectFillUsingOperation(r, NSCompositeSourceOver);
}

static NSBezierPath *
DockRoundedPath(NSRect r, unsigned corners, CGFloat radius)
{
  NSBezierPath *path = [NSBezierPath bezierPath];
  CGFloat rMinXMinY = (corners & DockCornerMinXMinY) ? radius : 0.0;
  CGFloat rMaxXMinY = (corners & DockCornerMaxXMinY) ? radius : 0.0;
  CGFloat rMaxXMaxY = (corners & DockCornerMaxXMaxY) ? radius : 0.0;
  CGFloat rMinXMaxY = (corners & DockCornerMinXMaxY) ? radius : 0.0;

  [path moveToPoint: NSMakePoint(NSMinX(r) + rMinXMinY, NSMinY(r))];
  [path appendBezierPathWithArcFromPoint: NSMakePoint(NSMaxX(r), NSMinY(r))
                                 toPoint: NSMakePoint(NSMaxX(r), NSMaxY(r))
                                  radius: rMaxXMinY];
  [path appendBezierPathWithArcFromPoint: NSMakePoint(NSMaxX(r), NSMaxY(r))
                                 toPoint: NSMakePoint(NSMinX(r), NSMaxY(r))
                                  radius: rMaxXMaxY];
  [path appendBezierPathWithArcFromPoint: NSMakePoint(NSMinX(r), NSMaxY(r))
                                 toPoint: NSMakePoint(NSMinX(r), NSMinY(r))
                                  radius: rMinXMaxY];
  [path appendBezierPathWithArcFromPoint: NSMakePoint(NSMinX(r), NSMinY(r))
                                 toPoint: NSMakePoint(NSMaxX(r), NSMinY(r))
                                  radius: rMinXMinY];
  [path closePath];
  return path;
}

/* The 3D Dock at the bottom of the screen: a glass shelf seen from
 * slightly above, so that the icons look as if they stand on it.  The far
 * edge catches the light and the near one is darker, which is what makes
 * the surface read as lying flat rather than standing up. */
/* The gradients of the shelf, made once: the Dock is redrawn for every
 * frame of the magnification. */
static NSGradient *
DockShelfGradient(int which)
{
  static NSGradient *g[5];

  if (g[0] == nil)
    {
      /* The glass of the surface, brightest at the back where it catches
       * the light. */
      g[0] = [[NSGradient alloc] initWithColorsAndLocations:
        [NSColor colorWithCalibratedWhite: 0.86 alpha: 0.72], (CGFloat)0.0,
        [NSColor colorWithCalibratedWhite: 0.93 alpha: 0.58], (CGFloat)0.5,
        [NSColor colorWithCalibratedWhite: 0.99 alpha: 0.78], (CGFloat)1.0,
        nil];
      /* A broad sheen across the surface, as a window light would leave
       * on glass. */
      g[1] = [[NSGradient alloc] initWithColorsAndLocations:
        [NSColor colorWithCalibratedWhite: 1.0 alpha: 0.0], (CGFloat)0.0,
        [NSColor colorWithCalibratedWhite: 1.0 alpha: 0.0], (CGFloat)0.30,
        [NSColor colorWithCalibratedWhite: 1.0 alpha: 0.30], (CGFloat)0.42,
        [NSColor colorWithCalibratedWhite: 1.0 alpha: 0.0], (CGFloat)0.58,
        [NSColor colorWithCalibratedWhite: 1.0 alpha: 0.0], (CGFloat)1.0,
        nil];
      /* The glow under the back edge's highlight. */
      g[2] = [[NSGradient alloc] initWithStartingColor:
        [NSColor colorWithCalibratedWhite: 1.0 alpha: 0.0]
                                          endingColor:
        [NSColor colorWithCalibratedWhite: 1.0 alpha: 0.65]];
      /* The front face, which looks down and away from the light. */
      g[3] = [[NSGradient alloc] initWithStartingColor:
        [NSColor colorWithCalibratedWhite: 0.72 alpha: 0.90]
                                          endingColor:
        [NSColor colorWithCalibratedWhite: 0.40 alpha: 0.92]];
      /* The shelf's shadow on the desktop under it. */
      g[4] = [[NSGradient alloc] initWithStartingColor:
        [NSColor colorWithCalibratedWhite: 0.0 alpha: 0.38]
                                          endingColor:
        [NSColor colorWithCalibratedWhite: 0.0 alpha: 0.0]];
    }
  return g[which];
}

- (void)drawShelfWithScale:(CGFloat)sf
{
  DockShelf s = DockShelfMake(barRect, sf);
  CGFloat px = 1.0 / sf;
  NSBezierPath *surface = [NSBezierPath bezierPath];
  NSBezierPath *rim = [NSBezierPath bezierPath];
  NSRect glow;

  /* The shadow first, softened at the ends so that it does not end in a
   * hard corner beside the lip. */
  if (NSHeight(s.shadow) > 0.0)
    {
      NSRect shadow = NSInsetRect(s.shadow, NSHeight(s.shadow), 0);

      [DockShelfGradient(4) drawInRect: shadow angle: 270];
    }

  [surface moveToPoint: s.frontLeft];
  [surface lineToPoint: s.frontRight];
  [surface lineToPoint: s.backRight];
  [surface lineToPoint: s.backLeft];
  [surface closePath];

  [DockShelfGradient(0) drawInBezierPath: surface angle: 90];
  [DockShelfGradient(1) drawInBezierPath: surface angle: 20];

  /* Light caught by the back edge, spreading a little onto the glass. */
  glow = NSMakeRect(s.backLeft.x, s.backLeft.y - 3 * px,
                    s.backRight.x - s.backLeft.x, 3 * px);
  [DockShelfGradient(2) drawInRect: glow angle: 90];

  /* The sides and the back: a fine bright line, half a pixel inside, so
   * that the outline stays one device pixel wide; the back brightest. */
  [rim moveToPoint: NSMakePoint(s.frontLeft.x + px / 2, s.frontLeft.y)];
  [rim lineToPoint: NSMakePoint(s.backLeft.x + px / 2, s.backLeft.y - px / 2)];
  [rim moveToPoint: NSMakePoint(s.backRight.x - px / 2, s.backRight.y - px / 2)];
  [rim lineToPoint: NSMakePoint(s.frontRight.x - px / 2, s.frontRight.y)];
  [rim setLineWidth: px];
  [[NSColor colorWithCalibratedWhite: 1.0 alpha: 0.85] set];
  [rim stroke];
  DockBlendRect(NSMakeRect(s.backLeft.x, s.backLeft.y - px,
                           s.backRight.x - s.backLeft.x, px),
                [NSColor whiteColor]);

  [DockShelfGradient(3) drawInRect: s.lip angle: 270];
  /* The lip's lower edge, where the shadow begins. */
  DockBlendRect(NSMakeRect(NSMinX(s.lip), NSMinY(s.lip), NSWidth(s.lip), px),
                [NSColor colorWithCalibratedWhite: 0.0 alpha: 0.30]);

  /* The front edge of the glass, where it is brightest. */
  DockBlendRect(NSMakeRect(NSMinX(s.lip), NSMaxY(s.lip) - px,
                           NSWidth(s.lip), px),
                [NSColor colorWithCalibratedWhite: 1.0 alpha: 0.95]);

  if (NSIsEmptyRect(dividerRect) == NO)
    {
      /* Across the shelf from front to back, a light line beside a dark
       * one like a groove in the glass. */
      CGFloat x = DockPixelAlign(NSMidX(dividerRect), sf);
      NSRect groove = NSMakeRect(x - px, s.frontLeft.y,
                                 px, s.backLeft.y - s.frontLeft.y);

      DockBlendRect(groove, [NSColor colorWithCalibratedWhite: 0.25 alpha: 0.45]);
      groove.origin.x += px;
      DockBlendRect(groove, [NSColor colorWithCalibratedWhite: 1.0 alpha: 0.85]);
    }
}

/* What an icon needs to draw itself onto the 3D shelf: whether there is a
 * shelf, and where it is in the icon's own coordinates. */
- (BOOL)getShelf:(DockShelf *)shelf forView:(NSView *)view
{
  CGFloat dy;

  if ((style != DockStyle3D) || ([self edge] != DockEdgeBottom)
      || NSIsEmptyRect(barRect))
    return NO;

  *shelf = DockShelfMake(barRect, _dockScaleFactor());
  dy = -[view frame].origin.y;
  shelf->frontLeft.y += dy;
  shelf->frontRight.y += dy;
  shelf->backLeft.y += dy;
  shelf->backRight.y += dy;
  shelf->lip.origin.y += dy;
  shelf->shadow.origin.y += dy;
  return YES;
}

/* 3D at a side, and Modern everywhere: a flat translucent panel against
 * the screen edge.  3D's is dark, Modern's light and frosted;
 * both have a fine light border that keeps them apart from what is behind
 * them. */
- (void)drawPanelWithScale:(CGFloat)sf
{
  BOOL modern = (style == DockStyleModern);
  DockEdge edge = [self edge];
  DockPanel p = DockPanelMake(barRect, edge, modern ? 5.0 : 6.0, sf);
  CGFloat px = 1.0 / sf;
  NSBezierPath *path = DockRoundedPath(p.borderRect, p.corners, p.radius);

  [(modern ? [NSColor colorWithCalibratedWhite: 0.94 alpha: 0.62]
           : [NSColor colorWithCalibratedWhite: 0.08 alpha: 0.55]) set];
  [path fill];

  [path setLineWidth: px];
  [(modern ? [NSColor colorWithCalibratedWhite: 1.0 alpha: 0.80]
           : [NSColor colorWithCalibratedWhite: 1.0 alpha: 0.45]) set];
  [path stroke];

  if (modern == NO)
    {
      /* 3D: a faint second line just inside the border, the light caught
       * by the inner edge of the glass. */
      NSBezierPath *inner = DockRoundedPath(NSInsetRect(p.borderRect, px, px),
                                            p.corners,
                                            MAX(0.0, p.radius - px));

      [inner setLineWidth: px];
      [[NSColor colorWithCalibratedWhite: 1.0 alpha: 0.16] set];
      [inner stroke];
    }

  if (NSIsEmptyRect(dividerRect) == NO)
    {
      NSColor *c = modern ? [NSColor colorWithCalibratedWhite: 0.0 alpha: 0.25]
                          : [NSColor colorWithCalibratedWhite: 1.0 alpha: 0.50];
      NSRect line;

      /* A line across the Dock, short of its edges. */
      if (edge == DockEdgeBottom)
        line = NSMakeRect(DockPixelAlign(NSMidX(dividerRect), sf),
                          NSMinY(dividerRect) + 8,
                          px, NSHeight(dividerRect) - 16);
      else
        line = NSMakeRect(NSMinX(dividerRect) + 8,
                          DockPixelAlign(NSMidY(dividerRect), sf),
                          NSWidth(dividerRect) - 16, px);
      DockBlendRect(line, c);
    }
}

- (void)drawRect:(NSRect)rect
{
  CGFloat sf = _dockScaleFactor();

  [super drawRect: rect];

  if (NSIsEmptyRect(barRect))
    return;

  /* Only the bar itself is drawn: while the pointer magnifies the Dock,
   * the view also covers the room the enlarged icons grow into. */
  if (style == DockStyleClassic)
    [self drawFlatBar: rect];
  else if ((style == DockStyle3D) && ([self edge] == DockEdgeBottom))
    [self drawShelfWithScale: sf];
  else
    [self drawPanelWithScale: sf];
}

/* Classic: the bar as it has always been, flat and opaque. */
- (void)drawFlatBar:(NSRect)rect
{
  [backColor set];
  NSRectFill(NSIntersectionRect(rect, barRect));

  if (NSIsEmptyRect(dividerRect) == NO)
    {
      NSRect line;

      /* A line across the Dock, short of its edges. */
      if (position == DockPositionBottom)
        line = NSMakeRect(NSMidX(dividerRect) - 1, NSMinY(dividerRect) + 8,
                          2, NSHeight(dividerRect) - 16);
      else
        line = NSMakeRect(NSMinX(dividerRect) + 8, NSMidY(dividerRect) - 1,
                          NSWidth(dividerRect) - 16, 2);

      [[backColor shadowWithLevel: 0.4] set];
      NSRectFill(line);
    }
}

/* Starts the persistent worker thread if it is not already running. Called
 * only from -performLaunchRefreshSelector:target:withObject:. */
- (void)ensureLaunchRefreshThreadRunning
{
  if (launchRefreshThread != nil)
    return;

  launchRefreshThreadShouldStop = NO;
  launchRefreshThread = [[NSThread alloc] initWithTarget: self
                                                 selector: @selector(_launchRefreshThreadMain)
                                                   object: nil];
  [launchRefreshThread start];
}

/* Runs for as long as the Dock exists (stopped in -dealloc), taking scans
 * handed to it by -performLaunchRefreshSelector:target:withObject: via
 * performSelector:onThread:. Staying alive between rounds is the point:
 * -[GWX11WindowManager openDisplay] caches one X connection per thread, so
 * the same thread every round means the same connection every round,
 * instead of a fresh XOpenDisplay (Xauthority read, cookie handshake,
 * extension queries) every 2s. Mirrors -[GWX11AppManager scanThreadMain] in
 * X11AppSupport.m. */
- (void)_launchRefreshThreadMain
{
  NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];

  /* A run loop with nothing at all scheduled on it does not actually wait
   * inside -runMode:beforeDate: (there is nothing to wait FOR), and
   * -performSelector:onThread:...'s delivery mechanism needs the target run
   * loop to be genuinely parked to notice a hand-off arriving from another
   * thread. An arbitrary port, never used for anything itself, is enough to
   * give the loop something to hold open. */
  [[NSRunLoop currentRunLoop] addPort: [NSPort port] forMode: NSDefaultRunLoopMode];

  while (!launchRefreshThreadShouldStop)
    {
      NSAutoreleasePool *inner = [[NSAutoreleasePool alloc] init];
      [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode
                               beforeDate: [NSDate dateWithTimeIntervalSinceNow: 1.0]];
      RELEASE(inner);
    }
  [[GWX11WindowManager sharedManager] closeThreadDisplay];
  RELEASE(pool);
}

/* Not joined: the thread notices launchRefreshThreadShouldStop within a
 * second (the runMode timeout above) and drops its own X connection when it
 * does; blocking -dealloc on that would trade one idle cost for a worse
 * one. See -[GWX11AppManager stopScanThread] in X11AppSupport.m, which the
 * same reasoning applies to. */
- (void)stopLaunchRefreshThread
{
  launchRefreshThreadShouldStop = YES;
  RELEASE(launchRefreshThread);
  launchRefreshThread = nil;
}

- (void)performLaunchRefreshSelector:(SEL)selector
                               target:(id)target
                           withObject:(id)argument
{
  [self ensureLaunchRefreshThreadRunning];
  [target performSelector: selector
                  onThread: launchRefreshThread
                withObject: argument
             waitUntilDone: NO];
}

/* How often a bouncing icon's app is looked for. Half a second keeps the
 * bounce from outliving the first window by more than that, and costs one
 * client-list read per tick only while something is launching. */
#define DOCK_LAUNCH_SCAN_INTERVAL 0.5

- (void)iconStartedLaunching:(DockIcon *)icon
{
  if (launchScanTimer != nil)
    return;
  launchScanTimer = [NSTimer scheduledTimerWithTimeInterval: DOCK_LAUNCH_SCAN_INTERVAL
                                                     target: self
                                                   selector: @selector(_launchScanTimerFired:)
                                                   userInfo: nil
                                                    repeats: YES];
}

- (void)_launchScanTimerFired:(NSTimer *)timer
{
  if ([self _runLaunchRefreshRoundOfLaunchingIcons: YES] == 0)
    {
      [launchScanTimer invalidate];
      launchScanTimer = nil;
    }
}

@end

