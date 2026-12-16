/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_DSStoreBackgroundPicture - a folder's background picture is kept
 * either as the path Workspace writes (a ustr "pict" record) or as the
 * alias record a native store holds (a blob "pict" record).  The store
 * hands out each as what it is: the path as a path, the alias record as
 * its bytes for FSNAlias to resolve, never one in place of the other. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "DSStore.h"
#import "DSStoreEntry.h"
#include "DSStoreReference.m"

#include <unistd.h>

static DSStore *reloaded(DSStore *s, NSString *path)
{
  if ([s save] == NO) {
    return nil;
  }
  s = [DSStore storeWithPath:path];
  return [s load] ? s : nil;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSString *path = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"t_bgpict_%d", getpid()]];
  const char bytes[] = "alias record bytes";
  NSData *alias = [NSData dataWithBytes:bytes length:sizeof(bytes)];
  DSStore *s;

  s = [DSStore createStoreAtPath:path withEntries:nil];
  [s setBackgroundImagePathForDirectory:@"/pics/sea.png"];
  s = reloaded(s, path);
  PASS_EQUAL([s backgroundImagePathForDirectory], @"/pics/sea.png",
             "the path Workspace keeps is read back");
  PASS([s backgroundImageAliasForDirectory] == nil, "a kept path is no alias record");

  s = [DSStore createStoreAtPath:path withEntries:nil];
  [s setEntry:[[[DSStoreEntry alloc] initWithFilename:@"."
                                                 code:@"pict"
                                                 type:@"blob"
                                                value:alias] autorelease]];
  s = reloaded(s, path);
  PASS_EQUAL([s backgroundImageAliasForDirectory], alias,
             "a native store's alias record is handed out as it is");
  PASS([s backgroundImagePathForDirectory] == nil,
       "an alias record is not passed off as a path");

  [[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
  [arp release];
  return 0;
}
