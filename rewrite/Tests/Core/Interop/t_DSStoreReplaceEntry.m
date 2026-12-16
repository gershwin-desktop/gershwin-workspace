/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_DSStoreReplaceEntry - a record set again takes the place of the one it
 * replaces without being compared with every other record: a folder's icon
 * positions are written one record per item, so a folder of thousands of
 * items compared records millions of times on each save. */

#import "DSStore.h"
#import "DSStoreEntry.h"
#include "DSStoreReference.m"
#import "Testing.h"
#import <Foundation/Foundation.h>

static const int Count = 2000;
static NSUInteger compared = 0;

@implementation DSStoreEntry (CountedEquality)
- (BOOL)isEqual:(id)other
{
  compared++;
  return self == other;
}
@end

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  DSStore *store = [DSStore createStoreAtPath:@"/nonexistent/.DS_Store" withEntries:nil];
  NSArray *entries;
  int i;

  for (i = 0; i < Count; i++) {
    [store setEntry:[DSStoreEntry iconLocationEntryForFile:[NSString stringWithFormat:@"f%d", i]
                                                         x:i
                                                         y:i]];
  }
  compared = 0;
  for (i = 0; i < Count; i++) {
    [store setEntry:[DSStoreEntry iconLocationEntryForFile:[NSString stringWithFormat:@"f%d", i]
                                                         x:i + 1
                                                         y:i + 1]];
  }
  entries = [store entries];
  PASS([entries count] == (NSUInteger)Count, "each item keeps one record");
  PASS([store iconLocationForFilename:@"f7"].x == 8, "the record set last is the one kept");
  PASS(compared < (NSUInteger)Count, "replacing %d records compares records %lu times", Count,
       (unsigned long)compared);

  [arp release];
  return 0;
}
