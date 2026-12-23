/* Workspace.m
 *  
 * Copyright (C) 2003-2016 Free Software Foundation, Inc.
 *
 * Author: Enrico Sersale <enrico@imago.ro>
 *         Riccardo Mottola
 * Date: August 2001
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

#include "config.h"

#import <objc/runtime.h>
#import "GWRecentFolders.h"
#import "FileViewer/GWRewindPanel.h"
#import "GWCommandWindow.h"
#import "CompletionField.h"

/* the following for getrlimit */
#include <sys/types.h>
#include <sys/time.h>
#include <unistd.h>
#include <sys/stat.h>
#ifdef HAVE_SYS_RESOURCE_H
#include <sys/resource.h>
#endif
/* getrlimit */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import <GNUstepGUI/GSInfoPanel.h>
#import <GNUstepBase/GNUstep.h>

#import "GWFunctions.h"
#import "GWMenuCommands.h"
#import "GWModifierState.h"
#import "GWToolPath.h"
#import "ISOWrite/BlockDeviceInfo.h"
#import "FSNodeRep.h"
#import "FSNCutMarker.h"
#import "FSNSpringLoader.h"
#import "FSNFunctions.h"
#import "FSNAuthorization.h"
#import "FSNAlias.h"
#import "FSNAliasFile.h"
#import "FSNLocationFile.h"
#import "GWViewerChrome.h"
#import "GWStationery.h"
#import "Workspace.h"
#import "GWWatchEventCoalescer.h"
#import "GWScaleFactor.h"
#import "GWModalEditMenu.h"

#import "Dialogs.h"
#import "AppDataTrash.h"
#import "OpenWithController.h"
#import "RunExternalController.h"
#import "Preferences/PrefController.h"
#import "Preferences/DesktopPref.h"
#import "GWApplicationLauncher.h"
#import "GWURLOpener.h"
#import "GWVolumeNaming.h"
#import "GWDesktopManager.h"
#import "VolumeManager.h"
#import "GWDesktopWindow.h"
#import "GWDockWindow.h"
#import "Dock.h"
#import "GWTrashFlight.h"
#import "GWViewersManager.h"
#import "GWNavigationHistory.h"
#import "ViewOptions/GWViewOptionsPanel.h"
#import "GWViewer.h"
#import "GWSearchController.h"
#import "GWSmartFolders.h"
#import "Inspector.h"
#import "LookInside/GWLookInsideController.h"
#import "Operation.h"
#import "GWTrashOrigins.h"
#import "History/History.h"
#import "X11AppSupport.h"
#import "Thumbnailer/GWThumbnailer.h"
#import "GWThumbnailStore.h"
#import "GSGlobalShortcutsManager.h"
#import "GSFileMetadata.h"
#import "DSStore.h"
#import "DSStoreInfo.h"
#import "GWViewSettingsManager.h"
#import "GWFontWatcher.h"
#import "GWIdleHeapTrim.h"
#import "GWApplicationRegistry.h"
#import "GWMetaArchive.h"
#import "FSNIconsView.h"
#import "GWMetadataProvider.h"
#import "FSNBrowser.h"
#import "LookInside/GWLookInsideColumnPreviewProvider.h"
#import "GWIconPositionStore.h"
#import "GWExtensionsManager.h"
#import "GWAlignLogically.h"
#import "GWArchiveOperation.h"
#import "Network/NetworkFSNode.h"
#import "Network/SMBDiscovery.h"
#import "Network/NetworkServiceManager.h"
#import "Network/NetworkServiceItem.h"
#import "Network/NetworkVolumeManager.h"
#import "AVFSMount.h"
#import "LowDiskWarn.h"
#import "GWListenerModes.h"
#import "GWOpenFileQueue.h"
#if HAVE_DBUS
#import "DBusConnection.h"
#import "FileManagerDBusInterface.h"
#endif


static NSString *defaulteditor = @"nedit.app";
static NSString *defaultxterm = @"xterm";

static Workspace *gworkspace = nil;

/* Whether items may be added to or taken from the folder at path, by the
 * user or once they authenticate (the file operation asks for that); the
 * user is told when not. */
static BOOL folderTakesChanges(Class c, NSString *path)
{
  if (FSNCanChangeDirectoryWithAuthorization(path))
    {
      return YES;
    }
  showAlertNoPermission(c, path);
  return NO;
}

/* Forward declarations for methods resolved at runtime on container/view objects.
 * Avoids method-not-found warnings when calling on `id` typed objects. */
@interface NSObject (WorkspaceForwardDecls)
- (void)workspaceWillUnmountVolumeAtPath:(NSString *)vpath;
- (void)workspaceDidUnmountVolumeAtPath:(NSString *)vpath;
- (void)setCustomIconPositions:(NSDictionary *)positions;
- (NSArray *)icons;
- (void)cleanupIconPositions;
- (void)batchRepositionIcons:(NSArray *)icons toCenterPoints:(NSArray *)points;
@end

@interface Workspace (PrivateMethods)
- (void)_updateTrashContents;

/* "Move to Trash", played out as a flight of the selected icons into the
 * Dock's Trash icon (see GWTrashFlight.h) once - and only once - the
 * recycle is actually confirmed; falls back to a plain, unanimated recycle
 * when there is nothing to animate from. */
- (void)recycleFiles:(NSArray *)files
         fromBasePath:(NSString *)basePath
            filePaths:(NSArray *)filePaths;
- (NSArray *)trashFlightSourcesForPaths:(NSArray *)paths;
- (NSArray *)trashFlightSourcesInKeyWindowForPaths:(NSArray *)paths;
- (NSArray *)trashFlightSourcesInOpenWindowsForPaths:(NSArray *)paths;
- (void)trashExternalPathsOnMainThread:(NSDictionary *)request;
- (BOOL)pathsAreAllShownByTheDesktop:(NSArray *)paths;
- (void)recycleFiles:(NSArray *)files
         fromBasePath:(NSString *)basePath
            filePaths:(NSArray *)filePaths
           confirmed:(BOOL)confirmed;
- (void)setTrashFlightSources:(NSArray *)sources hidden:(BOOL)hidden;
- (void)startTrashFlightForFilePaths:(NSArray *)filePaths;

/* The Preferences window, built the first time it is asked for rather than
 * before the desktop is shown. */
- (PrefController *)preferencesController;
@end

@interface Workspace ()
- (void)goToFolderAtPath:(NSString *)path;
- (id)_frontFolderViewer;
- (NSString *)_rewindFolder;
- (void)_updateRewindItemsInGoMenu;
- (void)_rebuildRecentFoldersMenu;
- (id)iconViewForCommand:(id)sender;
- (NSString *)shownFolderPathOfWindow:(id)window;
- (void)showInfoOfShownFolder:(id)sender;
- (BOOL)pathsAreInTrash:(NSArray *)paths;
- (void)putBack:(id)sender;
- (void)putBackItems:(NSArray *)putBackOps;
@end

/* Watches for the ONE GWFileSystemWillChangeNotification that means "this
 * particular recycle was actually confirmed" (matched on operation type and
 * source path).
 *
 * -performFileOperation:... does NOT block on Eau's confirmation panel: the
 * panel is shown non-modally (see the "EauAlertPanel shown non-modally" log
 * line) and the call returns at once, well before the user answers - proved
 * directly by triggering a recycle, never touching the panel, and finding
 * the file still sitting unmoved seconds later.  The real confirm/cancel
 * decision, and this notification, can therefore arrive at any later time,
 * on a later run loop turn, long after
 * -recycleFiles:fromBasePath:filePaths: below has already returned - so this
 * watcher outlives that call.  It owns itself (created with a bare +alloc,
 * never released by its creator) for exactly that reason, and releases
 * itself the moment it actually fires; if the user cancels, it simply never
 * fires and is never released, one small leaked object per cancelled Trash
 * attempt - the trade-off for never guessing at an outcome with a timer. */
@interface _GWTrashRecycleWatcher : NSObject
{
  NSString *basePath;
  NSArray *filePaths;
  Workspace *workspace;
  BOOL fired;
}
- (id)initWithBasePath:(NSString *)aBasePath
              filePaths:(NSArray *)aFilePaths
              workspace:(Workspace *)aWorkspace;
- (void)willChange:(NSNotification *)notif;
@end

@implementation _GWTrashRecycleWatcher

- (id)initWithBasePath:(NSString *)aBasePath
              filePaths:(NSArray *)aFilePaths
              workspace:(Workspace *)aWorkspace
{
  self = [super init];

  if (self)
    {
      ASSIGN (basePath, aBasePath);
      ASSIGN (filePaths, aFilePaths);
      workspace = aWorkspace;  /* not retained: the app singleton outlives this */
    }

  return self;
}

- (void)dealloc
{
  RELEASE (basePath);
  RELEASE (filePaths);
  [super dealloc];
}

- (void)willChange:(NSNotification *)notif
{
  NSDictionary *info = (NSDictionary *)[notif object];

  /* Guards against a stray notification from some other, unrelated
   * operation that happens to fire while this one is still waiting -
   * matched on operation type and source, the same fields
   * -fileSystemDidChange: already keys off. */
  if (fired
      || ![[info objectForKey: @"operation"] isEqual: NSWorkspaceRecycleOperation]
      || ![[info objectForKey: @"source"] isEqual: basePath])
    return;

  fired = YES;
  [[NSNotificationCenter defaultCenter] removeObserver: self];
  [workspace startTrashFlightForFilePaths: filePaths];
  RELEASE (self);   /* balances the +1 -recycleFiles:... created us with */
}

@end

/* NSMenu -update checks only the submenus it shows itself, and the menu
 * bar shows them all elsewhere: every menu is checked. */
/* A window Close Window may close: one with a close button that is
 * neither the Desktop nor the Dock. */
static BOOL isClosableWindow(NSWindow *win)
{
  return win != nil && ([win styleMask] & NSClosableWindowMask)
         && [win isKindOfClass: [GWDesktopWindow class]] == NO
         && [win isKindOfClass: [GWDockWindow class]] == NO;
}

static void updateMenuTree(NSMenu *menu)
{
  NSEnumerator *e = [[menu itemArray] objectEnumerator];
  NSMenuItem *item;

  [menu update];
  while ((item = [e nextObject]) != nil)
    {
      if ([item hasSubmenu])
        {
          updateMenuTree([item submenu]);
        }
    }
}

/* The icon arrangement that keeps a Sort By order. */
static FSNIconsArrangement GWArrangementForSortType(NSInteger sortType)
{
  switch (sortType) {
  case FSNInfoNameType:
    return FSNIconsArrangeName;
  case FSNInfoKindType:
    return FSNIconsArrangeKind;
  case FSNInfoDateType:
    return FSNIconsArrangeDateModified;
  case FSNInfoSizeType:
    return FSNIconsArrangeSize;
  default:
    return FSNIconsArrangeNone;
  }
}

@implementation Workspace

#ifndef byname
  #define byname 0
  #define bykind 1
  #define bydate 2
  #define bysize 3
  #define byowner 4
#endif


#ifndef TSHF_MAXF
  #define TSHF_MAXF 999
#endif

+ (void)initialize
{
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *userPrefs = [@"~/Library/Preferences/org.gnustep.Workspace.plist" stringByExpandingTildeInPath];

  if (![fm fileExistsAtPath: userPrefs])
    {
      NSString *localPrefs = @"/Local/Library/Preferences/GlobalDefaults/org.gnustep.Workspace.plist";
      NSString *systemPrefs = @"/System/Library/Preferences/GlobalDefaults/org.gnustep.Workspace.plist";
      NSDictionary *d = nil;

      if ([fm fileExistsAtPath: localPrefs])
        {
          d = [NSDictionary dictionaryWithContentsOfFile: localPrefs];
        }
      else if ([fm fileExistsAtPath: systemPrefs])
        {
          d = [NSDictionary dictionaryWithContentsOfFile: systemPrefs];
        }

      if (d != nil)
        {
          [defaults registerDefaults: d];
        }
    }

  [defaults setObject: @"Workspace" 
               forKey: @"DesktopApplicationName"];
  [defaults setObject: @"gworkspace" 
               forKey: @"DesktopApplicationSelName"];
  [defaults synchronize];
}

+ (Workspace *)gworkspace
{
  if (gworkspace == nil) {
    gworkspace = [[Workspace alloc] init];
  }	
  return gworkspace;
}

+ (void)registerForServices
{
  NSArray *sendTypes = [NSArray arrayWithObjects: NSFilenamesPboardType, nil];	
  NSArray *returnTypes = [NSArray arrayWithObjects: NSFilenamesPboardType, nil];	
  [NSApp registerServicesMenuSendTypes: sendTypes returnTypes: returnTypes];
}

/* Here and not beside the links in WorkspaceServices.m: with a handler in
 * both it and WorkspaceOpening.m the Windows linker finds the NSException
 * type info defined twice. */
- (void)disconnectDaemons
{
  id fswatcher = [fswatcherLink proxy];

  if (fswatcher != nil) {
    NS_DURING
      [fswatcher unregisterClient: (id <FSWClientProtocol>)self];
    NS_HANDLER
    NS_ENDHANDLER
  }
  [fswatcherLink disconnect];
  [ddbdLink disconnect];
  [mdextractorLink disconnect];
}

- (void)dealloc
{
  [self disconnectDaemons];
  DESTROY (fswatcherLink);
  DESTROY (ddbdLink);
  DESTROY (mdextractorLink);
  [[NSDistributedNotificationCenter defaultCenter] removeObserver: self];
  [wsnc removeObserver: self];
  [[NSNotificationCenter defaultCenter] removeObserver: self];
  RELEASE (gwProcessName);
  RELEASE (gwBundlePath);
  RELEASE (defEditor);
  RELEASE (defXterm);
  RELEASE (defXtermArgs);
  RELEASE (selectedPaths);
  RELEASE(recentFolderPathsShown);
  RELEASE (trashContents);
  RELEASE (trashPath);
  RELEASE (watchedPaths);
  RELEASE(watchEvents);
  RELEASE (history);
  RELEASE (infoPanel);
  RELEASE (openWithController);
  RELEASE (openWithMenu);
  RELEASE (vwrsManager);
  RELEASE (dtopManager);
  DESTROY (inspector);
  DESTROY (fileOpsManager);
  RELEASE (launchedApps);
  [openFileQueue invalidate];
  DESTROY(openFileQueue);
  if (launchDotFallbacks) {
    // Invalidate any pending timers and release the dictionary
    NSEnumerator *enm = [[launchDotFallbacks allValues] objectEnumerator];
    id t = nil;
    while ((t = [enm nextObject])) {
      if ([t isKindOfClass:[NSTimer class]] && [t isValid]) {
        [(NSTimer *)t invalidate];
      }
    }
    RELEASE(launchDotFallbacks);
  }
  RELEASE (storedAppinfoPath);
  RELEASE (storedAppinfoLock);
  DESTROY (lowDiskWarn);
  [idleHeapTrim invalidate];
  DESTROY (idleHeapTrim);

#if HAVE_DBUS
  DESTROY (fileManagerDBusInterface);
#endif
    
  [super dealloc];
}

- (void)applicationWillFinishLaunching:(NSNotification *)aNotification
{
  NSUserDefaults *defaults;
  id entry;
  BOOL boolentry;
  NSArray *extendedInfo;
  NSMenu *menu;
  NSString *lockpath;
  NSUInteger i;
  
  GWInstallX11IOErrorLogger();
    
  [[self class] registerForServices];
  
  ASSIGN (gwProcessName, [[NSProcessInfo processInfo] processName]);
  ASSIGN (gwBundlePath, [[NSBundle mainBundle] bundlePath]);
  
  fm = [NSFileManager defaultManager];
  ws = [NSWorkspace sharedWorkspace];
  fsnodeRep = [FSNodeRep sharedInstance];
  /* Supply FSNode with the Finder-metadata provider so cells/views can read
   * label colours, invisibility, custom icons and icon positions without
   * depending on the metadata implementation directly. */
  [fsnodeRep setMetadataProvider: [GWMetadataProvider sharedProvider]];
  [FSNBrowser setPreviewProvider: [GWLookInsideColumnPreviewProvider sharedProvider]];
  [fsnodeRep setIconPositionStore: [GWIconPositionStore sharedStore]];
  /* Let external .gwext bundles decorate nodes and extend the context menu. */
  [fsnodeRep setDecorationDelegate: [GWExtensionsManager defaultManager]];
  /* Disks go by their file system label wherever a name is shown. */
  [fsnodeRep setVolumeNaming:[GWVolumeNaming sharedNaming]];
  [[GWExtensionsManager defaultManager] loadExtensions];


	    
  defaults = [NSUserDefaults standardUserDefaults];
  [defaults setObject: gwProcessName forKey: @"GSWorkspaceApplication"];
        
  entry = [defaults objectForKey: @"reserved_names"];
  if (entry) 
    {
      [fsnodeRep setReservedNames: entry];
    } 
  else 
    {
      [fsnodeRep setReservedNames: [NSArray arrayWithObjects: @".gwsort", nil]];
    }
        
  entry = [defaults stringForKey: @"defaulteditor"];
  if (entry == nil)
    {
      defEditor = [[NSString alloc] initWithString: defaulteditor];
    } 
  else 
    {
      ASSIGN (defEditor, entry);
    }

	entry = [defaults stringForKey: @"defxterm"];
	if (entry == nil) {
		defXterm = [[NSString alloc] initWithString: defaultxterm];
	} else {
		ASSIGN (defXterm, entry);
  }

	entry = [defaults stringForKey: @"defaultxtermargs"];
	if (entry == nil) {
		defXtermArgs = nil;
	} else {
		ASSIGN (defXtermArgs, entry);
  }
  
  teminalService = [defaults boolForKey: @"terminal_services"];
  [self setUseTerminalService: teminalService];
  		
	entry = [defaults objectForKey: @"default_sortorder"];	
	if (entry == nil) { 
		[defaults setObject: @"0" forKey: @"default_sortorder"];
    [fsnodeRep setDefaultSortOrder: byname];
	} else {
    [fsnodeRep setDefaultSortOrder: [entry intValue]];
	}

  boolentry = [defaults boolForKey: @"GSFileBrowserHideDotFiles"];
  [fsnodeRep setHideSysFiles: boolentry];

	entry = [defaults objectForKey: @"hiddendirs"];
	if (entry) {
    [fsnodeRep setHiddenPaths: entry];
	} 

  maxHistoryCache =
    (int)GWNavigationHistoryLimitFromDefault([defaults objectForKey: @"history_cache"]);
  
  dontWarnOnQuit = [defaults boolForKey: @"NoWarnOnQuit"];

  if ([defaults objectForKey: @"use_thumbnails"] == nil)
    boolentry = YES;
  else
    boolentry = [defaults boolForKey: @"use_thumbnails"];
  [fsnodeRep setUseThumbnails: boolentry];
  
  selectedPaths = [[NSArray alloc] initWithObjects: NSHomeDirectory(), nil];
  trashContents = [NSMutableArray new];
  ASSIGN (trashPath, [self trashPath]);
  [self _updateTrashContents];
  
  // Create standard user directories in $HOME if they don't exist
  [self createStandardUserDirectories];
  
  watchedPaths = [[NSCountedSet alloc] initWithCapacity: 1];
  /* __block, so the block does not retain self: the coalescer goes with it. */
  {
    __block Workspace *gw = self;

    watchEvents = [[GWWatchEventCoalescer alloc] initWithHandler:^(NSDictionary *info) {
      [gw watchedPathChangeArrived:info];
    }];
  }
  fswnotifications = YES;
  [self connectFSWatcher];
    
  dtopManager = [GWDesktopManager desktopManager];
    
  storedAppinfoPath = [NSTemporaryDirectory() stringByAppendingPathComponent: @"GSLaunchedApplications"];
  RETAIN (storedAppinfoPath); 
  lockpath = [storedAppinfoPath stringByAppendingPathExtension: @"lock"];   
  storedAppinfoLock = [[NSDistributedLock alloc] initWithPath: lockpath];

  launchedApps = [NSMutableArray new];   
  activeApplication = nil;   
  openFileQueue = [[GWOpenFileQueue alloc] initWithDelegate:(id<GWOpenFileQueueDelegate>)self];
  /* Files are handed to Workspace while a modal panel runs, too. */
  [openFileQueue setRunLoopModes:[NSArray arrayWithObjects:NSDefaultRunLoopMode,
                                                           NSModalPanelRunLoopMode, nil]];

  if ([defaults boolForKey: @"no_desktop"] == NO)
  { 
    [dtopManager activateDesktop];

  }

  /* The Dock shows once it knows the applications that are running; asked
   * for now, the window scan runs on its thread while the menu is built,
   * and the Dock comes up right after the desktop. */
  [self initializeWorkspace];

  /* The menu is built once the desktop is on screen, which is what the
   * user waits for at login; the menu bar shows the menu as soon as the
   * desktop window has it. */
  [self createMenu];
  /* The information the installed modules add under icons, offered only
   * when there is one. */
  extendedInfo = [fsnodeRep availableExtendedInfoNames];
  if ([extendedInfo count] > 0)
    {
      NSMenu *viewMenu = [[[NSApp mainMenu] itemWithTitle: NSLocalizedString(@"View", @"")] submenu];
      NSInteger index = [viewMenu indexOfItemWithTitle: NSLocalizedString(@"Sort By", @"")];
      NSMenuItem *showItem = [[[NSMenuItem alloc] initWithTitle: NSLocalizedString(@"Show", @"")
                                                         action: NULL
                                                  keyEquivalent: @""] autorelease];

      menu = AUTORELEASE ([NSMenu new]);
      for (i = 0; i < [extendedInfo count]; i++)
        {
          [menu addItemWithTitle: [extendedInfo objectAtIndex: i]
                          action: @selector(setExtendedShownType:)
                   keyEquivalent: @""];
        }
      [showItem setSubmenu: menu];
      [viewMenu insertItem: [NSMenuItem separatorItem] atIndex: index];
      [viewMenu insertItem: showItem atIndex: index];
    }
  [dtopManager takeMainMenu];

  history = [[History alloc] init];
  
  openWithController = [[OpenWithController alloc] init];
  runExtController = [[RunExternalController alloc] init];
  	    
  
  vwrsManager = [GWViewersManager viewersManager];
  [[GWViewOptionsPanel sharedPanel] setViewersManager: vwrsManager];
  /* Folders spring open under a drag through the viewers manager, which
     knows what kind of window each folder lives in. */
  [[FSNSpringLoader sharedLoader] setDelegate: vwrsManager];
  // Don't open viewer windows on startup - just show desktop
  // [vwrsManager showViewers];
  
  inspector = [Inspector new];
  
  fileOpsManager = [Operation new];
  /* Undo and Redo run through the same controller as every file
   * operation, so they get its progress window, locking and change
   * notifications. */
  [[GWFileUndoStack sharedStack] setPerformer: fileOpsManager];
  [[GWFileUndoStack sharedStack] setTrashPath: trashPath];
  [fsnodeRep setTrashPath: trashPath];
  
  [self connectDDBd];
  
  if ([defaults boolForKey: @"GSMetadataIndexingEnabled"]) {
    [self connectMDExtractor];
  }
    
  [defaults synchronize];
  terminating = NO;
  
  [self setContextHelp];
}

static BOOL (*orig_getInfoForFile)(id, SEL, NSString*, NSString**, NSString**);

static BOOL swizzled_getInfoForFile(id self, SEL _cmd, NSString *fullPath, NSString **appName, NSString **type)
{
  BOOL result = orig_getInfoForFile(self, _cmd, fullPath, appName, type);
  if (result == YES && *appName != nil) {
    return YES;
  }
  NSString *ext = [fullPath pathExtension];
  if ([ext length] == 0) {
    NSString *filename = [[fullPath lastPathComponent] lowercaseString];
    *appName = [self getBestAppInRole: nil forExtension: filename];
    if (*appName != nil) {
      *type = NSPlainFileType;
      return YES;
    }
  }
  return result;
}

- (void)_swizzleGetInfoForFileForNoExtensionFiles
{
  Class cls = [NSWorkspace class];
  SEL sel = @selector(getInfoForFile:application:type:);
  Method m = class_getInstanceMethod(cls, sel);
  if (m) {
    orig_getInfoForFile = (BOOL (*)(id, SEL, NSString*, NSString**, NSString**))method_getImplementation(m);
    method_setImplementation(m, (IMP)swizzled_getInfoForFile);
  }
}

- (void)applicationDidFinishLaunching:(NSNotification *)aNotification
{
  /* A DO write to a dead or overloaded peer (an app the user closed, or the
   * DO port churning under load) raises SIGPIPE; a library can reset the
   * disposition to SIG_DFL after main(), whose default action terminates the
   * Workspace mid-operation.  Re-assert the ignore here, after everything is
   * loaded. */
#ifndef _WIN32
  signal(SIGPIPE, SIG_IGN);
#endif

  [self _swizzleGetInfoForFileForNoExtensionFiles];

#ifdef HAVE_MDKIT
  /* Live search folders made by earlier versions become smart folders. */
  [GWSmartFolders migrateLiveSearchFolders];
#endif

  /* The manager starts its mDNS and SMB discovery when it is created and
   * keeps it up to date from then on; created here, the Network entries are
   * already known by the time the first window or the Network folder shows
   * them, instead of only starting once something asks for them. */
  [NetworkServiceManager sharedManager];

  NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
  NSNotificationCenter *dnc = [NSDistributedNotificationCenter defaultCenter];
  
  NS_DURING
    {
      [NSApp setServicesProvider:self];
      GWListenerServesModalPanels();
    }
  NS_HANDLER
    {
    }
  NS_ENDHANDLER

  [nc addObserver: self 
         selector: @selector(fileSystemWillChange:) 
             name: @"GWFileSystemWillChangeNotification"
           object: nil];

  [nc addObserver: self 
         selector: @selector(fileSystemDidChange:) 
             name: @"GWFileSystemDidChangeNotification"
           object: nil];

  [nc addObserver: self
         selector: @selector(customIconDidChange:)
             name: @"GWCustomIconDidChangeNotification"
           object: nil];

  [dnc addObserver: self 
          selector: @selector(changeDefaultEditor:) 
              name: @"GWDefaultEditorChangedNotification"
            object: nil];

  [dnc addObserver: self 
          selector: @selector(thumbnailsDidChange:) 
              name: @"GWThumbnailsDidChangeNotification"
            object: nil];

  /* Keeps the thumbnail store in step with files that come and go. */
  [[Thumbnailer sharedThumbnailer] startAutomaticChecks];

  [dnc addObserver: self 
          selector: @selector(removableMediaPathsDidChange:) 
              name: @"GSRemovableMediaPathsDidChangeNotification"
            object: nil];

  [dnc addObserver: self 
          selector: @selector(reservedMountNamesDidChange:) 
              name: @"GSReservedMountNamesDidChangeNotification"
            object: nil];
 
  [dnc addObserver: self 
          selector: @selector(hideDotsFileDidChange:) 
              name: @"GSHideDotFilesDidChangeNotification"
            object: nil];

  [dnc addObserver: self
          selector: @selector(applicationForExtensionsDidChange:)
              name: @"GWAppForExtensionDidChangeNotification"
            object: nil];

  /* Listen for user-initiated unmount notifications from the eject(1)
   * and umount(1) CLI tools, so the "Volume Removed Unexpectedly"
   * dialog is suppressed when those tools are used. */
  [dnc addObserver: self
          selector: @selector(workspaceWillUnmountFromCLI:)
              name: @"GWWorkspaceWillUnmountNotification"
            object: nil];

  /* Listen for successful unmount notifications from the eject(1) and
   * umount(1) CLI tools, so the desktop icon is removed and the volume
   * list is updated. */
  [dnc addObserver: self
          selector: @selector(workspaceDidUnmountFromCLI:)
              name: @"GWWorkspaceDidUnmountNotification"
            object: nil];

  lowDiskWarn = [[LowDiskWarn alloc] init];
  [lowDiskWarn startMonitoring];

  // Initialize font directory watcher so new fonts are picked up live
  fontWatcher = [[GWFontWatcher alloc] initWithWorkspace: self];

  // Register font directories with fswatcher so we get notified of changes
  if (fontWatcher != nil) {
    NSEnumerator *fontDirEnum = [[fontWatcher fontDirectoryPaths] objectEnumerator];
    NSString *fontDir;
    while ((fontDir = [fontDirEnum nextObject]) != nil) {
      [self addWatcherForPath: fontDir];
    }
  }

  /* An application installed while the session runs must show up in
   * Open With without logging out: it is registered once it was shown or
   * launched, with no folder watched for it. */
  applicationRegistry = [[GWApplicationRegistry alloc]
                          initWithListPath: [GWApplicationRegistry defaultListPath]
                              servicesTool: GWPathOfTool(@"make_services")];
  [[NSNotificationCenter defaultCenter] addObserver: self
                                           selector: @selector(applicationShown:)
                                               name: FSNApplicationShownNotification
                                             object: nil];

  // Initialize global shortcuts manager only if this instance is rendering the desktop
  if ([dtopManager isActive]) {
    globalShortcutsManager = [[GSGlobalShortcutsManager sharedManager] retain];
    if (![globalShortcutsManager startWithVerbose:YES]) {  // Enable verbose for debugging
      DESTROY(globalShortcutsManager);
    }
  }
  
#if HAVE_DBUS
  // Initialize and register the FileManager DBus interface
  fileManagerDBusInterface = [[FileManagerDBusInterface alloc] initWithWorkspace:self];
  if (![fileManagerDBusInterface registerOnDBus]) {
    DESTROY(fileManagerDBusInterface);
  } else {
    
    /* Messages are handled as they arrive; the Dock's service on the same
     * bus relies on this as well. */
    [[fileManagerDBusInterface dbusConnection] watchForMessages];
  }
#endif

  /* Launch builds and throws away a lot (desktop, Dock, preferences, the
     git walks of Dock folders), and so does every viewer that closes later.
     The heap is trimmed once Workspace has been quiet for a few seconds,
     the first time right after launch. */
  idleHeapTrim = [[GWIdleHeapTrim alloc] initWithDelay: 5.0
                                                target: self
                                                action: @selector(releaseFreedHeapMemory)];
  [idleHeapTrim noteActivity];
}

- (void)releaseFreedHeapMemory
{
  FSNReleaseFreedHeapMemory();
}

- (void)applicationDidBecomeActive:(NSNotification *)aNotification
{
  [self resetSelectedPaths];
}

- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)app 
{
#define TEST_CLOSE(o, w) if ((o) && ([w isVisible])) [w close]
  
  if ([fileOpsManager operationsPending]) {
    NSRunAlertPanel(nil, 
                  NSLocalizedString(@"Wait the operations to terminate!", @""),
					        NSLocalizedString(@"OK", @""), 
                  nil, 
                  nil);  
    return NSTerminateCancel;  
  }

  // Stop global shortcuts manager if it was started
  if (globalShortcutsManager) {
    [globalShortcutsManager stop];
    DESTROY(globalShortcutsManager);
  }

  // Stop font directory watcher
  if (fontWatcher) {
    [fontWatcher release];
    fontWatcher = nil;
  }
  DESTROY(applicationRegistry);
  
  [wsnc removeObserver: self];
  
  fswnotifications = NO;
  terminating = YES;

  /* Write out any icon positions still waiting on the debounce timer. */
  [[GWIconPositionStore sharedStore] flushPending];
  
  [self updateDefaults];
  
  TEST_CLOSE (prefController, [prefController myWin]);
  TEST_CLOSE (history, [history myWin]); 

  [self disconnectDaemons];
  
  [lowDiskWarn stopMonitoring];

  /* Unmount all network volumes */
  [[NetworkVolumeManager sharedManager] unmountAll];
  		
  return NSTerminateNow; 
}

- (NSString *)defEditor
{
  return defEditor;
}

- (NSString *)defXterm
{
  return defXterm;
}

- (NSString *)defXtermArgs
{
  return defXtermArgs;
}

- (GWViewersManager *)viewersManager
{
  return vwrsManager;
}

- (GWDesktopManager *)desktopManager
{
  return dtopManager;
}

- (History *)historyWindow
{
  return history;
}

- (id)rootViewer
{
  return nil;
}

- (void)showRootViewer
{
  id viewer = [vwrsManager rootViewer];
  
  if (viewer == nil) {
    [vwrsManager showRootViewer];
  } else {
    [viewer activate];
  }
}

- (void)rootViewerSelectFiles:(NSArray *)paths
{
  NSString *path = [[paths objectAtIndex: 0] stringByDeletingLastPathComponent];
  FSNode *parentnode = [FSNode nodeWithPath: path];
  NSArray *selection = [NSArray arrayWithArray: paths];
  id viewer = [vwrsManager rootViewer];
  id nodeView = nil;

  if ([paths count] == 1)
    {
      FSNode *node = [FSNode nodeWithPath: [paths objectAtIndex: 0]];
      
      if ([node isDirectory] && ([node isPackage] == NO))
        {
          parentnode = [FSNode nodeWithPath: [node path]];
          selection = [NSArray arrayWithObject: [node path]];
        }
    }
  
  if (viewer == nil)
    viewer = [vwrsManager showRootViewer];
  
  nodeView = [viewer nodeView];
  [nodeView showContentsOfNode: parentnode];
  [nodeView selectRepsOfPaths: selection];
  
  if ([nodeView respondsToSelector: @selector(scrollSelectionToVisible)])
    [nodeView scrollSelectionToVisible];
}

- (void)newViewerAtPath:(NSString *)path
{
  FSNode *targetNode = [FSNode nodeWithPath: path];


  /* Route through the canonical open: a folder opens a viewer (growing from
   * the focused viewer's icon when it is shown there). */
  if (targetNode && [targetNode hasValidPath]) {
    [vwrsManager openNode: targetNode fromViewer: nil];
  }
}

- (void)changeDefaultEditor:(NSNotification *)notif
{
  NSString *editor = [notif object];

  if (editor) {
    ASSIGN (defEditor, editor);
  }
}

- (void)changeDefaultXTerm:(NSString *)xterm 
                 arguments:(NSString *)args
{
  ASSIGN (defXterm, xterm);
  
  if ([args length]) {
    ASSIGN (defXtermArgs, args);
  } else {
    DESTROY (defXtermArgs);
  }
}

- (void)setUseTerminalService:(BOOL)value
{
  teminalService = value;
}

- (NSString *)gworkspaceProcessName
{
  return gwProcessName;
}

- (void)updateDefaults
{
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  id entry;

  if ([[prefController myWin] isVisible])
    {
      [prefController updateDefaults]; 
    }
	
  [history updateDefaults];

  [defaults setObject: [fsnodeRep hiddenPaths] 
               forKey: @"hiddendirs"];

  entry = [NSNumber numberWithInt: [fsnodeRep defaultSortOrder]];
  [defaults setObject: entry forKey: @"default_sortorder"];

  [vwrsManager updateDefaults];

  [dtopManager updateDefaults];

  [defaults setObject: defEditor forKey: @"defaulteditor"];
  [defaults setObject: defXterm forKey: @"defxterm"];
  if (defXtermArgs != nil)
    {
      [defaults setObject: defXtermArgs forKey: @"defaultxtermargs"];
    }

  [defaults setBool: teminalService forKey: @"terminal_services"];
	
  [defaults setBool: [fsnodeRep usesThumbnails]  
             forKey: @"use_thumbnails"];

  entry = [NSNumber numberWithInt: maxHistoryCache];
  [defaults setObject: entry forKey: @"history_cache"];

	[defaults synchronize];
}

- (void)setContextHelp
{
  NSHelpManager *manager = [NSHelpManager sharedHelpManager];
  NSString *help;

  help = @"History.rtfd";
  [manager setContextHelp: (NSAttributedString *)help 
                forObject: [[history myWin] contentView]];

  help = @"RunExternal.rtfd";
  [manager setContextHelp: (NSAttributedString *)help 
                forObject: [[runExtController win] contentView]];
}


- (NSAttributedString *)contextHelpFromName:(NSString *)fileName
{
  NSString *bpath = [[NSBundle mainBundle] bundlePath];
  NSString *resPath = [bpath stringByAppendingPathComponent: @"Resources"];
  NSArray *languages = [NSUserDefaults userLanguages];
  NSUInteger i;
     
  for (i = 0; i < [languages count]; i++)
    {
      NSString *language = [languages objectAtIndex: i];
      NSString *langDir = [NSString stringWithFormat: @"%@.lproj", language];  
      NSString *helpPath = [langDir stringByAppendingPathComponent: @"Help"];
      
      helpPath = [resPath stringByAppendingPathComponent: helpPath];
      helpPath = [helpPath stringByAppendingPathComponent: fileName];
      
      if ([fm fileExistsAtPath: helpPath])
	{
	  NS_DURING
	    {
	      NSAttributedString *help = [[NSAttributedString alloc] initWithPath: helpPath
							       documentAttributes: NULL];
	      return AUTORELEASE (help);
	    }
	  NS_HANDLER
	    {
	      return nil;
	    }
	  NS_ENDHANDLER;
	}
    }
  
  return nil;
}

- (int)defaultViewerType
{
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  id entry = [defaults objectForKey: @"defaultViewerType"];

  if (entry) {
    return [entry intValue];
  }

  // Default to browsing mode for backward compatibility
  return BROWSING;
}

- (void)setDefaultViewerType:(int)type
{
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  [defaults setObject: [NSNumber numberWithInt: type] forKey: @"defaultViewerType"];
  [defaults synchronize];

}

- (BOOL)validateMenuItem:(id <NSMenuItem>)anItem
{
  SEL action = [anItem action];

  /* While a dialog runs, only editing the text typed in it is on; Cut,
   * Copy, Paste and Select All reach that text (-performEditAction:). */
  if ([NSApp modalWindow] != nil) {
    return GWModalEditItemIsEnabled(anItem, [[NSApp keyWindow] firstResponder]);
  }

  // "Set Browsing/Spatial as Default" are always available: they change the
  // default viewer type for newly opened windows regardless of the current
  // selection or window.
  if (sel_isEqual(action, @selector(setDefaultBrowsingBehaviour:))
      || sel_isEqual(action, @selector(setDefaultSpatialBehaviour:)))
    {
      BOOL isSpatial = sel_isEqual(action, @selector(setDefaultSpatialBehaviour:));
      [anItem setState: ([self defaultViewerType] == (isSpatial ? SPATIAL : BROWSING))
                       ? NSOnState : NSOffState];
      return YES;
    }

  // Submenu container items (menu titles) are never disabled.
  if (sel_isEqual(action, @selector(submenuAction:)))
    {
      return YES;
    }

  // === App-level items handled directly by Workspace ===

  if (sel_isEqual(action, @selector(emptyTrash:))) {
    return ([trashContents count] != 0);
  }
  /* What is in the Trash can only go back where it came from. */
  if (anItem == trashMenuItem) {
    BOOL inTrash = [self pathsAreInTrash:selectedPaths];

    [anItem setTitle:inTrash ? NSLocalizedString(@"Put Back", @"")
                             : NSLocalizedString(@"Move to Trash", @"")];
    if (inTrash) {
      return [GWTrashOrigins putBackOperationsForPaths:selectedPaths] != nil;
    }
  }
  if (sel_isEqual(action, @selector(activateContextHelp:))) {
    return ([NSHelpManager isContextHelpModeActive] == NO);
  }
  if (sel_isEqual(action, @selector(showViewOptions:))) {
    GWViewOptionsPanel *viewOptions = [GWViewOptionsPanel sharedPanel];

    [anItem setTitle: [viewOptions isShown] ? NSLocalizedString(@"Hide View Options", @"")
                                            : NSLocalizedString(@"Show View Options", @"")];
    return [viewOptions isShown] || [viewOptions hasViewerToEdit];
  }

  // Cut/copy/paste act on text being edited or an Info window's icon, if
  // either is in front, and on the selected items otherwise.
  if (sel_isEqual(action, @selector(cut:)) || sel_isEqual(action, @selector(copy:))
      || sel_isEqual(action, @selector(paste:)))
    {
      NSResponder *editResponder = [self editResponderForAction: action];

      if (editResponder != nil)
        {
          if ([editResponder respondsToSelector: @selector(validateMenuItem:)])
            {
              return [(id)editResponder validateMenuItem: anItem];
            }
          return [editResponder respondsToSelector: action];
        }
    }
  if (sel_isEqual(action, @selector(cut:))
      || sel_isEqual(action, @selector(copy:)))
    {
      return ([self _selectedItemPathsForMenuCommand] != nil);
    }
  if (sel_isEqual(action, @selector(paste:))) {
    return [self pasteboardHasValidContent];
  }

  // Go To menu navigation commands are always available: they jump to a
  // fixed location and never depend on the current selection or window.
  if (sel_isEqual(action, @selector(goToComputer:))
      || sel_isEqual(action, @selector(goToHome:))
      || sel_isEqual(action, @selector(goToApplications:))
      || sel_isEqual(action, @selector(goToUtilities:))
      || sel_isEqual(action, @selector(goToDocuments:))
      || sel_isEqual(action, @selector(goToDesktop:))
      || sel_isEqual(action, @selector(goToDownloads:))
      || sel_isEqual(action, @selector(goToMusic:))
      || sel_isEqual(action, @selector(goToPictures:))
      || sel_isEqual(action, @selector(goToVideos:))
      || sel_isEqual(action, @selector(goToNetwork:))
      || sel_isEqual(action, @selector(goToFolder:))
      || sel_isEqual(action, @selector(connectToServer:))
      || sel_isEqual(action, @selector(showHistory:))
      || sel_isEqual(action, @selector(openRecentFolder:))
      || sel_isEqual(action, @selector(openParentFolder:)))
    {
      return YES;
    }
  if (sel_isEqual(action, @selector(openInTerminal:)))
    {
      NSArray *paths = [anItem respondsToSelector: @selector(representedObject)]
                       ? [(id)anItem representedObject] : nil;

      if ([paths isKindOfClass: [NSArray class]] == NO) {
        paths = [self _selectedItemPathsForMenuCommand];
      }
      return ([self _terminalFolderForPaths: paths] != nil);
    }

  /* The folder in front can change while the menu stays as it was built. */
  if (sel_isEqual(action, @selector(showRewind:)))
    {
      return [self _rewindFolder] != nil;
    }
  if (sel_isEqual(action, @selector(showRewindSchedule:)))
    {
      return [GWRewindPanel isScheduleAvailable];
    }

  if (sel_isEqual(action, @selector(showSummaryInfo:)))
    {
      return [selectedPaths count] > 0;
    }

  /* Named after what it compresses, as the archive will be. */
  if (sel_isEqual(action, @selector(compressFiles:)))
    {
      NSArray *items = [self _selectedItemPathsForMenuCommand];
      NSUInteger count = [items count];

      if (count == 1)
        {
          [anItem setTitle: [NSString stringWithFormat: NSLocalizedString(@"Compress “%@”", @""),
                                      [[items objectAtIndex: 0] lastPathComponent]]];
        }
      else if (count > 1)
        {
          [anItem setTitle: [NSString stringWithFormat: NSLocalizedString(@"Compress %lu Items", @""),
                                      (unsigned long)count]];
        }
      else
        {
          [anItem setTitle: NSLocalizedString(@"Compress", @"")];
        }
      return count > 0;
    }

  if (sel_isEqual(action, @selector(showOriginal:)))
    {
      return [FSNAlias canShowOriginalForPaths: selectedPaths];
    }

  if (sel_isEqual(action, @selector(cycleWindows:))) {
    return ([[self _cyclableWindows] count] > 1);
  }

  /* The order belongs to the folder, so it can only change where the user
   * may write; the check mark shows the order the front window uses. */
  if (sel_isEqual(action, @selector(sortBy:))) {
    NSString *dir = [self _sortableDirectoryForMenu];
    id view = [[self _viewerForKeyWindow] nodeView];
    BOOL current;

    /* An icon view shows the arrangement it keeps; the others the order. */
    if ([view isKindOfClass:[FSNIconsView class]]) {
      current = (dir != nil && [view arrangement] == GWArrangementForSortType([anItem tag]));
    } else {
      current = (dir != nil && [[FSNodeRep sharedInstance] sortOrderForDirectory:dir] ==
                                   (unsigned int)[anItem tag]);
    }

    [anItem setState:current ? NSOnState : NSOffState];
    return (dir != nil);
  }

  // Always-enabled app-level commands
  if (sel_isEqual(action, @selector(showViewer:))
      || sel_isEqual(action, @selector(runCommand:))
      || sel_isEqual(action, @selector(find:))
      || sel_isEqual(action, @selector(showPreferences:))
      || sel_isEqual(action, @selector(terminate:))
      || sel_isEqual(action, @selector(hide:))
      || sel_isEqual(action, @selector(hideOtherApplications:))
      || sel_isEqual(action, @selector(unhideAllApplications:))
      || sel_isEqual(action, @selector(orderFrontStandardAboutPanel:))
      || sel_isEqual(action, @selector(orderFrontStandardInfoPanel:))
      || sel_isEqual(action, @selector(orderFrontStandardInfoPanelWithOptions:))
      || sel_isEqual(action, @selector(showInfo:))
      || sel_isEqual(action, @selector(workspaceHelp:))
      || sel_isEqual(action, @selector(openGershwinHelp:))
      || sel_isEqual(action, @selector(openFeedback:))
      || sel_isEqual(action, @selector(openLegal:))
      || sel_isEqual(action, @selector(lookInside:)))
    {
      return YES;
    }

  /* Only icons have places to tidy: a folder window in list, column or
   * Item Flow view has none. */
  if (sel_isEqual(action, @selector(cleanUp:))
      || sel_isEqual(action, @selector(cleanUpBy:)))
    {
      return ([self iconViewForCommand: anItem] != nil);
    }

  /* Arranging needs a folder window - it is not offered for the Desktop.
   * Resolved from the key window, else the main window, else any viewer,
   * because with the menu bar in Menu.app no window of ours is key while the
   * menu is being validated. */
  if (sel_isEqual(action, @selector(alignLogically:)))
    {
      return ([self _viewerForKeyWindow] != nil);
    }

  /* File operations are undone application-wide, as in the Finder: the
   * title names what would be undone or redone. */
  if (sel_isEqual(action, @selector(undo:)))
    {
      GWFileUndoStack *stack = [GWFileUndoStack sharedStack];

      [anItem setTitle: [stack undoMenuTitle]];
      return [stack canUndo];
    }
  if (sel_isEqual(action, @selector(redo:)))
    {
      GWFileUndoStack *stack = [GWFileUndoStack sharedStack];

      [anItem setTitle: [stack redoMenuTitle]];
      return [stack canRedo];
    }

  // === Window-level standard operations — forward to key window ===
  if (sel_isEqual(action, @selector(performClose:)))
    {
      return [self windowToClose] != nil;
    }
  if (sel_isEqual(action, @selector(performMiniaturize:))
      || sel_isEqual(action, @selector(performZoom:)))
    {
      NSWindow *keyWindow = [NSApp keyWindow];
      if ([keyWindow respondsToSelector:@selector(validateMenuItem:)])
        return [keyWindow validateMenuItem:anItem];
      return NO;
    }

  /* Asked of the folder window itself, which knows whether it has a toolbar
   * and titles the item accordingly. */
  if (sel_isEqual(action, @selector(toggleToolbarShown:))
      || sel_isEqual(action, @selector(runToolbarCustomizationPalette:)))
    {
      NSWindow *win = [self _folderWindowForToolbarCommand];
      return (win != nil) && [win validateMenuItem: anItem];
    }

  if (sel_isEqual(action, @selector(toggleFullScreen:)))
    {
      unsigned long xwindow = [[self _frontFolderViewer] nativeWindowID];

      [anItem setTitle: [[GWX11WindowManager sharedManager] isWindowFullScreen: xwindow]
                          ? _(@"Exit Full Screen")
                          : _(@"Enter Full Screen")];
      return xwindow != 0;
    }

  /* Settings of all windows, as in Finder: always available, checked while
   * the bar is shown. */
  if (sel_isEqual(action, @selector(togglePathBar:)))
    {
      [anItem setState: [GWViewerChrome showsPathBar] ? NSOnState : NSOffState];
      return YES;
    }
  if (sel_isEqual(action, @selector(toggleStatusBar:)))
    {
      [anItem setState: [GWViewerChrome showsStatusBar] ? NSOnState : NSOffState];
      return YES;
    }

  // === View type / behaviour — enabled whenever a viewer window exists ===
  if (sel_isEqual(action, @selector(setViewerType:))
      || sel_isEqual(action, @selector(setViewerBehaviour:))
      || sel_isEqual(action, @selector(toggleInspector:))
      || sel_isEqual(action, @selector(toggleSidebar:))) {
      /* With a detached global menu (Menu.app) the viewer is not always the
       * key window when the menu validates, so resolve the target viewer from
       * the key window, else the main window, else the first live viewer.
       * Only when no viewer window exists at all (pure desktop context) are
       * these items greyed out. */
      id viewer = [self _viewerForKeyWindow];
      if (sel_isEqual(action, @selector(toggleInspector:)))
        {
          if (viewer && [viewer respondsToSelector: @selector(isInspectorShown)])
            {
              [anItem setState: [viewer isInspectorShown] ? NSOnState : NSOffState];
            }
          return (viewer != nil);
        }
      if (sel_isEqual(action, @selector(toggleSidebar:)))
        {
          /* The sidebar exists only in browsing viewers; spatial viewers do
           * not respond, so the item is greyed out there.  Mirrors the
           * Inspector item: fixed "Show Sidebar" title, checkmark when the
           * sidebar is showing. */
          if (viewer && [viewer respondsToSelector: @selector(toggleSidebar:)]
              && [viewer respondsToSelector: @selector(isSidebarShown)])
            {
              [anItem setState: [viewer isSidebarShown] ? NSOnState : NSOffState];
              return YES;
            }
          return NO;
        }
      if (sel_isEqual(action, @selector(setViewerType:)))
        {
          if (viewer && [viewer respondsToSelector: @selector(viewType)])
            {
              GWViewType vtype = [viewer viewType];
              [anItem setState: ([anItem tag] == vtype) ? NSOnState : NSOffState];
              return [viewer showsViewType: [anItem tag]];
            }
        }
      else if (sel_isEqual(action, @selector(setViewerBehaviour:)))
        {
          if (viewer && [viewer respondsToSelector: @selector(vtype)])
            {
              int vt = [viewer vtype];
              [anItem setState: ([anItem tag] == vt) ? NSOnState : NSOffState];
              return YES;
            }
        }
      /* No viewer window: this is the desktop context. */
      return NO;
    }

  // === Context-dependent file/viewer operations ===
  // Forward to the key window's delegate (GWViewer, GWSpatialViewer,
  // GWDesktopManager) via validateItem: which checks selection state,
  // writability, trash path, etc.
  id delegate = [[self menuTargetWindow] delegate];
  if ([delegate respondsToSelector:@selector(validateItem:)])
    {
      return [delegate validateItem:anItem];
    }

  // Fallback: if no window handles it, disable the item
  return NO;
}

            
- (void)fileSystemWillChange:(NSNotification *)notif
{
}

- (void)fileSystemDidChange:(NSNotification *)notif
{
  NSDictionary *info = (NSDictionary *)[notif object];
  
  if (info) { 
    CREATE_AUTORELEASE_POOL(arp);   
    NSString *source = [info objectForKey: @"source"];
    NSString *destination = [info objectForKey: @"destination"];
  
    if ([source isEqual: trashPath] || [destination isEqual: trashPath]) {
      [self _updateTrashContents];
    }

    [[ddbdLink proxy] fileSystemDidChange: [NSArchiver archivedDataWithRootObject: info]];
    
    RELEASE (arp);
  } 
}

- (void)setSelectedPaths:(NSArray *)paths
{
 
  if (paths && ([selectedPaths isEqualToArray: paths] == NO))
    {
      ASSIGN (selectedPaths, paths);
      
      [self updateOpenWithMenu];
      
      [[NSNotificationCenter defaultCenter]
 				 postNotificationName: @"GWCurrentSelectionChangedNotification"
                                               object: nil];      
    }
}

- (void)resetSelectedPaths
{
  if (selectedPaths == nil) {
    return;
  }
				
  [[NSNotificationCenter defaultCenter]
 				 postNotificationName: @"GWCurrentSelectionChangedNotification"
	 								        object: nil];    
}

- (NSArray *)selectedPaths
{
  return selectedPaths;
}

- (void)newFolder:(id)sender
{
  NSString *basePath = nil;
  NSWindow *keyWindow = [NSApp keyWindow];
  
  // Try to get the path from the active viewer
  if (keyWindow && [keyWindow respondsToSelector: @selector(delegate)]) {
    id delegate = [(NSWindow *)keyWindow delegate];
    if (delegate && [delegate respondsToSelector: @selector(newFolder)]) {
      [delegate newFolder];
      return;
    }
  }
  
  // Fall back to using selected paths
  if (selectedPaths && [selectedPaths count] > 0) {
    basePath = [selectedPaths objectAtIndex: 0];
    
    // If it's a file, use its parent directory
    BOOL isDir = NO;
    if ([fm fileExistsAtPath: basePath isDirectory: &isDir] && !isDir) {
      basePath = [basePath stringByDeletingLastPathComponent];
    }
  }
  
  // If no path was determined, use home directory
  if (!basePath) {
    basePath = NSHomeDirectory();
  }
  
  [self newObjectAtPath: basePath isDirectory: YES];
}

- (void)newObjectAtPath:(NSString *)basePath 
            isDirectory:(BOOL)directory
{
  NSString *fileName;
  NSString *operation;
  NSMutableDictionary *notifObj;  
    
	if ([self verifyFileAtPath: basePath] == NO) {
		return;
	}
	
  if (folderTakesChanges([self class], basePath) == NO)
    {
      return;
    }

  if (directory) {
    fileName = @"New Folder";
    operation = @"WorkspaceCreateDirOperation";
  } else {
    fileName = @"NewFile";
    operation = @"WorkspaceCreateFileOperation";
  }

  fileName = FSNUnusedName(fileName, basePath);

  notifObj = [NSMutableDictionary dictionaryWithCapacity: 1];		
  [notifObj setObject: operation forKey: @"operation"];	
  [notifObj setObject: basePath forKey: @"source"];	
  [notifObj setObject: basePath forKey: @"destination"];	
  [notifObj setObject: [NSArray arrayWithObject: fileName] forKey: @"files"];	

  [self performFileOperation: notifObj];
}

/* Make Alias records (issue #71) for the current selection, in the
   folder that contains it - mirroring Duplicate but writing alias
   record files instead of copies. */
- (void)makeAliasFiles:(id)sender
{
  [self performOperationOnSelection: FSNWorkspaceCreateAliasOperation];
}

/* Runs operation on the selected items, in the folder that holds them. */
- (void)performOperationOnSelection:(NSString *)operation
{
  NSString *basePath;
  NSInteger tag;

  if ([selectedPaths count] == 0)
    {
      return;
    }
  basePath = [[selectedPaths objectAtIndex: 0] stringByDeletingLastPathComponent];
  if (folderTakesChanges([self class], basePath) == NO)
    {
      return;
    }
  [self performFileOperation: operation
		      source: basePath
		 destination: basePath
		       files: [selectedPaths valueForKey: @"lastPathComponent"]
			 tag: &tag];
}

/* Show Original: a viewer on the folder that holds the original, with the
   original selected.  When it cannot be found the alias is the only thing
   left to act on, so the alert offers to discard it. */
- (void)showOriginal:(id)sender
{
  NSString *aliasPath;
  NSString *original;

  if ([FSNAlias canShowOriginalForPaths: selectedPaths] == NO)
    {
      return;
    }
  aliasPath = [selectedPaths objectAtIndex: 0];
  original = [FSNAlias originalOfItemAtPath: aliasPath];

  if (original != nil)
    {
      [self selectFile: original
        inFileViewerRootedAtPath: [original stringByDeletingLastPathComponent]];
      return;
    }

  {
    NSAlert *alert = [[[NSAlert alloc] init] autorelease];

    [alert setMessageText: [NSString stringWithFormat:
      NSLocalizedString(@"The original of \"%@\" cannot be found.", @""),
      [aliasPath lastPathComponent]]];
    [alert setInformativeText: NSLocalizedString(
      @"It may have been moved, renamed or deleted.", @"")];
    [alert addButtonWithTitle: NSLocalizedString(@"OK", @"")];
    [alert addButtonWithTitle: NSLocalizedString(@"Delete Alias", @"")];
    if ([alert runModal] == NSAlertSecondButtonReturn)
      {
        /* Already asked above; the trash path records the undo step. */
        [self recycleFiles: [NSArray arrayWithObject: [aliasPath lastPathComponent]]
               fromBasePath: [aliasPath stringByDeletingLastPathComponent]
                  filePaths: [NSArray arrayWithObject: aliasPath]
                 confirmed: YES];
      }
  }
}

/* The File menu sends duplicateFiles:; with the menu bar owned by another
 * process there is often no key window to take it, so the application
 * delegate must answer it like makeAliasFiles:, or Duplicate stays disabled. */
- (void)duplicateFiles:(id)sender
{
  [self duplicateFiles];
}

- (void)duplicateFiles
{
  [self performOperationOnSelection: NSWorkspaceDuplicateOperation];
}

- (void)deleteFiles:(id)sender
{
  [self deleteFiles];
}

- (void)deleteFiles
{
  [self performOperationOnSelection: NSWorkspaceDestroyOperation];
}

- (void)print:(id)sender
{
  NSWindow *kwin = [NSApp keyWindow];
  
  if (kwin && [kwin respondsToSelector: @selector(print:)]) {
    [kwin print: sender];
  }
}

/* The window File > Close Window closes: the key window, or when none is
 * key - the window manager has not given one the focus yet - the frontmost
 * window that has a close button.  Never the Desktop or the Dock. */
- (NSWindow *)windowToClose
{
  NSWindow *kwin = [NSApp keyWindow];
  NSWindow *win;

  if (isClosableWindow (kwin))
    {
      return kwin;
    }
  for (win in [NSApp orderedWindows])
    {
      if ([win isVisible] && isClosableWindow (win))
        {
          return win;
        }
    }
  return nil;
}

- (void)performClose:(id)sender
{
  [[self windowToClose] performClose: sender];
}

- (void)recycleFiles:(id)sender
{
  if ([self pathsAreInTrash:selectedPaths]) {
    [self putBackItems:[GWTrashOrigins putBackOperationsForPaths:selectedPaths]];
  } else if (selectedPaths && [selectedPaths count] > 0) {
    [self moveToTrash];
  }
}

- (void)moveToTrash
{
  NSArray *filePaths = [self pathsLeftAfterEjectingVolumesInPaths: selectedPaths];
  NSString *basePath;

  if ([filePaths count] == 0)
    {
      return;
    }
  basePath = [[filePaths objectAtIndex: 0] stringByDeletingLastPathComponent];
  if (folderTakesChanges([self class], basePath) == NO)
    {
      return;
    }
  [self recycleFiles: [filePaths valueForKey: @"lastPathComponent"]
        fromBasePath: basePath
           filePaths: filePaths];
}

- (BOOL)verifyFileAtPath:(NSString *)path
{
  if ([fm fileExistsAtPath: path] == NO)
    {
      NSString *err = NSLocalizedString(@"Error", @"");
      NSString *msg = NSLocalizedString(@": no such file or directory!", @"");
      NSString *buttstr = NSLocalizedString(@"Continue", @"");
      NSMutableDictionary *notifObj = [NSMutableDictionary dictionaryWithCapacity: 1];		
      NSString *basePath = [path stringByDeletingLastPathComponent];
		
      NSRunAlertPanel(err, @"%@%@", buttstr, nil, nil, path, msg);   

      [notifObj setObject: NSWorkspaceDestroyOperation forKey: @"operation"];	
      [notifObj setObject: basePath forKey: @"source"];	
      [notifObj setObject: basePath forKey: @"destination"];	
      [notifObj setObject: [NSArray arrayWithObjects: path, nil] forKey: @"files"];	

      [[NSNotificationCenter defaultCenter]
 					 postNotificationName: @"GWFileSystemWillChangeNotification"
						       object: notifObj];
      [[NSNotificationCenter defaultCenter]
 				  postNotificationName: @"GWFileSystemDidChangeNotification"
						object: notifObj];
      return NO;
    }
	
  return YES;
}

- (void)setUsesThumbnails:(BOOL)value
{  
  if ([fsnodeRep usesThumbnails] == value) {
    return;
  }
  
  [fsnodeRep setUseThumbnails: value];
  
  [vwrsManager thumbnailsDidChangeInPaths: nil];
  [dtopManager thumbnailsDidChangeInPaths: nil];
}

- (void)thumbnailsDidChange:(NSNotification *)notif
{
  NSDictionary *info = [notif userInfo];
  NSArray *deleted = [info objectForKey: @"deleted"];	
  NSArray *created = [info objectForKey: @"created"];	
  NSMutableArray *tmbdirs = [NSMutableArray array];
  NSUInteger i;

  [fsnodeRep thumbnailsDidChange: info];

  if ([fsnodeRep usesThumbnails] == NO)
    return;

  if (deleted && [deleted count])
    {
      for (i = 0; i < [deleted count]; i++) {
        NSString *path = [deleted objectAtIndex: i];
        NSString *dir = [path stringByDeletingLastPathComponent];

        if ([tmbdirs containsObject: dir] == NO) {
          [tmbdirs addObject: dir];
        }
      }

      [vwrsManager thumbnailsDidChangeInPaths: tmbdirs];
      [dtopManager thumbnailsDidChangeInPaths: tmbdirs];

      [tmbdirs removeAllObjects];
    }

    if (created && [created count]) {
      GWThumbnailStore *store = [fsnodeRep thumbnailStore];

      for (i = 0; i < [created count]; i++) {
        NSString *key = [created objectAtIndex: i];
        NSString *dir = [key stringByDeletingLastPathComponent];

        if ([store fileForPath: key kind: GWThumbnailKindThumbnail source: nil]
            && [tmbdirs containsObject: dir] == NO) {
          [tmbdirs addObject: dir];
        }
      }
      
      [vwrsManager thumbnailsDidChangeInPaths: tmbdirs];
      [dtopManager thumbnailsDidChangeInPaths: tmbdirs];
    }
}

- (void)removableMediaPathsDidChange:(NSNotification *)notif
{
  NSArray *removables;

  removables = [[[NSUserDefaults standardUserDefaults] persistentDomainForName: NSGlobalDomain] objectForKey: @"GSRemovableMediaPaths"];

  [fsnodeRep setVolumes: removables];
  [dtopManager removableMediaPathsDidChange];
}

- (void)reservedMountNamesDidChange:(NSNotification *)notif
{

}

- (void)hideDotsFileDidChange:(NSNotification *)notif
{
  NSDictionary *info = [notif userInfo];
  BOOL hide = [[info objectForKey: @"hide"] boolValue];
  
  [fsnodeRep setHideSysFiles: hide];
  [vwrsManager hideDotsFileDidChange: hide];
  [dtopManager hideDotsFileDidChange: hide];
}

- (void)hiddenFilesDidChange:(NSArray *)paths
{
  [vwrsManager hiddenFilesDidChange: paths];
  [dtopManager hiddenFilesDidChange: paths];
}

/* An Info window gave the item another icon: the views showing its folder
   draw it again. */
- (void)customIconDidChange:(NSNotification *)notif
{
  NSArray *paths = [NSArray arrayWithObject:
                              [[notif object] stringByDeletingLastPathComponent]];

  [vwrsManager thumbnailsDidChangeInPaths: paths];
  [dtopManager thumbnailsDidChangeInPaths: paths];
}

- (void)applicationForExtensionsDidChange:(NSNotification *)notif
{
  NSDictionary *changedInfo = [notif userInfo];
  NSString *app = [changedInfo objectForKey: @"app"];
  NSArray *extensions = [changedInfo objectForKey: @"exts"];
  NSUInteger i;

  for (i = 0; i < [extensions count]; i++) {
    [[NSWorkspace sharedWorkspace] setBestApp: app
                                       inRole: nil 
                                 forExtension: [extensions objectAtIndex: i]];  
  }
}

- (int)maxHistoryCache
{
  return maxHistoryCache;
}

- (void)setMaxHistoryCache:(int)value
{
  maxHistoryCache = value;
}

/* Icons are looked up on worker threads too; the registry's timer and
 * task belong to the main run loop. */
- (void)applicationShown:(NSNotification *)notif
{
  [applicationRegistry performSelectorOnMainThread: @selector(noteApplicationAtPath:)
                                        withObject: [notif object]
                                     waitUntilDone: NO];
}

- (oneway void)watchedPathDidChange:(NSData *)dirinfo
{
  CREATE_AUTORELEASE_POOL(arp);
  NSDictionary *info = [NSUnarchiver unarchiveObjectWithData: dirinfo];
  NSString *event = [info objectForKey: @"event"];

  /* Saving a folder's .DS_Store, which every view change and window close
   * does, creates and deletes files in it that no view shows; each view
   * would sort and lay out all its items again for them. */
  if (([event isEqual:@"GWFileDeletedInWatchedDirectory"] ||
       [event isEqual:@"GWFileCreatedInWatchedDirectory"]) &&
      [FSNodeRep namesAreAllInternalMetadata:[info objectForKey:@"files"]]) {
    RELEASE(arp);
    return;
  }
  /* fswatcher sends a change for every few files it reads at once; the
   * views get a burst of them as one. */
  [watchEvents addEvent:info];
  RELEASE(arp);
}

/* A change in a watched folder, as the views are to see it. */
- (void)watchedPathChangeArrived:(NSDictionary *)info
{
  CREATE_AUTORELEASE_POOL(arp);
  NSString *event = [info objectForKey:@"event"];

  if ([event isEqual: @"GWFileDeletedInWatchedDirectory"]
            || [event isEqual: @"GWFileCreatedInWatchedDirectory"]) {
    NSString *path = [info objectForKey: @"path"];

    if ([path isEqual: trashPath]) {
      [self _updateTrashContents];
    }

    if ([event isEqual: @"GWFileCreatedInWatchedDirectory"]
        && [fsnodeRep usesThumbnails]) {
      [[Thumbnailer sharedThumbnailer] makeThumbnails: path];
    }

    // Check if a font was added or removed in a font directory
    if (fontWatcher != nil) {
      [fontWatcher fontDirectoryDidChange: path];
    }
  }
  
	[[NSNotificationCenter defaultCenter]
 				 postNotificationName: @"GWFileWatcherFileDidChangeNotification"
	 								     object: info];  
  RELEASE (arp);                       
}

- (oneway void)globalWatchedPathDidChange:(NSDictionary *)dirinfo
{
}

// MARK: - Async probe timers

- (void)slideImage:(NSImage *)image 
	      from:(NSPoint)fromPoint
		to:(NSPoint)toPoint
{
         [[NSWorkspace sharedWorkspace] slideImage: image from: fromPoint to: toPoint];
}


//
// NSServicesRequests protocol
//
- (id)validRequestorForSendType:(NSString *)sendType
                     returnType:(NSString *)returnType
{	
  BOOL sendOK = ((sendType == nil) || ([sendType isEqual: NSFilenamesPboardType]));
  BOOL returnOK = ((returnType == nil)
		   || ([returnType isEqual: NSFilenamesPboardType]
		       && (selectedPaths != nil)));

  if (sendOK && returnOK)
    {
      return self;
    }
  return nil;
}
	
- (BOOL)readSelectionFromPasteboard:(NSPasteboard *)pboard
{
  return ([[pboard types] indexOfObject: NSFilenamesPboardType] != NSNotFound);
}

- (BOOL)writeSelectionToPasteboard:(NSPasteboard *)pboard
                             types:(NSArray *)types
{
	if ([types containsObject: NSFilenamesPboardType]) {
		NSArray *typesDeclared = [NSArray arrayWithObject: NSFilenamesPboardType];

		[pboard declareTypes: typesDeclared owner: self];
		
		return [pboard setPropertyList: selectedPaths 
									  		   forType: NSFilenamesPboardType];
	}
	
	return NO;
}

//
// Workspace service
//

- (void)openInWorkspace:(NSPasteboard *)pboard
	       userData:(NSString *)userData
		  error:(NSString **)error
{
  NSArray *types = [pboard types];
  if ([types containsObject: NSStringPboardType])
    {
      NSString *path = [pboard stringForType: NSStringPboardType];
      path = [path stringByTrimmingCharactersInSet:
		     [NSCharacterSet whitespaceAndNewlineCharacterSet]];
      [self openSelectedPaths: [NSArray arrayWithObject: path] newViewer: YES];
    }
}

- (void)showInfo:(id)sender
{
  /* Build the panel only once: GSInfoPanel's init caches the localized
     Info.plist dictionary without retaining it, so a second GSInfoPanel
     in this process reads freed memory and crashes. */
  if (infoPanel == nil) {
    infoPanel = [[GSInfoPanel alloc] initWithDictionary: nil];
    [infoPanel setReleasedWhenClosed: NO];
    /* NSPanel hides on deactivation by default; launching another
       application deactivates Workspace and would hide the panel. */
    [infoPanel setHidesOnDeactivate: NO];
    [infoPanel setTitle: [NSString stringWithFormat: _(@"About %@"),
                                   [[NSProcessInfo processInfo] processName]]];
  }
  [infoPanel orderFront: self];
}

- (void)showPreferences:(id)sender
{
  [[self preferencesController] activate];
}

- (void)showDockPreferences:(id)sender
{
  /* The Dock settings live in the Desktop pane. */
  [(DesktopPref *)[[self preferencesController] activatePreferenceOfClass: [DesktopPref class]]
                    showDockSettings];
}

- (void)activateContextHelp:(id)sender
{
  if ([NSHelpManager isContextHelpModeActive] == NO) {
    [NSHelpManager setContextHelpModeActive: YES];
  }
}

- (void)showViewer:(id)sender
{
  [vwrsManager showRootViewer];
}

- (void)showHistory:(id)sender
{
  [history activate];
}

- (void)workspaceHelp:(id)sender
{
  NSAlert *alert = [NSAlert new];
  [alert setMessageText: _(@"Workspace Help")];
  [alert setInformativeText: _(@"You can get help by pressing the Option key (the mouse cursor becomes a question mark) and then clicking on any user interface element.")];
  [alert addButtonWithTitle: _(@"OK")];
  [alert runModal];
  RELEASE (alert);
}

/* Through the desktop's own URL opener, as a link from any other
 * application: it finds the browser the user chose among GNUstep
 * applications and desktop files, and starts a Qt browser at the
 * desktop's scale. xdg-open is not there on every system (NextBSD). */
- (void)openURLInBrowser:(NSString *)url
{
  [self openURL: [NSURL URLWithString: url]];
}

- (void)openGershwinHelp:(id)sender
{
  [self openURLInBrowser: @"https://github.com/gershwin-desktop/gershwin-desktop/wiki"];
}

- (void)openFeedback:(id)sender
{
  [self openURLInBrowser: @"https://github.com/orgs/gershwin-desktop/discussions"];
}

- (void)openLegal:(id)sender
{
  [self openURLInBrowser: @"https://raw.githubusercontent.com/gershwin-desktop/gershwin-workspace/refs/heads/main/COPYING"];
}

/* Where the Go menu takes the user: a browsing window in front goes there
 * itself, as its sidebar and path bar take it; with none in front, the
 * folder opens in a window of its own. */
- (void)goToFolderAtPath:(NSString *)path
{
  id viewer = [self _frontFolderViewer];
  FSNode *node = [FSNode nodeWithPath: path];

  if ([viewer respondsToSelector: @selector(openNodeInPlace:)] && [node isDirectory])
    {
      [viewer openNodeInPlace: node];
      [[viewer win] makeKeyAndOrderFront: nil];
      return;
    }
  [self openSelectedPaths: [NSArray arrayWithObject: path] newViewer: YES];
}

/* Option leads to the counterpart of a Go item; GWOptionKeyIsDown() reads it
 * from the keyboard because the global Menu sends no modifiers. */
- (void)goToComputer:(id)sender
{
  [self goToFolderAtPath: GWGoPathForPlace(GWGoPlaceComputer, GWOptionKeyIsDown())];
}

- (void)goToHome:(id)sender
{
  [self goToFolderAtPath: GWGoPathForPlace(GWGoPlaceHome, GWOptionKeyIsDown())];
}

- (void)goToApplications:(id)sender
{
  BOOL option = GWOptionKeyIsDown();
  NSString *path = GWGoPathForPlace(GWGoPlaceApplications, option);

  if (path == nil) {
    return;
  }
  /* The folder of the user is not there before the first application is put in. */
  [self navigateToDirectory: path withLabel: _(@"Applications")];
}

- (void)navigateToDirectory:(NSString *)dirPath withLabel:(NSString *)label
{
  // Check if directory exists
  BOOL isDir = NO;
  if (![fm fileExistsAtPath: dirPath isDirectory: &isDir] || !isDir) {
    // Try to create the directory if it doesn't exist
    NSError *error = nil;
    if (![fm createDirectoryAtPath: dirPath withIntermediateDirectories: YES attributes: nil error: &error]) {
      NSAlert *alert = [NSAlert alertWithError: error];
      [alert setMessageText: [NSString stringWithFormat: _(@"Cannot access %@"), label]];
      [alert setInformativeText: [NSString stringWithFormat: _(@"Could not create or access the %@ folder"), label]];
      [alert runModal];
      return;
    }
  }
  
  [self goToFolderAtPath: dirPath];
}

/* Changing the items makes a menu update itself again, which would land
 * in -menuNeedsUpdate: once more without end. */
static BOOL rebuildingMenus = NO;

/* The Go menu's update also rebuilds Recent Folders, so folders deleted
 * meanwhile are not offered and no viewer has to know about the menu.  The
 * submenu is not its own delegate: GNUstep's -performKeyEquivalent: counts
 * a menu's items before it lets the delegate update that menu, and a list
 * that shrank there was walked past its end. */
- (void)menuNeedsUpdate:(NSMenu *)menu
{
  if (menu != goMenu || rebuildingMenus)
    {
      return;
    }
  rebuildingMenus = YES;
  [self _updateRewindItemsInGoMenu];
  [self _rebuildRecentFoldersMenu];
  rebuildingMenus = NO;
}

- (void)_rebuildRecentFoldersMenu
{
  NSMenu *menu = recentFoldersMenu;
  NSEnumerator *e;
  NSString *path;
  NSArray *paths;
  id <NSMenuItem> item;

    /* Asked on every update of the menus; built again only when the folders
     * changed, as each item added is also sent to the menu server. */
    paths = [[GWRecentFolders sharedRecentFolders] folderPaths];
    if ([paths isEqualToArray:recentFolderPathsShown]) {
      return;
    }
    ASSIGN(recentFolderPathsShown, paths);
    while ([menu numberOfItems] > 0) {
      [menu removeItemAtIndex: 0];
    }
    e = [paths objectEnumerator];
    while ((path = [e nextObject]) != nil) {
      /* The name a viewer window shows for the folder (Documents is
       * Dokumente in a German UI), not the raw name on disk. */
      item = [menu addItemWithTitle: [[FSNode nodeWithPath: path] name]
                             action: @selector(openRecentFolder:)
                      keyEquivalent: @""];
      [item setRepresentedObject: path];
      [item setToolTip: path];
      [item setTarget: self];
    }
  if ([menu numberOfItems] > 0)
    {
      [menu addItem: [NSMenuItem separatorItem]];
    }
  item = [menu addItemWithTitle: _(@"Clear Menu")
                         action: @selector(clearRecentFolders:)
                  keyEquivalent: @""];
  [item setTarget: self];
  [item setEnabled:[paths count] > 0];
}

/* Marks the Go menu items Rewind adds, so they can be taken out again. */
static const NSInteger GWRewindMenuTag = 0x52574e44;

/* The folder of the front folder window, when it has snapshots. */
- (NSString *)_rewindFolder
{
  NSString *folder = [[[self _frontFolderViewer] shownFolderNode] path];

  return [GWRewindPanel isAvailableForFolder: folder] ? folder : nil;
}

/* Only where there are snapshots, so Go stays as it is on systems and
 * folders without ZFS. */
- (void)_updateRewindItemsInGoMenu
{
  NSInteger i;
  BOOL rewind = ([self _rewindFolder] != nil);
  BOOL schedule = [GWRewindPanel isScheduleAvailable];
  id <NSMenuItem> item;

  for (i = [goMenu numberOfItems] - 1; i >= 0; i--)
    {
      if ([[goMenu itemAtIndex: i] tag] == GWRewindMenuTag)
        {
          [goMenu removeItemAtIndex: i];
        }
    }
  if (rewind == NO && schedule == NO)
    {
      return;
    }
  item = [NSMenuItem separatorItem];
  [item setTag: GWRewindMenuTag];
  [goMenu addItem: item];
  if (rewind)
    {
      item = [goMenu addItemWithTitle: _(@"Rewind...")
                               action: @selector(showRewind:)
                        keyEquivalent: @""];
      [item setTarget: self];
      [item setTag: GWRewindMenuTag];
    }
  if (schedule)
    {
      item = [goMenu addItemWithTitle: _(@"Rewind Schedule...")
                               action: @selector(showRewindSchedule:)
                        keyEquivalent: @""];
      [item setTarget: self];
      [item setTag: GWRewindMenuTag];
    }
}

- (void)showRewind:(id)sender
{
  NSString *folder = [self _rewindFolder];

  if (folder != nil)
    {
      [[GWRewindPanel sharedPanel] showForFolder: folder];
    }
}

- (void)showRewindSchedule:(id)sender
{
  [[GWRewindPanel sharedPanel] showSchedule];
}

- (void)openRecentFolder:(id)sender
{
  [self openSelectedPaths: [NSArray arrayWithObject: [sender representedObject]]
                newViewer: YES];
}

- (void)clearRecentFolders:(id)sender
{
  [[GWRecentFolders sharedRecentFolders] clear];
}

- (void)goToDocuments:(id)sender
{
  NSString *documentsPath = [NSHomeDirectory() stringByAppendingPathComponent: @"/Documents"];
  [self navigateToDirectory: documentsPath withLabel: _(@"Documents")];
}

- (void)goToDesktop:(id)sender
{
  NSString *desktopPath = [NSHomeDirectory() stringByAppendingPathComponent: @"/Desktop"];
  [self navigateToDirectory: desktopPath withLabel: _(@"Desktop")];
}

- (void)goToDownloads:(id)sender
{
  NSString *downloadsPath = [NSHomeDirectory() stringByAppendingPathComponent: @"/Downloads"];
  [self navigateToDirectory: downloadsPath withLabel: _(@"Downloads")];
}

- (void)goToMusic:(id)sender
{
  NSString *musicPath = [NSHomeDirectory() stringByAppendingPathComponent: @"/Music"];
  [self navigateToDirectory: musicPath withLabel: _(@"Music")];
}

- (void)goToPictures:(id)sender
{
  NSString *picturesPath = [NSHomeDirectory() stringByAppendingPathComponent: @"/Pictures"];
  [self navigateToDirectory: picturesPath withLabel: _(@"Pictures")];
}

- (void)goToVideos:(id)sender
{
  NSString *videosPath = [NSHomeDirectory() stringByAppendingPathComponent: @"/Videos"];
  [self navigateToDirectory: videosPath withLabel: _(@"Videos")];
}

- (void)goToNetwork:(id)sender
{
  
  /* Start network service discovery if not already running */
  NetworkServiceManager *manager = [NetworkServiceManager sharedManager];

  /* Windows hosts mostly do not announce via mDNS; ask the WS-Discovery and
     NetBIOS probes to look again now that someone wants to see the network.
     The viewer fills in as hosts answer, with or without an mDNS daemon. */
  [[SMBDiscovery sharedDiscovery] requestFallbackRefresh];

  if (![manager isBrowsing]) {
    [manager startBrowsing];
  }
  
  /* Create a NetworkFSNode for the /Network virtual location */
  NetworkFSNode *networkNode = [NetworkFSNode networkRootNode];
  
  /* Respect the default viewer mode (Spatial vs Browsing) */
  if ([self defaultViewerType] == SPATIAL) {
    [vwrsManager viewerOfType: SPATIAL
                     showType: nil
                      forNode: networkNode
                showSelection: NO
               closeOldViewer: nil
                     forceNew: NO];
  } else {
    [vwrsManager viewerForNode: networkNode
                      showType: 0
                 showSelection: NO
                      forceNew: YES
                       withKey: @"network_viewer"];
  }
}


/* The folder a path typed in Go to Folder names: a relative one is in the
 * home folder, where its typeahead completes it. */
static NSString *GWGoToFolderPath(NSString *typed)
{
  NSString *path = [typed stringByExpandingTildeInPath];

  if ([path isAbsolutePath] == NO) {
    path = [NSHomeDirectory() stringByAppendingPathComponent: path];
  }
  return [path stringByStandardizingPath];
}

- (void)goToFolder:(id)sender
{
  /* Start with an empty field so the user types the path (or relies on the
   * grey typeahead suggestion); no pre-filled home directory. */
  GWDialog *dialog = [[GWDialog alloc] initWithTitle: _(@"Go to Folder:")
                                             editText: @""
                                          switchTitle: nil];
  [dialog setCompletionKind: CompletionFieldFolders];
  [dialog setValidator: ^BOOL(NSString *path) {
    if ([path length] == 0) return NO;
    BOOL isDir = NO;
    return ([fm fileExistsAtPath: GWGoToFolderPath(path) isDirectory: &isDir] && isDir);
  }];

  if ([dialog runModal] == NSAlertDefaultReturn) {
    NSString *path = [dialog getEditFieldText];
    if ([path length] > 0) {
      [self goToFolderAtPath: GWGoToFolderPath(path)];
    }
  }

  RELEASE (dialog);
}

- (void)performMountInBackground:(NSDictionary *)mountInfo
{
  NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
  
  NetworkServiceItem *serviceItem = [mountInfo objectForKey:@"serviceItem"];
  NSPanel *progressPanel = [mountInfo objectForKey:@"progressPanel"];
  NSString *hostname = [mountInfo objectForKey:@"hostname"];
  id passwordObj = [mountInfo objectForKey:@"password"];
  NSString *password = (passwordObj != [NSNull null]) ? passwordObj : nil;
  NSString *username = [serviceItem username];
  NSString *scheme = [mountInfo objectForKey:@"scheme"];
  
  /* Perform the mount operation based on scheme */
  NetworkVolumeManager *volumeManager = [NetworkVolumeManager sharedManager];
  NSString *mountPoint = nil;
  
  if ([scheme isEqualToString:@"sftp"]) {
    mountPoint = [volumeManager mountSFTPService:serviceItem
                                        username:username
                                        password:password];
  } else if ([scheme isEqualToString:@"webdav"] || [scheme isEqualToString:@"webdavs"]) {
    mountPoint = [volumeManager mountWebDAVService:serviceItem
                                          username:username
                                          password:password];
  }
  
  /* Get any detailed error message from the volume manager */
  NSString *errorMessage = mountPoint ? nil : [volumeManager lastErrorMessage];
  
  /* Return to main thread to update UI */
  NSMutableDictionary *resultDict = [NSMutableDictionary dictionaryWithObjectsAndKeys:
                               mountPoint ? mountPoint : [NSNull null], @"mountPoint",
                               progressPanel, @"progressPanel",
                               hostname, @"hostname",
                               nil];
  if (errorMessage) {
    [resultDict setObject:errorMessage forKey:@"errorMessage"];
  }
  [self performSelectorOnMainThread: @selector(finishMountOperation:)
                         withObject: resultDict
                      waitUntilDone: NO];
  
  [mountInfo release];
  [pool release];
}

- (void)finishMountOperation:(NSDictionary *)result
{
  NSPanel *progressPanel = [result objectForKey:@"progressPanel"];
  id mountPointObj = [result objectForKey:@"mountPoint"];
  NSString *hostname = [result objectForKey:@"hostname"];
  NSString *mountPoint = (mountPointObj != [NSNull null]) ? mountPointObj : nil;
  
  [progressPanel close];
  [progressPanel release];
  
  if (mountPoint) {
    /* Successfully mounted - open it in a viewer */
    [self openSelectedPaths:[NSArray arrayWithObject:mountPoint] newViewer:YES];
  } else {
    /* Show a detailed error from the mount operation, or a generic fallback */
    NSString *errorMessage = [result objectForKey:@"errorMessage"];
    if (errorMessage && [errorMessage length] > 0) {
      NSRunAlertPanel(NSLocalizedString(@"Connection Failed", @""),
                      @"%@",
                      _(@"OK"), nil, nil,
                      errorMessage);
    } else {
      NSRunAlertPanel(NSLocalizedString(@"Connection Failed", @""),
                      NSLocalizedString(@"Could not connect to %@\n\nCheck the hostname and try again.", @""),
                      _(@"OK"), nil, nil, hostname);
    }
  }
}

- (void)connectToServer:(id)sender
{
  [self connectToServerWithText: @"sftp://"];
}

/* The dialog opens with the text filled in, so a link handed over by
 * another application shows host, port and user before anything connects. */
- (void)connectToServerWithText:(NSString *)initialText
{
  GWDialog *dialog = [[GWDialog alloc] initWithTitle: _(@"Connect to Server:") 
                                             editText: initialText
                                          switchTitle: nil];
  [dialog setCompletionKind: CompletionFieldNothing];
  NSModalResponse response = [dialog runModal];
  
  if (response == NSAlertDefaultReturn) {
    NSString *urlString = [dialog getEditFieldText];
    if (urlString && [urlString length] > 0) {
      /* Parse the URL */
      NSURL *url = [NSURL URLWithString:urlString];
      if (!url) {
        NSRunAlertPanel(NSLocalizedString(@"Error", @""), 
                        _(@"Invalid URL format"), 
                        _(@"OK"), nil, nil);
        RELEASE(dialog);
        return;
      }
      
      NSString *scheme = [[url scheme] lowercaseString];
      if (!scheme) {
        NSRunAlertPanel(NSLocalizedString(@"Error", @""), 
                        _(@"URL must include a scheme (sftp://, webdav://, webdavs://)"), 
                        _(@"OK"), nil, nil);
        RELEASE(dialog);
        return;
      }
      
      /* Check for supported schemes */
      BOOL isSFTP = [scheme isEqualToString:@"sftp"];
      BOOL isWebDAV = [scheme isEqualToString:@"webdav"];
      BOOL isWebDAVS = [scheme isEqualToString:@"webdavs"];
      
      if (!isSFTP && !isWebDAV && !isWebDAVS) {
        NSRunAlertPanel(NSLocalizedString(@"Error", @""), 
                        _(@"Supported URL schemes: sftp://, webdav://, webdavs://"), 
                        _(@"OK"), nil, nil);
        RELEASE(dialog);
        return;
      }
      
      NSString *hostname = [url host];
      if (!hostname || [hostname length] == 0) {
        NSRunAlertPanel(NSLocalizedString(@"Error", @""), 
                        _(@"URL must include a hostname"), 
                        _(@"OK"), nil, nil);
        RELEASE(dialog);
        return;
      }
      
      /* Extract components */
      NSString *username = [url user];
      NSNumber *portNum = [url port];
      /* Default port: 22 for SFTP, 80 for WebDAV, 443 for WebDAVS */
      int defaultPort = isSFTP ? 22 : (isWebDAVS ? 443 : 80);
      int port = portNum ? [portNum intValue] : defaultPort;
      NSString *remotePath = [url path];
      NSString *password = nil;
      
      /* If no username in URL, prompt for credentials NOW (on main thread) */
      if (!username || [username length] == 0) {
        
        NSString *dialogTitle = isSFTP ? NSLocalizedString(@"Connect to SFTP Server", @"")
                                       : NSLocalizedString(@"Connect to WebDAV Server", @"");
        NSDictionary *creds = [NetworkVolumeManager runCredentialsPanelWithTitle:dialogTitle
                                                                        hostname:hostname];
        if (creds) {
          username = [[creds objectForKey:@"username"] retain];
          password = [[creds objectForKey:@"password"] retain];
        } else {
          RELEASE(dialog);
          return;
        }
        
        if (!username || [username length] == 0) {
          [password release];
          RELEASE(dialog);
          return;
        }
        
        [username autorelease];
        
        /* Keep password for mount (will autorelease later) */
        if (password && [password length] > 0) {
          [password autorelease];
        } else {
          [password release];
          password = nil;
        }
      }
      
      /* Create a NetworkServiceItem for manual connection */
      NetworkServiceItem *serviceItem = [[NetworkServiceItem alloc] init];
      serviceItem.hostName = hostname;
      serviceItem.port = port;
      serviceItem.name = [NSString stringWithFormat:@"%@", hostname];
      
      /* Set the appropriate service type based on URL scheme */
      if (isSFTP) {
        serviceItem.type = @"_sftp-ssh._tcp.";
      } else if (isWebDAVS) {
        serviceItem.type = @"_webdavs._tcp.";
      } else {
        serviceItem.type = @"_webdav._tcp.";
      }
      serviceItem.domain = @"local.";          /* Default domain */
      if (username && [username length] > 0) {
        [serviceItem setUsername:username];
      }
      if (remotePath && [remotePath length] > 0) {
        [serviceItem setRemotePath:remotePath];
      }
      
      /* Show a connecting dialog */
      NSPanel *progressPanel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, 300, 100)
                                                          styleMask:NSTitledWindowMask
                                                            backing:NSBackingStoreBuffered
                                                              defer:NO];
      [progressPanel setTitle:@"Connecting..."];
      [progressPanel center];
      
      NSTextField *progressLabel = [[NSTextField alloc] initWithFrame:NSMakeRect(20, 40, 260, 40)];
      [progressLabel setStringValue:[NSString stringWithFormat:@"Connecting to %@...", hostname]];
      [progressLabel setBezeled:NO];
      [progressLabel setDrawsBackground:NO];
      [progressLabel setEditable:NO];
      [progressLabel setSelectable:NO];
      [progressLabel setAlignment:NSCenterTextAlignment];
      [[progressPanel contentView] addSubview:progressLabel];
      [progressLabel release];
      
      NSProgressIndicator *spinner = [[NSProgressIndicator alloc] initWithFrame:NSMakeRect(130, 15, 40, 40)];
      [spinner setStyle:NSProgressIndicatorSpinningStyle];
      [spinner setDisplayedWhenStopped:NO];
      [spinner startAnimation:nil];
      [[progressPanel contentView] addSubview:spinner];
      [spinner release];
      
      [progressPanel orderFront:nil];
      
      /* Create a dictionary to pass data to the background thread */
      NSDictionary *mountInfo = [NSDictionary dictionaryWithObjectsAndKeys:
                                 serviceItem, @"serviceItem",
                                 progressPanel, @"progressPanel",
                                 hostname, @"hostname",
                                 password ? password : [NSNull null], @"password",
                                 scheme, @"scheme",
                                 nil];
      [mountInfo retain];
      
      /* Mount on a background thread to keep UI responsive (GNUstep thread,
       * not libdispatch - see AppImageIconProvider). */
      [NSThread detachNewThreadSelector: @selector(performMountInBackground:)
                               toTarget: self
                             withObject: mountInfo];
      
      [serviceItem release];
    }
  }
  
  RELEASE (dialog);
}

- (void)goToUtilities:(id)sender
{
  NSString *utilitiesPath = @"/System/Applications/Utilities";
  BOOL isDir = NO;
  
  if ([fm fileExistsAtPath: utilitiesPath isDirectory: &isDir] && isDir) {
    [self openSelectedPaths: [NSArray arrayWithObject: utilitiesPath] newViewer: YES];
  } else {
    NSRunAlertPanel(NSLocalizedString(@"Error", @""), 
                    _(@"The Utilities folder could not be found at:\n\n%@"), 
                    _(@"OK"), nil, nil, utilitiesPath);
  }
}

- (void)goBackwardInHistory:(id)sender
{
  NSWindow *kwin = [NSApp keyWindow];
  
  if (kwin && [vwrsManager hasViewerWithWindow: kwin]) {
    GWViewer *viewer = [vwrsManager viewerWithWindow: kwin];
    if (viewer) {
      [viewer goBackwardInHistory];
    }
  }
}

- (void)goForwardInHistory:(id)sender
{
  NSWindow *kwin = [NSApp keyWindow];
  
  if (kwin && [vwrsManager hasViewerWithWindow: kwin]) {
    GWViewer *viewer = [vwrsManager viewerWithWindow: kwin];
    if (viewer) {
      [viewer goForwardInHistory];
    }
  }
}

- (void)selectAllInViewer:(id)sender
{
  NSWindow *kwin = [NSApp keyWindow];

  if ([self performEditAction:@selector(selectAll:) sender:sender])
    return;

  if (kwin && [vwrsManager hasViewerWithWindow: kwin])
    {
      id viewer = [vwrsManager viewerWithWindow: kwin];
      if (viewer)
        {
          [viewer selectAllInViewer];
        }
    }
  else if (kwin && [dtopManager hasWindow: kwin])
    {
      [[dtopManager desktopView] selectAll];
    }
  else if (kwin)
    {
      // Fallback for dialogs with text fields (e.g., Run, Go to Folder).
      // NSTextView and the field editor both respond to selectAll:.
      NSResponder *fr = [kwin firstResponder];
      if ([fr respondsToSelector: @selector(selectAll:)])
        {
          [fr selectAll: sender];
        }
    }
}

/* Full screen is the window manager's to make (see GWX11WindowManager);
 * asking it for the opposite of what the window shows now keeps the menu
 * right when the window manager itself left full screen. */
- (void)toggleFullScreen:(id)sender
{
  GWX11WindowManager *wm = [GWX11WindowManager sharedManager];
  unsigned long xwindow = [[self _frontFolderViewer] nativeWindowID];

  [wm setWindow: xwindow fullScreen: ![wm isWindowFullScreen: xwindow]];
}

- (void)openParentFolder:(id)sender
{
  NSWindow *kwin = [NSApp keyWindow];
  
  if (kwin && [vwrsManager hasViewerWithWindow: kwin]) {
    GWViewerBase *viewer = [vwrsManager viewerWithWindow: kwin];
    
    if ([viewer enclosingFolderNode]) {
      [viewer openEnclosingFolderClosingViewer: NO];
    } else {
      NSRunAlertPanel(NSLocalizedString(@"Error", @""), _(@"Already at the root directory"), _(@"OK"), nil, nil);
    }
  }
}


- (void)showAttributesInspector:(id)sender
{
  [self showInfoForPaths: selectedPaths];
}

- (void)showInfoForPaths:(NSArray *)paths
{
  [inspector showInfoForPaths: paths];
}

- (void)showSummaryInfo:(id)sender
{
  if ([selectedPaths count] > 1)
    {
      [inspector showSummaryInfoForPaths: selectedPaths];
    }
  else
    {
      [self showAttributesInspector: nil];
    }
}

/* Find searches in the front folder window.  A spatial window shows one
 * folder only, so its search opens a browsing window on that folder; with
 * no folder window, one opens on the home folder. */
- (void)find:(id)sender
{
  NSString *folder = NSHomeDirectory();
  NSWindow *win;
  GWViewer *viewer = nil;

  for (win in [NSApp orderedWindows]) {
    id candidate = [vwrsManager viewerWithWindow:win];

    if (candidate == nil || [win isVisible] == NO) {
      continue;
    }
    if ([candidate isKindOfClass:[GWViewer class]]) {
      viewer = candidate;
    }
    else {
      folder = [[candidate shownFolderNode] path];
    }
    break;
  }
  if (viewer == nil) {
    viewer = [vwrsManager viewerOfType:BROWSING
                              showType:nil
                               forNode:[FSNode nodeWithPath:folder]
                         showSelection:NO
                        closeOldViewer:nil
                              forceNew:YES];
  }
  [viewer beginFind];
}

/* The key window's first responder takes an Edit menu command itself when
   it is text being edited, as in any text field, or when it answers the
   command in a window other than a folder window or the Desktop, as the
   icon of an Info window does. nil when the command is for the selected
   items. */
- (NSResponder *)editResponderForAction:(SEL)action
{
  NSWindow *kwin = [NSApp keyWindow];
  NSResponder *fr = [kwin firstResponder];

  if (fr == nil) {
    return nil;
  }
  if ([fr isKindOfClass:[NSText class]]) {
    return fr;
  }
  if ([fr respondsToSelector:action] && [vwrsManager hasViewerWithWindow:kwin] == NO
      && [dtopManager hasWindow:kwin] == NO) {
    return fr;
  }
  return nil;
}

/* YES when the key window's first responder took the command. */
- (BOOL)performEditAction:(SEL)action sender:(id)sender
{
  NSResponder *fr = [self editResponderForAction:action];

  if (fr == nil) {
    return NO;
  }
  if ([fr respondsToSelector:action]) {
    [fr performSelector:action withObject:sender];
  }
  return YES;
}

/* The view of the window a menu command is meant for: the front folder
 * window or the Desktop. Menu.app sends commands while no window of ours
 * is key, so the key window alone would often name none. */
- (id)_nodeViewForMenuCommand
{
  NSWindow *win = [self menuTargetWindow];

  if ([vwrsManager hasViewerWithWindow:win]) {
    return [[vwrsManager viewerWithWindow:win] nodeView];
  }
  if ([dtopManager hasWindow:win]) {
    return [dtopManager desktopView];
  }
  return nil;
}

/* With nothing selected a view reports its own folder, which commands on
 * the selection must not act on. */
- (NSArray *)_selectedItemPathsForMenuCommand
{
  id nodeView = [self _nodeViewForMenuCommand];
  NSArray *selection = [nodeView selectedPaths];

  if ([selection count] == 0 ||
      [selection isEqual:[NSArray arrayWithObject:[[nodeView baseNode] path]]]) {
    return nil;
  }
  return selection;
}

- (void)_putSelectedItemsOnPasteboardCut:(BOOL)cut
{
  NSArray *selection = [self _selectedItemPathsForMenuCommand];
  NSPasteboard *pb = [NSPasteboard generalPasteboard];

  if (selection == nil) {
    return;
  }
  [pb declareTypes:[NSArray arrayWithObject:NSFilenamesPboardType] owner:nil];
  if ([pb setPropertyList:selection forType:NSFilenamesPboardType]) {
    [fileOpsManager setFilenamesCut:cut];
    /* Cut items stay where they are until pasted, so they are drawn dimmed to
     * show they are pending a move. */
    if (cut) {
      [FSNCutMarker markPathsCut:selection];
    } else {
      [FSNCutMarker clear];
    }
  }
}

- (void)cut:(id)sender
{
  if ([self performEditAction:@selector(cut:) sender:sender]) {
    return;
  }
  [self _putSelectedItemsOnPasteboardCut:YES];
}

- (void)copy:(id)sender
{
  if ([self performEditAction:@selector(copy:) sender:sender]) {
    return;
  }
  [self _putSelectedItemsOnPasteboardCut:NO];
}

- (void)paste:(id)sender
{
  NSPasteboard *pb = [NSPasteboard generalPasteboard];
  id nodeView = [self _nodeViewForMenuCommand];
  NSArray *sourcePaths;
  BOOL cut;
  NSMutableDictionary *opDict;
  NSMutableArray *files;
  NSString *source;
  NSString *operation;

  if ([self performEditAction:@selector(paste:) sender:sender]) {
    return;
  }
  if (nodeView == nil || [[pb types] containsObject:NSFilenamesPboardType] == NO) {
    return;
  }
  sourcePaths = [pb propertyListForType:NSFilenamesPboardType];
  /* Escape ends a Cut: what is left on the pasteboard pastes as a copy. */
  cut = [fileOpsManager filenamesWasCut] && [FSNCutMarker hasCutPaths];
  if ([sourcePaths count] == 0) {
    return;
  }
  source = [[sourcePaths objectAtIndex:0] stringByDeletingLastPathComponent];
  files = [NSMutableArray array];
  for (NSString *spath in sourcePaths) {
    [files addObject:[spath lastPathComponent]];
  }

  /* Copies pasted where they came from are duplicates beside the
   * originals; the views refuse a paste onto the items themselves. */
  if (cut == NO && [source isEqual:[[nodeView shownNode] path]] &&
      [[nodeView shownNode] isWritableWithAuthorization]) {
    NSInteger tag;

    [self performFileOperation:NSWorkspaceDuplicateOperation
                        source:source
                   destination:source
                         files:files
                           tag:&tag];
    return;
  }
  if ([nodeView validatePasteOfFilenames:sourcePaths wasCut:cut] == NO) {
    return;
  }

  if (cut == NO) {
    operation = NSWorkspaceCopyOperation;
  } else if ([source isEqual:trashPath]) {
    operation = @"WorkspaceRecycleOutOperation";
  } else {
    operation = NSWorkspaceMoveOperation;
  }

  opDict = [NSMutableDictionary dictionary];
  [opDict setObject:operation forKey:@"operation"];
  [opDict setObject:source forKey:@"source"];
  [opDict setObject:[[nodeView shownNode] path] forKey:@"destination"];
  [opDict setObject:files forKey:@"files"];
  [FSNCutMarker clear];
  [self performFileOperation:opDict];
}

- (void)runCommand:(id)sender
{
  [runExtController activate];
}

- (void)emptyTrash:(id)sender
{
  CREATE_AUTORELEASE_POOL(arp);
  FSNode *node = [FSNode nodeWithPath: trashPath];
  NSMutableArray *subNodes = [[node subNodes] mutableCopy];
  int count = [subNodes count];
  NSUInteger i;  
  
  for (i = 0; i < count; i++)
    {
      FSNode *nd = [subNodes objectAtIndex: i];

      if ([nd isReserved])
	{
	  [subNodes removeObjectAtIndex: i];
	  i--;
	  count --;
	}
    }
  
  if ([subNodes count])
    {
      NSMutableArray *files = [NSMutableArray array];
      NSMutableDictionary *opinfo = [NSMutableDictionary dictionary];

      for (i = 0; i < [subNodes count]; i++)
	{
	  [files addObject: [[(FSNode *)[subNodes objectAtIndex: i] path] lastPathComponent]];
	}

      [opinfo setObject: @"WorkspaceemptyTrashOperation" forKey: @"operation"];
      [opinfo setObject: trashPath forKey: @"source"];
      [opinfo setObject: trashPath forKey: @"destination"];
      [opinfo setObject: files forKey: @"files"];

      [self performFileOperation: opinfo];
    }

  RELEASE (subNodes);
  RELEASE (arp);
}


//
// DesktopApplication protocol
//
- (void)selectionChanged:(NSArray *)newsel
{
  if (newsel && [newsel count] && ([vwrsManager orderingViewers] == NO)) {
    [self setSelectedPaths: [FSNode pathsOfNodes: newsel]];
    /* An open Look Inside panel shows whatever is selected now. */
    [[GWLookInsideController sharedController] selectionDidChange: selectedPaths];
    /* Menus are checked after each event; a selection that changes without
     * one, as when another program removes the selected item, would leave
     * them acting on what is gone. */
    updateMenuTree([NSApp mainMenu]);
  }
}

- (void)openSelectionInNewViewer:(BOOL)newv
{
  if (selectedPaths && [selectedPaths count]) {
    [self openSelectedPaths: selectedPaths newViewer: newv];
  }  
}

/* What Open With offers applications for: the extension all paths share,
 * lowercased, or the name of one that has none; nil when they differ. */
static NSString *GWOpenWithKey(NSArray *paths)
{
  NSString *key = nil;
  NSEnumerator *e = [paths objectEnumerator];
  NSString *path;

  while ((path = [e nextObject]) != nil) {
    NSString *ext = [[path pathExtension] lowercaseString];

    if ([ext length] == 0) {
      ext = [[path lastPathComponent] lowercaseString];
    }
    if (key != nil && [ext isEqual: key] == NO) {
      return nil;
    }
    key = ext;
  }
  return key;
}

- (void)updateOpenWithMenu
{
  if (openWithMenu == nil)
    return;

  while ([openWithMenu numberOfItems] > 0)
    [openWithMenu removeItemAtIndex: 0];

  if (selectedPaths == nil || [selectedPaths count] == 0)
    return;

  [self addOpenWithItemsForKey: GWOpenWithKey(selectedPaths) toMenu: openWithMenu];
}

/* The applications that open what key names, as items of menu, and Other...
 * for the one that is not listed. */
- (void)addOpenWithItemsForKey:(NSString *)key toMenu:(NSMenu *)menu
{
  NSEnumerator *e;
  NSString *app;
  NSMenuItem *item;

  if (key != nil) {
    /* Applications deleted since the list was written are left out. */
    e = [[applicationRegistry presentApplications:
            [[[NSWorkspace sharedWorkspace] infoForExtension: key] allKeys]]
          objectEnumerator];
    while ((app = [e nextObject]) != nil) {
      item = [NSMenuItem new];

      app = [app stringByDeletingPathExtension];
      [item setTitle: app];
      [item setTarget: self];
      [item setAction: @selector(openSelectionWithApp:)];
      [item setRepresentedObject: app];
      [item setEnabled: YES];
      [menu addItem: item];
      RELEASE (item);
    }
  }
  if ([menu numberOfItems] > 0) {
    [menu addItem: [NSMenuItem separatorItem]];
  }
  item = [NSMenuItem new];
  [item setTitle: _(@"Other...")];
  [item setTarget: self];
  [item setAction: @selector(openSelectionWithOtherApp:)];
  [item setEnabled: YES];
  [menu addItem: item];
  RELEASE (item);
}

/* The folder Open in Terminal acts on: the selection's, else the one the
 * window in front shows (the Desktop's when the Desktop is key). */
- (NSString *)_terminalFolderForPaths:(NSArray *)paths
{
  NSWindow *kwin = [NSApp keyWindow];
  NSString *shown = (kwin != nil) ? [self shownFolderPathOfWindow: kwin] : nil;

  if (shown == nil) {
    shown = [[[self _frontFolderViewer] shownFolderNode] path];
  }
  return GWTerminalFolderForPaths(paths, shown);
}

/* Terminal has to start its shell in the folder it is asked to open. */
- (void)openTerminalInFolder:(NSString *)folder
{
  if (folder == nil || [ws openFile: folder withApplication: @"Terminal"] == NO) {
    FSNShowCannotOpenAlert(folder ? [folder lastPathComponent] : _(@"Terminal"));
  }
}

- (void)openInTerminal:(id)sender
{
  NSArray *paths = [sender representedObject];

  if ([paths isKindOfClass: [NSArray class]] == NO) {
    paths = [self _selectedItemPathsForMenuCommand];
  }
  [self openTerminalInFolder: [self _terminalFolderForPaths: paths]];
}

/* Open With > Other...: any application, named or by path. */
- (void)openSelectionWithOtherApp:(id)sender
{
  NSArray *paths = [[selectedPaths copy] autorelease];
  GWDialog *dialog;
  NSString *typed = nil;
  NSString *appPath;
  NSUInteger i;

  if ([paths count] == 0 || GWConfirmOpeningCount([paths count]) == NO) {
    return;
  }
  dialog = [[GWDialog alloc] initWithTitle: _(@"Open With Application:")
                                  editText: @""
                               switchTitle: nil];
  if ([dialog runModal] == NSAlertDefaultReturn) {
    typed = [[[dialog getEditFieldText] copy] autorelease];
  }
  RELEASE (dialog);
  if (typed == nil) {
    return;
  }

  appPath = GWApplicationPathForTypedName(typed, ^NSString *(NSString *name) {
    return [ws fullPathForApplication: name];
  });
  if (appPath == nil) {
    NSRunAlertPanel(_(@"Error"), _(@"The application \"%@\" could not be found."),
                    _(@"OK"), nil, nil, typed);
    return;
  }
  for (i = 0; i < [paths count]; i++) {
    NSString *path = [paths objectAtIndex: i];

    if ([self openFile: path withApplication: appPath] == NO) {
      FSNShowCannotOpenAlert([path lastPathComponent]);
    }
  }
}

- (void)openSelectionWithApp:(id)sender
{
  NSString *appName = (NSString *)[(NSMenuItem *)sender representedObject];
  NSUInteger count = (selectedPaths ? [selectedPaths count] : 0);
  
  if (count) {
    NSUInteger i;

    if (GWConfirmOpeningCount(count) == NO) {
      return;
    }

    for (i = 0; i < count; i++) {
      NSString *path = [selectedPaths objectAtIndex: i];
    
      NS_DURING
        {
      [self openFile: path withApplication: appName];
        }
      NS_HANDLER
        {
      FSNShowCannotOpenAlert([path lastPathComponent]);                                     
        }
      NS_ENDHANDLER  
    }
  }
}

- (void)performFileOperation:(NSDictionary *)opinfo
{
  NSString *operation = [opinfo objectForKey: @"operation"];
  NSString *source = [opinfo objectForKey: @"source"];
  NSString *destination = [opinfo objectForKey: @"destination"];
  NSArray *files = [opinfo objectForKey: @"files"];
  NSInteger tag;

  if (destination == nil && [operation isEqualToString:NSWorkspaceRecycleOperation])
    destination = [self trashPath];

  [self performFileOperation: operation source: source 
		 destination: destination files: files tag: &tag];
}

- (BOOL)filenamesWasCut
{
  return [fileOpsManager filenamesWasCut];
}

- (void)setFilenamesCut:(BOOL)value
{
  [fileOpsManager setFilenamesCut: value];
}

                          
- (void)concludeRemoteFilesDragOperation:(NSData *)opinfo
                             atLocalPath:(NSString *)localPath
{
  NSDictionary *infoDict = [NSUnarchiver unarchiveObjectWithData: opinfo];
  NSArray *srcPaths = [infoDict objectForKey: @"paths"];
  BOOL bookmark = [[infoDict objectForKey: @"bookmark"] boolValue];
  NSString *connName = [infoDict objectForKey: @"dndconn"];
  NSArray *locContents = [fm directoryContentsAtPath: localPath];
  BOOL samename = NO;
  int i;

  if (locContents) {
    NSConnection *conn;
    id remote;
  
    for (i = 0; i < [srcPaths count]; i++) {
      NSString *name = [[srcPaths objectAtIndex: i] lastPathComponent];

      if ([locContents containsObject: name]) {
        samename = YES;
        break;
      }
    }
    
    conn = [NSConnection connectionWithRegisteredName: connName host: @""];
  
    if (conn) {
      remote = [conn rootProxy];
      
      if (remote) {
        NSMutableDictionary *reply = [NSMutableDictionary dictionary];
        NSData *rpdata;
      
        [reply setObject: localPath forKey: @"destination"];
        [reply setObject: srcPaths forKey: @"paths"];
        [reply setObject: [NSNumber numberWithBool: bookmark] forKey: @"bookmark"];  
        [reply setObject: [NSNumber numberWithBool: !samename] forKey: @"dndok"];
        rpdata = [NSArchiver archivedDataWithRootObject: reply];
      
        [remote setProtocolForProxy: @protocol(GWRemoteFilesDraggingInfo)];
        remote = (id <GWRemoteFilesDraggingInfo>)remote;
      
        [remote remoteDraggingDestinationReply: rpdata];
      }
    }
  }
}

- (NSString *)trashPath
{
  static NSString *tpath = nil;
  
  if (tpath == nil) {
    tpath = [NSHomeDirectory() stringByAppendingPathComponent: @".Trash"]; 
    RETAIN (tpath);
  }
  
  return tpath;
}

- (BOOL)isRootFilesystem:(NSString *)path
{
  return [path isEqualToString: @"/"];
}

- (BOOL)pasteboardHasValidContent
{
  NSPasteboard *pb = [NSPasteboard generalPasteboard];
  return ([[pb types] containsObject: NSFilenamesPboardType]);
}

/* The folder a window shows: the Desktop's, or a folder window's. */
- (NSString *)shownFolderPathOfWindow:(id)window
{
  if ([dtopManager hasWindow: window])
    {
      return [[dtopManager desktopNode] path];
    }
  return [[[vwrsManager viewerWithWindow: window] shownNode] path];
}

- (void)showInfoOfShownFolder:(id)sender
{
  NSString *path = [sender representedObject];

  if (path != nil)
    {
      [self showInfoForPaths: [NSArray arrayWithObject: path]];
    }
}

- (NSMenu *)emptySpaceContextMenuForViewer:(id)viewer
{
  NSMenu *menu;
  NSMenuItem *menuItem;

  menu = [[NSMenu alloc] initWithTitle: @""];

  // New Folder
  menuItem = [NSMenuItem new];
  [menuItem setTitle: NSLocalizedString(@"New Folder", @"")];
  [menuItem setTarget: viewer];
  [menuItem setAction: @selector(newFolder:)];
  [menu addItem: menuItem];
  RELEASE (menuItem);

  menuItem = [NSMenuItem new];
  [menuItem setTitle: _(@"Open in Terminal")];
  [menuItem setTarget: self];
  [menuItem setAction: @selector(openInTerminal:)];
  /* The folder the clicked window shows, not the key window's; without
   * one the item falls back to the key window's folder. */
  {
    NSString *shown = [self shownFolderPathOfWindow: viewer];

    if (shown != nil)
      {
        [menuItem setRepresentedObject: [NSArray arrayWithObject: shown]];
      }
  }
  [menu addItem: menuItem];
  RELEASE (menuItem);

  // Get Info, on the folder the window shows
  menuItem = [NSMenuItem new];
  [menuItem setTitle: NSLocalizedString(@"Get Info", @"")];
  [menuItem setTarget: self];
  [menuItem setAction: @selector(showInfoOfShownFolder:)];
  [menuItem setRepresentedObject: [self shownFolderPathOfWindow: viewer]];
  [menu addItem: menuItem];
  RELEASE (menuItem);

  [menu addItem: [NSMenuItem separatorItem]];

  // Paste (if applicable)
  menuItem = [NSMenuItem new];
  [menuItem setTitle: NSLocalizedString(@"Paste", @"")];
  [menuItem setTarget: self];
  [menuItem setAction: @selector(paste:)];
  NSPasteboard *pb = [NSPasteboard generalPasteboard];
  [menuItem setEnabled: ([[pb types] containsObject: NSFilenamesPboardType])];
  [menu addItem: menuItem];
  RELEASE (menuItem);

  [menu addItem: [NSMenuItem separatorItem]];

  // Clean Up
  menuItem = [NSMenuItem new];
  [menuItem setTitle: NSLocalizedString(@"Clean Up", @"")];
  [menuItem setTarget: self];
  [menuItem setAction: @selector(cleanUp:)];
  [menuItem setRepresentedObject: viewer];
  [menu addItem: menuItem];
  RELEASE (menuItem);

  menuItem = [NSMenuItem new];
  [menuItem setTitle: NSLocalizedString(@"Clean Up By", @"")];
  [menuItem setSubmenu: [self cleanUpBySubmenuForWindow: viewer]];
  [menu addItem: menuItem];
  RELEASE (menuItem);

  // Arrange Logically - only for folder windows, not the Desktop
  if ([dtopManager hasWindow: viewer] == NO)
    {
      menuItem = [NSMenuItem new];
      [menuItem setTitle: NSLocalizedString(@"Arrange Logically", @"")];
      [menuItem setTarget: self];
      [menuItem setAction: @selector(alignLogically:)];
      [menuItem setRepresentedObject: viewer];
      [menu addItem: menuItem];
      RELEASE (menuItem);
    }

  /* The options are a folder window's; the Desktop has its own settings,
     which its view adds to the menu. */
  if ([dtopManager hasWindow: viewer] == NO)
    {
      [menu addItem: [NSMenuItem separatorItem]];
      menuItem = [NSMenuItem new];
      [menuItem setTitle: NSLocalizedString(@"Show View Options", @"")];
      [menuItem setTarget: self];
      [menuItem setAction: @selector(showViewOptions:)];
      [menu addItem: menuItem];
      RELEASE (menuItem);
    }

  return [menu autorelease];
}

/* Whether there are paths and every one lies right in the Trash. */
- (BOOL)pathsAreInTrash:(NSArray *)paths
{
  if ([paths count] == 0) {
    return NO;
  }
  for (NSString *path in paths) {
    if ([[path stringByDeletingLastPathComponent] isEqual:trashPath] == NO) {
      return NO;
    }
  }
  return YES;
}

- (void)putBack:(id)sender
{
  [self putBackItems:[sender representedObject]];
}

- (void)putBackItems:(NSArray *)putBackOps
{
  for (NSDictionary *op in putBackOps) {
    [self performFileOperation:op];
  }
}

- (NSMenu *)contextMenuForNodes:(NSArray *)nodes inWindow:(NSWindow *)window
{
  return [self contextMenuForNodes: nodes
                          inWindow: window
                       ejectTarget: window
                       ejectAction: @selector(ejectVolumes:)];
}

/* The menu a view shows for its selected nodes: the window of the view
 * opens, recycles, duplicates and aliases them, and ejects them unless a
 * view ejects its own way. */
- (NSMenu *)contextMenuForNodes:(NSArray *)nodes
                       inWindow:(NSWindow *)window
                    ejectTarget:(id)ejectTarget
                    ejectAction:(SEL)ejectAction
{
  NSMenu *menu;
  NSMenuItem *menuItem;
  NSString *openWithKey;
  NSUInteger i;
  BOOL isMountPoint = NO;
  BOOL allMountPoints = YES;
  
  if (!nodes || [nodes count] == 0) {
    return nil;
  }
  
  openWithKey = GWOpenWithKey([nodes valueForKey: @"path"]);

  // Check if any selected items are mount points
  for (i = 0; i < [nodes count]; i++) {
    FSNode *node = [nodes objectAtIndex: i];
    if ([node isMountPoint]) {
      isMountPoint = YES;
    } else {
      allMountPoints = NO;
    }
  }
  
  menu = [[NSMenu alloc] initWithTitle: @""];
  
  // Open
  menuItem = [NSMenuItem new];
  [menuItem setTitle: NSLocalizedString(@"Open", @"")];
  [menuItem setTarget: window];
  [menuItem setAction: @selector(openSelection:)];
  [menuItem setEnabled: YES];
  [menu addItem: menuItem];
  RELEASE (menuItem);
  
  // Open as Folder - only for bundles (packages)
  {
    BOOL allBundles = YES;
    for (i = 0; i < [nodes count]; i++) {
      if ([[nodes objectAtIndex: i] isPackage] == NO) {
        allBundles = NO;
        break;
      }
    }
    if (allBundles) {
      menuItem = [NSMenuItem new];
      [menuItem setTitle: NSLocalizedString(@"Open as Folder", @"")];
      [menuItem setTarget: window];
      [menuItem setAction: @selector(openSelectionAsFolder:)];
      [menuItem setEnabled: YES];
      [menu addItem: menuItem];
      RELEASE (menuItem);
    }
  }
  
  // Open With submenu - only for files with same extension
  BOOL canShowOpenWith = (openWithKey != nil);
  for (i = 0; canShowOpenWith && i < [nodes count]; i++) {
    FSNode *node = [nodes objectAtIndex: i];

    if ([node isDirectory] == NO) {
      if ([node isPlain] == NO) {
        canShowOpenWith = NO;
        break;
      }
    } else {
      if (([node isPackage] == NO) || [node isApplication]) {
        canShowOpenWith = NO;
        break;
      }
    }
  }
  
  if (canShowOpenWith) {
    menuItem = [NSMenuItem new];
    [menuItem setTitle: NSLocalizedString(@"Open With", @"")];
    [menuItem setEnabled: YES];
    NSMenu *owMenu = [[NSMenu alloc] initWithTitle: @""];

    [self addOpenWithItemsForKey: openWithKey toMenu: owMenu];
    [menuItem setSubmenu: owMenu];
    RELEASE (owMenu);
    [menu addItem: menuItem];
    RELEASE (menuItem);
  }

  menuItem = [NSMenuItem new];
  [menuItem setTitle: NSLocalizedString(@"Open in Terminal", @"")];
  [menuItem setTarget: self];
  [menuItem setAction: @selector(openInTerminal:)];
  [menuItem setRepresentedObject: [nodes valueForKey: @"path"]];
  [menuItem setEnabled: YES];
  [menu addItem: menuItem];
  RELEASE (menuItem);
  
  /* The items come in groups, as in the reference: opening; putting
   * away; what is shown of the items and what is made of them; the
   * clipboard; the label. */
  [menu addItem: [NSMenuItem separatorItem]];

  // Show Eject for mount points, Move to Recycler for regular files
  if (isMountPoint) {
    BOOL hasRootFS = NO;
    NSMutableArray *formatCandidates = [NSMutableArray array];
    // Check if any selected item is the root filesystem
    for (i = 0; i < [nodes count]; i++) {
      FSNode *node = [nodes objectAtIndex: i];
      if ([self isRootFilesystem: [node path]]) {
        hasRootFS = YES;
        break;
      }

      if (allMountPoints && [node isMountPoint]
          && [BlockDeviceInfo isFormattableMountPoint: [node path]]) {
        [formatCandidates addObject:[node path]];
      }
    }
    
    menuItem = [NSMenuItem new];
    [menuItem setTitle: NSLocalizedString(@"Eject", @"")];
    [menuItem setTarget: ejectTarget];
    [menuItem setAction: ejectAction];
    [menuItem setEnabled: !hasRootFS];
    [menu addItem: menuItem];
    RELEASE (menuItem);

    if ([formatCandidates count] > 0) {
      [menu addItem: [NSMenuItem separatorItem]];

      menuItem = [NSMenuItem new];
      [menuItem setTitle: NSLocalizedString(@"Format Disk...", @"")];
      [menuItem setTarget: self];
      [menuItem setAction: @selector(formatSelectedMountPoints:)];
      [menuItem setRepresentedObject: formatCandidates];
      [menuItem setEnabled: !hasRootFS];
      [menu addItem: menuItem];
      RELEASE (menuItem);
    }
  } else if ([self pathsAreInTrash:[nodes valueForKey:@"path"]]) {
    /* What is in the Trash goes back where it came from; nothing goes
     * back when that place is gone or taken. */
    NSArray *putBackOps = [GWTrashOrigins putBackOperationsForPaths:[nodes valueForKey:@"path"]];

    menuItem = [NSMenuItem new];
    [menuItem setTitle: NSLocalizedString(@"Put Back", @"")];
    [menuItem setTarget: self];
    [menuItem setAction: @selector(putBack:)];
    [menuItem setRepresentedObject: putBackOps];
    [menuItem setEnabled: putBackOps != nil];
    [menu addItem: menuItem];
    RELEASE (menuItem);
  } else {
    // Move to Recycler
    BOOL canRecycle = YES;
    
    // Check if items are in trash or not writable
    for (i = 0; i < [nodes count]; i++) {
      FSNode *node = [nodes objectAtIndex: i];
      NSString *nodePath = [node path];
      
      // Disable if item is in trash
      if ([nodePath hasPrefix: trashPath]) {
        canRecycle = NO;
        break;
      }
      
      /* Its folder decides, not the item: a read-only file in a folder
       * of the user's goes to the Trash. */
      if (FSNCanRemoveItemWithAuthorization(nodePath) == NO) {
        canRecycle = NO;
        break;
      }
    }
    
    menuItem = [NSMenuItem new];
    [menuItem setTitle: NSLocalizedString(@"Move to Recycler", @"")];
    [menuItem setTarget: window];
    [menuItem setAction: @selector(recycleFiles:)];
    [menuItem setEnabled: canRecycle];
    [menu addItem: menuItem];
    RELEASE (menuItem);
  }

  [menu addItem: [NSMenuItem separatorItem]];

  // Get Info
  menuItem = [NSMenuItem new];
  [menuItem setTitle: NSLocalizedString(@"Get Info", @"")];
  [menuItem setTarget: self];
  [menuItem setAction: @selector(showAttributesInspector:)];
  [menuItem setEnabled: YES];
  [menu addItem: menuItem];
  RELEASE (menuItem);

  /* Every view builds its context menu here, so this is the one place that
   * offers the totals of a selection.  Finder 10.6 shows the item only while
   * Option is held; an alternate item is not reliable in a GNUstep pop-up, so
   * a plain item is always shown for several items. */
  if ([nodes count] > 1) {
    menuItem = [NSMenuItem new];
    [menuItem setTitle: NSLocalizedString(@"Get Summary Info", @"")];
    [menuItem setTarget: [Workspace gworkspace]];
    [menuItem setAction: @selector(showSummaryInfo:)];
    [menuItem setEnabled: YES];
    [menu addItem: menuItem];
    RELEASE (menuItem);
  }

  // Compress or Extract - not for disks
  if (!isMountPoint) {
    // Check if the single selected item is an archive supported by libarchive
    BOOL isArchiveFile = NO;
    if ([nodes count] == 1) {
      FSNode *singleNode = [nodes objectAtIndex: 0];
      NSString *ext = [[[singleNode path] pathExtension] lowercaseString];
      if ([GWMetaArchive isArchiveExtension: ext])
        isArchiveFile = YES;
    }

    if (isArchiveFile) {
      // Extract - single archive selected
      menuItem = [NSMenuItem new];
      [menuItem setTitle: NSLocalizedString(@"Extract", @"")];
      [menuItem setTarget: [Workspace gworkspace]];
      [menuItem setAction: @selector(extractArchive:)];
      [menuItem setEnabled: YES];
      [menu addItem: menuItem];
      RELEASE (menuItem);
    } else {
      // Compress - any non-zip selection
      menuItem = [NSMenuItem new];
      [menuItem setTitle: NSLocalizedString(@"Compress", @"")];
      [menuItem setTarget: [Workspace gworkspace]];
      [menuItem setAction: @selector(compressFiles:)];
      [menuItem setEnabled: YES];
      [menu addItem: menuItem];
      RELEASE (menuItem);
    }
  }

  // Only show Duplicate if not all mount points
  if (!allMountPoints) {
    // Duplicate
    menuItem = [NSMenuItem new];
    [menuItem setTitle: NSLocalizedString(@"Duplicate", @"")];
    [menuItem setTarget: window];
    [menuItem setAction: @selector(duplicateFiles:)];
    [menuItem setEnabled: YES];
    [menu addItem: menuItem];
    RELEASE (menuItem);

    // Make Alias (issue #71)
    menuItem = [NSMenuItem new];
    [menuItem setTitle: NSLocalizedString(@"Make Alias", @"")];
    [menuItem setTarget: window];
    [menuItem setAction: @selector(makeAliasFiles:)];
    [menuItem setEnabled: YES];
    [menu addItem: menuItem];
    RELEASE (menuItem);
  }

  // Look Inside, as the Space bar does
  menuItem = [NSMenuItem new];
  [menuItem setTitle: NSLocalizedString(@"Look Inside", @"")];
  [menuItem setTarget: [Workspace gworkspace]];
  [menuItem setAction: @selector(lookInside:)];
  [menuItem setEnabled: YES];
  [menu addItem: menuItem];
  RELEASE (menuItem);

  [menu addItem: [NSMenuItem separatorItem]];

  // Copy
  menuItem = [NSMenuItem new];
  [menuItem setTitle: NSLocalizedString(@"Copy", @"")];
  [menuItem setTarget: [Workspace gworkspace]];
  [menuItem setAction: @selector(copy:)];
  [menuItem setEnabled: YES];
  [menu addItem: menuItem];
  RELEASE (menuItem);

  // Label - not for disks
  if (!isMountPoint) {
    [menu addItem: [NSMenuItem separatorItem]];
    menuItem = [NSMenuItem new];
    [menuItem setTitle: NSLocalizedString(@"Label", @"")];
    [menuItem setEnabled: YES];
    [menuItem setSubmenu: [self labelColorSubmenuForWindow:
                                  window]];
    [menu addItem: menuItem];
    RELEASE (menuItem);
  }

  /* Hand the assembled menu to any loaded extensions so they can append their
   * own items (e.g. a git-repo bundle).  Extensions decide themselves whether
   * they apply to the current selection. */
  [[GWExtensionsManager defaultManager] appendContextMenuItems: menu
                                                    forNodes: nodes];

  return AUTORELEASE (menu);
}

/*
 * =================================================================
 * Label Color support
 * =================================================================
 */

/**
 * Action for label colour menu items.
 * Reads the label number from [sender tag] (0-7, where 0 = None),
 * applies it to all selected files in the active viewer, and updates
 * the display.
 */
/**
 * Convert GSFileLabel (from xattr FinderInfo) to DSStoreLabelColor
 * (from .DS_Store lclr entries).  Both enums use the same encoding
 * (1=Red, 2=Orange, 3=Yellow, 4=Green, 5=Blue, 6=Purple, 7=Grey), so the
 * conversion is the identity; kept as a named function so the shared
 * encoding is explicit at the call site.
 */
static DSStoreLabelColor GSFileLabelToDSStoreLabelColor(GSFileLabel gsLabel)
{
  return (DSStoreLabelColor)gsLabel;
}

- (void)setLabelForNodes:(id)sender
{
  NSInteger labelNumber = [sender tag];
  NSWindow *kwin = GWWindowForCommand(sender, [self menuTargetWindow]);

  if (!kwin)
    return;

  id nodeView = nil;
  NSArray *selection = nil;

  if ([vwrsManager hasViewerWithWindow: kwin])
    {
      nodeView = [[vwrsManager viewerWithWindow: kwin] nodeView];
    }
  else if ([dtopManager hasWindow: kwin])
    {
      nodeView = [dtopManager desktopView];
    }

  if (!nodeView)
    return;

  selection = [nodeView selectedPaths];
  if (!selection || [selection count] == 0)
    {
      /* If no selection, use the base node (current directory) */
      selection = [NSArray arrayWithObject: [[nodeView baseNode] path]];
    }

  [self setLabelNumber: labelNumber forPaths: selection nodeView: nodeView];
}

/* The one place that gives files a label: the Label menu and the Summary
 * Info window both come here, so every viewer and the Desktop show it. */
- (NSUInteger)setLabelNumber:(NSInteger)labelNumber
                    forPaths:(NSArray *)selection
                    nodeView:(id)nodeView
{
  NSUInteger i;
  NSUInteger count = [selection count];
  NSUInteger failures = 0;

  /* ================================================================
   * 1. Write label via xattr (com.apple.FinderInfo) — existing path
   * ================================================================ */
  for (i = 0; i < count; i++)
    {
      NSString *path = [selection objectAtIndex: i];

      GSFileMetadata *md = [GSFileMetadata metadataForFileAtPath: path];
      if (md == nil)
        {
          md = [[[GSFileMetadata alloc] init] autorelease];
        }

      [md setLabelNumber: labelNumber];

      NSError *error = nil;
      if (![md writeToFileAtPath: path error: &error])
        {
          failures++;
        }
    }

  /* ================================================================
   * 2. Write lclr entries to .DS_Store / per-volume cache
   *    (handles non-writable volumes via ~/Library/Caches)
   * ================================================================ */
  {
    NSMutableDictionary *pathsByDir = [NSMutableDictionary dictionary];
    DSStoreLabelColor dsColor = GSFileLabelToDSStoreLabelColor((GSFileLabel)labelNumber);

    for (i = 0; i < count; i++)
      {
        NSString *path = [selection objectAtIndex: i];
        NSString *parent = [path stringByDeletingLastPathComponent];
        NSString *filename = [path lastPathComponent];

        NSMutableArray *files = [pathsByDir objectForKey: parent];
        if (!files)
          {
            files = [NSMutableArray array];
            [pathsByDir setObject: files forKey: parent];
          }
        [files addObject: filename];
      }

    for (NSString *dirPath in pathsByDir)
      {
        NSArray *files = [pathsByDir objectForKey: dirPath];

        DSStoreInfo *dsInfo = [DSStoreInfo infoForDirectoryPath: dirPath
                                                 loadImmediately: NO];
        for (NSString *filename in files)
          {
            DSStoreIconInfo *iconInfo = [DSStoreIconInfo infoForFilename: filename];
            [iconInfo setLabelColor: dsColor];
            [iconInfo setHasLabelColor: YES];  /* Always YES so lclr=0 is persisted */
            [dsInfo setIconInfo: iconInfo forFilename: filename];
          }

        GWViewSettingsManager *sm;
        sm = [GWViewSettingsManager managerForDirectoryPath: dirPath];
        [sm writeSettings: dsInfo];
      }
  }

  /* ================================================================
   * 3. Refresh the viewer and apply visual feedback
   * ================================================================ */
  /* The window that is key may be the Summary Info panel, so every viewer
   * is reloaded, not only the key one. */
  {
    NSEnumerator *ve = [[vwrsManager allViewers] objectEnumerator];
    GWViewer *viewer;

    while ((viewer = [ve nextObject]) != nil)
      {
        [viewer reloadNodeContents];
      }
    [[dtopManager desktopView] reloadContents];
  }

  /* Apply tag colors to selected files for immediate visual feedback */
  if (labelNumber != 0 && nodeView
      && [nodeView respondsToSelector: @selector(setTagColorsFromDictionary:)])
    {
      NSMutableDictionary *tagColors = [NSMutableDictionary dictionary];
      NSColor *color = [GSFileMetadata colorForLabel: (GSFileLabel)labelNumber];
      if (color)
        {
          for (i = 0; i < count; i++)
            {
              NSString *path = [selection objectAtIndex: i];
              NSString *filename = [path lastPathComponent];
              [tagColors setObject: color forKey: filename];
            }
          [(id)nodeView setTagColorsFromDictionary: tagColors];
        }
    }
  return failures;
}

/*
 * =================================================================
 * Compress / Extract with Mac metadata
 * =================================================================
 */

/**
 * Action: compress selected files into a .zip archive, preserving
 * macOS metadata (FinderInfo, ResourceFork, etc.) via AppleDouble.
 */
/* The icon view a Clean Up command tidies: that of the folder window it is
 * about, nil when that window shows no icons. */
- (id)iconViewForCommand:(id)sender
{
  NSWindow *win = GWWindowForCommand(sender, [self menuTargetWindow]);

  if (win != nil && [vwrsManager hasViewerWithWindow: win])
    {
      id nodeView = [[vwrsManager viewerWithWindow: win] nodeView];

      return [nodeView isKindOfClass: [FSNIconsView class]] ? nodeView : nil;
    }
  /* With no folder window in front Clean Up tidies the Desktop, which is
   * what is on the screen then. */
  return [dtopManager desktopView];
}

- (void)cleanUp:(id)sender
{
  id iconView = [self iconViewForCommand: sender];
  if (!iconView) return;
  [self cleanUpWithSort: FSNInfoNameType iconView: iconView
           sortSelector: @selector(compareAccordingToName:)];
}

- (void)cleanUpBy:(id)sender
{
  id iconView = [self iconViewForCommand: sender];
  if (!iconView) return;

  NSInteger tag = [sender tag];
  FSNInfoType sortType;
  SEL sortSel = @selector(compareAccordingToName:);

  switch (tag)
    {
    case 0: sortType = FSNInfoNameType;
            sortSel = @selector(compareAccordingToName:); break;
    case 1: sortType = FSNInfoKindType;
            sortSel = @selector(compareAccordingToKind:); break;
    case 2: sortType = FSNInfoDateType;
            sortSel = @selector(compareAccordingToDate:); break;
    case 3: sortType = FSNInfoSizeType;
            sortSel = @selector(compareAccordingToSize:); break;
    case 5: sortType = FSNInfoDateType;  /* creation date */
            sortSel = @selector(compareAccordingToCrDate:); break;
    /* The label is no order a folder keeps, so its own order stays by name. */
    case 6: sortType = FSNInfoNameType;
            sortSel = @selector(compareAccordingToLabel:); break;
    default: sortType = FSNInfoNameType; break;
    }

  if ([iconView respondsToSelector: @selector(setCustomIconPositions:)])
    [iconView setCustomIconPositions: nil];

  [self cleanUpWithSort: sortType iconView: iconView sortSelector: sortSel];
}

- (NSString *)_sortableDirectoryForMenu
{
  NSString *dir = [[[self _viewerForKeyWindow] shownNode] path];

  if (dir == nil || [fm isWritableFileAtPath:dir] == NO) {
    return nil;
  }
  return dir;
}

- (void)sortBy:(id)sender
{
  NSString *dir = [self _sortableDirectoryForMenu];
  id view = [[self _viewerForKeyWindow] nodeView];

  if (dir == nil) {
    return;
  }
  [[FSNodeRep sharedInstance] setSortOrder:(FSNInfoType)[sender tag] forDirectory:dir];
  /* Icons keep the places they were given, so a new order alone would not
   * move them: Sort By keeps them arranged by that key, as Finder's Keep
   * Arranged By does.  The viewer stores the arrangement with the folder's
   * other view options. */
  if ([view isKindOfClass:[FSNIconsView class]]) {
    [view setArrangement:GWArrangementForSortType([sender tag])];
  }
}

- (void)alignLogically:(id)sender
{
  id viewer = [vwrsManager viewerWithWindow: GWWindowForCommand(sender, nil)];

  if (viewer == nil)
    {
      viewer = [self _viewerForKeyWindow];
    }
  id iconView = viewer ? [viewer nodeView] : nil;

  if (!iconView) return;
  [[GWAlignLogically sharedAligner] alignLogicallyInIconView: iconView];
}

- (void)cleanUpWithSort:(FSNInfoType)sortType iconView:(id)iconView sortSelector:(SEL)sortSel
{
  [[FSNodeRep sharedInstance] setDefaultSortOrder: (int)sortType];

  /* Sort the icon array in place */
  if ([iconView respondsToSelector: @selector(icons)])
    {
      NSMutableArray *all = (NSMutableArray *)[iconView icons];

      /* Desktop special sort: "/" first, other mounted volumes next,
       * then everything else in the requested sort order. */
      if (NSClassFromString(@"GWDesktopView")
          && [iconView isKindOfClass: NSClassFromString(@"GWDesktopView")])
        {
          NSMutableArray *rootItems = [NSMutableArray array];
          NSMutableArray *volumeItems = [NSMutableArray array];
          NSMutableArray *otherItems = [NSMutableArray array];

          for (id icon in all)
            {
              FSNode *n = [icon node];
              NSString *p = [n path];
              if ([p isEqualToString: @"/"])
                [rootItems addObject: icon];
              else if ([n isMountPoint])
                [volumeItems addObject: icon];
              else
                [otherItems addObject: icon];
            }

          [volumeItems sortUsingSelector: sortSel];
          [otherItems sortUsingSelector: sortSel];

          [all removeAllObjects];
          [all addObjectsFromArray: rootItems];
          [all addObjectsFromArray: volumeItems];
          [all addObjectsFromArray: otherItems];
        }
      else
        {
          [all sortUsingSelector: sortSel];
        }
    }

  /* Snapshot icon positions for smooth animation */
  NSMutableDictionary *oldFrames = nil;
  if ([iconView respondsToSelector: @selector(icons)])
    {
      oldFrames = [NSMutableDictionary dictionary];
      for (id ic in [iconView icons])
        {
          NSString *name = [[ic node] name];
          [oldFrames setObject: [NSValue valueWithRect: [ic frame]]
                        forKey: name];
        }
    }

  if ([iconView respondsToSelector: @selector(cleanupIconPositions)])
    {
      [iconView cleanupIconPositions];
    }

  /* Write positions to DS_Store for each icon after cleanup */
  if ([iconView respondsToSelector: @selector(batchRepositionIcons:toCenterPoints:)]
      && [iconView respondsToSelector: @selector(icons)])
    {
      NSArray *all = [iconView icons];
      NSMutableArray *centers = [NSMutableArray arrayWithCapacity: [all count]];
      NSUInteger i;
      for (i = 0; i < [all count]; i++)
        {
          id ic = [all objectAtIndex: i];
          NSRect frm = [ic frame];
          NSPoint c = NSMakePoint(frm.origin.x + frm.size.width / 2.0,
                                   frm.origin.y + frm.size.height / 2.0);
          [centers addObject: [NSValue valueWithPoint: c]];
        }
      [iconView batchRepositionIcons: all toCenterPoints: centers];
    }

  /* Animate icons smoothly from old positions to new positions.  The shared
   * method invalidates old + new icon areas on the container, reverts each
   * icon to its pre-move frame so NSViewAnimation has a visible starting
   * point, runs the nonblocking animation and flushes dirty rects while it
   * plays (NSViewAnimation's setFrame: does not invalidate the prior frame,
   * leaving ghost pixels without the flush). */
  if (oldFrames && [iconView respondsToSelector: @selector(animateIconsFromOldFrames:)])
    {
      [iconView animateIconsFromOldFrames: oldFrames];
    }

}

- (void)compressFiles:(id)sender
{
  NSArray *selection = [self _selectedItemPathsForMenuCommand];

  if ([selection count] == 0)
    return;

  [GWArchiveOperation compressPaths: selection
                          toArchive: [GWArchiveOperation archivePathForPaths: selection]];
}

/**
 * Action: extract a .zip archive preserving macOS metadata.
 * The archive is extracted into a folder named after the archive
 * (without .zip extension) in the same directory.
 */
- (void)extractArchive:(id)sender
{
  NSArray *selection = selectedPaths;

  if ([selection count] != 1)
    return;

  NSString *archivePath = [selection objectAtIndex: 0];

  /* Destination: same directory, folder named after the archive.
   * Strip all archive-related extensions so "file.tar.gz" yields "file". */
  NSString *baseName = [archivePath lastPathComponent];
  while (1)
    {
      NSString *ext = [baseName pathExtension];
      if ([ext length] == 0 || ![GWMetaArchive isArchiveExtension: ext])
        break;
      baseName = [baseName stringByDeletingPathExtension];
    }
  NSString *parentDir = [archivePath stringByDeletingLastPathComponent];
  NSString *destDir = [parentDir stringByAppendingPathComponent:
                                   FSNUnusedName (baseName, parentDir)];

  [GWArchiveOperation extractArchive: archivePath toDirectory: destDir];
}

- (oneway void)terminateApplication
{
  [NSApp terminate: self];
}

- (BOOL)terminating
{
  return terminating;
}


- (void)createStandardUserDirectories
{
  NSFileManager *fileManager = [NSFileManager defaultManager];
  NSString *homeDirectory = NSHomeDirectory();
  NSArray *standardDirectories = @[
    @"Applications",
    @"Desktop",
    @"Documents",
    @"Downloads",
    @"Music",
    @"Pictures",
    @"Public",
    @"Templates",
    @"Videos"
  ];
  
  for (NSString *dirName in standardDirectories) {
    NSString *dirPath = [homeDirectory stringByAppendingPathComponent:dirName];
    BOOL isDirectory = NO;
    
    if (![fileManager fileExistsAtPath:dirPath isDirectory:&isDirectory]) {
      NS_DURING
        {
          [fileManager createDirectoryAtPath:dirPath 
                                       attributes:nil];
        }
      NS_HANDLER
        {
        }
      NS_ENDHANDLER
    }
  }
}

- (void)setViewerBehaviour:(id)sender
{
  /* The kind is carried by the item's tag (BROWSING/SPATIAL), not its title —
   * titles are localized, so comparing them broke on non-English locales. */
  unsigned int viewerType = (unsigned int)[sender tag];

  /* Resolve the source viewer from the key window, falling back to the main
   * window.  With a detached global menu (Menu.app) the viewer is not always
   * the key window when the item fires, which otherwise made this a silent
   * no-op ("sometimes nothing happens"). */
  id viewer = [vwrsManager viewerWithWindow: [NSApp keyWindow]];
  if (!viewer) {
    viewer = [vwrsManager viewerWithWindow: [NSApp mainWindow]];
  }
  if (!viewer) {
    return;
  }

  // Get the base node (current path) from the viewer
  FSNode *currentNode = [viewer baseNode];
  if (!currentNode) {
    return;
  }


  // Replace the current viewer window with one of the selected kind

  id newViewer = [vwrsManager replaceViewer: viewer
                             withViewerType: viewerType];

  if (newViewer) {
    /* viewerOfType:… already activates the new viewer; activating again here
     * would, for spatial, re-run viewer:didShowNode:. */
  }

}

- (void)setViewerType:(id)sender
{
  NSInteger tag = [sender tag];

  if (tag <= 0)
    return;

  /* Resolve the viewer from the key window, falling back to the main window,
   * then to the first live viewer.  With a detached global menu (Menu.app)
   * the viewer is not always the key window when the item fires, which would
   * otherwise make this a silent no-op.  Only viewer windows get the new view
   * type; the desktop ignores the item entirely (disabled via validation). */
  id viewer = [self _viewerForKeyWindow];
  if (!viewer) {
    return;
  }

  if ([viewer respondsToSelector: @selector(setViewerType:)])
    {
      [viewer setViewerType: sender];
    }
}

/* Resolves the target viewer the same way setViewerType: does, so menu
 * actions and their validation agree on which viewer window is meant. */
/* With the menu bar in Menu.app, choosing an item activates Menu.app, and
 * the item is validated once more after Workspace has lost its key and main
 * windows. The window in front is then still the one the user worked in. */
- (NSWindow *)menuTargetWindow
{
  NSWindow *win = [NSApp keyWindow];
  NSEnumerator *e;

  if (win == nil)
    {
      win = [NSApp mainWindow];
    }
  if (win != nil)
    {
      return win;
    }
  /* The Dock is in front of every window and holds no items to act on. */
  e = [[NSApp orderedWindows] objectEnumerator];
  while ((win = [e nextObject]) != nil)
    {
      if ([win isVisible]
          && ([vwrsManager hasViewerWithWindow: win] || [dtopManager hasWindow: win]))
        {
          return win;
        }
    }
  return nil;
}

- (id)_viewerForKeyWindow
{
  id viewer = [vwrsManager viewerWithWindow: [NSApp keyWindow]];
  if (!viewer) {
    viewer = [vwrsManager viewerWithWindow: [NSApp mainWindow]];
  }
  if (!viewer) {
    NSArray *wins = [vwrsManager viewerWindows];
    if ([wins count]) {
      viewer = [vwrsManager viewerWithWindow: [wins objectAtIndex: 0]];
    }
  }
  return viewer;
}

/* Only the folder window the user is looking at: unlike the view settings,
 * a toolbar command must never land on some other window. */
- (NSWindow *)_folderWindowForToolbarCommand
{
  return [[self _frontFolderViewer] win];
}

/* The viewer of the folder window in front, the key one or else the main
 * one, never some other window behind it. */
- (id)_frontFolderViewer
{
  id viewer = [vwrsManager viewerWithWindow: [NSApp keyWindow]];

  if (viewer == nil) {
    viewer = [vwrsManager viewerWithWindow: [NSApp mainWindow]];
  }
  return viewer;
}

- (void)toggleToolbarShown:(id)sender
{
  [[self _folderWindowForToolbarCommand] toggleToolbarShown: sender];
}

- (void)runToolbarCustomizationPalette:(id)sender
{
  [[self _folderWindowForToolbarCommand] runToolbarCustomizationPalette: sender];
}

- (void)toggleInspector:(id)sender
{
  id viewer = [self _viewerForKeyWindow];
  if (viewer && [viewer respondsToSelector: @selector(toggleInspector:)])
    {
      [viewer toggleInspector: sender];
    }
}

- (void)toggleSidebar:(id)sender
{
  id viewer = [self _viewerForKeyWindow];
  if (viewer && [viewer respondsToSelector: @selector(toggleSidebar:)])
    {
      [viewer toggleSidebar: sender];
      /* Update the menu item checkmark right away so the item reflects the
       * new state without waiting for the next menu validation (menu_invoke
       * and the UITest's select menu resolve by the item's current title, which
       * no longer changes). */
      if ([viewer respondsToSelector: @selector(isSidebarShown)]) {
        [self _setState: [viewer isSidebarShown] ofMenuItemWithAction: @selector(toggleSidebar:)];
      }
    }
}

/* Every open window follows: the viewers observe the change. */
- (void)togglePathBar:(id)sender
{
  [GWViewerChrome setShowsPathBar: ![GWViewerChrome showsPathBar]];
  [self _setState: [GWViewerChrome showsPathBar] ofMenuItemWithAction: _cmd];
}

- (void)toggleStatusBar:(id)sender
{
  [GWViewerChrome setShowsStatusBar: ![GWViewerChrome showsStatusBar]];
  [self _setState: [GWViewerChrome showsStatusBar] ofMenuItemWithAction: _cmd];
}

/* Updates the checkmark of a toggle in the main menu to match the given
 * state, so an in-process toggle (no menu display, no validation) still
 * leaves the menu state consistent. */
- (void)_setState:(BOOL)shown ofMenuItemWithAction:(SEL)act
{
  NSMenu *mainMenu = [NSApp mainMenu];
  for (NSMenuItem *top in [mainMenu itemArray])
    {
      NSMenu *sub = [top submenu];
      if (sub == nil) continue;
      for (NSMenuItem *item in [sub itemArray])
        {
          if ([item action] == act)
            {
              [item setState: shown ? NSOnState : NSOffState];
              return;
            }
        }
    }
}

- (void)setDefaultBrowsingBehaviour:(id)sender
{
  [self setDefaultViewerType: BROWSING];

  /* Informational confirmation.  Do NOT raise a modal here: dismissing it
   * under a real X11 click (as the UI tests do) can segfault the app, and a
   * headless/CI session would leave it up forever, freezing the Workspace and
   * the DriveUI server.  The change is already visible via the menu
   * checkmark, so log it and move on. */
  NSLog(@"Default viewer type set to Browsing for new viewer windows.");
}

- (void)setDefaultSpatialBehaviour:(id)sender
{
  [self setDefaultViewerType: SPATIAL];

  /* Informational confirmation; see setDefaultBrowsingBehaviour:. */
  NSLog(@"Default viewer type set to Spatial for new viewer windows.");
}

- (void)showViewOptions:(id)sender
{
  GWViewOptionsPanel *viewOptions = [GWViewOptionsPanel sharedPanel];

  [viewOptions setViewersManager: vwrsManager];
  [viewOptions toggleForMainWindow];
}

/* Front to back, the windows a person can switch to; the Desktop sits
 * below them and panels come and go with their own commands. */
- (NSArray *)_cyclableWindows
{
  NSMutableArray *wins = [NSMutableArray array];

  for (NSWindow *win in [NSApp orderedWindows]) {
    if ([win isVisible] && [win isMiniaturized] == NO && [win level] == NSNormalWindowLevel &&
        [win canBecomeKeyWindow] && [win isKindOfClass:[NSPanel class]] == NO) {
      [wins addObject:win];
    }
  }
  return wins;
}

/* Raising the backmost window, rather than the second one, walks through
 * every window in turn instead of swapping the front two. */
- (void)cycleWindows:(id)sender
{
  NSArray *wins = [self _cyclableWindows];

  if ([wins count] > 1) {
    [[wins lastObject] makeKeyAndOrderFront:sender];
  }
}

- (void)undo:(id)sender
{
  NSError *error = nil;
  NSResponder *fr = [[NSApp keyWindow] firstResponder];

  /* Typing in a name being edited is undone there, not a file operation. */
  if ([fr isKindOfClass: [NSText class]])
    {
      [[fr undoManager] undo];
      return;
    }

  if ([[GWFileUndoStack sharedStack] undo: &error] == NO && error != nil)
    {
      NSRunAlertPanel(NSLocalizedString(@"The operation cannot be undone.", @""),
                      @"%@", NSLocalizedString(@"OK", @""), nil, nil,
                      [error localizedDescription]);
    }
}

- (void)redo:(id)sender
{
  NSError *error = nil;
  NSResponder *fr = [[NSApp keyWindow] firstResponder];

  if ([fr isKindOfClass: [NSText class]])
    {
      [[fr undoManager] redo];
      return;
    }

  if ([[GWFileUndoStack sharedStack] redo: &error] == NO && error != nil)
    {
      NSRunAlertPanel(NSLocalizedString(@"The operation cannot be redone.", @""),
                      @"%@", NSLocalizedString(@"OK", @""), nil, nil,
                      [error localizedDescription]);
    }
}

- (void)toggleHiddenFiles
{
  // This would toggle the display of hidden files
  NSRunAlertPanel(@"Not Implemented Yet",
                  @"Toggle hidden files is not yet implemented.",
                  @"OK", nil, nil);
}

- (void)lookInside:(id)sender
{
  /* Menu entry point: uses the app-wide current selection, same as Get
   * Info's menu item does; the Space bar path in GWViewerWindow instead
   * uses the key folder window's own live selection (see
   * -performKeyEquivalent: there for why). */
  [[GWLookInsideController sharedController]
      toggleLookInsideForPaths: selectedPaths
                  sourceWindow: [NSApp keyWindow]];
}

- (void)emptyTrash
{
  [self emptyTrash:nil];
}

@end


@implementation Workspace (SharedInspector)

- (oneway void)showExternalSelection:(NSArray *)selection
{
  if ([selection count] > 0)
    {
      [self showInfoForPaths: selection];
    }
}

/* Move the given absolute paths to the Trash, at the request of another
 * application over DO.  org.freedesktop.FileManager1 has no trash method (it
 * only shows and selects, and D-Bus is not where we put this), so this is
 * Workspace's own extension to the same DO surface -showExternalSelection:
 * lives on.  It is declared on @protocol WorkspaceAppProtocol next to that
 * one (Workspace.h), which is the protocol a client sets on its proxy;
 * AppGarden is the first caller.
 *
 * It deliberately does NOT go through -moveToTrash, which works on
 * selectedPaths and on a single base path: an external caller hands us an
 * arbitrary list, whose items need not share a parent directory, and must
 * not change what the user has selected to get it done.  So the paths are
 * validated, grouped by parent directory, and each group is shown on screen
 * with its items selected before being handed to the same
 * -recycleFiles:fromBasePath:filePaths: the menu action ends up in - which
 * means the same Trash and the same fly-to-Trash flight, played from where
 * the user can see it start.  alreadyConfirmed passes the caller's own "are
 * you sure?" through to the operation, so the user is asked once and not
 * twice. */
- (oneway void)trashExternalPaths:(NSArray *)paths
                 alreadyConfirmed:(BOOL)alreadyConfirmed
{
  if ([paths count] == 0)
    {
      return;
    }

  /* oneway still arrives on the connection's own thread, and the recycle,
   * its confirmation panel and the flight all need the main thread.
   * -performSelectorOnMainThread: takes a single object, so the flag rides
   * along with the paths rather than in a global the next call would
   * overwrite. */
  [self performSelectorOnMainThread: @selector(trashExternalPathsOnMainThread:)
                         withObject:
                           [NSDictionary dictionaryWithObjectsAndKeys:
                              paths, @"paths",
                              [NSNumber numberWithBool: alreadyConfirmed],
                              @"confirmed",
                              nil]
                      waitUntilDone: NO];
}

@end


@implementation	Workspace (PrivateMethods)

- (PrefController *)preferencesController
{
  if (prefController == nil)
    {
      prefController = [PrefController new];
      [[NSHelpManager sharedHelpManager]
        setContextHelp: (NSAttributedString *)@"Preferences.rtfd"
             forObject: [[prefController myWin] contentView]];
    }
  return prefController;
}

- (void)trashExternalPathsOnMainThread:(NSDictionary *)request
{
  NSArray *paths = [request objectForKey: @"paths"];
  BOOL confirmed = [[request objectForKey: @"confirmed"] boolValue];
  NSMutableArray *directories = [NSMutableArray array];
  NSMutableDictionary *namesByDirectory
    = [NSMutableDictionary dictionaryWithCapacity: [paths count]];
  NSMutableDictionary *pathsByDirectory
    = [NSMutableDictionary dictionaryWithCapacity: [paths count]];
  NSArray *vpaths = [ws mountedLocalVolumePaths];
  NSUInteger i;

  for (i = 0; i < [paths count]; i++)
    {
      id candidate = [paths objectAtIndex: i];
      NSString *path = nil;
      NSString *directory;
      BOOL isDirectory = NO;

      /* A remote caller cannot be assumed to send NSStrings. */
      if ([candidate isKindOfClass: [NSString class]])
        {
          path = [(NSString *)candidate stringByStandardizingPath];
        }

      if ([path length] == 0)
        continue;

      /* A mounted volume is ejected by -moveToTrash rather than trashed;
         from a remote request that is too surprising to guess at, and the
         caller can eject it itself. */
      if ([vpaths containsObject: path])
        continue;

      if ([fm fileExistsAtPath: path isDirectory: &isDirectory] == NO)
        continue;

      /* One operation per directory, in the order the caller listed them:
         the operation takes names relative to a single source. */
      directory = [path stringByDeletingLastPathComponent];

      if ([namesByDirectory objectForKey: directory] == nil)
        {
          [directories addObject: directory];
          [namesByDirectory setObject: [NSMutableArray array]
                              forKey: directory];
          [pathsByDirectory setObject: [NSMutableArray array]
                              forKey: directory];
        }

      [[namesByDirectory objectForKey: directory]
        addObject: [path lastPathComponent]];
      [[pathsByDirectory objectForKey: directory] addObject: path];
    }

  for (i = 0; i < [directories count]; i++)
    {
      NSString *directory = [directories objectAtIndex: i];
      NSArray *groupPaths = [pathsByDirectory objectForKey: directory];

      /* A flight needs a live rep to fly from, so a folder no window is
       * showing has to be shown first.  -selectFiles:... is exactly that
       * and no more: it opens a viewer for the folder when none is open,
       * and activates the existing one otherwise (which deminiaturizes it
       * and makeKeyAndOrderFront:s it), then selects the items and scrolls
       * them into view.  So one call covers both "no window" and "window
       * open but behind something else", and the flight starts from a place
       * the user can actually watch it leave from.
       *
       * The desktop is the one exception: it is always on screen and has
       * nothing to raise, so items already on it are trashed from the
       * desktop icon as they are, rather than growing a viewer window that
       * would only get in the way of the animation. */
      if (![self pathsAreAllShownByTheDesktop: groupPaths])
        {
          [self selectFiles: groupPaths
            inFileViewerRootedAtPath: directory];
        }

      [self recycleFiles: [namesByDirectory objectForKey: directory]
             fromBasePath: directory
                filePaths: groupPaths
               confirmed: confirmed];
    }
}

/* YES when the desktop is showing every one of these paths right now. */
- (BOOL)pathsAreAllShownByTheDesktop:(NSArray *)paths
{
  id desktopView = [dtopManager desktopView];

  if (desktopView == nil
      || ![desktopView respondsToSelector: @selector(flightSourcesForPaths:)])
    {
      return NO;
    }

  return [[desktopView flightSourcesForPaths: paths] count] == [paths count];
}

- (void)_updateTrashContents
{
  FSNode *node = [FSNode nodeWithPath: trashPath];

  [trashContents removeAllObjects];

  if (node && [node isValid]) {
    NSArray *subNodes = [node subNodes];
    NSUInteger i;

    for (i = 0; i < [subNodes count]; i++) {
      FSNode *subnode = [subNodes objectAtIndex: i];

      if ([subnode isReserved] == NO) {
	[trashContents addObject: subnode];
      }
    }
  }
}

/* Resolves the live selection view the same way -cut:/-copy: do, and asks
 * it for screen rects + pictures of the icons that represent `paths`, so
 * the flight has something real to animate from.  nil when there is no key
 * window showing a selection at all (a script-driven recycle, or the
 * rare moment nothing is key) - the caller falls back to recycling at
 * once in that case, exactly as before this feature existed.
 *
 * The key window's selection is the first place to look, because that is
 * what a user-initiated -moveToTrash is recycling, and it is the only view
 * that knows which item is which when one path is on screen more than once.
 * Anything it cannot account for is then looked up in the other open
 * windows, so an item still flies when the window showing it is not the key
 * one - which is the normal case for a trash asked for over DO by another
 * application, where there is no key-window selection at all. */
- (NSArray *)trashFlightSourcesForPaths:(NSArray *)paths
{
  NSArray *sources = [self trashFlightSourcesInKeyWindowForPaths: paths];
  NSMutableArray *unmatched;
  NSArray *others;
  NSUInteger i, j;

  if (sources == nil || [paths count] == 0)
    return sources;

  /* Only what the key window did not already provide is left to look for,
     so one item is never flown from two windows at once. */
  unmatched = [NSMutableArray arrayWithCapacity: [paths count]];

  for (i = 0; i < [paths count]; i++)
    {
      NSString *path = [paths objectAtIndex: i];
      BOOL found = NO;

      for (j = 0; j < [sources count]; j++)
        {
          if ([[[sources objectAtIndex: j] objectForKey: @"path"]
                isEqual: path])
            {
              found = YES;
              break;
            }
        }

      if (found == NO)
        [unmatched addObject: path];
    }

  if ([unmatched count] == 0)
    return sources;

  others = [self trashFlightSourcesInOpenWindowsForPaths: unmatched];
  if ([others count] == 0)
    return sources;

  return [sources arrayByAddingObjectsFromArray: others];
}

/* The key window's own selected reps, filtered down to `paths` (the
   pre-existing behaviour, unchanged). */
- (NSArray *)trashFlightSourcesInKeyWindowForPaths:(NSArray *)paths
{
  NSWindow *kwin = [NSApp keyWindow];
  id nodeView = nil;
  NSArray *allSources;
  NSMutableArray *matched;
  NSUInteger i;

  if (kwin != nil)
    {
      if ([vwrsManager hasViewerWithWindow: kwin])
        nodeView = [[vwrsManager viewerWithWindow: kwin] nodeView];
      else if ([dtopManager hasWindow: kwin])
        nodeView = [dtopManager desktopView];
    }

  if (nodeView == nil
      || ![nodeView respondsToSelector: @selector(flightSourcesForSelectedReps)])
    return nil;

  allSources = [nodeView flightSourcesForSelectedReps];
  matched = [NSMutableArray arrayWithCapacity: [paths count]];

  for (i = 0; i < [allSources count]; i++)
    {
      NSDictionary *src = [allSources objectAtIndex: i];

      if ([paths containsObject: [src objectForKey: @"path"]])
        [matched addObject: src];
    }

  return matched;
}

/* Every other on-screen window that can be showing any of `paths` - the
   other open viewers, then the desktop - asked directly for those paths.
 * Windows that are not on screen are skipped: their rects are stale, and
 * animating towards the Trash from a place the user cannot see is worse
 * than not animating at all.  A view that does not implement
 * -flightSourcesForPaths: simply cannot contribute (an old cached window, a
 * custom view), which leaves the recycle itself unaffected.  A path shown
 * by more than one window flies from the first one found, so an item is
 * never flown twice. */
- (NSArray *)trashFlightSourcesInOpenWindowsForPaths:(NSArray *)paths
{
  NSMutableArray *sources = [NSMutableArray array];
  NSMutableArray *found = [NSMutableArray arrayWithCapacity: [paths count]];
  NSMutableArray *stillMissing
    = [NSMutableArray arrayWithArray: paths];
  NSMutableArray *nodeViews = [NSMutableArray array];
  NSArray *viewers = [vwrsManager allViewers];
  NSArray *fromView;
  id desktopView;
  NSUInteger i;

  for (i = 0; i < [viewers count]; i++)
    {
      NSWindow *win = [[viewers objectAtIndex: i] win];
      id nodeView = [[viewers objectAtIndex: i] nodeView];

      if (win != nil && [win isVisible] && nodeView != nil
          && [nodeView respondsToSelector: @selector(flightSourcesForPaths:)])
        [nodeViews addObject: nodeView];
    }

  desktopView = [dtopManager desktopView];

  if (desktopView != nil
      && [desktopView respondsToSelector: @selector(flightSourcesForPaths:)])
    [nodeViews addObject: desktopView];

  /* One pass per view, not per path: a view answers for the whole set at
     once, and a path an earlier window accounted for is dropped from the
     next view's question, so it cannot fly twice. */
  for (i = 0; i < [nodeViews count] && [stillMissing count] > 0; i++)
    {
      id nodeView = [nodeViews objectAtIndex: i];
      NSMutableArray *nextMissing = [NSMutableArray array];
      NSUInteger j, k;

      fromView = [nodeView flightSourcesForPaths: stillMissing];

      for (j = 0; j < [fromView count]; j++)
        {
          NSString *path = [[fromView objectAtIndex: j] objectForKey: @"path"];

          if ([found containsObject: path])
            continue;

          [found addObject: path];
          [sources addObject: [fromView objectAtIndex: j]];
        }

      for (k = 0; k < [stillMissing count]; k++)
        {
          if ([found containsObject: [stillMissing objectAtIndex: k]])
            continue;

          [nextMissing addObject: [stillMissing objectAtIndex: k]];
        }

      stillMissing = nextMissing;
    }

  return sources;
}

/* Hides (or shows again) the NSView-backed reps a flight animates - only
 * the icon/desktop views' reps are actual views; a list row or a browser
 * cell is a plain object that redraws through its owning view instead, and
 * simply keeps showing the item until the recycle operation's own
 * file-watcher notification removes it, same as before this feature
 * existed.  Prefers the owning view's own -setRep:hiddenForFlight: (which
 * also hides the shared selected-item name label FSNIconsView keeps beside
 * the icon, not inside it) over toggling the icon view directly, so that
 * label does not linger at the icon's old spot for the length of the
 * flight. */
- (void)setTrashFlightSources:(NSArray *)sources hidden:(BOOL)hidden
{
  NSUInteger i;

  for (i = 0; i < [sources count]; i++)
    {
      id rep = [[sources objectAtIndex: i] objectForKey: @"rep"];

      if ([rep isKindOfClass: [NSView class]])
        {
          NSView *view = (NSView *)rep;
          id container = [view superview];

          if ([container respondsToSelector: @selector(setRep:hiddenForFlight:)])
            {
              [container setRep: rep hiddenForFlight: hidden];
            }
          else
            {
              [view setHidden: hidden];
              [[view superview] setNeedsDisplayInRect: [view frame]];
            }
        }
    }
}

/* -moveToTrash's own entry point: calls the existing recycle operation
 * right away, exactly as before this feature existed - Eau's own
 * confirmation panel appears untouched, and nothing is hidden while it is
 * up.  -performFileOperation:... does not wait for that panel: it shows it
 * non-modally and returns at once (confirmed by triggering a recycle,
 * leaving the panel untouched, and finding the file still unmoved seconds
 * later), so the real confirm/cancel decision - and the
 * GWFileSystemWillChangeNotification that means "confirmed" - can arrive at
 * any later time, long after this call has returned.  The watcher below is
 * therefore registered and left to outlive this method, firing the flight
 * whenever the notification for THIS recycle (matched on operation and
 * source) actually shows up; nothing is hidden, and there is nothing to
 * "undo", until that happens. */
- (void)recycleFiles:(NSArray *)files
         fromBasePath:(NSString *)basePath
            filePaths:(NSArray *)filePaths
{
  [self recycleFiles: files
         fromBasePath: basePath
            filePaths: filePaths
           confirmed: NO];
}

/* `confirmed` is YES when the user was already asked - by an external
 * caller that has its own dialog for this (AppGarden's "Remove %@?"), or by
 * AppDataTrash - so the operation must not ask a second time on top of it. */
- (void)recycleFiles:(NSArray *)files
         fromBasePath:(NSString *)basePath
            filePaths:(NSArray *)filePaths
           confirmed:(BOOL)confirmed
{
  NSInteger tag;
  _GWTrashRecycleWatcher *watcher = [[_GWTrashRecycleWatcher alloc]
    initWithBasePath: basePath
            filePaths: filePaths
            workspace: self];

  [[NSNotificationCenter defaultCenter] addObserver: watcher
                                            selector: @selector(willChange:)
                                                name: @"GWFileSystemWillChangeNotification"
                                              object: nil];

  [self performFileOperation: NSWorkspaceRecycleOperation
                       source: basePath
                  destination: trashPath
                        files: files
                          tag: &tag
                     confirmed: confirmed];
}

/* Starts the "fly to Trash" animation for the icons representing
 * filePaths, once the recycle that is going to remove them has actually
 * been confirmed (see -recycleFiles:fromBasePath:filePaths: above); a
 * no-op when there is nothing to animate from (no live selection view
 * showing them, or the Trash icon is not currently on screen), leaving the
 * operation to run exactly as it always has. */
- (void)startTrashFlightForFilePaths:(NSArray *)filePaths
{
  Dock *dock = [dtopManager dock];
  NSRect trashRect = (dock != nil) ? [dock trashIconScreenRect] : NSZeroRect;
  NSArray *sources;
  NSMutableArray *containers;
  GWTrashFlight *flight;
  NSUInteger i;

  if (NSEqualRects (trashRect, NSZeroRect))
    return;

  sources = [self trashFlightSourcesForPaths: filePaths];
  if (sources == nil || [sources count] == 0)
    return;

  [self setTrashFlightSources: sources hidden: YES];

  /* Captured now, while each rep still has a superview: the recycle this
   * flight is about to run removes the rep's node, which drops the rep
   * from the view entirely (clearing -superview) well before the flight
   * ends, so there would be nothing left to ask by the time the
   * completion below runs.  Kept as a set of distinct views - several
   * flying icons can come from the same one. */
  containers = [NSMutableArray array];
  for (i = 0; i < [sources count]; i++)
    {
      id rep = [[sources objectAtIndex: i] objectForKey: @"rep"];
      id container = [rep respondsToSelector: @selector(superview)] ? [rep superview] : nil;

      if (container != nil && ![containers containsObject: container])
        [containers addObject: container];
    }

  flight = [[GWTrashFlight alloc] initWithItems: sources
                                       trashRect: trashRect
                                      completion: ^{
                                        NSUInteger j;

                                        /* However the recycle turned out,
                                         * the shared name-label editor
                                         * these views may have hidden for
                                         * the flight must not stay hidden
                                         * once it is over - the rep it was
                                         * showing is likely gone by now,
                                         * so -setRep:hiddenForFlight:'s own
                                         * restore path has nothing left to
                                         * find. */
                                        for (j = 0; j < [containers count]; j++)
                                          {
                                            id container = [containers objectAtIndex: j];

                                            if ([container respondsToSelector: @selector(showNameEditor)])
                                              [container showNameEditor];
                                          }
                                      }];
  [flight start];
  RELEASE (flight);
}

@end

