/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Reading a store another program wrote: the superblock's node count is
 * not needed to find the records (Q-A-0024), and replacing a record by
 * name and code leaves every other record alone (Q-A-0027, Q-A-0028). */

#import "CoreTestSupport.h"
#include "DSParse.inc"
#import "GWDSStore.h"
#import "Testing.h"

int main(void)
{
  @autoreleasepool {
    START_SET("Q-A-0024 the superblock node count is skipped, not used")
    GWDSStore *store = [[[GWDSStore alloc] init] autorelease];
    for (int i = 0; i < 5; i++) {
      [store setIconLocation:NSMakePoint(10 * i, 20)
                     forName:[NSString stringWithFormat:@"f%d.txt", i]];
    }
    DSFile *file = [DSFile fileWithData:[store fileData]];
    PASS([file problem] == nil, "the written store parses")
    NSMutableData *patched = [[[file data] mutableCopy] autorelease];
    /* Block offsets count from byte 4 of the file; the superblock is the
     * root node id, level count, record count, node count, page size. */
    NSUInteger at = 4 + [file superblockOffset] + 12;
    const unsigned char wrong[4] = { 0xde, 0xad, 0xbe, 0xef };
    [patched replaceBytesInRange:NSMakeRange(at, 4) withBytes:wrong];
    GWDSStore *back = [[[GWDSStore alloc] initWithData:patched] autorelease];
    PASS(back != nil && [[back records] count] == 5,
         "a wrong node count does not stop the records being read")
    NSPoint p = NSZeroPoint;
    PASS([back getIconLocation:&p forName:@"f4.txt"] && p.x == 40,
         "and the fields after it are not shifted")
    END_SET("Q-A-0024 the superblock node count is skipped, not used")

    START_SET("Q-A-0028 a replaced record is the one with its name and code")
    GWDSStore *store = [[[GWDSStore alloc] init] autorelease];
    for (int i = 0; i < 300; i++) {
      [store setIconLocation:NSMakePoint(i, i) forName:[NSString stringWithFormat:@"n%03d", i]];
    }
    [store setPlist:@{@"a" : @1} forName:@"n100" code:@"icvp"];
    NSUInteger before = [[store records] count];
    for (int i = 0; i < 300; i++) {
      [store setIconLocation:NSMakePoint(1000 + i, 5)
                     forName:[NSString stringWithFormat:@"n%03d", i]];
    }
    PASS([[store records] count] == before, "replacing every position adds no record")
    NSPoint q = NSZeroPoint;
    PASS([store getIconLocation:&q forName:@"n250"] && q.x == 1250 && q.y == 5,
         "each position is the new one")
    PASS([store plistForName:@"n100" code:@"icvp"] != nil,
         "a record of the same name and another code is kept")
    END_SET("Q-A-0028 a replaced record is the one with its name and code")
  }
  return 0;
}
