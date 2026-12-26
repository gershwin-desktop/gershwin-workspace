/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* What other processes ask of the application under the Distributed
 * Objects name "Workspace" (S-PLAT-704), next to the trash request of
 * GWOperations (S-OPS-603): opening files, showing a selection, Info
 * windows for an external selection (S-INSP-304) and the documented file
 * operation call (S-OPS-602).  Every request is checked and answered at
 * once; the work runs on a later turn of the main run loop, also while a
 * modal panel is up, so a caller never waits on a question or a window. */

#import "GWOperations.h"

@interface GWOperations (GWRequestServices)

/* The selectors of the documented NSWorkspace calls.  YES once the
 * request is accepted: the paths are absolute and exist. */
- (BOOL)openFile:(NSString *)path
    withApplication:(NSString *)application
      andDeactivate:(BOOL)deactivate;
/* What the wopen command sends, the application delegate's call: the same
 * as openFile: without an application. */
- (BOOL)application:(id)sender openFile:(NSString *)path;
/* NSWorkspace's openTempFile: of another process (S-SHELL-155): the file
 * goes to the application that claims it as a temporary file. */
- (BOOL)openTempFile:(NSString *)path;
/* NSWorkspace's launchApplication: of another process (S-SHELL-156): a name
 * or a path.  YES once there is such an application. */
- (BOOL)launchApplication:(NSString *)application
                 showIcon:(BOOL)showIcon
               autolaunch:(BOOL)autolaunch;
- (BOOL)selectFile:(NSString *)path inFileViewerRootedAtPath:(NSString *)rootPath;
/* S-OPS-602: operation is "move", "copy", "link", "destroy", "duplicate"
 * or "recycle"; tag gets the operation's number, or -1. */
- (BOOL)performFileOperation:(NSString *)operation
                      source:(NSString *)source
                 destination:(NSString *)destination
                       files:(NSArray *)files
                         tag:(NSInteger *)tag;

/* S-SHELL-160: the Open in Workspace service of other applications (the
 * NSServices entry of the Info plist): each path, file URL or file name on
 * the pasteboard opens as openFile: opens it. */
- (void)openInWorkspace:(NSPasteboard *)pasteboard
               userData:(NSString *)userData
                  error:(NSString **)error;

/* S-INSP-304: Info windows for the paths, as File > Get Info opens them. */
- (oneway void)showExternalSelection:(NSArray *)paths;

/* NSWorkspace's launchedApplications and activeApplication of another
 * process (S-PLAT-704): the toolkit's descriptions (name, path, process
 * identifier) of the running applications, and of the active one or nil.
 * This process is its own workspace application, so its NSWorkspace
 * answers from the toolkit's shared record, as it would for any caller. */
- (NSArray *)launchedApplications;
- (NSDictionary *)activeApplication;

@end

/* Makes this process the workspace application of its own NSWorkspace, so
 * NSWorkspace never hands a call to another process (S-PLAT-704).  Called
 * again once the toolkit has registered the name the process serves. */
void GWBecomeWorkspaceApplication(void);

/* Plain absolute paths of what arrived, which may be proxies of the
 * caller's objects: entries that are no strings, relative or missing are
 * dropped.  nil when list is no array. */
NSArray *GWRequestPaths(id list);
