/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* How an icon position is stored (S-VIEW-030, Q-A-0030): the centre of the
 * icon in the store's own coordinates, as the 16-byte Iloc record. */

#import "CoreTestSupport.h"
#import "GWDSStore.h"
#import "Testing.h"

static uint32_t Word(const unsigned char *p)
{
  return ((uint32_t)p[0] << 24) | ((uint32_t)p[1] << 16) | ((uint32_t)p[2] << 8) | p[3];
}

int main(void)
{
  @autoreleasepool {
    START_SET("S-VIEW-030 Q-A-0030 a position is the icon centre in an Iloc record")
    GWDSStore *store = [[[GWDSStore alloc] init] autorelease];
    [store setIconLocation:NSMakePoint(300, 200) forName:@"a.txt"];
    NSData *blob = [[store recordForName:@"a.txt" code:@"Iloc"] blob];
    PASS([blob length] == 16, "the record is 16 bytes");
    const unsigned char *bytes = [blob bytes];
    PASS(Word(bytes) == 300 && Word(bytes + 4) == 200,
         "x comes first, then y, each a big-endian 32-bit number, y counted downward");
    PASS(bytes[8] == 0xff && bytes[9] == 0xff && bytes[10] == 0xff && bytes[11] == 0xff &&
             bytes[12] == 0xff && bytes[13] == 0xff && bytes[14] == 0 && bytes[15] == 0,
         "and the rest is the filler other programs write");
    NSPoint point = NSZeroPoint;
    PASS([store getIconLocation:&point forName:@"a.txt"] && point.x == 300 && point.y == 200,
         "reading it back gives the same point, with no flip");
    PASS(![store getIconLocation:&point forName:@"none.txt"], "an item with no record has none");
    [store setIconLocation:NSMakePoint(-12, 7) forName:@"b.txt"];
    PASS([store getIconLocation:&point forName:@"b.txt"] && point.x == -12 && point.y == 7,
         "a negative coordinate keeps its sign");
    END_SET("S-VIEW-030 Q-A-0030 a position is the icon centre in an Iloc record")
  }
  return 0;
}
