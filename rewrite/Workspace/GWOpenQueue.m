/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWOpenQueue.h"

const NSTimeInterval GWOpenQueueLimit = 30.0;
const NSTimeInterval GWOpenQueueInterval = 0.2;

GWOpenTargetState GWOpenTargetStateOf(BOOL listed, BOOL alive, NSTimeInterval sinceStart)
{
  if (listed) {
    return GWOpenTargetReady;
  }
  if (!alive) {
    return GWOpenTargetEnded;
  }
  return sinceStart > GWOpenQueueLimit ? GWOpenTargetSilent : GWOpenTargetStarting;
}

NSString *GWOpenQueueGiveUpMessage(NSString *bundle, NSArray *opens, GWOpenTargetState why)
{
  NSMutableArray *targets = [NSMutableArray array];
  for (GWQueuedOpen *open in opens) {
    [targets addObject:[NSString stringWithFormat:@"\"%@\"", open.target]];
  }
  NSString *name = [[bundle lastPathComponent] stringByDeletingPathExtension];
  NSString *reason =
      why == GWOpenTargetEnded
          ? @"it ended before it could be asked"
          : [NSString
                stringWithFormat:@"it did not answer within %.0f s of its start", GWOpenQueueLimit];
  return [NSString stringWithFormat:@"Launch: %@ was not given %@: %@", name,
                                    [targets componentsJoinedByString:@", "], reason];
}

@implementation GWQueuedOpen {
  GWOpenKind _kind;
  NSString *_target;
  NSString *_application;
}

@synthesize kind = _kind, target = _target, application = _application;

+ (instancetype)openOfKind:(GWOpenKind)kind
                    target:(NSString *)target
               application:(NSString *)application
{
  GWQueuedOpen *open = [[self alloc] init];
  open->_kind = kind;
  open->_target = [target copy];
  open->_application = [application copy];
  return open;
}

@end

@implementation GWOpenQueue {
  /* Bundle paths in the order their first file came; the order of the
   * rounds, so an application that waits longest is looked at first. */
  NSMutableArray *_order;
  /* Bundle path -> its files in the order they came. */
  NSMutableDictionary *_queues;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil) {
    _order = [NSMutableArray array];
    _queues = [NSMutableDictionary dictionary];
  }
  return self;
}

- (void)addOpen:(GWQueuedOpen *)open forApplication:(NSString *)bundle
{
  NSMutableArray *queue = [_queues objectForKey:bundle];
  if (queue == nil) {
    queue = [NSMutableArray array];
    [_queues setObject:queue forKey:bundle];
    [_order addObject:bundle];
  }
  [queue addObject:open];
}

- (BOOL)isWaitingForApplication:(NSString *)bundle
{
  return [_queues objectForKey:bundle] != nil;
}

- (BOOL)isEmpty
{
  return [_order count] == 0;
}

- (NSArray *)takeQueueOfApplication:(NSString *)bundle
{
  NSArray *opens = [_queues objectForKey:bundle];
  [_queues removeObjectForKey:bundle];
  [_order removeObject:bundle];
  return opens;
}

- (BOOL)serviceWithState:(GWOpenTargetState (^)(NSString *bundle))state
                 deliver:(void (^)(GWQueuedOpen *open))deliver
                  giveUp:(void (^)(NSString *bundle, NSArray *opens, GWOpenTargetState why))giveUp
{
  /* The applications of this round: one that is added while it runs is
   * looked at in the next. */
  for (NSString *bundle in [_order copy]) {
    GWOpenTargetState now = state(bundle);
    if (now == GWOpenTargetStarting) {
      continue;
    }
    NSArray *opens = [self takeQueueOfApplication:bundle];
    if (now == GWOpenTargetReady) {
      for (GWQueuedOpen *open in opens) {
        deliver(open);
      }
    }
    else {
      giveUp(bundle, opens, now);
    }
  }
  return ![self isEmpty];
}

@end
