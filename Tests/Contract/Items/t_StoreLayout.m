/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_StoreLayout.m - the byte layout of the per-folder store file the
 * application writes, checked against what a Finder-written store looks
 * like (Q-A-0017 .. Q-A-0022).  The application writes a store for every
 * icon-view folder it opens, so a fixture folder opened and closed is
 * enough; the file is then parsed by DSParse. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "WTPClient.h"
#import "ItemsSupport.h"
#import "DSParse.h"
#include "DSParse.inc"

static DSFile *storeAfterCleanUp(WTPClient *client, NSString *root)
{
  NSString *path = [root stringByAppendingPathComponent: @".DS_Store"];
  NSNumber *win = ItemsOpen(client, root);

  ItemsCleanUp(client);
  ITEMS_WAIT([[NSFileManager defaultManager] fileExistsAtPath: path], 5.0);
  ItemsClose(client, win);
  usleep(300000);
  return [DSFile fileAtPath: path];
}

static NSUInteger pow2AtLeast(NSUInteger n, NSUInteger min)
{
  NSUInteger s = min;

  while (s < n)
    {
      s <<= 1;
    }
  return s;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("Items: store layout")
    NSString *refDir = ItemsRefDir();
    DSFile *ref = [DSFile fileAtPath: [refDir stringByAppendingPathComponent: @"E3-icon-size-96.parent.DS_Store"]];
    DSFile *refDeep = [DSFile fileAtPath: [refDir stringByAppendingPathComponent: @"E12-background.parent.DS_Store"]];
    NSString *small, *big, *huge;
    DSFile *s, *b, *h;
    NSUInteger i;
    BOOL sized = YES;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }

    small = ItemsTempRoot(@"store-small");
    ItemsMakeFiles(small, 5);
    s = storeAfterCleanUp(client, small);
    PASS(s != nil && [s problem] == nil, "the store of an opened folder parses (%s)", WTPStr([s problem]))
    PASS([[s records] count] > 0 && [[s records] count] == [s recordCountWord],
         "the superblock record count matches the records found")

    /* Q-A-0017 */
    PASS([s rootBlockOffset] == 0x1000 && [s rootBlockSize] == 0x800,
         "Q-A-0017 the allocator root block sits at 0x1000 and is 2048 bytes")
    if (ref != nil && [ref problem] == nil)
      {
        PASS([ref rootBlockOffset] == [s rootBlockOffset], "Q-A-0017 same root offset as the Finder reference")
      }

    /* Q-A-0018 */
    PASS([s superblockOffset] == 0x40 && [s superblockSize] == 32,
         "Q-A-0018 the first allocation (the tree superblock) lands at 0x40")
    if (ref != nil)
      {
        PASS([ref superblockOffset] == [s superblockOffset], "Q-A-0018 same superblock offset as the Finder reference")
      }

    /* Q-A-0019 */
    if (ref != nil && [ref headerTail] != nil)
      {
        PASS([[s headerTail] isEqual: [ref headerTail]],
             "Q-A-0019 the header trailer equals the Finder reference (%s)", WTPStr([s headerTail]))
      }
    else
      {
        PASS([[s headerTail] length] == 16, "Q-A-0019 the header trailer is 16 bytes (no reference file found)")
      }

    /* Q-A-0020 */
    for (i = 0; i < [[s nodeSizes] count]; i++)
      {
        NSUInteger size = [[[s nodeSizes] objectAtIndex: i] unsignedIntegerValue];
        NSUInteger used = [[[s nodeContentSizes] objectAtIndex: i] unsignedIntegerValue];

        if (size != pow2AtLeast(used, 256))
          {
            sized = NO;
          }
      }
    PASS(sized, "Q-A-0020 a node is sized to its content (rounded to a power of two, at least 256): %s for %s",
         WTPStr([s nodeSizes]), WTPStr([s nodeContentSizes]))
    PASS([[[s nodeSizes] objectAtIndex: 0] unsignedIntegerValue] < 8192, "Q-A-0020 a small tree is not padded to 8 KiB")

    /* Q-A-0021 */
    PASS([s depth] == 1 && [s levels] == 0, "Q-A-0021 a leaf-only tree records level count 0 (depth %lu, levels %u)",
         (unsigned long)[s depth], [s levels])

    big = ItemsTempRoot(@"store-big");
    ItemsMakeFiles(big, 150);
    b = storeAfterCleanUp(client, big);
    PASS(b != nil && [b problem] == nil && [b depth] >= 2, "a 150 item folder gives a store with an internal level (%s)", WTPStr([b problem]))
    PASS([b levels] == [b depth] - 1, "Q-A-0021 level count is depth minus one (%u for depth %lu)",
         [b levels], (unsigned long)[b depth])
    if (refDeep != nil && [refDeep problem] == nil && [refDeep depth] >= 2)
      {
        PASS([refDeep levels] == [refDeep depth] - 1, "Q-A-0021 the Finder reference follows the same rule")
      }

    /* Q-A-0022: internal nodes keep the rightmost child in the next-node word, each pivot
     * record preceded by its left child; a parse that finds every record once, in sorted
     * order, with the superblock's counts, shows exactly that layout. */
    PASS([b internalNodeCount] >= 1 && [b rightmostChildrenAreInNextWord],
         "Q-A-0022 an internal node keeps its rightmost child in its next-node word")
    PASS([[b records] count] == [b recordCountWord] && [b recordsSorted],
         "Q-A-0022 the in-order walk yields every record once, sorted (%lu of %u)",
         (unsigned long)[[b records] count], [b recordCountWord])
    PASS([[b nodeSizes] count] == [b nodeCountWord], "Q-A-0022 the superblock node count matches (%u)", [b nodeCountWord])
    if (refDeep != nil && [refDeep problem] == nil)
      {
        PASS([[refDeep records] count] == [refDeep recordCountWord] && [refDeep recordsSorted],
             "Q-A-0022 the parser reads the Finder reference with the same layout rules")
      }
    sized = YES;
    for (i = 0; i < [[b nodeSizes] count]; i++)
      {
        if ([[[b nodeSizes] objectAtIndex: i] unsignedIntegerValue] !=
            pow2AtLeast([[[b nodeContentSizes] objectAtIndex: i] unsignedIntegerValue], 256))
          {
            sized = NO;
          }
      }
    PASS(sized, "Q-A-0020 nodes of a multi-node tree are sized to content too: %s", WTPStr([b nodeSizes]))

    /* A third level needs several thousand items. */
    huge = ItemsTempRoot(@"store-huge");
    ItemsMakeFiles(huge, 6500);
    h = storeAfterCleanUp(client, huge);
    PASS(h != nil && [h problem] == nil && [h depth] >= 3, "a 6500 item folder gives a three level store (%s, depth %lu)",
         WTPStr([h problem]), (unsigned long)[h depth])
    PASS([h levels] == [h depth] - 1, "Q-A-0021 level count is depth minus one for a three level tree (%u)", [h levels])
    PASS([[h records] count] == [h recordCountWord] && [h recordsSorted],
         "Q-A-0022 a three level tree walks in order with every record once")

    [[NSFileManager defaultManager] removeItemAtPath: small error: NULL];
    [[NSFileManager defaultManager] removeItemAtPath: big error: NULL];
    [[NSFileManager defaultManager] removeItemAtPath: huge error: NULL];
  END_SET("Items: store layout")

  [pool release];
  return 0;
}
