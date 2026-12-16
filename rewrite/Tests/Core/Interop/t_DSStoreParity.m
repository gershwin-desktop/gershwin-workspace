/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_DSStoreParity - the two store engines in GWCore agree on every store
 * a Finder wrote in the fixtures: the reused one (DSStore) and the one the
 * views use (GWDSStore).  Each reads what the other writes, so a store
 * passes between them unchanged (T-041). */

#import "DSStore.h"
#import "DSStoreEntry.h"
#include "DSStoreReference.m"
#import "GWDSStore.h"
#import "InteropTestSupport.h"
#import "Testing.h"
#import <Foundation/Foundation.h>

/* name, code, type and value bytes of a reused entry, as GWDSRecord holds them. */
static NSString *keyOfEntry(DSStoreEntry *e)
{
  NSData *all = [e encode];
  NSUInteger skip = 4 + 2 * [[e filename] length] + 8;
  NSData *value =
      [all length] >= skip ? [all subdataWithRange:NSMakeRange(skip, [all length] - skip)] : nil;

  return [NSString stringWithFormat:@"%@|%@|%@|%@", [e filename], [e code], [e type], value];
}

static NSString *keyOfRecord(GWDSRecord *r)
{
  return [NSString stringWithFormat:@"%@|%@|%@|%@", [r name], [r code], [r type], [r value]];
}

static NSSet *keysOfStore(DSStore *s)
{
  NSMutableSet *keys = [NSMutableSet set];

  for (DSStoreEntry *e in [s entries]) {
    [keys addObject:keyOfEntry(e)];
  }
  return keys;
}

static NSSet *keysOfGWStore(GWDSStore *s)
{
  NSMutableSet *keys = [NSMutableSet set];

  for (GWDSRecord *r in [s records]) {
    [keys addObject:keyOfRecord(r)];
  }
  return keys;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSMutableArray *paths = [NSMutableArray array];
  NSString *scratch = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"t_dsparity.%d", getpid()]];
  NSString *copyPath = [scratch stringByAppendingPathComponent:@".DS_Store"];
  NSDirectoryEnumerator *walk = [fm enumeratorAtPath:FINDER106];
  NSString *rel;

  while ((rel = [walk nextObject]) != nil) {
    if ([rel hasSuffix:@"DS_Store"]) {
      [paths addObject:[FINDER106 stringByAppendingPathComponent:rel]];
    }
  }
  [paths addObject:@"../../../../Tests/FileViewer/ds_icon.DS_Store"];
  [paths addObject:@"../../../../Tests/FileViewer/ds_viewlist.DS_Store"];
  [fm createDirectoryAtPath:scratch withIntermediateDirectories:YES attributes:nil error:NULL];

  PASS([paths count] >= 20, "the Finder stores are found");
  for (NSString *path in paths) {
    NSAutoreleasePool *inner = [NSAutoreleasePool new];
    NSString *what = [path lastPathComponent];
    DSStore *reused = [DSStore storeWithPath:path];
    GWDSStore *own = [GWDSStore storeAtPath:path];
    NSSet *keys = keysOfStore(reused);
    GWDSStore *ownBack;
    DSStore *reusedBack;

    PASS(own != nil && [keys count] > 0 && [keys isEqual:keysOfGWStore(own)],
         "%s: both read the same records", [what UTF8String]);
    ownBack = [[[GWDSStore alloc] initWithData:[own fileData]] autorelease];
    PASS([keysOfGWStore(ownBack) isEqual:keysOfGWStore(own)], "%s: GWDSStore round trip",
         [what UTF8String]);
    [own writeToPath:copyPath];
    reusedBack = [DSStore storeWithPath:copyPath];
    PASS([keysOfStore(reusedBack) isEqual:keys], "%s: DSStore reads what GWDSStore wrote",
         [what UTF8String]);
    [reusedBack setEntry:[DSStoreEntry iconLocationEntryForFile:@"zz-new" x:5 y:6]];
    [reusedBack save];
    ownBack = [GWDSStore storeAtPath:copyPath];
    PASS([ownBack recordForName:@"zz-new" code:@"Iloc"] != nil &&
             [keysOfGWStore(ownBack) count] == [keys count] + 1,
         "%s: GWDSStore reads what DSStore wrote", [what UTF8String]);
    [inner release];
  }
  [fm removeItemAtPath:scratch error:NULL];
  [arp release];
  return 0;
}
