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

  [[NSFileManager defaultManager] removeItemAtPath:[path stringByDeletingLastPathComponent]
                                             error:NULL];
  [arp release];
  return 0;
}
