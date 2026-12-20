/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The store file the app writes: records round trip, foreign records are
 * carried byte for byte, and the layout follows Finder's (Q-A-0017 to
 * Q-A-0023), checked with the contract suite's reader. */

#import "CoreTestSupport.h"
#import "GWDSStore.h"
#import "Testing.h"
#include "DSParse.inc"

static GWDSStore *StoreWithIcons(NSUInteger count)
{
  GWDSStore *store = [[[GWDSStore alloc] init] autorelease];
  for (NSUInteger i = 0; i < count; i++) {
    [store setIconLocation:NSMakePoint(10 * i, 20) forName:[NSString stringWithFormat:@"f%03lu.txt", (unsigned long)i]];
  }
  return store;
}

static NSUInteger Pow2(NSUInteger n)
{
  NSUInteger s = 256;
  while (s < n) {
    s <<= 1;
  }
  return s;
}

static BOOL NodesSized(DSFile *f)
{
  for (NSUInteger i = 0; i < [[f nodeSizes] count]; i++) {
    if ([[[f nodeSizes] objectAtIndex:i] unsignedIntegerValue] !=
        Pow2([[[f nodeContentSizes] objectAtIndex:i] unsignedIntegerValue])) {
      return NO;
    }
  }
  return YES;
}

int main(void)
{
  @autoreleasepool {
    START_SET("small store")
    GWDSStore *store = StoreWithIcons(5);
    DSFile *f = [DSFile fileWithData:[store fileData]];
    PASS([f problem] == nil, "the written store parses (%s)", [[f problem] UTF8String])
    PASS([[f records] count] == 5 && [f recordCountWord] == 5, "five records")
    PASS([f rootBlockOffset] == 0x1000 && [f rootBlockSize] == 0x800, "Q-A-0017 root block at 0x1000, 2 KiB")
    PASS([f superblockOffset] == 0x40 && [f superblockSize] == 32, "Q-A-0018 superblock at 0x40")
    PASS([f depth] == 1 && [f levels] == 0, "Q-A-0021 a leaf-only tree has level count 0")
    PASS(NodesSized(f) && [[[f nodeSizes] objectAtIndex:0] unsignedIntegerValue] < 8192,
         "Q-A-0020 the node is sized to its content")
    GWDSStore *back = [[[GWDSStore alloc] initWithData:[store fileData]] autorelease];
    NSPoint p = NSZeroPoint;
    PASS([back getIconLocation:&p forName:@"f003.txt"] && p.x == 30 && p.y == 20, "a position reads back")
    END_SET("small store")

    START_SET("strings")
    GWDSStore *strings = [[[GWDSStore alloc] init] autorelease];
    [strings setString:@"Quarterly \u00e9" forName:@"a.txt" code:@"cmmt"];
    GWDSRecord *raw = [strings recordForName:@"a.txt" code:@"cmmt"];
    const unsigned char *rb = [raw.value bytes];
    PASS([raw.type isEqual:@"ustr"] && [raw.value length] == 4 + 11 * 2 && rb[3] == 11,
         "a string is a ustr: the count of UTF-16 units, then the units")
    GWDSStore *read = [[[GWDSStore alloc] initWithData:[strings fileData]] autorelease];
    PASS_EQUAL([read stringForName:@"a.txt" code:@"cmmt"], @"Quarterly \u00e9", "and reads back")
    [strings setTypeCode:@"icnv" forName:@"a.txt" code:@"vstl"];
    PASS([strings stringForName:@"a.txt" code:@"vstl"] == nil, "another type is no string")
    NSData *cut = [NSData dataWithBytes:"\0\0\0\x09" "ab" length:6];
    [strings setRecord:[[[GWDSRecord alloc] initWithName:@"b" code:@"cmmt" type:@"ustr"
                                                   value:cut] autorelease]];
    PASS([strings stringForName:@"b" code:@"cmmt"] == nil, "a count past the value is no string")
    END_SET("strings")

    START_SET("S-VIEW-037 a position record is patched in place")
    GWDSStore *patched = [[[GWDSStore alloc] init] autorelease];
    /* An 8-byte position, six flag bytes, two more and four bytes a
     * foreign program keeps after them. */
    unsigned char old[20] = {0, 0, 0, 10, 0, 0, 0, 20, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0, 0,
                             'T',  'A',  'I',  'L'};
    NSMutableData *value = [NSMutableData dataWithBytes:"\0\0\0\x14" length:4];
    [value appendBytes:old length:20];
    [patched setRecord:[[[GWDSRecord alloc] initWithName:@"a.txt" code:@"Iloc" type:@"blob"
                                                   value:value] autorelease]];
    [patched setIconLocation:NSMakePoint(300, 400) forName:@"a.txt"];
    NSData *blob = [[patched recordForName:@"a.txt" code:@"Iloc"] blob];
    PASS([blob length] == 20 && memcmp((const char *)[blob bytes] + 16, "TAIL", 4) == 0,
         "the trailing bytes another program wrote stay")
    NSPoint at = NSZeroPoint;
    PASS([patched getIconLocation:&at forName:@"a.txt"] && at.x == 300 && at.y == 400,
         "and the position is the new one")
    END_SET("S-VIEW-037 a position record is patched in place")

    START_SET("deep stores")
    DSFile *f = [DSFile fileWithData:[StoreWithIcons(150) fileData]];
    PASS([f problem] == nil && [f depth] >= 2 && [f levels] == [f depth] - 1, "150 items: an internal level")
    PASS([f rightmostChildrenAreInNextWord] && [f recordsSorted] && [[f records] count] == 150,
         "Q-A-0022 rightmost child in the next word, records sorted and complete")
    PASS([[f nodeSizes] count] == [f nodeCountWord] && NodesSized(f), "node count and sizes")
    f = [DSFile fileWithData:[StoreWithIcons(6500) fileData]];
    PASS([f problem] == nil && [f depth] >= 3 && [f levels] == [f depth] - 1,
         "6500 items: three levels (depth %lu)", (unsigned long)[f depth])
    PASS([[f records] count] == 6500 && [f recordsSorted], "every record once, in order")
    GWDSStore *back = [[[GWDSStore alloc] initWithData:[f data]] autorelease];
    PASS([[back records] count] == 6500, "the app reads its deep store back")
    END_SET("deep stores")

    START_SET("carrying foreign records")
    NSMutableString *big = [NSMutableString string];
    for (int i = 0; i < 3000; i++) {
      [big appendString:@"x"];
    }
    NSData *r1 = [DSFile rawRecordNamed:@"a.txt" code:@"zzzq" type:@"blob"
                                  value:[DSFile blobValue:[NSData dataWithBytes:"\1\2\3" length:3]]];
    NSData *r2 = [DSFile rawRecordNamed:@"b.txt" code:@"cmmt" type:@"ustr" value:[DSFile ustrValue:big]];
    NSData *crafted = [DSFile storeWithRawRecords:[NSArray arrayWithObjects:r1, r2, nil]];
    GWDSStore *store = [[[GWDSStore alloc] initWithData:crafted] autorelease];
    PASS(store != nil && [[store records] count] == 2, "a store written elsewhere is read")
    [store setIconLocation:NSMakePoint(5, 6) forName:@"a.txt"];
    [store setPlist:[NSDictionary dictionaryWithObject:@"none" forKey:@"arrangeBy"] forName:@"." code:@"icvp"];
    DSFile *f = [DSFile fileWithData:[store fileData]];
    PASS([f problem] == nil && [[f records] count] == 4, "the store with ours added parses")
    PASS([[[f recordNamed:@"a.txt" code:@"zzzq"] raw] isEqual:r1], "Q-A-0031 an unknown record is kept byte for byte")
    PASS([[[f recordNamed:@"b.txt" code:@"cmmt"] raw] isEqual:r2], "Q-A-0023 an oversized record survives")
    GWDSStore *back = [[[GWDSStore alloc] initWithData:[f data]] autorelease];
    PASS([[[back plistForName:@"." code:@"icvp"] objectForKey:@"arrangeBy"] isEqual:@"none"],
         "a property list record reads back")
    PASS([[[GWDSStore alloc] initWithData:[@"garbage" dataUsingEncoding:NSUTF8StringEncoding]] autorelease] == nil,
         "a file that is no store is refused")
    END_SET("carrying foreign records")
  }
  return 0;
}
