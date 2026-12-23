/* FSNIconLoader.m - Time-budgeted deferred decoration for lazy-loaded views.
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "FSNIconLoader.h"
#import "FSNode.h"

#import <AppKit/AppKit.h>
#import <GNUstepBase/GNUstep.h>

/* Timer cadence and per-fire budget.  At 50 ms cadence with a 20 ms budget
 * the loader costs at most ~40% of one core while draining a large backlog
 * and disappears completely once the queue is empty.  Up to 128 items per
 * fire keep a full directory (or desktop) draining within a second or two. */
#define FSN_LOADER_INTERVAL (0.05)
#define FSN_LOADER_BUDGET (0.02)
#define FSN_LOADER_MAX_ITEMS (128)

/* One request to decorate a node for a client.  It stays in its queue
 * after it is done or cancelled, and is skipped when its turn comes:
 * taking it out at once would mean searching the queue for it. */
@interface FSNIconLoaderItem : NSObject
{
@private
  id _client;             /* not retained: clients cancel in -dealloc */
  FSNode *_node;
  NSInteger _generation;
  NSString *_key;
  BOOL _finished;
  BOOL _promoted;
}

- (instancetype)initWithClient:(id <FSNDecorationClient>)client
                          node:(FSNode *)node
                    generation:(NSInteger)generation
                           key:(NSString *)key;

- (id)client;
- (FSNode *)node;
- (NSInteger)generation;
- (NSString *)key;
- (BOOL)isFinished;
- (void)setFinished;
- (BOOL)isPromoted;
- (void)setPromoted;

@end

@implementation FSNIconLoaderItem

- (instancetype)initWithClient:(id <FSNDecorationClient>)client
                          node:(FSNode *)node
                    generation:(NSInteger)generation
                           key:(NSString *)key
{
  self = [super init];

  if (self)
    {
      _client = client;
      _node = [node retain];
      _generation = generation;
      _key = [key copy];
    }

  return self;
}

- (void)dealloc
{
  RELEASE (_node);
  RELEASE (_key);
  [super dealloc];
}

- (id)client
{
  return _client;
}

- (FSNode *)node
{
  return _node;
}

- (NSInteger)generation
{
  return _generation;
}

- (NSString *)key
{
  return _key;
}

- (BOOL)isFinished
{
  return _finished;
}

/* Once finished the client may be gone: it is never messaged again. */
- (void)setFinished
{
  _finished = YES;
  _client = nil;
}

- (BOOL)isPromoted
{
  return _promoted;
}

- (void)setPromoted
{
  _promoted = YES;
}

@end

/* The pending items of one client, so cancelling it does not search the
 * queues. */
@interface FSNIconLoaderClientItems : NSObject
{
@public
  NSMutableArray *items;
  NSUInteger pending;
}
@end

@implementation FSNIconLoaderClientItems

- (instancetype)init
{
  self = [super init];
  if (self)
    {
      items = [NSMutableArray new];
    }
  return self;
}

- (void)dealloc
{
  RELEASE (items);
  [super dealloc];
}

@end

@implementation FSNIconLoader

static FSNIconLoader *_sharedLoader = nil;

+ (FSNIconLoader *)sharedLoader
{
  if (_sharedLoader == nil)
    {
      _sharedLoader = [[FSNIconLoader alloc] init];
    }
  return _sharedLoader;
}

- (instancetype)init
{
  self = [super init];

  if (self)
    {
      _urgentQueue = [NSMutableArray new];
      _bulkQueue = [NSMutableArray new];
      _itemsByKey = [NSMutableDictionary new];
      _itemsByClient = [NSMutableDictionary new];
      _pendingCount = 0;
      _timer = nil;
    }

  return self;
}

- (void)dealloc
{
  [_timer invalidate];
  RELEASE (_timer);
  RELEASE (_urgentQueue);
  RELEASE (_bulkQueue);
  RELEASE (_itemsByKey);
  RELEASE (_itemsByClient);
  [super dealloc];
}

static NSValue *clientKey(id client)
{
  return [NSValue valueWithPointer: client];
}

/* Marks a pending item done, processed or cancelled, and forgets it. */
- (void)finishItem:(FSNIconLoaderItem *)item
{
  NSValue *ckey = clientKey([item client]);
  FSNIconLoaderClientItems *entry = [_itemsByClient objectForKey: ckey];

  [_itemsByKey removeObjectForKey: [item key]];
  [item setFinished];
  _pendingCount--;
  if (entry != nil && --entry->pending == 0)
    {
      [_itemsByClient removeObjectForKey: ckey];
    }
}

/* Main-thread only: the decoration callbacks touch AppKit views. */
- (void)enqueueNode:(FSNode *)node
             client:(id <FSNDecorationClient>)client
             urgent:(BOOL)urgent
{
  NSString *key;
  FSNIconLoaderItem *item;
  FSNIconLoaderClientItems *entry;
  NSInteger generation = 0;

  if (node == nil || client == nil)
    {
      return;
    }

  key = [NSString stringWithFormat: @"%p|%@", client, [node path]];
  item = [_itemsByKey objectForKey: key];
  if (item != nil)
    {
      /* Already queued: an urgent re-request puts it in the urgent queue
       * as well; whichever copy comes first does the work.  Its stored
       * generation is kept - if the client reloaded since, the stale check
       * drops it at fire time. */
      if (urgent && [item isPromoted] == NO)
        {
          [item setPromoted];
          [_urgentQueue addObject: item];
          [self _startTimerIfNeeded];
        }
      return;
    }

  if ([client respondsToSelector: @selector(fsnDecorationGeneration)])
    {
      generation = [client fsnDecorationGeneration];
    }

  item = [[FSNIconLoaderItem alloc] initWithClient: client
                                              node: node
                                        generation: generation
                                               key: key];
  [_itemsByKey setObject: item forKey: key];
  entry = [_itemsByClient objectForKey: clientKey(client)];
  if (entry == nil)
    {
      entry = [FSNIconLoaderClientItems new];
      [_itemsByClient setObject: entry forKey: clientKey(client)];
      RELEASE (entry);
    }
  [entry->items addObject: item];
  entry->pending++;
  _pendingCount++;
  if (urgent)
    {
      [item setPromoted];
      [_urgentQueue addObject: item];
    }
  else
    {
      [_bulkQueue addObject: item];
    }
  RELEASE (item);
  [self _startTimerIfNeeded];
}

- (void)cancelClient:(id <FSNDecorationClient>)client
{
  FSNIconLoaderClientItems *entry;

  if (client == nil)
    {
      return;
    }
  entry = [_itemsByClient objectForKey: clientKey(client)];
  if (entry == nil)
    {
      return;
    }
  /* -finishItem: drops the entry with its last pending item. */
  RETAIN (entry);
  for (FSNIconLoaderItem *item in entry->items)
    {
      if ([item isFinished] == NO)
        {
          [self finishItem: item];
        }
    }
  RELEASE (entry);
  [self _stopTimerIfIdle];
}

- (NSUInteger)pendingCount
{
  return _pendingCount;
}

- (void)processNow
{
  [self _processQueue];
}

- (void)_startTimerIfNeeded
{
  if (_timer != nil)
    {
      return;
    }

  _timer = [[NSTimer timerWithTimeInterval: FSN_LOADER_INTERVAL
                                    target: self
                                  selector: @selector(_timerFired:)
                                  userInfo: nil
                                   repeats: YES] retain];

  /* Event tracking (scrolling, dragging) and modal panels run their own
   * run loop modes; without the timer there, decoration would pause
   * mid-scroll, and a disk mounted while an alert was open got a desktop
   * icon without an image until the alert closed. */
  [[NSRunLoop currentRunLoop] addTimer: _timer
                               forMode: NSDefaultRunLoopMode];
  [[NSRunLoop currentRunLoop] addTimer: _timer
                               forMode: NSEventTrackingRunLoopMode];
  [[NSRunLoop currentRunLoop] addTimer: _timer
                               forMode: NSModalPanelRunLoopMode];
}

- (void)_stopTimerIfIdle
{
  if (_pendingCount == 0)
    {
      /* Only finished items are left in the queues. */
      [_urgentQueue removeAllObjects];
      [_bulkQueue removeAllObjects];
      [_timer invalidate];
      DESTROY (_timer);
    }
}

- (void)_timerFired:(NSTimer *)timer
{
  [self _processQueue];
}

/* Process items until the per-fire time budget or item cap is reached.
 * Urgent items always go first.  Stale items (generation bumped) are
 * dropped without invoking the client; finished ones are skipped. */
- (void)_processQueue
{
  NSTimeInterval start = [NSDate timeIntervalSinceReferenceDate];
  NSUInteger processed = 0;

  while (_pendingCount > 0)
    {
      NSMutableArray *queue = ([_urgentQueue count] > 0) ? _urgentQueue : _bulkQueue;
      FSNIconLoaderItem *item = RETAIN ([queue objectAtIndex: 0]);
      id <FSNDecorationClient> client;
      FSNode *node;
      NSInteger generation;
      BOOL worked;

      [queue removeObjectAtIndex: 0];
      if ([item isFinished])
        {
          RELEASE (item);
          continue;
        }

      /* The client is alive while its item is pending: it cancels in
       * -dealloc.  It is held across the call, which may release it. */
      client = RETAIN ([item client]);
      node = RETAIN ([item node]);
      generation = [item generation];
      [self finishItem: item];
      RELEASE (item);

      worked = NO;
      if ([client respondsToSelector: @selector(fsnDecorationGeneration)] == NO
          || [client fsnDecorationGeneration] == generation)
        {
        worked = [client fsnLoaderDecorateNode:node];
        }
      RELEASE (client);
      RELEASE (node);

      /* Only work done counts toward the items of one tick: an icon its
       * view already decorated costs nothing, and counting it made
       * thousands of such items take a tick for every 128. */
      if (worked) {
        processed++;
      }
      if (([NSDate timeIntervalSinceReferenceDate] - start) >= FSN_LOADER_BUDGET
          || processed >= FSN_LOADER_MAX_ITEMS)
        {
          break;
        }
    }

  [self _stopTimerIfIdle];
}

@end
