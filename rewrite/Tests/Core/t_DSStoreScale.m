/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* Writing a folder's icon positions sets one record per item.  The store
 * finds the record of an item and the place for a new one by searching its
 * sorted records, so ten thousand sets cost a fraction of a second, not
 * minutes (Q-A-0027, S-CORE-DSSTORE-SCALE). */

#import "CoreTestSupport.h"
#import "GWDSStore.h"
#import "Testing.h"

static const NSUInteger Count = 10000;

int main(void)
{
  @autoreleasepool {
    START_SET("many records")
    GWDSStore *store = [[[GWDSStore alloc] init] autorelease];
    NSDate *start = [NSDate date];
    for (NSUInteger i = 0; i < Count; i++) {
      /* Descending names put every new record at the front, the worst case
       * for a store that keeps its records in order. */
      NSString *name = [NSString stringWithFormat:@"Item %05lu", (unsigned long)(Count - i)];
      [store setIconLocation:NSMakePoint(i, 1) forName:name];
    }
    for (NSUInteger i = 0; i < Count; i++) {
      NSString *name = [NSString stringWithFormat:@"Item %05lu", (unsigned long)(i + 1)];
      [store setIconLocation:NSMakePoint(i, 2) forName:name];
    }
    NSTimeInterval seconds = -[start timeIntervalSinceNow];
    PASS([[store records] count] == Count, "setting an entry again replaces it")
    NSPoint p = NSZeroPoint;
    PASS([store getIconLocation:&p forName:@"Item 00042"] && p.x == 41 && p.y == 2,
         "the replaced position is the one read back")
    NSArray *records = [store records];
    BOOL sorted = YES;
    for (NSUInteger i = 1; i < [records count]; i++) {
      if ([[(GWDSRecord *)[records objectAtIndex:i - 1] name]
              caseInsensitiveCompare:[(GWDSRecord *)[records objectAtIndex:i] name]] !=
          NSOrderedAscending) {
        sorted = NO;
      }
    }
    PASS(sorted, "the records stay in the order the file needs")
    PASS(seconds < 5.0, "20000 sets take under 5 seconds (took %.2f)", seconds)
    END_SET("many records")
  }
  return 0;
}
