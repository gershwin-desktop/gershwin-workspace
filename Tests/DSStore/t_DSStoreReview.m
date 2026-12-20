/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_DSStoreReview - regressions found when the store code was reviewed for
 * reuse in the rewrite. */

#import "DSStore.h"
#import "DSStoreEntry.h"
#import "Testing.h"
#import <Foundation/Foundation.h>
#include <unistd.h>

static NSUInteger compared = 0;

@implementation DSStoreEntry (CountedEquality)
- (BOOL)isEqual:(id)other
{
  compared++;
  return self == other;
}
@end

static NSString *scratchStore(void)
{
  NSString *dir = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"t_dsreview.%d", getpid()]];

  [[NSFileManager defaultManager] createDirectoryAtPath:dir
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  return [dir stringByAppendingPathComponent:@".DS_Store"];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSString *path = scratchStore();

  START_SET("a four-char value outside ASCII survives a save")
  {
    /* Four-char codes are bytes, not text: 0xA5 is a bullet in the old
     * single-byte encoding the codes were typed in. */
    NSString *code = [[[NSString alloc] initWithBytes:"\xA5"
                                                      "abc"
                                               length:4
                                             encoding:NSMacOSRomanStringEncoding] autorelease];
    DSStoreEntry *e = [[[DSStoreEntry alloc] initWithFilename:@"a"
                                                         code:@"vSrn"
                                                         type:@"type"
                                                        value:code] autorelease];
    DSStore *s = [DSStore createStoreAtPath:path withEntries:[NSArray arrayWithObject:e]];
    DSStore *back;
    NSData *raw = [e encode];

    PASS([raw length] == 4 + 2 + 4 + 4 + 4 && memcmp((const char *)[raw bytes] + 14,
                                                     "\xA5"
                                                     "abc",
                                                     4) == 0,
         "the value is encoded as its own four bytes");
    PASS([s save], "store saved");
    back = [DSStore storeWithPath:path];
    PASS_EQUAL([[back entryForFilename:@"a" code:@"vSrn"] value], code,
               "the value reads back unchanged");
  }
  END_SET("a four-char value outside ASCII survives a save")

  START_SET("a negative window origin reads back negative")
  {
    /* top -20, left -30, bottom 400, right 500, big-endian int16. */
    static const unsigned char fwi0[16] = { 0xFF, 0xEC, 0xFF, 0xE2, 0x01, 0x90, 0x01, 0xF4,
                                            'i',  'c',  'n',  'v',  0,    0,    0,    0 };
    DSStoreEntry *e = [[[DSStoreEntry alloc]
        initWithFilename:@"."
                    code:@"fwi0"
                    type:@"blob"
                   value:[NSData dataWithBytes:fwi0 length:sizeof(fwi0)]] autorelease];
    DSStore *s = [DSStore createStoreAtPath:path withEntries:[NSArray arrayWithObject:e]];
    NSRect r = [s windowGeometryRectForDirectory];

    PASS(r.origin.x == -30 && r.origin.y == -20 && r.size.width == 530 && r.size.height == 420,
         "window bounds keep their sign");
    e = [DSStoreEntry windowGeometryEntryForFile:@"."
                                            rect:NSMakeRect(-30, -20, 530, 420)
                                       viewStyle:@"icnv"];
    PASS(memcmp([[e value] bytes], fwi0, 8) == 0, "negative bounds are written signed");
  }
  END_SET("a negative window origin reads back negative")

  START_SET("removing an item's records does not compare every record")
  {
    DSStore *s = [DSStore createStoreAtPath:path withEntries:nil];
    int i;

    for (i = 0; i < 500; i++) {
      [s setEntry:[DSStoreEntry longEntryForFile:@"many"
                                            code:[NSString stringWithFormat:@"c%03d", i]
                                           value:i]];
      [s setEntry:[DSStoreEntry iconLocationEntryForFile:[NSString stringWithFormat:@"f%d", i]
                                                       x:i
                                                       y:i]];
    }
    compared = 0;
    [s removeAllEntriesForFilename:@"many"];
    PASS(compared == 0 && [[s entries] count] == 500, "records dropped without comparing");
    compared = 0;
    [s removeEntriesForFilename:@"f1" codes:[NSSet setWithObject:@"Iloc"]];
    [s removeEntryForFilename:@"f2" code:@"Iloc"];
    PASS(compared == 0 && [[s entries] count] == 498, "single records dropped by identity");
  }
  END_SET("removing an item's records does not compare every record")

  START_SET("a record of a type the store does not know is written back as read")
  {
    NSData *payload = [NSData dataWithBytes:"hello" length:5];
    DSStoreEntry *e = [[[DSStoreEntry alloc] initWithFilename:@"a"
                                                         code:@"zzzz"
                                                         type:@"xyzw"
                                                        value:payload] autorelease];
    DSStore *s = [DSStore createStoreAtPath:path withEntries:[NSArray arrayWithObject:e]];
    DSStore *back;

    PASS([[e encode] length] == [e byteLength], "the record is as long as it counts itself");
    PASS([s save], "store saved");
    back = [DSStore storeWithPath:path];
    PASS_EQUAL([[back entryForFilename:@"a" code:@"zzzz"] value], payload,
               "the bytes read back unchanged");
  }
  END_SET("a record of a type the store does not know is written back as read")

  START_SET("reloading a store frees what it read before")
  {
    DSStore *s = [DSStore createStoreAtPath:path withEntries:nil];
    int before;

    [s setEntry:[DSStoreEntry longEntryForFile:@"a" code:@"c000" value:1]];
    PASS([s save], "store saved");
    GSDebugAllocationActive(YES);
    before = GSDebugAllocationCount([DSBuddyAllocator class]);
    {
      NSAutoreleasePool *pool = [NSAutoreleasePool new];

      [s load];
      [s load];
      [pool release];
    }
    PASS(GSDebugAllocationCount([DSBuddyAllocator class]) <= before + 1,
         "one allocator per store");
    GSDebugAllocationActive(NO);
  }
  END_SET("reloading a store frees what it read before")

  [[NSFileManager defaultManager] removeItemAtPath:[path stringByDeletingLastPathComponent]
                                             error:NULL];
  [arp release];
  return 0;
}
