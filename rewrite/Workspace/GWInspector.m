/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 *
 * The elevation follows the sudo(8) manual: -A asks through the askpass
 * program of the session.
 */

#import "GWInspector.h"
#import "GWDesktopWindowController.h"
#import "GWInspectorSummary.h"
#import "GWViewerWindowController.h"
#import <GWCore/GWCore.h>

#include <stdlib.h>
#include <unistd.h>

/* More items than this get the summary window (S-INSP-001). */
static const NSUInteger MaximumInfoWindows = 10;
/* The step of the cascade (S-INSP-003). */
static const CGFloat CascadeStep = 22;

@implementation GWInspector {
  NSMutableArray *_windows;
  /* The top left corner of the window placed last. */
  NSPoint _lastTopLeft;
  NSMutableDictionary *_lockRequests;
}

+ (instancetype)sharedInspector
{
  static GWInspector *shared;
  if (shared == nil) {
    shared = [[self alloc] init];
  }
  return shared;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil) {
    _windows = [NSMutableArray array];
    _lockRequests = [NSMutableDictionary dictionary];
    /* Info windows follow the change notices of S-OPS-601, not each other
     * (S-INSP-303). */
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(fileSystemDidChange:)
                                                 name:GWFileSystemDidChangeNotification
                                               object:nil];
  }
  return self;
}

- (NSArray *)infoWindows
{
  NSMutableArray *windows = [NSMutableArray array];
  for (GWInspectorWindowController *controller in _windows) {
    [windows addObject:[controller window]];
  }
  return windows;
}

- (GWInspectorWindowController *)controllerForPath:(NSString *)path
{
  for (GWInspectorWindowController *controller in _windows) {
    if ([controller.path isEqualToString:path]) {
      return controller;
    }
  }
  return nil;
}

#pragma mark - Opening

- (void)showInfoForPaths:(NSArray *)paths
{
  NSMutableArray *items = [NSMutableArray array];
  for (id path in paths) {
    if (![path isKindOfClass:[NSString class]] || ![path isAbsolutePath]) {
      continue;
    }
    NSString *standard = [path stringByStandardizingPath];
    if (![items containsObject:standard]) {
      [items addObject:standard];
    }
  }
  if ([items count] == 0) {
    return;
  }
  if ([items count] > MaximumInfoWindows) {
    [[GWInspectorSummary sharedSummary] showPaths:items];
    return;
  }
  for (NSString *path in items) {
    GWInspectorWindowController *controller = [self controllerForPath:path];
    if (controller == nil) {
      controller = [[GWInspectorWindowController alloc] initWithPath:path owner:self];
      if (controller == nil) {
        continue;
      }
      [self place:[controller window]];
      [_windows addObject:controller];
    }
    /* An item with a window gets that window forward, not a second one. */
    [[controller window] makeKeyAndOrderFront:nil];
  }
}

/* Each window steps down and to the right of the last one; a tall window
 * steps on while its upper half shows, and the steps start over at the
 * top when one would not fit (S-INSP-003). */
- (void)place:(NSWindow *)window
{
  NSRect visible = [[NSScreen mainScreen] visibleFrame];
  NSRect frame = [window frame];
  NSPoint start = NSMakePoint(NSMinX(visible) + 60, NSMaxY(visible) - 30);
  NSPoint topLeft = start;
  if ([_windows count] > 0) {
    topLeft = NSMakePoint(_lastTopLeft.x + CascadeStep, _lastTopLeft.y - CascadeStep);
  }
  if (topLeft.y - NSHeight(frame) / 2 < NSMinY(visible) ||
      topLeft.x + NSWidth(frame) > NSMaxX(visible)) {
    topLeft = start;
  }
  [window setFrameTopLeftPoint:topLeft];
  _lastTopLeft = topLeft;
}

#pragma mark - GWInspectorOwner

- (void)infoWindowWillClose:(GWInspectorWindowController *)controller
{
  /* Released on the next turn of the loop, not inside its own close. */
  GWInspectorWindowController *keep = controller;
  [_windows removeObjectIdenticalTo:controller];
  [keep performSelector:@selector(self) withObject:nil afterDelay:0];
}

/* Linux lets only a privileged process set the immutable flag: the
 * application runs itself through the elevation tool and its password
 * window, as an administrator operation does (S-INSP-205). */
- (void)infoWindow:(GWInspectorWindowController *)controller
         setLocked:(BOOL)locked
            ofPath:(NSString *)path
{
  NSString *sudo = nil;
  for (NSString *candidate in @[ @"/usr/bin/sudo", @"/usr/sbin/sudo", @"/usr/local/bin/sudo" ]) {
    if ([[NSFileManager defaultManager] isExecutableFileAtPath:candidate]) {
      sudo = candidate;
      break;
    }
  }
  NSString *binary = [[NSBundle mainBundle] executablePath];
  if (sudo == nil || binary == nil) {
    [controller reportFailure:@"Locking this item needs administrator rights."];
    [controller refresh];
    return;
  }
  NSTask *task = [[NSTask alloc] init];
  [task setLaunchPath:sudo];
  [task setArguments:@[ @"-A", binary, @"--set-locked", locked ? @"1" : @"0", path ]];
  [[NSNotificationCenter defaultCenter] addObserver:self
                                           selector:@selector(lockTaskEnded:)
                                               name:NSTaskDidTerminateNotification
                                             object:task];
  NSValue *key = [NSValue valueWithNonretainedObject:task];
  /* The task and the window live until the task ended. */
  [_lockRequests setObject:@[ task, controller ] forKey:key];
  @try {
    [task launch];
  }
  @catch (NSException *exception) {
    [[NSNotificationCenter defaultCenter] removeObserver:self
                                                    name:NSTaskDidTerminateNotification
                                                  object:task];
    [_lockRequests removeObjectForKey:key];
    [controller reportFailure:nil];
  }
}

- (void)lockTaskEnded:(NSNotification *)note
{
  NSTask *task = [note object];
  [[NSNotificationCenter defaultCenter] removeObserver:self
                                                  name:NSTaskDidTerminateNotification
                                                object:task];
  NSValue *key = [NSValue valueWithNonretainedObject:task];
  GWInspectorWindowController *controller = [[_lockRequests objectForKey:key] lastObject];
  [_lockRequests removeObjectForKey:key];
  if (controller == nil) {
    return;
  }
  if ([task terminationStatus] != 0) {
    [controller reportFailure:nil];
  }
  [controller refresh];
}

#pragma mark - Live updates (S-INSP-302)

- (void)fileSystemDidChange:(NSNotification *)note
{
  NSDictionary *info = [note userInfo];
  NSString *operation = [info objectForKey:GWFileSystemOperationKey];
  NSString *source = [info objectForKey:GWFileSystemSourceKey];
  NSString *destination = [info objectForKey:GWFileSystemDestinationKey];
  NSArray *files = [info objectForKey:GWFileSystemFilesKey];
  NSArray *origfiles = [info objectForKey:GWFileSystemOrigFilesKey];
  if ([destination length] == 0) {
    destination = source;
  }
  BOOL moves = [operation isEqualToString:@"rename"] || [operation isEqualToString:@"move"];
  for (GWInspectorWindowController *controller in [_windows copy]) {
    NSString *path = controller.path;
    NSString *moved = nil;
    if (moves && [files count] == [origfiles count]) {
      for (NSUInteger i = 0; i < [origfiles count] && moved == nil; i++) {
        NSString *before = [source stringByAppendingPathComponent:[origfiles objectAtIndex:i]];
        NSString *after = [destination stringByAppendingPathComponent:[files objectAtIndex:i]];
        if ([path isEqualToString:before]) {
          moved = after;
        }
        else if ([path hasPrefix:[before stringByAppendingString:@"/"]]) {
          /* An enclosing folder moved: the item moved with it. */
          moved = [after stringByAppendingString:[path substringFromIndex:[before length]]];
        }
      }
    }
    if (moved != nil && ![moved isEqualToString:path]) {
      [controller followToPath:moved];
    }
    else {
      /* A deleted or trashed item closes its window there. */
      [controller refresh];
    }
  }
}

@end

#pragma mark - File > Get Info

@implementation GWViewerWindowController (GWInspector)

/* With nothing selected the command describes the window's own folder, the
 * item the window stands for. */
- (void)getInfo:(id)sender
{
  NSArray *paths = [self selectedPaths];
  [[GWInspector sharedInspector] showInfoForPaths:[paths count] > 0 ? paths : @[ self.path ]];
}

@end

@implementation GWDesktopWindowController (GWInspector)

- (void)getInfo:(id)sender
{
  NSArray *paths = [self selectedPaths];
  if ([paths count] == 0) {
    paths = @[ [NSHomeDirectory() stringByAppendingPathComponent:@"Desktop"] ];
  }
  [[GWInspector sharedInspector] showInfoForPaths:paths];
}

@end

#pragma mark - The privileged helper

int GWInspectorLockHelperMain(const char *flag, const char *path)
{
  @autoreleasepool {
    /* Only through the elevation tool, which names the user it acts for. */
    const char *invoker = getenv("SUDO_UID");
    if (geteuid() != 0 || invoker == NULL || flag == NULL || path == NULL) {
      return 1;
    }
    char *end = NULL;
    unsigned long uid = strtoul(invoker, &end, 10);
    if (end == invoker || *end != '\0') {
      return 1;
    }
    BOOL locked = strcmp(flag, "1") == 0;
    if (!locked && strcmp(flag, "0") != 0) {
      return 1;
    }
    NSString *target =
        [[NSFileManager defaultManager] stringWithFileSystemRepresentation:path
                                                                    length:strlen(path)];
    return [GWItemInfo helperSetLocked:locked ofPath:target invokingUser:(uid_t)uid] == 0 ? 0 : 1;
  }
}
