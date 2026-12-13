/* DDBUpdateQueue.m
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "DDBUpdateQueue.h"

@implementation DDBUpdateQueue

- (id)initWithTarget:(id)target selector:(SEL)selector
{
  self = [super init];

  if (self != nil)
    {
      _target = [target retain];
      _selector = selector;
      _updates = [NSMutableArray new];
      _condition = [NSCondition new];
      [NSThread detachNewThreadSelector: @selector(applyUpdates)
                               toTarget: self
                             withObject: nil];
    }

  return self;
}

- (void)dealloc
{
  [_target release];
  [_updates release];
  [_condition release];
  [super dealloc];
}

- (void)addUpdate:(id)update
{
  [_condition lock];
  [_updates addObject: update];
  [_condition signal];
  [_condition unlock];
}

/* The one thread that applies updates: one applied beside another could
 * finish first, and a folder removed after it was added would stay. */
- (void)applyUpdates
{
  while (YES)
    {
      NSAutoreleasePool *pool = [NSAutoreleasePool new];
      id update;

      [_condition lock];
      while ([_updates count] == 0)
        {
          [_condition wait];
        }
      update = [[_updates objectAtIndex: 0] retain];
      [_updates removeObjectAtIndex: 0];
      [_condition unlock];

      [_target performSelector: _selector withObject: update];
      [update release];
      [pool release];
    }
}

@end
