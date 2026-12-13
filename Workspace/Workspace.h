/* Workspace.h
 *  
 * Copyright (C) 2003-2016 Free Software Foundation, Inc.
 *
 * Author: Enrico Sersale <enrico@imago.ro>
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

#ifndef WORKSPACE_H
#define WORKSPACE_H

#import <Foundation/Foundation.h>
#import <AppKit/NSApplication.h>
#import <AppKit/NSWorkspace.h>

#define NOEDIT 0
#define NOXTERM 1

/* defines the maximum number of files to open before issuing a dialog */
#define MAX_FILES_TO_OPEN_DIALOG 8


@class NSWorkspace;
@class FSNode;
@class FSNodeRep;
@class GWViewersManager;
@class GWDesktopManager;
@class Inspector;
@class Operation;
@class GWViewer;
@class PrefController;
@class NSPanel;
@class History;
@class OpenWithController;
@class RunExternalController;
@class GWLaunchedApp;
@class GSGlobalShortcutsManager;
@class LowDiskWarn;
@class GWFontWatcher;

@protocol	FSWClientProtocol

- (oneway void)watchedPathDidChange:(NSData *)dirinfo;

- (oneway void)globalWatchedPathDidChange:(NSDictionary *)dirinfo;

@end


@protocol	FSWatcherProtocol

- (oneway void)registerClient:(id <FSWClientProtocol>)client
              isGlobalWatcher:(BOOL)global;

- (oneway void)unregisterClient:(id <FSWClientProtocol>)client;

- (oneway void)client:(id <FSWClientProtocol>)client
                          addWatcherForPath:(NSString *)path;

- (oneway void)client:(id <FSWClientProtocol>)client
                          removeWatcherForPath:(NSString *)path;

@end


@protocol	DDBdProtocol

- (oneway void)insertPath:(NSString *)path;

- (oneway void)removePath:(NSString *)path;

- (NSString *)annotationsForPath:(NSString *)path;

- (oneway void)setAnnotations:(NSString *)annotations
                      forPath:(NSString *)path;

- (oneway void)fileSystemDidChange:(NSData *)info;

@end


@protocol	MDExtractorProtocol

@end

/* The protocol of the remote dnd source */
@protocol GWRemoteFilesDraggingInfo
- (oneway void)remoteDraggingDestinationReply:(NSData *)reply;
@end 


@interface Workspace : NSObject <FSWClientProtocol>
{	
  FSNodeRep *fsnodeRep;
  
  NSArray *selectedPaths;
  NSMutableArray *trashContents;
  NSString *trashPath;
  /* File > Move to Trash, which is Put Back for items in the Trash. */
  id trashMenuItem;
  
  id fswatcher;
  BOOL fswnotifications;
  NSCountedSet *watchedPaths;
  
  id ddbd;
  id mdextractor;
  
  PrefController *prefController;
  NSPanel *infoPanel;
  
  History *history;
  NSMenu *recentFoldersMenu;
  NSMenu *goMenu;
  int maxHistoryCache;
    
  GWViewersManager *vwrsManager;
  GWDesktopManager *dtopManager;  
  Inspector *inspector;
  Operation *fileOpsManager;
  
  BOOL dontWarnOnQuit;
  BOOL terminating;
  
  LowDiskWarn *lowDiskWarn;
  
  OpenWithController *openWithController;
  NSMenu *openWithMenu;
  RunExternalController *runExtController;
  
  GSGlobalShortcutsManager *globalShortcutsManager;
  
  GWFontWatcher *fontWatcher;

#if HAVE_DBUS
  id fileManagerDBusInterface;
#endif
  
  NSString *gwProcessName;  	      
  NSString *gwBundlePath;  	      
  NSString *defEditor;
  NSString *defXterm;
  NSString *defXtermArgs;
  BOOL teminalService;
          
  NSFileManager *fm;

  //
  // WorkspaceApplication
  //
  NSWorkspace *ws;  
  NSNotificationCenter *wsnc; 
  
  NSMutableArray *launchedApps;
  GWLaunchedApp *activeApplication;
  // Fallback timers to show the dock dot for non-GNUstep apps
  // Keyed by a composite "path\nname" string; values are NSTimer*
  NSMutableDictionary *launchDotFallbacks;
  
  NSString *storedAppinfoPath;
  NSDistributedLock *storedAppinfoLock;
  
}

+ (Workspace *)gworkspace;

+ (void)registerForServices;

- (NSString *)defEditor;

- (NSString *)defXterm;

- (NSString *)defXtermArgs;

- (GWViewersManager *)viewersManager;

- (GWDesktopManager *)desktopManager;

- (History *)historyWindow;

- (id)rootViewer;

- (void)showRootViewer;

- (void)rootViewerSelectFiles:(NSArray *)paths;

- (void)newViewerAtPath:(NSString *)path;

- (void)changeDefaultEditor:(NSNotification *)notif;

- (void)changeDefaultXTerm:(NSString *)xterm 
                 arguments:(NSString *)args;
             
- (void)setUseTerminalService:(BOOL)value;             

- (NSString *)gworkspaceProcessName;

- (void)updateDefaults;

- (void)setContextHelp;

- (NSAttributedString *)contextHelpFromName:(NSString *)fileName;
					 
- (void)startXTermOnDirectory:(NSString *)dirPath;

- (int)defaultSortType;

- (void)setDefaultSortType:(int)type;

- (int)defaultViewerType;

- (void)setDefaultViewerType:(int)type;

- (void)fileSystemWillChange:(NSNotification *)notif;

- (void)fileSystemDidChange:(NSNotification *)notif;
                      
- (void)setSelectedPaths:(NSArray *)paths;

- (void)resetSelectedPaths;

- (NSArray *)selectedPaths;

- (NSArray *)getSelectedPaths;

- (void)newObjectAtPath:(NSString *)basePath 
            isDirectory:(BOOL)directory;

- (void)duplicateFiles:(id)sender;
- (void)duplicateFiles;
- (void)makeAliasFiles:(id)sender;
- (void)showOriginal:(id)sender;

- (void)deleteFiles:(id)sender;

/* The window the application menu's commands are for. */
- (NSWindow *)menuTargetWindow;

- (void)deleteFiles;

- (void)moveToTrash;

- (BOOL)verifyFileAtPath:(NSString *)path;

- (void)setUsesThumbnails:(BOOL)value;

- (void)thumbnailsDidChange:(NSNotification *)notif;

- (void)removableMediaPathsDidChange:(NSNotification *)notif;

- (void)reservedMountNamesDidChange:(NSNotification *)notif;

- (void)hideDotsFileDidChange:(NSNotification *)notif;

- (void)hiddenFilesDidChange:(NSArray *)paths;

- (void)customIconDidChange:(NSNotification *)notif;

- (void)applicationForExtensionsDidChange:(NSNotification *)notif;

- (int)maxHistoryCache;

- (void)setMaxHistoryCache:(int)value;

- (void)slideImage:(NSImage *)image
							from:(NSPoint)fromPoint
								to:(NSPoint)toPoint;

- (void)setViewerBehaviour:(id)sender;

- (void)setViewerType:(id)sender;

- (void)toggleInspector:(id)sender;
- (void)togglePathBar:(id)sender;
- (void)toggleStatusBar:(id)sender;

- (void)setDefaultBrowsingBehaviour:(id)sender;

- (void)setDefaultSpatialBehaviour:(id)sender;

- (void)cycleWindows:(id)sender;

- (void)undo:(id)sender;

- (void)redo:(id)sender;

- (void)toggleHiddenFiles;

- (void)lookInside:(id)sender;

- (void)emptyTrash;

//
// NSServicesRequests protocol
//
- (id)validRequestorForSendType:(NSString *)sendType
                     returnType:(NSString *)returnType;

- (BOOL)readSelectionFromPasteboard:(NSPasteboard *)pboard;


- (BOOL)writeSelectionToPasteboard:(NSPasteboard *)pboard
                             types:(NSArray *)types;
                             
										 
//
// Menu Operations
//
#if 0
- (void)closeMainWin:(id)sender;
#endif

- (void)showInfo:(id)sender;

- (void)showPreferences:(id)sender;

/* The preferences window, showing the pane with the Dock settings. */
- (void)showDockPreferences:(id)sender;

- (void)showViewer:(id)sender;

- (void)showHistory:(id)sender;

- (void)showAttributesInspector:(id)sender;

/* An Info window for each path, or one summary for many. */
- (void)showInfoForPaths:(NSArray *)paths;
- (void)showSummaryInfo:(id)sender;
- (NSUInteger)setLabelNumber:(NSInteger)labelNumber
                    forPaths:(NSArray *)paths
                    nodeView:(id)nodeView;
- (void)openRecentFolder:(id)sender;
- (void)clearRecentFolders:(id)sender;
- (void)showRewind:(id)sender;
- (void)showRewindSchedule:(id)sender;




- (void)find:(id)sender;

- (void)goToNetwork:(id)sender;


- (void)runCommand:(id)sender;

- (void)checkRemovableMedia:(id)sender;

- (NSWindow *)windowToClose;
- (void)performClose:(id)sender;

- (void)emptyTrash:(id)sender;


//
// DesktopApplication protocol
//
- (void)selectionChanged:(NSArray *)newsel;

- (void)openSelectionInNewViewer:(BOOL)newv;

- (void)openSelectionWithApp:(id)sender;

- (void)performFileOperation:(NSDictionary *)opinfo;

- (BOOL)filenamesWasCut;

- (void)setFilenamesCut:(BOOL)value;

                          
- (void)concludeRemoteFilesDragOperation:(NSData *)opinfo
                             atLocalPath:(NSString *)localPath;

- (void)createStandardUserDirectories;

- (NSString *)trashPath;

- (BOOL)isRootFilesystem:(NSString *)path;

- (BOOL)pasteboardHasValidContent;

- (NSMenu *)emptySpaceContextMenuForViewer:(id)viewer;

- (NSMenu *)contextMenuForNodes:(NSArray *)nodes
                     openTarget:(id)openTarget
                  openWithTarget:(id)openWithTarget
                  infoTarget:(id)infoTarget
             duplicateTarget:(id)duplicateTarget
                 aliasTarget:(id)aliasTarget
               recycleTarget:(id)recycleTarget
                 ejectTarget:(id)ejectTarget
                  openAction:(SEL)openAction
             duplicateAction:(SEL)duplicateAction
                aliasAction:(SEL)aliasAction
               recycleAction:(SEL)recycleAction
                 ejectAction:(SEL)ejectAction
            includeOpenWith:(BOOL)includeOpenWith;

- (id)workspaceApplication;

- (BOOL)terminating;


@end


@interface Workspace (SharedInspector)

/* The two entry points other Gershwin processes use over Distributed
 * Objects, declared in GWMetadata/MDFinder/MDFinder.h as
 * @protocol WorkspaceAppProtocol (which stays the protocol a client sets on
 * its proxy).  Both are oneway: a caller must never wait on Workspace. */

/* Opens the Info windows of the items another process found. */
- (oneway void)showExternalSelection:(NSArray *)selection;

/* Moves the given absolute paths to the Trash, the same way the "Move to
 * Trash" menu action does (same Trash, same fly-to-Trash animation), without
 * needing the paths to share a parent directory.  Each folder is first put on
 * screen with its items selected - opening a viewer when none is open,
 * deminiaturizing and raising the existing one when it is - so the animation
 * is played from where the user can see it; items already showing on the
 * desktop are trashed from there instead.  Pass alreadyConfirmed:YES when the
 * caller has already asked the user, so the operation does not put a second
 * panel on top of that dialog; alreadyConfirmed:NO (the default for anything
 * remote) lets it ask.  org.freedesktop.FileManager1 specifies no trash
 * method, so this is Workspace's own extension, not part of any standard
 * interface. */
- (oneway void)trashExternalPaths:(NSArray *)paths
                 alreadyConfirmed:(BOOL)alreadyConfirmed;

@end


@interface Workspace (WorkspaceApplication)

- (BOOL)performFileOperation:(NSString *)operation 
                      source:(NSString *)source 
                 destination:(NSString *)destination 
                       files:(NSArray *)files 
                         tag:(NSInteger *)tag;

/* The same operation with the confirmation suppressed, for a caller that has
 * already asked the user itself (AppDataTrash, and the Distributed Objects
 * trash call) so the operation does not put a second panel on top. */
- (BOOL)performFileOperation:(NSString *)operation 
                      source:(NSString *)source 
                 destination:(NSString *)destination 
                       files:(NSArray *)files 
                         tag:(NSInteger *)tag
                  confirmed:(BOOL)alreadyConfirmed;

- (BOOL)selectFile:(NSString *)fullPath
							inFileViewerRootedAtPath:(NSString *)rootFullpath;

- (BOOL)selectFiles:(NSArray *)fullPaths
							inFileViewerRootedAtPath:(NSString *)rootFullpath;

- (NSArray *)launchedApplications;

- (NSDictionary *)activeApplication;

- (BOOL)openFile:(NSString *)fullPath
          withApplication:(NSString *)appname
            andDeactivate:(BOOL)flag;

- (BOOL)launchApplication:(NSString *)appname
		             showIcon:(BOOL)showIcon
	             autolaunch:(BOOL)autolaunch;

- (BOOL)openTempFile:(NSString *)fullPath;

@end


@interface Workspace (Applications)

- (void)initializeWorkspace;

- (void)applicationName:(NSString **)appName
                andPath:(NSString **)appPath
                forName:(NSString *)name;

- (BOOL)launchApplication:(NSString *)appname
		            arguments:(NSArray *)args;

- (void)appWillLaunch:(NSNotification *)notif;

- (void)appDidLaunch:(NSNotification *)notif;

- (void)appDidTerminate:(NSNotification *)notif;

- (void)appDidBecomeActive:(NSNotification *)notif;

- (void)appDidResignActive:(NSNotification *)notif;

- (void)activateAppWithPath:(NSString *)path
                    andName:(NSString *)name;

- (void)activateAppWithPath:(NSString *)path
                    andName:(NSString *)name
                        pid:(pid_t)pid;

- (void)appDidHide:(NSNotification *)notif;

- (void)appDidUnhide:(NSNotification *)notif;

- (void)hideOtherApplicationsRequested:(NSNotification *)notif;

- (void)unhideAllApplicationsRequested:(NSNotification *)notif;

- (void)unhideAppWithPath:(NSString *)path
                  andName:(NSString *)name;

- (void)applicationTerminated:(GWLaunchedApp *)app;

- (GWLaunchedApp *)launchedAppWithPath:(NSString *)path
                               andName:(NSString *)name;

- (NSArray *)storedAppInfo;

- (void)updateStoredAppInfoWithLaunchedApps:(NSArray *)apps;

- (void)checkLastRunningApps;

- (void)adoptRunningX11Applications;

@end


@interface GWLaunchedApp : NSObject
{
  NSTask *task;
  NSString *name;
  NSString *path;
  NSNumber *identifier;
  NSConnection *conn;
  id application;
  BOOL active;
  BOOL hidden;
  
  /* X11 application support for non-GNUstep applications */
  BOOL isX11App;
  
  Workspace *gw;   
  NSNotificationCenter *nc;
}

+ (id)appWithApplicationPath:(NSString *)apath
             applicationName:(NSString *)aname
                launchedTask:(NSTask *)atask;

+ (id)appWithApplicationPath:(NSString *)apath
             applicationName:(NSString *)aname
           processIdentifier:(NSNumber *)ident
                checkRunning:(BOOL)check;

/**
 * Creates an X11 app entry for a non-GNUstep application.
 * Uses timer-based monitoring and X11 for window management.
 */
+ (id)x11AppWithPath:(NSString *)apath
                name:(NSString *)aname
                 pid:(pid_t)pid;

- (NSDictionary *)appInfo;

- (void)setTask:(NSTask *)atask;

- (NSTask *)task;

- (void)setPath:(NSString *)apath;

- (NSString *)path;

- (void)setName:(NSString *)aname;

- (NSString *)name;

- (void)setIdentifier:(NSNumber *)ident;

- (NSNumber *)identifier;

- (id)application;

- (void)setActive:(BOOL)value;

- (BOOL)isActive;

- (void)activateApplication;

- (void)setHidden:(BOOL)value;

- (BOOL)isHidden;

- (void)hideApplication;

- (void)unhideApplication;

- (BOOL)isApplicationHidden;

- (BOOL)gwlaunched;

- (BOOL)isRunning;

- (void)terminateApplication;

- (void)terminateTask;

- (void)connectApplication:(BOOL)showProgress;

- (void)connectionDidDie:(NSNotification *)notif;

/* X11 app specific methods */
- (BOOL)isX11App;
- (void)setIsX11App:(BOOL)value;

@end


@interface NSWorkspace (WorkspaceApplication)

- (id)_workspaceApplication;

@end

/* Mounting, unmounting, ejecting, formatting and renaming volumes
 * (WorkspaceVolumes.m). */
@interface Workspace (Volumes)

- (BOOL)unmountVolumeAtPath:(NSString *)path;

/* Ejects the volumes among nodes (desktop, viewer windows, their toolbar);
 * the root file system is refused with an alert, other items are left
 * alone. */
- (void)ejectVolumesAmongNodes:(NSArray *)nodes;

/* Moving a mounted volume to the Trash ejects it: ejects the volumes among
 * paths, refusing the root file system as above, and returns the other
 * paths, which are the ones to recycle. */
- (NSArray *)pathsLeftAfterEjectingVolumesInPaths:(NSArray *)paths;

/* Directories under which removable / user-mounted volumes appear.
   Returns the per-user-resolved list in priority order:
   /media, /Volumes, /run/media/$user, /media/$user. */
+ (NSArray *)volumeMountRoots;

- (void)formatSelectedMountPoints:(id)sender;

- (BOOL)canRenameVolumeAtPath:(NSString *)path;

- (BOOL)renameVolumeAtPath:(NSString *)path toName:(NSString *)name error:(NSString **)message;

/*
 * User-initiated unmount tracking.
 * Records paths that the user intentionally unmounts via the GUI,
 * so showMountedVolumes in GWDesktopView can reliably suppress the
 * "Volume Removed Unexpectedly" dialog regardless of how the
 * unmount is performed.
 */
- (void)noteUserInitiatedUnmountAtPath:(NSString *)path;
- (BOOL)isRecentUserUnmount:(NSString *)path;

@end


/* The helper processes reached over distributed objects: fswatcher,
 * ddbd and mdextractor (WorkspaceServices.m). */
@interface Workspace (Services)

- (void)connectFSWatcher;

- (void)fswatcherConnectionDidDie:(NSNotification *)notif;

- (void)connectDDBd;

- (void)ddbdConnectionDidDie:(NSNotification *)notif;

- (BOOL)ddbdactive;

- (void)ddbdInsertPath:(NSString *)path;

- (void)ddbdRemovePath:(NSString *)path;

- (NSString *)ddbdGetAnnotationsForPath:(NSString *)path;

- (void)ddbdSetAnnotations:(NSString *)annotations
                   forPath:(NSString *)path;

- (void)connectMDExtractor;

- (void)mdextractorConnectionDidDie:(NSNotification *)notif;

- (void)addWatcherForPath:(NSString *)path;

- (void)removeWatcherForPath:(NSString *)path;

/* Stops watching path and every watched path inside it, from the list of
   what is watched: a volume about to be unmounted is not listed, which
   would hang on a server that has gone. */
- (void)removeWatchersInsidePath:(NSString *)path;

@end

/* The main menu and the submenus built on demand (WorkspaceMenus.m). */
@interface Workspace (Menus)

- (void)createMenu;

/* The orders icons can be cleaned up by, for the View menu and the menu
 * of a window's empty space alike. */
- (NSMenu *)cleanUpBySubmenuForWindow:(NSWindow *)window;

/* The Finder label colors, for the File menu and context menus. */
- (NSMenu *)labelColorSubmenuForWindow:(NSWindow *)window;

@end

/* Opening files, folders, applications, URLs and smart folders
 * (WorkspaceOpening.m). */
@interface Workspace (Opening)

- (void)openSelectedPaths:(NSArray *)paths 
                newViewer:(BOOL)newv;

- (void)openSelectedPathsWith;

- (BOOL)openFile:(NSString *)fullPath;

/* Open With: opens fullPath in appName, its icon growing out of its place
 * like on any other open. */
- (BOOL)openFile:(NSString *)fullPath withApplication:(NSString *)appName;

/* Files dropped onto an application's icon: the application's icon grows
 * out of its place and the application opens them. */
- (void)openPaths:(NSArray *)paths withApplicationNode:(FSNode *)app;

/** Opens a URL with the application registered for its scheme; asks the
 * user only when nothing is registered. */
- (BOOL)openURL:(NSURL *)url;

- (BOOL)application:(NSApplication *)theApplication 
           openFile:(NSString *)filename;

- (void)openSelection:(id)sender;

- (void)openSelectionAsFolder:(id)sender;

#ifdef HAVE_MDKIT
/* Shows a smart folder (.savedSearch) in a folder window. */
- (BOOL)openSmartFolderAtPath:(NSString *)path;
#endif

@end

#endif // WORKSPACE_H
