/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

#import "GWApplicationRegistry.h"

/* A folder of new applications shows them one icon at a time; waiting
 * this long after the last one rebuilds the list once for all of them. */
static const NSTimeInterval kRegistryDebounceInterval = 0.5;

/* NSWorkspace in every application listens for this name, sent with this
 * object, and then reads the list make_services wrote (libs-gui
 * NSWorkspace.m). */
static NSString * const GWWorkspacePreferencesChanged = @"GSWorkspacePreferencesChanged";
static NSString * const GWWorkspaceNotificationObject = @"GSWorkspaceNotification";

static NSDate *modificationDate(NSString *path)
{
  return [[[NSFileManager defaultManager] fileAttributesAtPath: path
                                                  traverseLink: YES]
           fileModificationDate];
}

/* What make_services reads of an application: a bundle's Info.plist, or
 * the AppImage file itself. nil when there is no application at path. */
static NSDate *applicationDate(NSString *path)
{
  NSFileManager *fm = [NSFileManager defaultManager];
  BOOL isDir = NO;
  NSDate *newest = nil;
  NSEnumerator *e;
  NSString *plist;

  if ([fm fileExistsAtPath: path isDirectory: &isDir] == NO)
    {
      return nil;
    }
  if (isDir == NO)
    {
      return modificationDate(path);
    }
  e = [[NSArray arrayWithObjects: @"Resources/Info-gnustep.plist",
                @"Resources/Info.plist", @"Contents/Info.plist", nil] objectEnumerator];
  while ((plist = [e nextObject]) != nil)
    {
      NSDate *date = modificationDate([path stringByAppendingPathComponent: plist]);

      if (date != nil && (newest == nil || [date compare: newest] == NSOrderedDescending))
        {
          newest = date;
        }
    }
  return newest;
}

@implementation GWApplicationRegistry

+ (NSString *)defaultListPath
{
  NSString *library = [NSSearchPathForDirectoriesInDomains(NSLibraryDirectory,
                                                           NSUserDomainMask, YES)
                        objectAtIndex: 0];

  return [library stringByAppendingPathComponent: @"Services/.GNUstepAppList"];
}

- (instancetype)initWithListPath:(NSString *)listPath
                    servicesTool:(NSString *)toolPath
{
  self = [super init];
  if (self)
    {
      _listPath = [listPath copy];
      _toolPath = [toolPath copy];
      _noted = [NSMutableDictionary new];
      _missingNoted = [NSMutableSet new];
    }
  return self;
}

- (void)dealloc
{
  [[NSNotificationCenter defaultCenter] removeObserver: self];
  [_debounceTimer invalidate];
  [_debounceTimer release];
  [_runningTask release];
  [_listPath release];
  [_toolPath release];
  [_listDate release];
  [_listedApplications release];
  [_listedPaths release];
  [_noted release];
  [_missingNoted release];
  [super dealloc];
}

/* The list is read again only when make_services rewrote it. */
- (void)readListIfChanged
{
  NSDate *date = modificationDate(_listPath);
  NSMutableDictionary *applications;
  NSMutableSet *paths;
  NSDictionary *list;
  NSEnumerator *e;
  NSString *name;

  if (date == nil || [date isEqual: _listDate])
    {
      return;
    }
  list = [NSDeserializer deserializePropertyListFromData:
                           [NSData dataWithContentsOfFile: _listPath]
                                       mutableContainers: NO];
  applications = [NSMutableDictionary dictionary];
  paths = [NSMutableSet set];
  e = [list keyEnumerator];
  while ((name = [e nextObject]) != nil)
    {
      id value = [list objectForKey: name];

      /* Application paths; the maps of extensions and schemes are not. */
      if ([value isKindOfClass: [NSString class]])
        {
          [applications setObject: value forKey: name];
          [paths addObject: [value stringByStandardizingPath]];
        }
    }
  ASSIGN (_listDate, date);
  ASSIGN (_listedApplications, applications);
  ASSIGN (_listedPaths, paths);
  /* A new list may still name a gone application, if make_services
   * failed: that is worth one more rebuild, not one per menu. */
  [_missingNoted removeAllObjects];
}

- (BOOL)needsRegistering:(NSString *)appPath
{
  NSDate *date = applicationDate(appPath);

  if (date == nil)
    {
      return NO;
    }
  [self readListIfChanged];
  if (_listDate == nil
      || [_listedPaths containsObject: [appPath stringByStandardizingPath]] == NO)
    {
      return YES;
    }
  return [date compare: _listDate] == NSOrderedDescending;
}

- (BOOL)noteApplicationAtPath:(NSString *)appPath
{
  NSString *path = [appPath stringByStandardizingPath];
  NSDate *date;

  if ([self needsRegistering: path] == NO)
    {
      return NO;
    }
  /* make_services may not take it (no executable, a broken Info.plist):
   * every later look at it must not rebuild the list again. */
  date = applicationDate(path);
  if ([[_noted objectForKey: path] isEqual: date])
    {
      return NO;
    }
  [_noted setObject: date forKey: path];
  [self scheduleRebuild];
  return YES;
}

- (NSArray *)presentApplications:(NSArray *)appNames
{
  NSMutableArray *present = [NSMutableArray array];
  NSFileManager *fm = [NSFileManager defaultManager];
  BOOL missing = NO;
  NSEnumerator *e = [appNames objectEnumerator];
  NSString *name;

  [self readListIfChanged];
  while ((name = [e nextObject]) != nil)
    {
      NSString *path = [_listedApplications objectForKey: name];

      if (path != nil && [fm fileExistsAtPath: path] == NO)
        {
          if ([_missingNoted containsObject: path] == NO)
            {
              [_missingNoted addObject: path];
              missing = YES;
            }
          continue;
        }
      [present addObject: name];
    }
  if (missing)
    {
      [self scheduleRebuild];
    }
  return present;
}

- (void)scheduleRebuild
{
  [_debounceTimer invalidate];
  [_debounceTimer release];
  _updatePending = YES;
  _debounceTimer = [[NSTimer scheduledTimerWithTimeInterval: kRegistryDebounceInterval
                                                     target: self
                                                   selector: @selector(debounceTimerFired:)
                                                   userInfo: nil
                                                    repeats: NO] retain];
}

- (BOOL)isUpdatePending
{
  return _updatePending;
}

- (void)debounceTimerFired:(NSTimer *)timer
{
  [_debounceTimer release];
  _debounceTimer = nil;
  _updatePending = NO;

  if (_toolPath == nil)
    {
      NSLog(@"GWApplicationRegistry: make_services not found, the application list stays as it is");
      return;
    }
  [self rebuildWithTool: _toolPath];
}

- (void)rebuildWithTool:(NSString *)toolPath
{
  NSTask *task;

  /* make_services reads every installed application; copies run
   * side by side would only slow each other down and write the same file. */
  if (_runningTask != nil)
    {
      _rebuildAgain = YES;
      return;
    }

  task = [[NSTask new] autorelease];

  [task setLaunchPath: toolPath];
  /* make_services reads every installed bundle; Workspace goes on and
   * hears when it is done. */
  [[NSNotificationCenter defaultCenter] addObserver: self
                                           selector: @selector(servicesToolDidTerminate:)
                                               name: NSTaskDidTerminateNotification
                                             object: task];
  NS_DURING
    {
      [task launch];
      _runningTask = [task retain];
    }
  NS_HANDLER
    {
      [[NSNotificationCenter defaultCenter] removeObserver: self
                                                      name: NSTaskDidTerminateNotification
                                                    object: task];
      NSLog(@"GWApplicationRegistry: failed to run make_services: %@", localException);
    }
  NS_ENDHANDLER;
}

- (void)servicesToolDidTerminate:(NSNotification *)notification
{
  NSTask *task = [notification object];
  int status = [task terminationStatus];
  NSString *toolPath = [task launchPath];

  [[NSNotificationCenter defaultCenter] removeObserver: self
                                                  name: NSTaskDidTerminateNotification
                                                object: task];
  [_runningTask autorelease];
  _runningTask = nil;
  if (status != 0)
    {
      NSLog(@"GWApplicationRegistry: make_services exited with status %d", status);
    }
  else
    {
      [self announceApplicationsChanged];
    }
  /* The run that just ended may have scanned a folder before an install
   * made meanwhile was complete. */
  if (_rebuildAgain)
    {
      _rebuildAgain = NO;
      [self rebuildWithTool: toolPath];
    }
}

- (void)announceApplicationsChanged
{
  [[NSDistributedNotificationCenter defaultCenter]
    postNotificationName: GWWorkspacePreferencesChanged
                  object: GWWorkspaceNotificationObject];
}

@end
