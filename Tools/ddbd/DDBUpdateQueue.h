/* DDBUpdateQueue.h
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* Applies updates one at a time, in the order they were added, on a
 * thread of its own, so that the caller is not kept waiting. */
@interface DDBUpdateQueue : NSObject
{
  id _target;
  SEL _selector;
  NSMutableArray *_updates;
  NSCondition *_condition;
}

/* Each update is applied by sending selector to target with the update as
 * its argument. The queue lives as long as the process. */
- (id)initWithTarget:(id)target selector:(SEL)selector;

- (void)addUpdate:(id)update;

@end
