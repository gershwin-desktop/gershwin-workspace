/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Written from Desktop.md 2.10, Operations.md S-PLAT-705 and S-PLAT-706,
 * the Unity launcher entry description and the public NSConnection and
 * NSPort interfaces. */

#import "GWDockIcon.h"

#import <AppKit/NSApplication.h> /* the modal run loop modes */

NSString *const GWDockIconServiceName = @"DockIcon";
NSString *const GWDockCountKey = @"count";
NSString *const GWDockCountVisibleKey = @"count-visible";
NSString *const GWDockProgressKey = @"progress";
NSString *const GWDockProgressVisibleKey = @"progress-visible";
NSString *const GWDockUrgentKey = @"urgent";

NSString *GWDockBadgeText(long long count)
{
  if (count > 99) {
    return @"99+";
  }
  return [NSString stringWithFormat:@"%lld", MAX(count, 0LL)];
}

NSString *GWLauncherEntryApplicationName(NSString *applicationID)
{
  NSString *name = applicationID;
  if ([name hasPrefix:@"application://"]) {
    name = [name substringFromIndex:[@"application://" length]];
  }
  if ([name hasSuffix:@".desktop"]) {
    name = [name substringToIndex:[name length] - [@".desktop" length]];
  }
  return [name length] > 0 ? name : nil;
}

/* A message port is a socket file named "<pid>.<number>" in the ports
 * folder of its user; the name shows in the port's description, the only
 * public place it can be read. */
static int ProcessOfPort(NSPort *port)
{
  if (port == nil ||
      [NSStringFromClass([port class]) rangeOfString:@"MessagePort"].location == NSNotFound) {
    return 0;
  }
  NSString *text = [port description];
  NSRange marker = [text rangeOfString:@"file name "];
  if (marker.location == NSNotFound) {
    return 0;
  }
  NSString *file = [[text substringFromIndex:NSMaxRange(marker)] lastPathComponent];
  int pid = [file intValue];
  return pid > 0 ? pid : 0;
}

int GWPeerProcessOfConnection(NSConnection *connection)
{
  return ProcessOfPort([connection sendPort]);
}

static BOOL BoolValue(id value, BOOL *out)
{
  if ([value isKindOfClass:[NSNumber class]]) {
    *out = [value boolValue];
    return YES;
  }
  return NO;
}

@implementation GWDockIndicators

- (BOOL)applyProperties:(NSDictionary *)properties
{
  NSString *before = [self drawnState];
  id value = [properties objectForKey:GWDockCountKey];
  if ([value isKindOfClass:[NSNumber class]]) {
    _count = MAX([value longLongValue], 0LL);
  }
  value = [properties objectForKey:GWDockProgressKey];
  if ([value isKindOfClass:[NSNumber class]]) {
    double progress = [value doubleValue];
    _progress = progress != progress ? -1 : MIN(MAX(progress, -1.0), 1.0);
  }
  BOOL flag;
  if (BoolValue([properties objectForKey:GWDockCountVisibleKey], &flag)) {
    _countVisible = flag;
  }
  if (BoolValue([properties objectForKey:GWDockProgressVisibleKey], &flag)) {
    _progressVisible = flag;
  }
  if (BoolValue([properties objectForKey:GWDockUrgentKey], &flag)) {
    _urgent = flag;
  }
  return ![before isEqualToString:[self drawnState]];
}

- (BOOL)clear
{
  BOOL changed = ![self isEmpty];
  _count = 0;
  _countVisible = NO;
  _progress = 0;
  _progressVisible = NO;
  _urgent = NO;
  return changed;
}

/* What the drawing depends on, so a repeated update redraws nothing. */
- (NSString *)drawnState
{
  return [NSString stringWithFormat:@"%@|%@|%d", [self badgeText] ?: @"",
                                    _progressVisible ? @(_progress) : @"", _urgent];
}

- (BOOL)isEmpty
{
  return [self badgeText] == nil && !_progressVisible && !_urgent;
}

- (NSString *)badgeText
{
  /* A count of 0 is not worth a badge. */
  return _countVisible && _count > 0 ? GWDockBadgeText(_count) : nil;
}

@end

/* Stands between the service's port and its connection to learn which
 * port each request came from; the connection still handles every
 * message, synchronously, so the peer is known while a call runs. */
@interface GWDockIconPortWatcher : NSObject
@property (nonatomic, weak) id target;
@property (nonatomic, strong) NSPort *currentPeer;
@end

@implementation GWDockIconPortWatcher

- (void)handlePortMessage:(NSPortMessage *)message
{
  NSPort *previous = _currentPeer;
  _currentPeer = [message sendPort];
  [_target handlePortMessage:message];
  _currentPeer = previous;
}

@end

@implementation GWDockIconService {
  NSConnection *_connection;
  GWDockIconPortWatcher *_watcher;
}

- (instancetype)initWithDelegate:(id<GWDockIconDelegate>)delegate
{
  self = [super init];
  if (self != nil) {
    _delegate = delegate;
  }
  return self;
}

- (void)dealloc
{
  [self unregister];
}

- (BOOL)registerName:(NSString *)name
{
  if (_connection != nil) {
    return YES;
  }
  NSConnection *connection = [[NSConnection alloc] init];
  [connection setRootObject:self];
  if (![connection registerName:name]) {
    [connection invalidate];
    return NO;
  }
  /* Served while a menu or a modal panel runs (S-DOCK-057). */
  [connection addRunLoop:[NSRunLoop currentRunLoop]];
  [connection addRequestMode:NSModalPanelRunLoopMode];
  [connection addRequestMode:NSEventTrackingRunLoopMode];
  _connection = connection;

  NSPort *port = [connection receivePort];
  _watcher = [[GWDockIconPortWatcher alloc] init];
  _watcher.target = [port delegate];
  [port setDelegate:(id)_watcher];
  [[NSNotificationCenter defaultCenter] addObserver:self
                                           selector:@selector(connectionDied:)
                                               name:NSConnectionDidDieNotification
                                             object:nil];
  return YES;
}

- (void)unregister
{
  if (_connection == nil) {
    return;
  }
  [[NSNotificationCenter defaultCenter] removeObserver:self
                                                  name:NSConnectionDidDieNotification
                                                object:nil];
  [[_connection receivePort] setDelegate:_watcher.target];
  [_connection registerName:nil];
  [_connection invalidate];
  _connection = nil;
  _watcher = nil;
}

/* A client's connection shares the service's receive port. */
- (void)connectionDied:(NSNotification *)note
{
  NSConnection *dead = [note object];
  if (dead == _connection || [dead receivePort] != [_connection receivePort]) {
    return;
  }
  int pid = GWPeerProcessOfConnection(dead);
  if (pid > 0) {
    [_delegate dockIconProcessDidDisconnect:pid];
  }
}

- (void)process:(NSDictionary *)properties cleared:(BOOL)cleared
{
  int pid = ProcessOfPort(_watcher.currentPeer);
  /* An unknown caller could only change another application's tile. */
  if (pid > 0) {
    [_delegate dockIconProcess:pid didUpdate:properties cleared:cleared];
  }
}

- (oneway void)setBadgeCount:(int64_t)count
{
  [self process:@{ GWDockCountKey : @(count) } cleared:NO];
}

- (oneway void)setCountVisible:(BOOL)visible
{
  [self process:@{ GWDockCountVisibleKey : @(visible) } cleared:NO];
}

- (oneway void)setProgressValue:(double)value
{
  [self process:@{ GWDockProgressKey : @(value) } cleared:NO];
}

- (oneway void)setProgressVisible:(BOOL)visible
{
  [self process:@{ GWDockProgressVisibleKey : @(visible) } cleared:NO];
}

- (oneway void)setUrgent:(BOOL)urgent
{
  [self process:@{ GWDockUrgentKey : @(urgent) } cleared:NO];
}

- (oneway void)clearAll
{
  [self process:@{} cleared:YES];
}

@end
