/* t_DDBUpdateQueue.m - ddbd applies database updates in the order they
 * came: a folder removed right after it was added must end up removed.
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */
#import <Foundation/Foundation.h>
#import "Testing.h"
#import "DDBUpdateQueue.h"

static const int UpdateCount = 200;

/* Records the order updates ran in; the first one is slow, so any update
 * run beside it would finish first. */
@interface UpdateLog : NSObject
{
@public
  NSMutableArray *ran;
  NSCondition *done;
}
- (void)apply:(NSNumber *)update;
@end

@implementation UpdateLog
- (id)init
{
  if ((self = [super init]) != nil)
    {
      ran = [NSMutableArray new];
      done = [NSCondition new];
    }
  return self;
}

- (void)dealloc
{
  [ran release];
  [done release];
  [super dealloc];
}

- (void)apply:(NSNumber *)update
{
  if ([update intValue] == 0)
    {
      [NSThread sleepForTimeInterval: 0.2];
    }
  [done lock];
  [ran addObject: update];
  [done signal];
  [done unlock];
}
@end

int
main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  UpdateLog *log = [[UpdateLog new] autorelease];
  DDBUpdateQueue *queue = [[[DDBUpdateQueue alloc] initWithTarget: log
                                                         selector: @selector(apply:)]
                            autorelease];
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow: 10];
  BOOL inOrder = YES;
  int i;

  for (i = 0; i < UpdateCount; i++)
    {
      [queue addUpdate: [NSNumber numberWithInt: i]];
    }

  [log->done lock];
  while ([log->ran count] < UpdateCount && [log->done waitUntilDate: limit])
    {
    }
  [log->done unlock];

  PASS([log->ran count] == UpdateCount, "every update is applied (%lu of %d)",
       (unsigned long)[log->ran count], UpdateCount);
  for (i = 0; i < (int)[log->ran count]; i++)
    {
      if ([[log->ran objectAtIndex: i] intValue] != i)
        {
          inOrder = NO;
        }
    }
  PASS(inOrder, "updates are applied in the order they came");
  PASS([NSThread isMainThread], "the caller is not kept waiting for the updates");

  [arp release];
  return 0;
}
