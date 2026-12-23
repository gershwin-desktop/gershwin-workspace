/* WorkspaceApplication.m
 *  
 * Copyright (C) 2006-2016 Free Software Foundation, Inc.
 *
 * Author: Enrico Sersale <enrico@imago.ro>
 * Date: January 2006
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
#include <string.h>
#include <unistd.h>
#include <limits.h>

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import <GNUstepBase/GNUstep.h>

#import "Workspace.h"
#import "GWFunctions.h"
#import "GWApplicationRegistry.h"
#import "FSNodeRep.h"
#import "FSNFunctions.h"
#import "Workspace.h"
#import "AppDataTrash.h"
#import "GWDesktopManager.h"
#import "Dock.h"
#import "DockIcon.h"
#import "DockStartup.h"
#import "DockAdoption.h"
#import "GWViewersManager.h"
#import "Operation.h"
#import "X11AppSupport.h"
#import "GWApplicationLauncher.h"
#import "GWProcessOwnership.h"
#import "GWOpenFileQueue.h"
#import "GWWindowOwnership.h"
#import "GWProcessAlive.h"
#include <limits.h>
#include <unistd.h>

@interface Workspace (OpenFileQueue) <GWOpenFileQueueDelegate>
- (BOOL)_openPath:(NSString *)fullPath
               kind:(GWOpenRequestKind)kind
    withApplication:(NSString *)appname;
@end

@implementation Workspace (WorkspaceApplication)


- (BOOL)performFileOperation:(NSString *)operation 
                      source:(NSString *)source 
                 destination:(NSString *)destination 
                       files:(NSArray *)files 
                         tag:(NSInteger *)tag
{
  return [self performFileOperation: operation
                             source: source
                        destination: destination
                              files: files
                                tag: tag
                         confirmed: NO];
}

/* `confirmed` is YES when the user was already asked about this exact
 * operation by whoever asked for it (AppGarden's "Remove %@?" over the
 * Distributed Objects trash call), so the operation must not put its own
 * panel on top of that one - the same override AppDataTrash uses a few
 * lines below for the dialog it shows itself. */
- (BOOL)performFileOperation:(NSString *)operation 
                      source:(NSString *)source 
                 destination:(NSString *)destination 
                       files:(NSArray *)files 
                         tag:(NSInteger *)tag
                  confirmed:(BOOL)confirmed
{
      NSMutableDictionary *opdict = [NSMutableDictionary dictionary];

      if (operation != nil)
        {
          [opdict setObject: operation forKey: @"operation"];
        }
      if (source != nil)
        {
          [opdict setObject: source forKey: @"source"];
        }
      if (destination == nil && [operation isEqualToString: NSWorkspaceRecycleOperation])
        {
          destination = [self trashPath];
        }
      if (destination != nil)
        {
          [opdict setObject: destination forKey: @"destination"];
        }

      if (files != nil)
	[opdict setObject: files forKey: @"files"];

      if (confirmed)
        {
          [opdict setObject: [NSNumber numberWithBool: NO] forKey: @"confirm"];
        }

      /* When trashing application bundles, offer (once) to also move their
       * related user data to the Trash.  This runs in the single choke point
       * all recycle paths funnel through (shortcut, menu, drag-and-drop, Dock),
       * so every way of trashing behaves identically. */
      if ([operation isEqualToString: NSWorkspaceRecycleOperation]
          && [destination isEqualToString: [self trashPath]]
          && [files count])
        {
          NSMutableArray *appPaths = [NSMutableArray array];
          NSString *promptName = nil;

          for (NSString *file in files)
            {
              NSString *path = [source stringByAppendingPathComponent: file];
              if ([AppDataTrash relatedUserDataPathsForApplicationAtPath: path] == nil)
                continue;
              [appPaths addObject: path];
              if (promptName == nil)
                promptName = [[path lastPathComponent] stringByDeletingPathExtension];
            }

          if ([appPaths count])
            {
              NSMutableArray *allRelated = [NSMutableArray array];
              for (NSString *appPath in appPaths)
                {
                  NSArray *related =
                    [AppDataTrash relatedUserDataPathsForApplicationAtPath: appPath];
                  if (related)
                    [allRelated addObjectsFromArray: related];
                }

              NSArray *pathsToMove = nil;
              if ([AppDataTrash confirmTrashForApplicationNamed: promptName
                                                  relatedPaths: allRelated
                                                   pathsToMove: &pathsToMove] == NO)
                return NO;

              /* Our dialog already confirmed the trash; skip the generic
               * Operation-framework confirmation dialog. */
              [opdict setObject: [NSNumber numberWithBool: NO] forKey: @"confirm"];

              [fileOpsManager performOperation: opdict];
              *tag = 0;

              if (pathsToMove && [pathsToMove count])
                [AppDataTrash movePathsToTrash: pathsToMove];
              RELEASE (pathsToMove);

              return YES;
            }
        }

      [fileOpsManager performOperation: opdict];

      *tag = 0;
    
      return YES;
  
  
}

- (BOOL)selectFile:(NSString *)fullPath
											inFileViewerRootedAtPath:(NSString *)rootFullpath
{
  return [self selectFiles: [NSArray arrayWithObject: fullPath]
             inFileViewerRootedAtPath: rootFullpath];
}

- (BOOL)selectFiles:(NSArray *)fullPaths
											inFileViewerRootedAtPath:(NSString *)rootFullpath
{
  NSMutableArray *nodes = [NSMutableArray arrayWithCapacity: [fullPaths count]];
  NSUInteger i;
  
  for (i = 0; i < [fullPaths count]; i++) {
    FSNode *node = [FSNode nodeWithPath: [fullPaths objectAtIndex: i]];
    if (node && [node isValid]) {
      [nodes addObject: node];
    }
  }
  
  if ([nodes count] > 0) {
    FSNode *base;
  
    if ((rootFullpath == nil) || ([rootFullpath length] == 0)) {
      base = [FSNode nodeWithPath: path_separator()];
    } else {
      base = [FSNode nodeWithPath: rootFullpath];
    }
  
    if (base && [base isValid]) {
      if (([base isDirectory] == NO) || [base isPackage]) {
        return NO;
      }
    
      [vwrsManager selectRepsOfNodes: nodes inViewerWithBaseNode: base];
      return YES;
    }
  }
   
  return NO;
}

- (NSArray *)launchedApplications
{
  NSMutableArray *launched = [NSMutableArray array];
  NSUInteger i;
  
  for (i = 0; i < [launchedApps count]; i++)
    {
      [launched addObject: [[launchedApps objectAtIndex: i] appInfo]];
    }

  return [launched makeImmutableCopyOnFail: NO];
}

- (NSDictionary *)activeApplication
{
  if (activeApplication != nil) {
    return [activeApplication appInfo];
  }
  return nil;
}

- (BOOL)openFile:(NSString *)fullPath
          withApplication:(NSString *)appname
            andDeactivate:(BOOL)flag
{
  if (appname == nil) {
    NSString *ext = [[fullPath pathExtension] lowercaseString];
    
    appname = [ws getBestAppInRole: nil forExtension: ext];
    
    if (appname == nil) {
      appname = defEditor;      
    }
  }

  GWOpenRequestKind kind = flag ? GWOpenRequestFile : GWOpenRequestFileWithoutUI;

  return [self _openPath:fullPath kind:kind withApplication:appname];
}

- (BOOL)launchApplication:(NSString *)appname
		             showIcon:(BOOL)showIcon
	             autolaunch:(BOOL)autolaunch
{
  NSString *appPath, *appName;
  GWLaunchedApp *app;
  id application;
  NSArray	*args = nil;


  [self applicationName: &appName andPath: &appPath forName: appname];
 
  app = [self launchedAppWithPath: appPath andName: appName];
 
  if (app == nil) {
    if (autolaunch) {
	    args = [NSArray arrayWithObjects: @"-autolaunch", @"YES", nil];
	  }
    
    return [self launchApplication: appname arguments: args];
  
  } else {
    /* Check if app is still running before trying to activate */
    if ([app isRunning]) {
      /* App is running - activate it instead of re-launching */
      application = [app application];
      
      if (application != nil) {
        /* GNUstep app with DO connection - activate normally */
        [application activateIgnoringOtherApps: YES];
      } else {
        /* Non-GNUstep/X11 app - use X11 window activation */
        [self activateAppWithPath: appPath andName: appName];
      }
      return YES;
    } else {
      /* App entry exists but process is not running - clean up and re-launch */
      [self applicationTerminated: app];

      if (autolaunch) {
	      args = [NSArray arrayWithObjects: @"-autolaunch", @"YES", nil];
	    }
             
      return [self launchApplication: appname arguments: args];
    }
  }

  return YES;
}

- (BOOL)openTempFile:(NSString *)fullPath
{
  NSString *ext = [[fullPath pathExtension] lowercaseString];
  NSString *name = [ws getBestAppInRole:nil forExtension:ext];

  if (name == nil) {
    NSWarnLog(@"No known applications for file extension '%@'", ext);
    return NO;
  }

  return [self _openPath:fullPath kind:GWOpenRequestTempFile withApplication:name];
}

@end

/* Files are opened one at a time.  The first one for an application that
 * does not run starts it with the file; the next ones come while it is
 * still starting and cannot be asked yet.  They wait in openFileQueue
 * until it can, in order and behind the file it was started with; its
 * windows come forward at once all the same.  Programs that never connect
 * (X11 programs, AppImages) are only brought forward, at once. */
@implementation Workspace (OpenFileQueue)

- (GWLaunchedApp *)_launchedAppNamed:(NSString *)name
{
  NSUInteger i;

  for (i = 0; i < [launchedApps count]; i++) {
    GWLaunchedApp *app = [launchedApps objectAtIndex:i];

    if ([[app name] isEqual:name]) {
      return app;
    }
  }
  return nil;
}

- (BOOL)_deliverPath:(NSString *)fullPath
                kind:(GWOpenRequestKind)kind
       toApplication:(id)application
                  of:(GWLaunchedApp *)app
{
  NS_DURING
  {
    switch (kind) {
      case GWOpenRequestFile:
        [application application:NSApp openFile:fullPath];
        break;
      case GWOpenRequestFileWithoutUI:
        [application application:NSApp openFileWithoutUI:fullPath];
        break;
      case GWOpenRequestTempFile:
        [application application:NSApp openTempFile:fullPath];
        break;
    }
  }
  NS_HANDLER
  {
    NSString *appName = [[[app name] retain] autorelease];

    [self applicationTerminated:app];
    NSWarnLog(@"Failed to contact '%@' to open %@", appName, fullPath);
    return NO;
  }
  NS_ENDHANDLER

  if (kind != GWOpenRequestFileWithoutUI) {
    [NSApp deactivate];
  }
  return YES;
}

- (BOOL)_openPath:(NSString *)fullPath
               kind:(GWOpenRequestKind)kind
    withApplication:(NSString *)appname
{
  NSString *appPath, *appName;
  GWLaunchedApp *app;
  id application;

  [self applicationName:&appName andPath:&appPath forName:appname];
  if (appPath == nil && [appname isAbsolutePath]) {
    appPath = appname;
  }

  app = [self launchedAppWithPath: appPath andName: appName];

  if (app != nil && [app isRunning] == NO) {
    /* App entry exists but process is not running - clean up and re-launch */
    [self applicationTerminated:app];
    app = nil;
  }

  if (app == nil) {
    NSString *option = (kind == GWOpenRequestTempFile) ? @"-GSTempPath" : @"-GSFilePath";
    NSArray *args = [NSArray arrayWithObjects:option, fullPath, nil];
    GWLaunchedApp *launched;

    if ([self launchApplication:appname arguments:args] == NO) {
      return NO;
    }
    /* Started with this file: the next ones must not overtake it. */
    launched = [self _launchedAppNamed:appName];
    if (launched != nil && GWOpenFileQueueApplicationWillConnect([launched path])) {
      [openFileQueue noteLaunchForKey:appName];
    }
    return YES;
  }

  if ([openFileQueue mustQueueForKey:appName]) {
    [openFileQueue enqueuePath:fullPath kind:kind forKey:appName];
    return YES;
  }

  /*
   * If we are opening many files together and our app is a non-GNUstep X11 app,
   * we must wait a little for the last launched task to terminate.
   * Else we'd end waiting two seconds in -connectApplication.
   */
  if (kind != GWOpenRequestTempFile) {
    GWProcessStartupRunLoop(0.1);
  }

  application = [app application];

  /* Files for this application may have started to wait meanwhile. */
  if ([openFileQueue mustQueueForKey:appName]) {
    [openFileQueue enqueuePath:fullPath kind:kind forKey:appName];
    return YES;
  }

  if (application == nil) {
    if ([app isRunning] && GWOpenFileQueueApplicationWillConnect([app path])) {
      /* A GNUstep application that has not registered its connection
       * yet: the file waits for it. */
      [openFileQueue enqueuePath:fullPath kind:kind forKey:appName];
      return YES;
    }
    /* Non-GNUstep/X11 app - it's running but has no DO connection.
     * We can't open files in it via DO, so just activate it. */
    [self activateAppWithPath:appPath andName:appName];
    return YES;
  }

  return [self _deliverPath:fullPath kind:kind toApplication:application of:app];
}

/* A process that runs but has not registered its connection may be a
 * GNUstep application that is still starting or a program that never
 * registers (an X11 program in a bundle); the two cannot be told apart.
 * Either way its windows come forward now, while the file waits.  This
 * does not go through -activateAppWithPath:andName:, which hides the
 * windows of an application that is already in front. */
- (void)_bringForwardUnconnectedApp:(GWLaunchedApp *)app
{
  GWX11WindowManager *wm = [GWX11WindowManager sharedManager];
  pid_t pid = 0;

  if ([app identifier] != nil) {
    pid = (pid_t)[[app identifier] intValue];
  }
  if (pid <= 0 && [app task] != nil) {
    @try {
      pid = [[app task] processIdentifier];
    }
    @catch (id ex) {
      pid = 0;
    }
  }
  if ([app isX11App] && [[GWX11AppManager sharedManager] activateX11App:[app name]]) {
    return;
  }
  if (pid > 0 && [wm activateWindowsForPID:pid]) {
    return;
  }
  /* Programs that do not set _NET_WM_PID are found by their class hints. */
  if ([wm activateWindowsOfApplication:GWX11OwnershipForApplication([app name], [app path], pid)]) {
    return;
  }
  /* No window yet: at least its menu shows. */
  if (pid > 0) {
    [wm makeApplicationFrontmostWithPID:pid];
  }
}

#pragma mark - GWOpenFileQueueDelegate

- (id)openFileQueue:(GWOpenFileQueue *)queue applicationForKey:(NSString *)key
{
  return [[self _launchedAppNamed:key] connectedApplication];
}

- (BOOL)openFileQueue:(GWOpenFileQueue *)queue isProcessAliveForKey:(NSString *)key
{
  GWLaunchedApp *app = [self _launchedAppNamed:key];

  return (app != nil && [app isRunning]);
}

- (BOOL)openFileQueue:(GWOpenFileQueue *)queue
          deliverPath:(NSString *)path
                 kind:(GWOpenRequestKind)kind
        toApplication:(id)application
               forKey:(NSString *)key
{
  GWLaunchedApp *app = [self _launchedAppNamed:key];

  if (app == nil) {
    return NO;
  }
  return [self _deliverPath:path kind:kind toApplication:application of:app];
}

- (void)openFileQueue:(GWOpenFileQueue *)queue didQueuePath:(NSString *)path forKey:(NSString *)key
{
  GWLaunchedApp *app = [self _launchedAppNamed:key];

  /* One that has connected comes forward when it gets the file. */
  if (app != nil && [app isRunning] && [app isConnected] == NO) {
    [self _bringForwardUnconnectedApp:app];
  }
}

- (void)openFileQueue:(GWOpenFileQueue *)queue
     didGiveUpOnPaths:(NSArray *)paths
               forKey:(NSString *)key
               reason:(GWOpenGiveUpReason)reason
{
  NSLog(@"Workspace: could not open %@ with %@: %@", [paths componentsJoinedByString:@", "], key,
        GWOpenFileQueueReasonDescription(reason));

  /* As before the files waited: what is running comes forward. */
  if (reason == GWOpenGiveUpTimedOut) {
    GWLaunchedApp *app = [self _launchedAppNamed:key];

    if (app != nil && [app isRunning]) {
      [self activateAppWithPath:[app path] andName:[app name]];
    }
  }
}

@end


@implementation Workspace (Applications)

/* Workspace notifications arrive through the per-user distributed
 * notification center, which this user's sessions on other X displays share;
 * only those of this session may touch launchedApps and the Dock. */
- (BOOL)_isSessionNotification:(NSNotification *)notif
{
  return [GWProcessOwnership isNotificationInfoInCurrentSession: [notif userInfo]];
}

/* A process that has terminated can no longer be attributed by its
 * environment, so its termination is ours only when we track that pid. */
- (BOOL)_isTrackedProcess:(NSNumber *)ident
{
  pid_t pid = (pid_t)[ident intValue];
  NSUInteger i;

  if (pid <= 0)
    return NO;
  for (i = 0; i < [launchedApps count]; i++)
    {
      GWLaunchedApp *app = [launchedApps objectAtIndex: i];

      if ([[app identifier] intValue] == pid)
        return YES;
    }
  return ([[dtopManager dock] iconForApplicationPID: pid] != nil);
}

- (void)initializeWorkspace
{
  wsnc = [ws notificationCenter];
  
  [wsnc addObserver: self
	         selector: @selector(appWillLaunch:)
		           name: NSWorkspaceWillLaunchApplicationNotification
		         object: nil];

  [wsnc addObserver: self
	         selector: @selector(appDidLaunch:)
		           name: NSWorkspaceDidLaunchApplicationNotification
		         object: nil];    

  [wsnc addObserver: self
	         selector: @selector(appDidTerminate:)
		           name: NSWorkspaceDidTerminateApplicationNotification
		         object: nil];    

  [wsnc addObserver: self
	         selector: @selector(appDidBecomeActive:)
		           name: NSApplicationDidBecomeActiveNotification
		         object: nil];

  [wsnc addObserver: self
	         selector: @selector(appDidResignActive:)
		           name: NSApplicationDidResignActiveNotification
		         object: nil];    

  [wsnc addObserver: self
	         selector: @selector(appDidHide:)
		           name: NSApplicationDidHideNotification
		         object: nil];

  [wsnc addObserver: self
	         selector: @selector(appDidUnhide:)
		           name: NSApplicationDidUnhideNotification
		         object: nil];    

  /* libs-gui posts it under this name without exporting a constant. */
  [wsnc addObserver: self
	         selector: @selector(hideOtherApplicationsRequested:)
		           name: @"GSHideOtherApplicationsNotification"
		         object: nil];

  [wsnc addObserver: self
	         selector: @selector(unhideAllApplicationsRequested:)
		           name: @"GSUnhideAllApplicationsNotification"
		         object: nil];
    
  [self checkLastRunningApps];
  /* Their icons are in the Dock now. */
  [dtopManager dockSourceDidFinish: DockStartupRunningApps];

  // Init fallback timers dict for non-GNUstep apps' dock dot
  launchDotFallbacks = [NSMutableDictionary new];
  
  // Set up X11 app manager delegate for non-GNUstep app lifecycle events
  [[GWX11AppManager sharedManager] setDelegate: (id<GWX11AppManagerDelegate>)self];

  /* After the registry, so that the GNUstep applications it restored are
   * not adopted a second time by their windows. */
  [self adoptRunningX11Applications];
}

- (void)applicationName:(NSString **)appName
                andPath:(NSString **)appPath
                forName:(NSString *)name
{
  *appName = [[name lastPathComponent] stringByDeletingPathExtension];
  *appPath = [ws fullPathForApplication: *appName];
}
                
- (BOOL)launchApplication:(NSString *)appname
		            arguments:(NSArray *)args
{
  NSString *appPath, *appName;
  NSTask *task;
  GWLaunchedApp *app;
  NSString *path;
  NSDictionary *userinfo;
  NSString *host;

  /* Resolve the app's name and full path up front so that plain executables
     (e.g. AppImages) can be launched even though they are not bundles. */
  [self applicationName: &appName andPath: &appPath forName: appname];

  /* An application launched by its path, maybe never shown in a viewer,
     must still reach Open With. */
  if ([appname isAbsolutePath]) {
    [applicationRegistry noteApplicationAtPath: appname];
  }

  path = [ws locateApplicationBinary: appname];

  if (path == nil) {
    NSFileManager *dfm = [NSFileManager defaultManager];
    BOOL isDir;

    /* The app may not be known yet - regenerate the application list and
       resolve again before giving up. */
    if (appPath == nil) {
      [ws findApplications];
      [self applicationName: &appName andPath: &appPath forName: appname];

      /* An application bundle installed since the list was read is known
         now; without this the file it was asked to open would be lost. */
      if (appPath != nil && [dfm fileExistsAtPath: appPath isDirectory: &isDir] && isDir) {
        path = [ws locateApplicationBinary: appPath];
      }
    }

    /* Not a GNUstep bundle - maybe an AppImage or other plain executable file.
       Launch it directly, passing the file path as a plain argument instead of
       the GNUstep -GSFilePath option. */
    if (path == nil && appPath != nil
      && [dfm fileExistsAtPath: appPath isDirectory: &isDir] && !isDir
      && [dfm isExecutableFileAtPath: appPath])
      {
        NSMutableArray *plain = [NSMutableArray arrayWithCapacity: [args count]];
        unsigned int i;

        for (i = 0; i < [args count]; i++)
          {
            NSString *arg = [args objectAtIndex: i];
            if ([arg isEqualToString: @"-GSFilePath"] == NO)
              {
                [plain addObject: arg];
              }
          }
        args = plain;
        path = appPath;
      }
    else if (path == nil)
      {
        return NO;
      }
  }

  /*
  * Try to ensure that apps we launch display in this workspace
  * ie they have the same -NSHost specification.
  */
  host = [[NSUserDefaults standardUserDefaults] stringForKey: @"NSHost"];
      
  if (host != nil) {
    NSHost *h = [NSHost hostWithName: host];
    
    if ([h isEqual: [NSHost currentHost]] == NO) {
      if ([args containsObject: @"-NSHost"] == NO) {
		    NSMutableArray *a;

		    if (args == nil) {
		      a = [NSMutableArray arrayWithCapacity: 2];
		    } else {
		      a = AUTORELEASE ([args mutableCopy]);
		    }
		    
        [a insertObject: @"-NSHost" atIndex: 0];
		    [a insertObject: host atIndex: 1];
		    args = a;
		  }
    }
	}

  [self applicationName: &appName andPath: &appPath forName: appname];
  
  if (appPath == nil) {
    [ws findApplications];
    [self applicationName: &appName andPath: &appPath forName: appname];
  }

  if (appPath == nil && [appname isAbsolutePath] == YES)
    {
      appPath = appname;
    }
  
  /* Check if this app is already running (either tracked by Workspace or found via X11) */
  if (appPath && appName) {
    GWLaunchedApp *existing = [self launchedAppWithPath: appPath andName: appName];
    if (existing && [existing isRunning]) {
      /* Our tracked instance is running; don't launch again. Activate instead. */
      [[dtopManager dock] appDidLaunch: appPath appName: appName];
      [self activateAppWithPath: appPath andName: appName];
      return YES;
    }
    
    /* Also check if the app is running on the system via X11 (external launch) */
    GWX11WindowManager *wm = [GWX11WindowManager sharedManager];
    
    /* Priority 1: Check if there's a known PID from a previous dock icon */
    DockIcon *dockIcon = [[dtopManager dock] iconForApplicationPath: appPath];
    pid_t knownPID = dockIcon ? [dockIcon appPID] : 0;
    BOOL hasWindows = NO;
    
    if (knownPID > 0) {
      hasWindows = [wm hasWindowsForPID: knownPID];
    }
    
    /* Then a process it started, or with no pid known its WM_CLASS; a
     * window that only carries the name in its title is another program's
     * (a browser showing a page about the app). */
    if (!hasWindows) {
      hasWindows = [wm hasWindowsOfApplication:
                       GWX11OwnershipForApplication(appName, appPath, knownPID)];
    }
    
    if (hasWindows) {
      /* App is running somewhere on the system (possibly launched externally).
         Notify the Dock so the icon's "running" dot appears, and activate the app
         to raise/unminimize its window immediately. */
      [[dtopManager dock] appDidLaunch: appPath appName: appName];
      [[dtopManager dock] setAppIsX11Only: YES forPath: appPath name: appName];
      /* Activate the app to raise/unminimize its window immediately */
      [self activateAppWithPath: appPath andName: appName pid: knownPID];
      return YES;
    }
  }
  
  /* There is no process identifier yet to attribute this launch by, so name
   * the display it is meant for (see _isSessionNotification:). */
  userinfo = [NSDictionary dictionaryWithObjectsAndKeys: appName, 
			                                                   @"NSApplicationName",
	                                                       appPath, 
                                                         @"NSApplicationPath",
                                                         [GWProcessOwnership currentDisplay],
                                                         GWLaunchDisplayKey,
	                                                       nil];
                 
  [wsnc postNotificationName: NSWorkspaceWillLaunchApplicationNotification
	                    object: ws
	                  userInfo: userinfo];

  /* Use GWApplicationLauncher to get same error handling as ELF binaries */
  task = [[NSTask alloc] init];
  [task setLaunchPath:path];
  [task setArguments:args];

  BOOL launched = [GWApplicationLauncher launchAndMonitorTask:task];

  if (!launched) {
    [task release];
    return NO;
  }
  
  /* Create GWLaunchedApp immediately with the PID from the task.
   * For GNUstep apps, the appDidLaunch notification will update this entry.
   * For non-GNUstep apps, we need this entry for X11AppManager registration. */
  pid_t pid = 0;
  @try {
    pid = [task processIdentifier];
  } @catch (NSException *ex) {
    pid = 0;
  }
  
  NSNumber *pidNumber = [NSNumber numberWithInt:(int)pid];
  app = [GWLaunchedApp appWithApplicationPath:appPath
                              applicationName:appName
                            processIdentifier:pidNumber
                                 checkRunning:NO];
  
  if (app) {
    [launchedApps addObject:app];
    
    /* Register with X11AppManager for window monitoring.  We don't know
     * yet if this is a GNUstep app (DO connection not ready), so register
     * anyway for non-GNUstep monitoring.  isX11App is NOT set here — it
     * will be determined in appDidLaunch: where the DO connection status
     * is known. */
    if (pid > 0) {
      [[GWX11AppManager sharedManager] registerX11App: appName
                                                 path: appPath
                                                  pid: pid];
    }
  }
  
  [task release];
  return YES;    
}

- (void)appWillLaunch:(NSNotification *)notif
{
  NSDictionary *info = [notif userInfo];
  NSString *path = [info objectForKey: @"NSApplicationPath"];
  NSString *name = [info objectForKey: @"NSApplicationName"];
  
  if (path && name && [self _isSessionNotification: notif]) {
    [[dtopManager dock] appWillLaunch: path appName: name];

    /* Create a GWLaunchedApp entry now so the fallback timer
     * (_launchDotFallbackTimerFired:) can track the process.
     * If the app is already tracked, this is a no-op. */
    if ([self launchedAppWithPath:path andName:name] == nil) {
      GWLaunchedApp *newApp = [GWLaunchedApp appWithApplicationPath:path
                                                    applicationName:name
                                                  processIdentifier:nil
                                                       checkRunning:NO];
      if (newApp) {
        [launchedApps addObject:newApp];
      }
    }

    // Schedule 10s fallback: if no window/connection appears but the
    // process hasn't exited, show the dock dot anyway.
    [self _scheduleLaunchDotFallbackForPath: path name: name];
  }
}

- (void)appDidLaunch:(NSNotification *)notif
{
  NSDictionary *info = [notif userInfo];
  NSString *name = [info objectForKey: @"NSApplicationName"];
  NSString *path = [info objectForKey: @"NSApplicationPath"];
  NSNumber *ident = [info objectForKey: @"NSApplicationProcessIdentifier"];
  GWLaunchedApp *app;

  if ([self _isSessionNotification: notif] == NO) {
    return;
  }
  app = [self launchedAppWithPath: path andName: name];

  if (app) {
    [app setIdentifier: ident];
    
  } else { 
    /*
    * if launched by an other process
    */
    app = [GWLaunchedApp appWithApplicationPath: path
                                applicationName: name
                              processIdentifier: ident
                                   checkRunning: NO];
    
    if (app) {
      /* Always add to launchedApps so subsequent Dock clicks can find
       * the app and activate it.  Previously this was conditional on
       * [app application] (DO connection), which excluded X11 apps
       * like Chrome — causing launchAppWithPath: to return nil and
       * the activation fallback to rely on fragile X11 name matching. */
      [launchedApps addObject: app];
    }  
  }

  /*
   * Always notify the Dock for any app we track, so the Dock icon's
   * "launched" flag is set to YES.  Without this, subsequent clicks on
   * the Dock icon would launch a new instance instead of raising the
   * existing one.
   */
  if (app) {
    pid_t dockPid = ident ? (pid_t)[ident intValue] : 0;
    [[dtopManager dock] appDidLaunch: path appName: name pid: dockPid];
    [self _cancelLaunchDotFallbackForPath: path name: name];

    /* Register with X11AppManager for window activation on subsequent
     * Dock clicks.  This is needed for externally-launched apps (e.g.
     * first Dock click goes through NSWorkspace, not our launcher, so
     * they weren't registered in launchApplication:arguments:).
     * We use the PID directly from the notification — no [app application]
     * call (which would trigger connectApplication: runloop spinning). */
    if (dockPid > 0 && ![app isX11App]) {
      [app setIsX11App: YES];
      [[GWX11AppManager sharedManager] registerX11App: name
                                                 path: path
                                                  pid: dockPid];
    }
  }

  /* It has opened the file it was started with; files that wait for it
   * can go now. */
  if (name != nil) {
    [openFileQueue applicationDidFinishLaunchingForKey:name];
  }
}

- (void)appDidTerminate:(NSNotification *)notif
{
  NSDictionary *info = [notif userInfo];
  NSString *name = [info objectForKey: @"NSApplicationName"];
  NSString *path = [info objectForKey: @"NSApplicationPath"];
  GWLaunchedApp *app;

  if ([self _isSessionNotification: notif] == NO
      && [self _isTrackedProcess: [info objectForKey: @"NSApplicationProcessIdentifier"]] == NO) {
    return;
  }
  app = [self launchedAppWithPath: path andName: name];

  /*
   * Relying solely on the connection death notification misses apps that
   * never establish a connection (e.g. X11 or non-GNUstep apps). Use
   * the workspace termination notification as a fallback to update the Dock
   * and internal state.
   */
  if (app == nil && name)
    {
      NSUInteger i;

      for (i = 0; i < [launchedApps count]; i++)
        {
          GWLaunchedApp *candidate = [launchedApps objectAtIndex: i];

          if ([[candidate name] isEqual: name])
            {
              app = candidate;
              break;
            }
        }
    }

  if (app)
    {
      // Cancel any pending fallback when termination is observed
      [self _cancelLaunchDotFallbackForPath: [app path] name: [app name]];
      [self applicationTerminated: app];
    }
  else if (name)
    {
      /* Ensure undocked icons are cleared even if we did not track the app. */
      [self _cancelLaunchDotFallbackForPath: path name: name];
      [[dtopManager dock] appTerminated: path appName: name];
    }
}

- (void)appDidBecomeActive:(NSNotification *)notif
{
  if ([self _isSessionNotification: notif] == NO) {
    return;
  }
  NSDictionary *info = [notif userInfo];
  NSString *name = [info objectForKey: @"NSApplicationName"];
  NSString *path = [info objectForKey: @"NSApplicationPath"];
  GWLaunchedApp *app = [self launchedAppWithPath: path andName: name];

  if (app) {
    NSUInteger i;
    
    for (i = 0; i < [launchedApps count]; i++) {
      GWLaunchedApp *a = [launchedApps objectAtIndex: i];
      [a setActive: (a == app)];
    }
    
    activeApplication = app;

    /* If this is a non-GNUstep app (no connection), show dock dot now. */
    if ([app application] == nil && name && path) {
      pid_t pid = [app identifier] ? (pid_t)[[app identifier] intValue] : 0;
      [[dtopManager dock] appDidLaunch: path appName: name pid: pid];
      [[dtopManager dock] setAppIsX11Only: YES forPath: path name: name];
      [self _cancelLaunchDotFallbackForPath: path name: name];
    }

  } else {
    activeApplication = nil;

    /* Heuristic: even if we don't track the app, activation implies a window
       is present. Ensure the dock shows the running dot. */
    if (name && path) {
      [[dtopManager dock] appDidLaunch: path appName: name];
      [[dtopManager dock] setAppIsX11Only: YES forPath: path name: name];
      [self _cancelLaunchDotFallbackForPath: path name: name];
    }
  }
}

#pragma mark - Non-GNUstep dock dot fallback helpers

- (NSString *)_launchKeyForPath:(NSString *)path name:(NSString *)name
{
  if (!path || !name) return nil;
  return [NSString stringWithFormat:@"%@\n%@", path, name];
}

- (void)_scheduleLaunchDotFallbackForPath:(NSString *)path name:(NSString *)name
{
  NSString *key = [self _launchKeyForPath:path name:name];
  if (!key) return;
  // Avoid duplicating timers
  if ([launchDotFallbacks objectForKey:key] != nil) return;

  NSDictionary *ui = [NSDictionary dictionaryWithObjectsAndKeys:
                      path, @"path",
                      name, @"name",
                      [NSNumber numberWithInt:0], @"retryCount",
                      nil];
  NSTimer *t = [NSTimer scheduledTimerWithTimeInterval:0.5
                                                target:self
                                              selector:@selector(_launchDotFallbackTimerFired:)
                                              userInfo:ui
                                               repeats:NO];
  [launchDotFallbacks setObject:t forKey:key];
}

- (void)_cancelLaunchDotFallbackForPath:(NSString *)path name:(NSString *)name
{
  NSString *key = [self _launchKeyForPath:path name:name];
  if (!key) return;
  NSTimer *t = [launchDotFallbacks objectForKey:key];
  if (t) {
    if ([t isValid]) [t invalidate];
    [launchDotFallbacks removeObjectForKey:key];
  }
}

- (void)_launchDotFallbackTimerFired:(NSTimer *)timer
{
  NSDictionary *ui = [timer userInfo];
  NSString *path = [ui objectForKey:@"path"];
  NSString *name = [ui objectForKey:@"name"];
  int retryCount = [[ui objectForKey:@"retryCount"] intValue];
  NSString *key = [self _launchKeyForPath:path name:name];

  if (!(path.length && name.length)) {
    if (key) [launchDotFallbacks removeObjectForKey:key];
    return;
  }

  GWLaunchedApp *app = [self launchedAppWithPath:path andName:name];
  BOOL shouldShowDot = NO;
  BOOL processRunning = NO;
  pid_t appPID = 0;

  /* Check if process is running and get the PID */
  if (app) {
    NSTask *task = [app task];
    if (task) {
      processRunning = [task isRunning];
      @try { appPID = [task processIdentifier]; } @catch (id ex) { appPID = 0; }
    } else {
      NSNumber *ident = [app identifier];
      if (ident) {
        appPID = (pid_t)[ident intValue];
        processRunning = GWProcessIsAlive(appPID);
      }
    }
  }

  /* If we still don't have a PID or running status, try the Dock icon.
   * For apps launched via NSWorkspace (not our launcher), the GWLaunchedApp
   * was created in appWillLaunch: but may not have a PID yet. */
  if (appPID <= 0) {
    DockIcon *icon = [[dtopManager dock] iconForApplicationPath: path];
    if (icon) {
      appPID = [icon appPID];
    }
  }
  if (appPID > 0 && !processRunning) {
    processRunning = GWProcessIsAlive(appPID);
  }

  /* As a last resort, if the app is tracked but we couldn't determine
   * a PID, assume it might be running (the notification wouldn't fire
   * if the launch failed).  This ensures the fallback retries and
   * eventually shows the dock dot. */
  if (app && !processRunning && appPID <= 0) {
    processRunning = YES;
  }

  /* Check if a window is visible on X11 (faster response for non-GNUstep apps) */
  GWX11WindowManager *wm = [GWX11WindowManager sharedManager];
  
  /* Priority 1: Check by PID first */
  if (appPID > 0 && [wm hasWindowsForPID:appPID]) {
    shouldShowDot = YES;
  }
  
  /* Then a process it started, or with no pid known its WM_CLASS. */
  if (!shouldShowDot
      && [wm hasWindowsOfApplication: GWX11OwnershipForApplication(name, path, appPID)]) {
    shouldShowDot = YES;
  }

  /* If no window yet but process is running, retry (up to 20 times = 10s) */
  if (!shouldShowDot && processRunning && retryCount < 20) {
    NSDictionary *newUi = [NSDictionary dictionaryWithObjectsAndKeys:
                           path, @"path",
                           name, @"name",
                           [NSNumber numberWithInt:retryCount + 1], @"retryCount",
                           nil];
    NSTimer *t = [NSTimer scheduledTimerWithTimeInterval:0.5
                                                  target:self
                                                selector:@selector(_launchDotFallbackTimerFired:)
                                                userInfo:newUi
                                                 repeats:NO];
    NSTimer *oldTimer = [launchDotFallbacks objectForKey:key];
    if (oldTimer && [oldTimer isValid]) {
      [oldTimer invalidate];
    }
    [launchDotFallbacks setObject:t forKey:key];
    return;
  }

  /* Show dot if window found or final timeout with running process */
  if (shouldShowDot || (processRunning && retryCount >= 20)) {
    [[dtopManager dock] appDidLaunch:path appName:name pid:appPID];
    [[dtopManager dock] setAppIsX11Only: YES forPath: path name: name];
  }

  /* Clean up */
  if (key) {
    [launchDotFallbacks removeObjectForKey:key];
  }
}

#pragma mark - GWX11AppManagerDelegate

- (void)x11AppDidLaunch:(NSString *)appName path:(NSString *)appPath pid:(pid_t)pid
{
  if (appName == nil || appPath == nil) return;
  [[dtopManager dock] appWillLaunch:appPath appName:appName pid:pid];
}

- (void)x11AppDidTerminate:(NSString *)appName path:(NSString *)appPath
{
  if (appName == nil) return;
  
  /* Find and clean up the GWLaunchedApp entry */
  GWLaunchedApp *app = [self launchedAppWithPath:appPath andName:appName];
  if (app) {
    [self applicationTerminated:app];
  } else {
    /* Just update the dock directly if we don't have a tracked app */
    [[dtopManager dock] appTerminated:appPath appName:appName];
  }
}

- (void)x11AppWindowsDidAppear:(NSString *)appName path:(NSString *)appPath
{
  if (appName == nil || appPath == nil) return;
  
  /* Get the PID from X11AppManager for more reliable tracking */
  pid_t pid = [[GWX11AppManager sharedManager] pidForX11App:appName];
  
  [[dtopManager dock] appDidLaunch:appPath appName:appName pid:pid];
  [[dtopManager dock] setAppIsX11Only: YES forPath: appPath name: appName];
  
  /* Cancel any pending fallback timer */
  [self _cancelLaunchDotFallbackForPath:appPath name:appName];
}

#pragma mark - X11 Activation (non-GNUstep apps)

- (BOOL)_x11ActivateForApp:(GWLaunchedApp *)app
                      name:(NSString *)name
                      path:(NSString *)path
                       pid:(pid_t)knownPID
{
  GWX11WindowManager *wm = [GWX11WindowManager sharedManager];
  
  /* If app is registered with X11AppManager, use that */
  if (app && [app isX11App]) {
    return [[GWX11AppManager sharedManager] activateX11App: name];
  }
  
  pid_t pid = knownPID;
  if (pid <= 0 && [app identifier]) pid = (pid_t)[[app identifier] intValue];
  if (pid <= 0 && [app task]) {
    @try { pid = [[app task] processIdentifier]; } @catch (id ex) { pid = 0; }
  }
  
  if (pid > 0) {
    if ([wm activateWindowsForPID: pid]) {
      return YES;
    }
  }
  
  if (name) {
    return [wm activateWindowsOfApplication:
                 GWX11OwnershipForApplication(name, path, pid)];
  }
  
  return NO;
}

/* The application a workspace notification of this session is about, nil
 * when it comes from another session or is about one not launched here. */
- (GWLaunchedApp *)_launchedAppOfNotification:(NSNotification *)notif
{
  NSDictionary *info = [notif userInfo];

  if ([self _isSessionNotification: notif] == NO)
    {
      return nil;
    }
  return [self launchedAppWithPath: [info objectForKey: @"NSApplicationPath"]
                           andName: [info objectForKey: @"NSApplicationName"]];
}

- (void)appDidResignActive:(NSNotification *)notif
{
  GWLaunchedApp *app = [self _launchedAppOfNotification: notif];

  [app setActive: NO];
  if (app != nil && app == activeApplication)
    {
      activeApplication = nil;
    }
}

- (void)activateAppWithPath:(NSString *)path
                    andName:(NSString *)name
{
  [self activateAppWithPath:path andName:name pid:0];
}

/* An application without a window has nothing to raise or focus, so the
 * window manager is told which one is frontmost; the menu bar then shows its
 * menu.  The pid comes from the caller (the Dock knows it) when the app was
 * started outside Workspace and its record has none. */
- (void)makeFrontmostIfWindowless:(GWLaunchedApp *)app pid:(pid_t)pid
{
  GWX11WindowManager *wm = [GWX11WindowManager sharedManager];
  pid_t appPID = pid;

  if (appPID <= 0 && [app identifier]) {
    appPID = (pid_t)[[app identifier] intValue];
  }
  if (appPID <= 0 && [app task]) {
    @try { appPID = [[app task] processIdentifier]; } @catch (id ex) { appPID = 0; }
  }
  if (appPID > 0 && [[wm windowsForPID: appPID] count] == 0) {
    [wm makeApplicationFrontmostWithPID: appPID];
  }
}

- (void)activateAppWithPath:(NSString *)path
                    andName:(NSString *)name
                        pid:(pid_t)pid
{
  GWLaunchedApp *app = [self launchedAppWithPath: path andName: name];
  GWX11WindowManager *wm = [GWX11WindowManager sharedManager];

  if (app && [app isActive] && ![app isHidden]) {
    pid_t appPID = pid;
    if (appPID <= 0 && [app identifier]) {
      appPID = (pid_t)[[app identifier] intValue];
    }
    if (appPID <= 0 && [app task]) {
      @try { appPID = [[app task] processIdentifier]; } @catch (id ex) { appPID = 0; }
    }

    BOOL anyMinimized = NO;
    BOOL hasWindows = NO;

    if (appPID > 0) {
      NSArray *windows = [wm windowsForPID: appPID];
      hasWindows = ([windows count] > 0);
      for (GWX11WindowInfo *info in windows) {
        if ([info isIconified]) {
          anyMinimized = YES;
          break;
        }
      }
    }

    if (!hasWindows && name) {
      NSArray *windows = [wm windowsOfApplication:
                               GWX11OwnershipForApplication(name, path, appPID)];
      hasWindows = ([windows count] > 0);
      for (GWX11WindowInfo *info in windows) {
        if ([info isIconified]) {
          anyMinimized = YES;
          break;
        }
      }
    }

    if (hasWindows && !anyMinimized) {
      if (appPID > 0) {
        if ([wm iconifyWindowsForPID: appPID]) {
          return;
        }
      } else if (name && [name length] > 0) {
        if ([wm iconifyWindowsOfApplication:
                  GWX11OwnershipForApplication(name, path, 0)]) {
          return;
        }
      }
    }
  }

  if (app) {
    [app activateApplication];
    [self makeFrontmostIfWindowless: app pid: pid];
    if ([app application] == nil) {
      /* For X11/non-GNUstep apps, try PID first, then name matching */
      pid_t appPID = pid;
      if (appPID <= 0 && [app identifier]) {
        appPID = (pid_t)[[app identifier] intValue];
      }
      if (appPID > 0 && [wm activateWindowsForPID:appPID]) {
        return;
      }
      [self _x11ActivateForApp: app name: name path: path pid: appPID];
    }
  } else {
    /* Fallback: try PID first if provided, then by name */
    if (pid > 0 && [wm activateWindowsForPID:pid]) {
      return;
    }
    [self makeFrontmostIfWindowless: nil pid: pid];
    [self _x11ActivateForApp: nil name: name path: path pid: pid];
  }
}

- (void)appDidHide:(NSNotification *)notif
{
  [self _launchedAppOfNotification: notif didHide: YES];
}

- (void)_launchedAppOfNotification:(NSNotification *)notif didHide:(BOOL)hidden
{
  GWLaunchedApp *app = [self _launchedAppOfNotification: notif];

  if (app == nil)
    {
      return;
    }
  [app setHidden: hidden];
  if (hidden)
    {
      [[dtopManager dock] appDidHide: [app path] appName: [app name]];
    }
  else
    {
      [[dtopManager dock] appDidUnhide: [app path] appName: [app name]];
    }
}

/* Hide Others only reaches GNUstep applications, which hide themselves on
 * this notification; X11 applications know nothing of it, so their windows
 * are iconified here.  Those the Dock shows are hidden through their
 * application so that the Dock knows them as hidden. */
- (void)hideOtherApplicationsRequested:(NSNotification *)notif
{
  pid_t sender;
  NSUInteger i;

  if ([self _isSessionNotification: notif] == NO) {
    return;
  }
  sender = (pid_t)[[[notif userInfo] objectForKey: @"NSApplicationProcessIdentifier"] intValue];

  for (i = 0; i < [launchedApps count]; i++) {
    GWLaunchedApp *app = [launchedApps objectAtIndex: i];

    if ([app isX11App] && [[app identifier] intValue] != sender) {
      [app hideApplication];
    }
  }
  [[GWX11WindowManager sharedManager] iconifyNonGNUstepWindowsExceptPID: sender];
}

/* Show All, the counterpart of Hide Others.  A GNUstep application whose
 * icon is suppressed - as it is here - hides by miniaturizing its windows
 * and never marks itself hidden, so its own unhide does nothing; X11
 * applications have no notion of the request at all.  Bringing every
 * iconified window back covers both. */
- (void)unhideAllApplicationsRequested:(NSNotification *)notif
{
  if ([self _isSessionNotification: notif] == NO) {
    return;
  }
  [[GWX11WindowManager sharedManager] restoreIconifiedWindows];
}

- (void)appDidUnhide:(NSNotification *)notif
{
  [self _launchedAppOfNotification: notif didHide: NO];
}

- (void)unhideAppWithPath:(NSString *)path
                  andName:(NSString *)name
{
  GWLaunchedApp *app = [self launchedAppWithPath: path andName: name];

  if (app && [app isHidden]) {
    [app unhideApplication];
    /* A GNUstep application announces its unhiding itself; an X11 one
     * does not, and its icon would stay marked hidden. */
    if ([app isX11App] && [app isHidden] == NO) {
      [[dtopManager dock] appDidUnhide: path appName: name];
    }
    if ([app application] == nil) {
      [self _x11ActivateForApp: app name: name path: path pid: 0];
    } else {
      /* GNUstep app: activate with full DO+X11 window raising */
      [app activateApplication];
    }
  } else if (!app) {
    [self _x11ActivateForApp: nil name: name path: path pid: 0];
  }
}

- (void)applicationTerminated:(GWLaunchedApp *)app
{
  NSMutableArray *gone;
  NSUInteger i;

  /* The same termination arrives on several paths (connection death, task
   * end, workspace notification), and whatever runs the run loop in between
   * - the Dock update, the release of the app's proxy to the dead process -
   * can let another path finish the app while this one still uses it.  Keep
   * it alive until we are done, and handle it only once. */
  AUTORELEASE (RETAIN (app));

  if (app == activeApplication) {
    activeApplication = nil;
  }

  if ([launchedApps indexOfObjectIdenticalTo: app] == NSNotFound) {
    return;
  }

  /* Take the entries out before anything can run the run loop, and let them
   * go only later: releasing one releases its proxy, which talks to the dead
   * process and would let re-entered code see the list half updated. */
  gone = [NSMutableArray array];
  i = [launchedApps count];
  while (i-- > 0) {
    GWLaunchedApp *entry = [launchedApps objectAtIndex: i];

    if ([entry isEqual: app]) {
      [gone addObject: entry];
      [launchedApps removeObjectAtIndex: i];
    }
  }

  [[dtopManager dock] appTerminated: [app path] appName: [app name]];

  /* Files waiting for it will not be opened. */
  [openFileQueue applicationTerminatedForKey:[app name]];
}

- (GWLaunchedApp *)launchedAppWithPath:(NSString *)path
                               andName:(NSString *)name
{
  if ((path != nil) && (name != nil))
    {
      NSUInteger i;

      for (i = 0; i < [launchedApps count]; i++)
        {
          GWLaunchedApp *app = [launchedApps objectAtIndex: i];

          if (([[app path] isEqual: path]) && ([[app name] isEqual: name]))
            {
              return app;
            }
        }
    }
    
  return nil;
}

- (NSArray *)storedAppInfo
{
  NSDictionary *runningInfo = nil;
  NSDictionary *apps = nil;
  
  if (FSNLockDistributedLock(storedAppinfoLock) == NO)
    {
      return nil;
    }

  if ([fm isReadableFileAtPath: storedAppinfoPath]) {
    runningInfo = [NSDictionary dictionaryWithContentsOfFile: storedAppinfoPath];
  }
        
  [storedAppinfoLock unlock];
  
  if (runningInfo == nil) {
    return nil;
  }
  
  apps = [runningInfo objectForKey: @"GSLaunched"];
  
  if (apps != nil) {
    return [apps allValues];
  }
  
  return nil;
}

- (void)updateStoredAppInfoWithLaunchedApps:(NSArray *)apps
{
  CREATE_AUTORELEASE_POOL(arp);
  NSMutableDictionary *runningInfo = nil;
  NSDictionary *oldapps = nil;
  NSMutableDictionary *newapps = nil;
  BOOL modified = NO;
  NSUInteger i;
    
  if (FSNLockDistributedLock(storedAppinfoLock) == NO)
    {
      RELEASE (arp);
      return;
    }

  if ([fm isReadableFileAtPath: storedAppinfoPath]) {
    runningInfo = [NSMutableDictionary dictionaryWithContentsOfFile: storedAppinfoPath];
  }

  if (runningInfo == nil) {
    runningInfo = [NSMutableDictionary dictionary];
    modified = YES;
  }

  oldapps = [runningInfo objectForKey: @"GSLaunched"];
  
  if (oldapps == nil) {
    newapps = [NSMutableDictionary new];
    modified = YES;
  } else {
    newapps = [oldapps mutableCopy];
  }
  
  for (i = 0; i < [apps count]; i++)
    {
      GWLaunchedApp *app = [apps objectAtIndex: i];
      NSString *appname = [app name];
      NSDictionary *oldInfo = [newapps objectForKey: appname];

      if ([app isRunning] == NO)
        {
          if (oldInfo != nil)
            {
              [newapps removeObjectForKey: appname];
	      modified = YES;
	    }

        }
      else
        {
          NSDictionary *info = [app appInfo];

          if ([info isEqual: oldInfo] == NO) {
            [newapps setObject: info forKey: appname];
            modified = YES;
          }
        }
    }
  
  if (modified)
    {
      [runningInfo setObject: newapps forKey: @"GSLaunched"];
      [runningInfo writeToFile: storedAppinfoPath atomically: YES];
    }

  RELEASE (newapps);  
  [storedAppinfoLock unlock];
  RELEASE (arp);
}

/* Applications that are no GNUstep applications are in no registry: only
 * their windows tell that they run. Without this, every one of them started
 * before Workspace (re)started ran on with no icon in the Dock. The window
 * scan makes X round trips, so it runs on the Dock's worker thread; the
 * result is applied here on the main thread, which then lets the Dock
 * appear (DockStartupX11Apps). */
- (void)adoptRunningX11Applications
{
  Dock *dock = [dtopManager dock];

  if (dock == nil)
    return;
  [dock performLaunchRefreshSelector: @selector(adoptionScanWorker:)
                               target: self
                           withObject: [NSSet setWithArray: [launchedApps valueForKey: @"path"]]];
}

/* The application list NSWorkspace resolves names with
 * (-fullPathForApplication:), read from where libs-gui reads it, since
 * NSWorkspace does not hand out the whole list. */
/* Worker thread (the Dock's launch-refresh thread and its X connection). */
- (void)adoptionScanWorker:(NSSet *)trackedPaths
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  GWX11ClientSnapshot *snapshot = [[GWX11WindowManager sharedManager] clientSnapshot];
  NSArray *windows = [snapshot sessionWindows];
  NSMutableArray *clients = [NSMutableArray arrayWithCapacity: [windows count]];
  NSDictionary *applications;
  NSUInteger i;

  for (i = 0; i < [windows count]; i++)
    {
      GWX11WindowInfo *info = [windows objectAtIndex: i];
      NSMutableDictionary *client = [NSMutableDictionary dictionary];

      [client setObject: [NSNumber numberWithInt: (int)[info ownerPID]]
                 forKey: DockAdoptionPIDKey];
      if ([info windowInstance] != nil)
        [client setObject: [info windowInstance] forKey: DockAdoptionInstanceKey];
      if ([info windowClass] != nil)
        [client setObject: [info windowClass] forKey: DockAdoptionClassKey];
      if ([info windowName] != nil)
        [client setObject: [info windowName] forKey: DockAdoptionTitleKey];
      [client setObject: [NSNumber numberWithBool: ([info isHidden] || [info isIconified])]
                 forKey: DockAdoptionHiddenKey];
      [client setObject: [NSNumber numberWithBool: [info skipsTaskbar]]
                 forKey: DockAdoptionSkipsTaskbarKey];
      [clients addObject: client];
    }

  applications = GWWindowOwnershipInstalledApplications();
  if (applications == nil)
    NSLog(@"Dock: no application list, running applications without a "
          @"GNUstep registry entry are not adopted");
  [self performSelectorOnMainThread: @selector(applyAdoptionPlan:)
                         withObject: DockAdoptionPlan(clients, applications,
                                                      GWWindowOwnershipInstalledClassMap(),
                                                      trackedPaths)
                      waitUntilDone: NO];
  [pool release];
}

/* Main thread: the adopted applications are tracked like ones launched
 * from here, so that their termination removes the icon, a click brings
 * them forward and hiding them shows. */
- (void)applyAdoptionPlan:(NSArray *)plan
{
  Dock *dock = [dtopManager dock];
  NSUInteger i;

  for (i = 0; i < [plan count]; i++)
    {
      NSDictionary *entry = [plan objectAtIndex: i];
      NSString *path = [entry objectForKey: DockAdoptionPathKey];
      NSString *name = [entry objectForKey: DockAdoptionNameKey];
      pid_t pid = (pid_t)[[entry objectForKey: DockAdoptionPIDKey] intValue];
      GWLaunchedApp *app;

      /* Launched or reported meanwhile through the usual ways. */
      if ([self launchedAppWithPath: path andName: name] != nil)
        continue;

      /* Running before registering: registering reports a launch, which
       * would make an icon that is not running yet bounce. */
      [dock appDidLaunch: path appName: name pid: pid];
      [dock setAppIsX11Only: YES forPath: path name: name];
      app = [GWLaunchedApp x11AppWithPath: path
                                     name: name
                                      pid: pid];
      if (app == nil)
        continue;
      [launchedApps addObject: app];
      if ([[entry objectForKey: DockAdoptionHiddenKey] boolValue])
        {
          [app setHidden: YES];
          [dock appDidHide: path appName: name];
        }
    }

  [dtopManager dockSourceDidFinish: DockStartupX11Apps];
}

- (void)checkLastRunningApps
{
  NSArray *oldrunning = [self storedAppInfo];

  if (oldrunning && [oldrunning count])
    {
      NSMutableArray *toremove = [NSMutableArray array];
      NSUInteger i;
    
      for (i = 0; i < [oldrunning count]; i++)
        {
          NSDictionary *dict = [oldrunning objectAtIndex: i];
          NSString *name = [dict objectForKey: @"NSApplicationName"];
          NSString *path = [dict objectForKey: @"NSApplicationPath"];
          NSNumber *ident = [dict objectForKey: @"NSApplicationProcessIdentifier"];
          pid_t pid = (pid_t)[ident intValue];

          /* The stored list is shared by all of this user's sessions; a live
           * application on another X display is that session's to show.
           * Dead entries still pass so that they get pruned below. */
          if (name && path && ident
              && ([GWProcessOwnership isProcessOwnedByCurrentUser: pid] == NO
                  || [GWProcessOwnership isProcessInCurrentSession: pid]))
            {
              GWLaunchedApp *app = [GWLaunchedApp appWithApplicationPath: path
                                                         applicationName: name
                                                       processIdentifier: ident
                                                            checkRunning: YES];
        
              if ((app != nil) && [app isRunning])
                {
                  BOOL hidden = [app isApplicationHidden];
          
                  [launchedApps addObject: app];
                  [app setHidden: hidden];
                  [[dtopManager dock] appDidLaunch: path appName: name];

                  if (hidden)
                    {
                      [[dtopManager dock] appDidHide: path appName: name];
                    }
          
                }
              else if (app != nil)
                {
                  [toremove addObject: app];
                }
            }
        }
    
      if ([toremove count])
        {
          [self updateStoredAppInfoWithLaunchedApps: toremove];
        }
    }
}




@end


@implementation GWLaunchedApp

+ (id)appWithApplicationPath:(NSString *)apath
             applicationName:(NSString *)aname
                launchedTask:(NSTask *)atask
{
  GWLaunchedApp *app = [GWLaunchedApp new];
  
  [app setPath: apath];
  [app setName: aname];
  [app setTask: atask];
  
  if (([app name] == nil) || ([app path] == nil)) {
    DESTROY (app);
  }
  
  return AUTORELEASE (app);  
}

+ (id)appWithApplicationPath:(NSString *)apath
             applicationName:(NSString *)aname
           processIdentifier:(NSNumber *)ident
                checkRunning:(BOOL)check
{
  GWLaunchedApp *app = [GWLaunchedApp new];
  
  [app setPath: apath];
  [app setName: aname];
  [app setIdentifier: ident];
  
  if (([app name] == nil) || ([app path] == nil) || ([app identifier] == nil)) {
    DESTROY (app);
  } else if (check) {
    [app connectApplication: NO];
  }
  
  return AUTORELEASE (app);  
}

+ (id)x11AppWithPath:(NSString *)apath
                name:(NSString *)aname
                 pid:(pid_t)pid
{
  GWLaunchedApp *app = [GWLaunchedApp new];
  
  [app setPath: apath];
  [app setName: aname];
  [app setIdentifier: [NSNumber numberWithInt: pid]];
  [app setIsX11App: YES];
  
  if (([app name] == nil) || ([app path] == nil) || (pid <= 0)) {
    DESTROY (app);
    return nil;
  }
  
  /* Register with the X11 app manager for process monitoring and window management */
  [[GWX11AppManager sharedManager] registerX11App: aname
                                             path: apath
                                              pid: pid];
  
  return AUTORELEASE (app);
}

- (void)dealloc
{
  [nc removeObserver: self];

  if (conn && [conn isValid]) {
    DESTROY (application);  
    RELEASE (conn);  
  }
  
  /* Unregister from X11 app manager if needed */
  if (isX11App && name) {
    [[GWX11AppManager sharedManager] unregisterX11App: name];
  }
  
  RELEASE (name);
  RELEASE (path);
  RELEASE (identifier);
  RELEASE (task);
    
  [super dealloc];
}

- (id)init
{
  self = [super init];
  
  if (self) {
    task = nil;
    name = nil;
    path = nil; 
    identifier = nil;
    conn = nil;
    application = nil;
    active = NO;
    hidden = NO;
    isX11App = NO;
    
    gw = [Workspace gworkspace];
    nc = [NSNotificationCenter defaultCenter];      
  }
  
  return self;
}

- (NSUInteger)hash
{
  return ([name hash] | [path hash]);
}

- (BOOL)isEqual:(id)other
{
  if (other == self) {
    return YES;
  }
  
  if ([other isKindOfClass: [GWLaunchedApp class]]) {
    return ([[(GWLaunchedApp *)other name] isEqual: name]
                && [[(GWLaunchedApp *)other path] isEqual: path]);
  }
  
  return NO;
}

- (NSDictionary *)appInfo
{
  NSMutableDictionary *dict = [NSMutableDictionary dictionary];
  
  [dict setObject: name forKey: @"NSApplicationName"];
  [dict setObject: path forKey: @"NSApplicationPath"];
  
  if (identifier != nil) {
    [dict setObject: identifier forKey: @"NSApplicationProcessIdentifier"];
  }

  return [dict makeImmutableCopyOnFail: NO];
}

- (void)setTask:(NSTask *)atask
{
  if (task && (task != atask)) {
    [nc removeObserver: self
                  name: NSTaskDidTerminateNotification
                object: task];
  }

  ASSIGN (task, atask);

  if (task) {
    [nc addObserver: self
            selector: @selector(taskDidTerminate:)
                name: NSTaskDidTerminateNotification
              object: task];
  }
}

- (NSTask *)task
{
  return task;
}

- (void)setPath:(NSString *)apath
{
  ASSIGN (path, apath);
}

- (NSString *)path
{
  return path;
}

- (void)setName:(NSString *)aname
{
  ASSIGN (name, aname);
}

- (NSString *)name
{
  return name;
}

- (void)setIdentifier:(NSNumber *)ident
{
  ASSIGN (identifier, ident);
}

- (NSNumber *)identifier
{
  return identifier;
}

- (id)application
{
  [self connectApplication: NO];
  return application;
}

- (id)connectedApplication
{
  [self _connectApplicationWaiting:NO];
  return application;
}

- (BOOL)isConnected
{
  return application != nil;
}

- (void)setActive:(BOOL)value
{
  active = value;
}

- (BOOL)isActive
{
  return active;
}

- (void)activateApplication
{
  /* First, try DO-based activation (works for GNUstep apps with a
   * live connection).  This is safe — sending a message to a nil
   * proxy is a no-op, and exceptions are caught. */
  NS_DURING
    {
      [application activateIgnoringOtherApps: YES];
      [application arrangeInFront: nil];
    }
  NS_HANDLER
    {
    }
  NS_ENDHANDLER

  /* Also try X11AppManager activation and direct PID-based X11 raising.
   * For X11 apps this is the primary path; for GNUstep apps it serves as
   * a backup if the DO activation above didn't raise windows reliably. */
  {
    GWX11WindowManager *wm = [GWX11WindowManager sharedManager];
    
    [[GWX11AppManager sharedManager] activateX11App: name];

    pid_t appPID = 0;
    if (identifier) {
      appPID = (pid_t)[identifier intValue];
    }
    if (appPID <= 0 && task) {
      @try { appPID = [task processIdentifier]; } @catch (id ex) { appPID = 0; }
    }
    if (appPID > 0) {
      [wm activateWindowsForPID: appPID];
    }
  }
}    

- (void)setHidden:(BOOL)value
{
  hidden = value;
}

- (BOOL)isHidden
{
  return hidden;
}

- (void)hideApplication
{
  if (isX11App) {
    /* Use X11 window manager for X11 apps */
    if ([[GWX11AppManager sharedManager] hideX11App: name]) {
      hidden = YES;
    }
    return;
  }
  
  NS_DURING
    {
      [application hide: nil];
    }
  NS_HANDLER
    {
    }
  NS_ENDHANDLER
}    

- (void)unhideApplication
{
  if (isX11App) {
    /* Use X11 window manager for X11 apps */
    if ([[GWX11AppManager sharedManager] unhideX11App: name]) {
      hidden = NO;
    }
    return;
  }
  
  NS_DURING
    {
  [application unhideWithoutActivation];
    }
  NS_HANDLER
    {
    }
  NS_ENDHANDLER
}    

- (BOOL)isApplicationHidden
{
  if (isX11App) {
    /* For X11 apps, check if they have visible windows */
    return ![[GWX11AppManager sharedManager] x11AppHasVisibleWindows: name];
  }
  
  BOOL apphidden = NO;
  
  if (application != nil) {
    NS_DURING
      {
    apphidden = [application isHidden];
      }
    NS_HANDLER
      {
      }
    NS_ENDHANDLER
  }
  
  return apphidden;
}

- (BOOL)isRunning
{
  /* For X11 apps, check if the process still exists by PID */
  if (isX11App) {
    return GWProcessIsAlive((pid_t)[identifier intValue]);
  }
  
  /* For GNUstep apps, check if we have a DO connection */
  if (application != nil) {
    return YES;
  }
  
  /* Also check if we have a task that's still running */
  if (task != nil) {
    @try {
      return [task isRunning];
    } @catch (id ex) {
      return NO;
    }
  }
  
  /* Check by PID as a last resort */
  return GWProcessIsAlive((pid_t)[identifier intValue]);
}

- (void)terminateApplication 
{  
  if (isX11App) {
    /* For X11 apps, use the X11 app manager to quit gracefully */
    [[GWX11AppManager sharedManager] quitX11App: name timeout: 5.0];
    return;
  }
  
  if (application) {
    NS_DURING
      {
    [application terminate: nil];
      }
    NS_HANDLER
      {
      }
    NS_ENDHANDLER
  } else { 
    /* if the app has no DO connection */
    [gw applicationTerminated: self];
  }
}

- (void)taskDidTerminate:(NSNotification *)notif
{
  if ([notif object] == task) {
    [gw applicationTerminated: self];
  }
}

/* DO rootProxy for a registered app name, bounded.  The one-shot class
 * convenience rootProxyForConnectionWithRegisteredName:host: runs the main
 * run loop in NSConnectionReplyMode waiting for the reply with NO request
 * timeout, so a wedged or dead peer (an app from a previous session whose DO
 * registration lingers) hangs the Workspace's main thread at startup forever.
 * That also freezes the DriveUI server (it posts to the main thread), which
 * makes every UI test that activates the Workspace time out.  Look the name
 * up first and bound rootProxy with request AND reply timeouts so a dead
 * peer fails fast instead of blocking startup: requestTimeout bounds the
 * send, replyTimeout bounds the wait for the rootproxy reply (whose default
 * is five minutes). */
- (id)_boundedRootProxyForRegisteredName:(NSString *)aName host:(NSString *)aHost
{
  NSConnection *c = [NSConnection connectionWithRegisteredName: aName host: aHost];
  if (c == nil)
    {
      return nil;
    }
  [c setRequestTimeout: 2.0];
  [c setReplyTimeout: 2.0];
  return [c rootProxy];
}

/* YES if the stored identifier is a live process whose executable lives
 * inside the recorded application path.  A stale session entry can carry a
 * PID that has since been reused by an unrelated process; connecting to
 * such a name would stall startup for nothing, so reused or vanished PIDs
 * are rejected before any DO handshake. */
- (BOOL)identifierBelongsToApplication
{
  pid_t pid;

  if (identifier == nil || (pid = (pid_t)[identifier intValue]) <= 0)
    {
      return NO;
    }

#if defined(__linux__)
  {
    NSString *exePath = [GWProcessOwnership executablePathOfProcess: pid];
    NSString *dir;

    if (exePath == nil)
      {
        return NO;    /* process is gone */
      }

    dir = [path stringByStandardizingPath];
    dir = [dir stringByDeletingLastPathComponent];
    return [exePath hasPrefix: [dir stringByAppendingString: @"/"]];
  }
#else
  return YES;   /* BSDs: fall back to the bounded DO handshake */
#endif
}

- (void)connectApplication:(BOOL)showProgress
{
  [self _connectApplicationWaiting:YES];
}

/* With wait, a task that still runs gets one more try a moment later. */
- (void)_connectApplicationWaiting:(BOOL)wait
{
  if (application == nil) {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    NSString *host = [defaults stringForKey: @"NSHost"];
    id app = nil;

    /* The stored PID may have been reused by an unrelated process since the
     * last session; skip the handshake entirely in that case. */
    if (identifier != nil && ![self identifierBelongsToApplication])
      {
        DESTROY (task);
        return;
      }

    if (host == nil) {
	    host = @"";
	  } else {
	    NSHost *h = [NSHost hostWithName: host];

      if ([h isEqual: [NSHost currentHost]]) {
	      host = @"";
	    }
	  }
  
    app = [self _boundedRootProxyForRegisteredName: name host: host];
    if (app == nil) {
      if ((task == nil || [task isRunning] == NO)) {
        DESTROY (task);
        return;
      }

      // Non-blocking: try once quickly without UI, then return.
      if (wait) {
        GWProcessStartupRunLoop(0.05);
        app = [self _boundedRootProxyForRegisteredName:name host:host];
      }
    }
    if (app) {
      NSConnection *c = [app connectionForProxy];

      [nc addObserver: self
             selector: @selector(connectionDidDie:)
                 name: NSConnectionDidDieNotification
               object: c];
      application = app;
      RETAIN (application);
      ASSIGN (conn, c);
    }
  }
}

- (void)connectionDidDie:(NSNotification *)notif
{
  if (conn == (NSConnection *)[notif object]) {
    [nc removeObserver: self
	                name: NSConnectionDidDieNotification
	              object: conn];

    DESTROY (application);
    DESTROY (conn);
    

    [gw applicationTerminated: self];
  }
}

#pragma mark - X11 App Accessors

- (BOOL)isX11App
{
  return isX11App;
}

- (void)setIsX11App:(BOOL)value
{
  isX11App = value;
}

@end


@implementation NSWorkspace (WorkspaceApplication)

- (id)_workspaceApplication
{
  return [Workspace gworkspace];
}

@end

