/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWFontWatcher.h"
#import "../CoreServices/GWEventStream.h"
#import "GWExternalTool.h"
#import <AppKit/AppKit.h>

const NSTimeInterval GWFontCacheDelay = 2.0;

@implementation GWFontCacheSchedule {
  NSTimeInterval _delay;
  NSMutableSet *_folders;
  NSTimeInterval _lastChange;
}

- (instancetype)initWithDelay:(NSTimeInterval)delay
{
  self = [super init];
  if (self != nil) {
    _delay = delay;
    _folders = [NSMutableSet set];
  }
  return self;
}

- (void)noteChangeInFolder:(NSString *)folder at:(NSTimeInterval)now
{
  if (folder == nil) {
    return;
  }
  [_folders addObject:folder];
  _lastChange = now;
}

- (BOOL)hasPendingChanges
{
  return [_folders count] > 0;
}

- (NSTimeInterval)secondsUntilRunAt:(NSTimeInterval)now
{
  if (_running || [_folders count] == 0) {
    return -1;
  }
  NSTimeInterval left = _lastChange + _delay - now;
  return left > 0 ? left : 0;
}

- (NSArray *)beginRunAt:(NSTimeInterval)now
{
  if ([self secondsUntilRunAt:now] != 0) {
    return nil;
  }
  NSArray *folders = [[_folders allObjects] sortedArrayUsingSelector:@selector(compare:)];
  [_folders removeAllObjects];
  _running = YES;
  return folders;
}

- (void)endRun
{
  _running = NO;
}

@end

NSDictionary *GWFontToolEnvironment(NSDictionary *base, NSString *home, NSString *systemPreferences)
{
  NSMutableDictionary *environment = [NSMutableDictionary dictionaryWithDictionary:base];
  if (home != nil) {
    environment[@"HOME"] = home;
  }
  if (systemPreferences != nil) {
    environment[@"FONTCONFIG_PATH"] = systemPreferences;
  }
  return environment;
}

NSArray *GWFontFolders(void)
{
  NSMutableArray *folders = [NSMutableArray array];
  NSSearchPathDomainMask domains =
      NSUserDomainMask | NSLocalDomainMask | NSNetworkDomainMask | NSSystemDomainMask;
  for (NSString *library in NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, domains, YES)) {
    NSString *fonts = [library stringByAppendingPathComponent:@"Fonts"];
    if (![folders containsObject:fonts]) {
      [folders addObject:fonts];
    }
  }
  return folders;
}

static BOOL IsFolder(NSString *path)
{
  BOOL isFolder = NO;
  return [[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&isFolder] && isFolder;
}

@interface GWFontWatcher ()
- (void)eventForContext:(NSArray *)context;
@end

/* The stream reports on the main run loop; info is the context array. */
static void GWFontEvents(ConstFSEventStreamRef stream, void *info, size_t count, void *paths,
                         const FSEventStreamEventFlags flags[], const FSEventStreamEventId ids[])
{
  (void)stream;
  (void)count;
  (void)paths;
  (void)flags;
  (void)ids;
  /* The watch array keeps the context alive until the stream is invalidated. */
  NSArray *context = (__bridge NSArray *)info;
  GWFontWatcher *watcher = context[0];
  [watcher eventForContext:context];
}

@implementation GWFontWatcher {
  GWFontCacheSchedule *_schedule;
  /* One dictionary per stream: "stream" (NSValue) and "context" (the array
   * the stream reports with: watcher, font folder, YES while the folder is
   * absent and an ancestor is watched in its place). */
  NSMutableArray *_watches;
  NSTimer *_timer;
  NSTask *_task;
  BOOL _started;
  BOOL _toolMissingLogged;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil) {
    _delay = GWFontCacheDelay;
  }
  return self;
}

/* Watches folder, or while it is absent the nearest existing ancestor,
 * for its coming into being (S-SHELL-281).  The ancestor is watched for its
 * own entries only: a home folder must not be walked.  NO when nothing
 * can be watched. */
- (BOOL)watchFolder:(NSString *)folder
{
  BOOL present = IsFolder(folder);
  NSString *target = folder;
  while (!IsFolder(target) && ![target isEqual:@"/"] && [target length] > 0) {
    target = [target stringByDeletingLastPathComponent];
  }
  if (!IsFolder(target)) {
    return NO;
  }
  NSArray *context = @[ self, folder, @(!present) ];
  FSEventStreamContext streamContext = { 0, (__bridge void *)context, NULL, NULL, NULL };
  FSEventStreamRef stream =
      FSEventStreamCreate(GW_ALLOCATOR_DEFAULT, GWFontEvents, &streamContext, GW_CF_ARRAY(@[ target ]),
                          kFSEventStreamEventIdSinceNow, 0.2, kFSEventStreamCreateFlagNoDefer);
  if (stream == NULL) {
    return NO;
  }
  if (!present) {
    GWEventStreamSetRecursive(stream, false);
  }
  FSEventStreamScheduleWithRunLoop(stream, GW_CF_RUNLOOP([NSRunLoop mainRunLoop]),
                                   GW_RUNLOOP_DEFAULT_MODE);
  if (!FSEventStreamStart(stream)) {
    FSEventStreamInvalidate(stream);
    FSEventStreamRelease(stream);
    return NO;
  }
  [_watches addObject:@{@"stream" : [NSValue valueWithPointer:stream], @"context" : context}];
  return YES;
}

- (void)endWatch:(NSDictionary *)watch
{
  FSEventStreamRef stream = [watch[@"stream"] pointerValue];
  FSEventStreamStop(stream);
  FSEventStreamInvalidate(stream);
  FSEventStreamRelease(stream);
  [_watches removeObject:watch];
}

- (BOOL)start
{
  if (_started) {
    return YES;
  }
  _schedule = [[GWFontCacheSchedule alloc] initWithDelay:_delay];
  _watches = [NSMutableArray array];
  for (NSString *folder in _folders != nil ? _folders : GWFontFolders()) {
    [self watchFolder:folder];
  }
  _started = [_watches count] > 0;
  return _started;
}

- (void)stop
{
  for (NSDictionary *watch in [_watches copy]) {
    [self endWatch:watch];
  }
  _watches = nil;
  [_timer invalidate];
  _timer = nil;
  _started = NO;
  if (_task != nil) {
    /* The run ends by itself; it must not send a notice for a stopped watch. */
    [[NSNotificationCenter defaultCenter] removeObserver:self
                                                    name:NSTaskDidTerminateNotification
                                                  object:_task];
    _task = nil;
  }
  _schedule = nil;
}

- (void)eventForContext:(NSArray *)context
{
  if (![context[2] boolValue]) {
    [self changeInFolder:context[1]];
    return;
  }
  /* An entry of the watched ancestor changed.  Moving the watch ends the
   * stream that is reporting, so it is done after this call returns. */
  [self performSelector:@selector(moveWatchOfContext:) withObject:context afterDelay:0];
}

/* The folder, or a nearer ancestor of it, may exist now. */
- (void)moveWatchOfContext:(NSArray *)context
{
  NSDictionary *found = nil;
  for (NSDictionary *watch in _watches) {
    if (watch[@"context"] == context) {
      found = watch;
    }
  }
  if (found == nil) {
    return;
  }
  NSString *folder = context[1];
  [self endWatch:found];
  [self watchFolder:folder];
  if (IsFolder(folder)) {
    /* A font may be in it already: scan it once. */
    [self changeInFolder:folder];
  }
}

- (void)changeInFolder:(NSString *)folder
{
  [_schedule noteChangeInFolder:folder at:[NSDate timeIntervalSinceReferenceDate]];
  [self arm];
}

/* One timer for the next run; every change replaces it so the wait starts
 * over, and a run that ends asks again for what came in meanwhile. */
- (void)arm
{
  [_timer invalidate];
  _timer = nil;
  NSTimeInterval wait = [_schedule secondsUntilRunAt:[NSDate timeIntervalSinceReferenceDate]];
  if (wait < 0) {
    return;
  }
  _timer = [NSTimer timerWithTimeInterval:wait
                                   target:self
                                 selector:@selector(timerFired:)
                                 userInfo:nil
                                  repeats:NO];
  /* The common-modes name does not cover the default mode here, so the
   * modes are named: fonts also refresh while a menu or a panel is up. */
  for (NSString *mode in
       @[ NSDefaultRunLoopMode, NSModalPanelRunLoopMode, NSEventTrackingRunLoopMode ]) {
    [[NSRunLoop mainRunLoop] addTimer:_timer forMode:mode];
  }
}

- (void)timerFired:(NSTimer *)timer
{
  _timer = nil;
  NSArray *folders = [_schedule beginRunAt:[NSDate timeIntervalSinceReferenceDate]];
  if (folders == nil) {
    [self arm];
    return;
  }
  NSString *tool = _toolPath != nil ? _toolPath : GWFindTool(@"fc-cache");
  if (tool == nil) {
    /* Fonts are optional furniture: say it once and stay quiet. */
    if (!_toolMissingLogged) {
      _toolMissingLogged = YES;
      NSLog(@"Workspace: fc-cache is not installed; the font list will not refresh");
    }
    [_schedule endRun];
    return;
  }
  NSDictionary *environment = _environment;
  if (environment == nil) {
    NSArray *preferences =
        NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSSystemDomainMask, YES);
    NSString *systemPreferences =
        [preferences count] > 0 ? [preferences[0] stringByAppendingPathComponent:@"Preferences"]
                                : nil;
    environment = GWFontToolEnvironment([[NSProcessInfo processInfo] environment],
                                        NSHomeDirectory(), systemPreferences);
  }
  NSTask *task = [[NSTask alloc] init];
  [task setLaunchPath:tool];
  [task setArguments:folders];
  [task setEnvironment:environment];
  [task setStandardOutput:[NSFileHandle fileHandleWithNullDevice]];
  [task setStandardError:[NSFileHandle fileHandleWithNullDevice]];
  /* Observed before the start so that a very quick end is not missed. */
  [[NSNotificationCenter defaultCenter] addObserver:self
                                           selector:@selector(taskEnded:)
                                               name:NSTaskDidTerminateNotification
                                             object:task];
  @try {
    [task launch];
  }
  @catch (NSException *e) {
    [[NSNotificationCenter defaultCenter] removeObserver:self
                                                    name:NSTaskDidTerminateNotification
                                                  object:task];
    [_schedule endRun];
    [self arm];
    return;
  }
  _task = task;
}

- (void)taskEnded:(NSNotification *)note
{
  NSTask *task = [note object];
  [[NSNotificationCenter defaultCenter] removeObserver:self
                                                  name:NSTaskDidTerminateNotification
                                                object:task];
  _task = nil;
  [_schedule endRun];
  if ([task terminationStatus] == 0) {
    if (_didUpdate != nil) {
      _didUpdate();
    }
    else {
      /* Every GNUstep application watches this one, so each refreshes its
       * font list. */
      [[NSDistributedNotificationCenter defaultCenter]
          postNotificationName:GSFontManagerAvailableFontsDidChangeNotification
                        object:nil
                      userInfo:nil
            deliverImmediately:YES];
    }
  }
  [self arm];
}

@end
