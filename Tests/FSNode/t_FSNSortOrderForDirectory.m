/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* View > Sort By stores the order in the folder itself; the next listing of
 * that folder must use it, and a folder the user cannot write keeps the
 * default rather than failing silently later. */

/* FSNodeRep.h uses AppKit types without importing AppKit. */
#import <AppKit/AppKit.h>

#import "FSNodeRep.h"
#import "Testing.h"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  FSNodeRep *rep = [FSNodeRep sharedInstance];
  NSString *dir = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"t_sort_%d", (int)getpid()]];

  [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
  [rep setDefaultSortOrder:FSNInfoNameType];

  PASS([rep sortOrderForDirectory:dir] == FSNInfoNameType,
       "a folder without its own order uses the default");
  PASS([rep setSortOrder:FSNInfoSizeType forDirectory:dir], "the order is stored");
  PASS([rep sortOrderForDirectory:dir] == FSNInfoSizeType, "the stored order is read back");
  PASS(sel_isEqual([rep compareSelectorForDirectory:dir], @selector(compareAccordingToSize:)),
       "listings of the folder compare by size");

  [fm setAttributes:[NSDictionary dictionaryWithObject:[NSNumber numberWithInt:0555]
                                                forKey:NSFilePosixPermissions]
       ofItemAtPath:dir
              error:NULL];
  if (geteuid() != 0) {
    PASS(![rep setSortOrder:FSNInfoKindType forDirectory:dir],
         "a read-only folder keeps its order");
  }

  [fm setAttributes:[NSDictionary dictionaryWithObject:[NSNumber numberWithInt:0755]
                                                forKey:NSFilePosixPermissions]
       ofItemAtPath:dir
              error:NULL];
  [fm removeItemAtPath:dir error:NULL];
  [arp release];
  return 0;
}
