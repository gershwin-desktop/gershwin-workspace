/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "GWWatchEventCoalescer.h"
#import <AppKit/AppKit.h>

static NSString *const GWCreatedEvent = @"GWFileCreatedInWatchedDirectory";
static NSString *const GWDeletedEvent = @"GWFileDeletedInWatchedDirectory";

/* fswatcher sends the names it read at once a few milliseconds apart while
 * a program keeps making files; a pause longer than that ends the burst. */
static const NSTimeInterval GWDefaultQuietInterval = 0.03;
/* A burst that goes on is still shown about five times a second. */
static const NSTimeInterval GWDefaultMaximumDelay = 0.2;

/* What happened in one folder since its changes last went out: the names
 * removed at any time, and the names whose last event was a creation, each
 * in the order they first came. */
@interface GWWatchFolderChanges : NSObject {
@public
  NSMutableArray *removed;
  NSMutableSet *removedSet;
  NSMutableArray *created;
  NSMutableSet *createdSet;
}
@end

@implementation GWWatchFolderChanges

- (id)init
{
  self = [super init];
  if (self) {
    removed = [NSMutableArray new];
    removedSet = [NSMutableSet new];
    created = [NSMutableArray new];
    createdSet = [NSMutableSet new];
  }
  return self;
}

- (void)dealloc
{
  [removed release];
  [removedSet release];
  [created release];
  [createdSet release];
  [super dealloc];
}

- (void)noteRemoved:(NSString *)name
{
  if ([removedSet containsObject:name] == NO) {
    [removedSet addObject:name];
    [removed addObject:name];
  }
  /* Removed after it was created: no view must show it.  The list is
   * cleaned when it goes out, so this stays one lookup per name. */
  [createdSet removeObject:name];
}

- (void)noteCreated:(NSString *)name
{
  if ([createdSet containsObject:name] == NO) {
    [createdSet addObject:name];
    [created addObject:name];
  }
}

/* The names still created, in order: a name removed after its creation
 * left the set but not the list. */
- (NSArray *)createdNames
{
  NSMutableArray *names = [NSMutableArray arrayWithCapacity:[createdSet count]];
  NSMutableSet *seen = [NSMutableSet setWithCapacity:[createdSet count]];

  for (NSString *name in created) {
    if ([createdSet containsObject:name] && [seen containsObject:name] == NO) {
      [seen addObject:name];
      [names addObject:name];
    }
  }
  return names;
}

@end

@implementation GWWatchEventCoalescer

- (id)initWithHandler:(void (^)(NSDictionary *info))handler
{
  self = [super init];
  if (self) {
    _handler = [handler copy];
    _folders = [NSMutableArray new];
    _changes = [NSMutableDictionary new];
    _quietInterval = GWDefaultQuietInterval;
    _maximumDelay = GWDefaultMaximumDelay;
  }
  return self;
}

- (void)dealloc
{
  [_timer invalidate];
  [_timer release];
  [_firstPending release];
  [_folders release];
  [_changes release];
  [_handler release];
  [super dealloc];
}

- (void)setQuietInterval:(NSTimeInterval)interval
{
  _quietInterval = interval;
}

- (void)setMaximumDelay:(NSTimeInterval)delay
{
  _maximumDelay = delay;
}

- (void)timerFired:(NSTimer *)timer
{
  [self flush];
}

/* (Re)starts the wait: the quiet interval from now, but never past the
 * maximum delay from the first change that waits. */
- (void)scheduleFlush
{
  NSTimeInterval waited = -[_firstPending timeIntervalSinceNow];
  NSTimeInterval delay = _quietInterval;
  NSRunLoop *loop = [NSRunLoop currentRunLoop];

  if (waited + delay > _maximumDelay) {
    delay = _maximumDelay - waited;
  }
  if (delay < 0) {
    delay = 0;
  }
  [_timer invalidate];
  [_timer release];
  _timer = [[NSTimer timerWithTimeInterval:delay
                                    target:self
                                  selector:@selector(timerFired:)
                                  userInfo:nil
                                   repeats:NO] retain];
  /* Changes reach Workspace while a menu is tracked or an alert is up too,
   * and the windows behind them should still follow. */
  [loop addTimer:_timer forMode:NSDefaultRunLoopMode];
  [loop addTimer:_timer forMode:NSEventTrackingRunLoopMode];
  [loop addTimer:_timer forMode:NSModalPanelRunLoopMode];
}

- (void)addEvent:(NSDictionary *)info
{
  NSString *event = [info objectForKey:@"event"];
  NSString *path = [info objectForKey:@"path"];
  NSArray *files = [info objectForKey:@"files"];
  BOOL created = [event isEqual:GWCreatedEvent];
  GWWatchFolderChanges *changes;

  if ((created == NO && [event isEqual:GWDeletedEvent] == NO) || path == nil ||
      [files count] == 0) {
    /* Anything else, such as a folder that is gone itself, could depend
     * on the changes before it: those go out first. */
    [self flush];
    _handler(info);
    return;
  }

  changes = [_changes objectForKey:path];
  if (changes == nil) {
    changes = [GWWatchFolderChanges new];
    [_changes setObject:changes forKey:path];
    [changes release];
    [_folders addObject:path];
  }
  for (NSString *name in files) {
    if (created) {
      [changes noteCreated:name];
    }
    else {
      [changes noteRemoved:name];
    }
  }

  if (_firstPending == nil) {
    _firstPending = [NSDate new];
  }
  [self scheduleFlush];
}

- (void)flush
{
  NSArray *folders;
  NSDictionary *changes;

  [_timer invalidate];
  DESTROY(_timer);
  DESTROY(_firstPending);
  if ([_folders count] == 0) {
    return;
  }

  /* Taken out first: a handler that runs the run loop may bring the next
   * changes in, and they wait for the next flush. */
  folders = [_folders autorelease];
  changes = [_changes autorelease];
  _folders = [NSMutableArray new];
  _changes = [NSMutableDictionary new];

  for (NSString *path in folders) {
    GWWatchFolderChanges *folder = [changes objectForKey:path];
    NSArray *createdNames = [folder createdNames];

    /* Removals first: a file replaced is taken away and shown anew. */
    if ([folder->removed count] > 0) {
      _handler([NSDictionary dictionaryWithObjectsAndKeys:path, @"path", GWDeletedEvent, @"event",
                                                          [NSArray arrayWithArray:folder->removed],
                                                          @"files", nil]);
    }
    if ([createdNames count] > 0) {
      _handler([NSDictionary dictionaryWithObjectsAndKeys:path, @"path", GWCreatedEvent, @"event",
                                                          createdNames, @"files", nil]);
    }
  }
}

@end
