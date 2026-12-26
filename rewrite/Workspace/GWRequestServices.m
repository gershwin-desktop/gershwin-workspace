/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWRequestServices.h"
#import "GWAppDelegate.h"
#import "GWInspector.h"
#import "GWLauncher.h"
#import "GWLocalization.h"
#import "GWNetworkCommands.h"
#import <GNUstepGUI/GSServicesManager.h>
#import <GWPlatform/GWPlatform.h>

#include <sys/stat.h>

/* Absolute, existing, as a plain local string; nil otherwise. */
static NSString *RequestPath(id entry)
{
  @try {
    if (![entry isKindOfClass:[NSString class]]) {
      return nil;
    }
    NSString *path = [NSString stringWithString:entry];
    struct stat st;
    if (![path isAbsolutePath] || lstat([path fileSystemRepresentation], &st) != 0) {
      return nil;
    }
    return [path stringByStandardizingPath];
  }
  @catch (NSException *e) {
    return nil;
  }
}

NSArray *GWRequestPaths(id list)
{
  NSMutableArray *paths = [NSMutableArray array];
  @try {
    if (![list isKindOfClass:[NSArray class]]) {
      return nil;
    }
    NSUInteger count = [list count];
    for (NSUInteger i = 0; i < count; i++) {
      NSString *path = RequestPath([list objectAtIndex:i]);
      if (path != nil) {
        [paths addObject:path];
      }
    }
  }
  @catch (NSException *e) {
    return nil;
  }
  return paths;
}

/* Runs on a later turn, in the modes a request is served in (S-PLAT-704). */
static void Later(id target, SEL action, id argument)
{
  [[NSRunLoop mainRunLoop] performSelector:action
                                    target:target
                                  argument:argument
                                     order:0
                                     modes:@[ NSDefaultRunLoopMode, NSModalPanelRunLoopMode ]];
}

void GWBecomeWorkspaceApplication(void)
{
  /* GNUstep's NSWorkspace hands its calls to the application that
   * GSWorkspaceApplication names, "Workspace" in the global defaults, and
   * only does the work in place when that name is the one this process
   * serves its services on.  Handed on, an open or launch asks NSWorkspace
   * again here, without end, or, when another process holds the name (the
   * earlier Workspace still running, or anything else), it goes to that
   * process: the launch is left to it and its list of running applications
   * is taken as this one's.  So the name is always this process's own,
   * whoever holds Workspace.  The argument domain holds it, so nothing is
   * written. */
  NSString *own = [[GSServicesManager manager] port] ?: [[NSProcessInfo processInfo] processName];
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  NSMutableDictionary *arguments = [[defaults volatileDomainForName:NSArgumentDomain] mutableCopy]
                                       ?: [NSMutableDictionary dictionary];
  [arguments setObject:own forKey:@"GSWorkspaceApplication"];
  [defaults removeVolatileDomainForName:NSArgumentDomain];
  [defaults setVolatileDomain:arguments forName:NSArgumentDomain];
}

@implementation GWOperations (GWRequestServices)

- (BOOL)application:(id)sender openFile:(NSString *)path
{
  return [self openFile:path withApplication:nil andDeactivate:YES];
}

/* What NSWorkspace sends to the application that declares the scheme of a
 * link (S-NET-206). */
- (BOOL)application:(id)sender openURL:(NSURL *)url
{
  return [url isKindOfClass:[NSURL class]] && [GWNetworkCommands openLink:[url absoluteString]];
}

- (BOOL)openFile:(NSString *)path
    withApplication:(NSString *)application
      andDeactivate:(BOOL)deactivate
{
  /* A link handed over as a string (S-NET-206). */
  if ([path isKindOfClass:[NSString class]] && [GWNetworkCommands openLink:path]) {
    return YES;
  }
  NSString *checked = RequestPath(path);
  if (checked == nil) {
    return NO;
  }
  NSString *app = nil;
  @try {
    if ([application isKindOfClass:[NSString class]] && [application length] > 0) {
      app = [NSString stringWithString:application];
    }
  }
  @catch (NSException *e) {
    app = nil;
  }
  Later(self, @selector(runOpen:), app != nil ? @[ checked, app ] : @[ checked ]);
  return YES;
}

- (void)runOpen:(NSArray *)job
{
  NSString *path = [job firstObject];
  NSString *app = [job count] > 1 ? [job lastObject] : nil;
  BOOL folder = NO;
  /* A folder opens in its window as a double click opens it; anything else
   * goes to its application. */
  if (app == nil && [[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&folder] &&
      folder && ![GWOperations isPackage:path]) {
    [(GWAppDelegate *)[NSApp delegate] openFolderAtPath:path newBrowser:NO];
    [NSApp activateIgnoringOtherApps:YES];
    return;
  }
  if (app != nil) {
    [GWLauncher openFile:path withApplication:app];
  }
  else {
    [GWLauncher openFile:path];
  }
}

- (BOOL)openTempFile:(NSString *)path
{
  NSString *checked = RequestPath(path);
  if (checked == nil) {
    return NO;
  }
  Later(self, @selector(runOpenTemp:), checked);
  return YES;
}

- (void)runOpenTemp:(NSString *)path
{
  [GWLauncher openTempFile:path];
}

- (BOOL)launchApplication:(NSString *)application
                 showIcon:(BOOL)showIcon
               autolaunch:(BOOL)autolaunch
{
  NSString *name = nil;
  @try {
    if ([application isKindOfClass:[NSString class]]) {
      name = [NSString stringWithString:application];
    }
  }
  @catch (NSException *e) {
    return NO;
  }
  if ([name length] == 0 || [[NSWorkspace sharedWorkspace] locateApplicationBinary:name] == nil) {
    return NO;
  }
  Later(self, @selector(runLaunch:), autolaunch ? @[ name, @"-autolaunch", @"YES" ] : @[ name ]);
  return YES;
}

- (void)runLaunch:(NSArray *)job
{
  [GWLauncher launchApplication:[job firstObject]
                      arguments:[job subarrayWithRange:NSMakeRange(1, [job count] - 1)]];
}

- (NSArray *)launchedApplications
{
  return [[NSWorkspace sharedWorkspace] launchedApplications];
}

- (NSDictionary *)activeApplication
{
  return [[NSWorkspace sharedWorkspace] activeApplication];
}

- (BOOL)selectFile:(NSString *)path inFileViewerRootedAtPath:(NSString *)rootPath
{
  NSString *checked = RequestPath(path);
  if (checked == nil) {
    return NO;
  }
  Later(self, @selector(runSelect:), checked);
  return YES;
}

- (void)runSelect:(NSString *)path
{
  /* The item selected in a window of its folder; a folder named alone is
   * shown itself (the documented call with no file). */
  [self.host operationsShowItems:@[ [path lastPathComponent] ]
                        inFolder:[path stringByDeletingLastPathComponent]];
  [NSApp activateIgnoringOtherApps:YES];
}

- (BOOL)performFileOperation:(NSString *)operation
                      source:(NSString *)source
                 destination:(NSString *)destination
                       files:(NSArray *)files
                         tag:(NSInteger *)tag
{
  if (tag != NULL) {
    *tag = -1;
  }
  NSString *op = nil;
  NSArray *names = nil;
  NSString *from = RequestPath(source);
  NSString *to = nil;
  @try {
    op = [operation isKindOfClass:[NSString class]] ? [NSString stringWithString:operation] : nil;
    if ([files isKindOfClass:[NSArray class]]) {
      NSMutableArray *list = [NSMutableArray array];
      for (NSUInteger i = 0; i < [files count]; i++) {
        id name = [files objectAtIndex:i];
        /* Names inside source, never paths that leave it. */
        if (![name isKindOfClass:[NSString class]] || [name length] == 0 ||
            [name rangeOfString:@"/"].location != NSNotFound || [name isEqual:@".."]) {
          return NO;
        }
        [list addObject:[NSString stringWithString:name]];
      }
      names = list;
    }
    if (destination != nil) {
      to = RequestPath(destination);
    }
  }
  @catch (NSException *e) {
    return NO;
  }
  if (from == nil || [names count] == 0) {
    return NO;
  }
  GWOperationRequest *request = [GWOperationRequest requestWithWorkspaceOperation:op
                                                                           source:from
                                                                      destination:to
                                                                            files:names];
  if (request == nil || (request.destination == nil && request.kind != GWOperationKindDelete &&
                         request.kind != GWOperationKindTrash)) {
    return NO;
  }
  /* The same confirmation rules as the menu commands; the call returns
   * once the engine accepted the request (S-OPS-602). */
  NSError *failure = nil;
  GWOperation *started = [[self.queue addRequests:@[ request ] delegate:self
                                            error:&failure] firstObject];
  if (started == nil) {
    return NO;
  }
  if (tag != NULL) {
    *tag = (NSInteger)started.identifier;
  }
  return YES;
}

- (void)openInWorkspace:(NSPasteboard *)pasteboard
               userData:(NSString *)userData
                  error:(NSString **)error
{
  NSArray *paths = nil;
  NSString *text = nil;
  @try {
    /* The caller's pasteboard arrives as a proxy; the local one of the same
     * name reads from the pasteboard server directly. */
    NSPasteboard *local = [NSPasteboard pasteboardWithName:[pasteboard name]];
    NSString *type = [local availableTypeFromArray:@[ NSFilenamesPboardType, NSStringPboardType ]];
    if ([type isEqual:NSFilenamesPboardType]) {
      paths = GWRequestPaths([local propertyListForType:type]);
    }
    else if (type != nil) {
      text = [local stringForType:type];
      paths = GWPathsFromServiceText(text, [[NSProcessInfo processInfo] hostName]);
    }
  }
  @catch (NSException *e) {
    paths = nil;
  }
  BOOL opened = NO;
  for (NSString *path in paths) {
    opened = [self openFile:path withApplication:nil andDeactivate:YES] || opened;
  }
  /* The asking application reports it, as for any service that fails. */
  if (!opened && error != NULL) {
    NSString *named =
        [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    *error =
        [NSString stringWithFormat:GWLocalized(@"%@ does not exist.", @"refusal"), named ?: @""];
  }
}

- (oneway void)showExternalSelection:(NSArray *)paths
{
  NSArray *checked = GWRequestPaths(paths);
  if ([checked count] == 0) {
    return;
  }
  Later(self, @selector(runShowInfo:), checked);
}

- (void)runShowInfo:(NSArray *)paths
{
  [[GWInspector sharedInspector] showInfoForPaths:paths];
  [NSApp activateIgnoringOtherApps:YES];
}

@end
