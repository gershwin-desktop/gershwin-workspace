/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

/* Files that only carry Finder metadata must never show up as items, or a
 * folder with a custom icon would list a stray "Icon" file. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "FSNodeRep.h"

int
main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  PASS([FSNodeRep isInternalMetadataName: @".DS_Store"], "a .DS_Store is internal");
  PASS([FSNodeRep isInternalMetadataName: @"._file"], "an AppleDouble sidecar is internal");
  PASS([FSNodeRep isInternalMetadataName: @"Icon\r"],
       "the Icon\\r file holding a folder's custom icon is internal");
  PASS([FSNodeRep isInternalMetadataName:@".gwsort"], "the folder's sort order file is internal");
  PASS(![FSNodeRep isInternalMetadataName: @"Icon"], "a plain Icon file is not");
  PASS(![FSNodeRep isInternalMetadataName: @"Icons"], "Icons is not");

  /* A .DS_Store is saved through a temporary file next to it, which the
   * folder's watcher reports as created and then deleted. */
  PASS([FSNodeRep isInternalMetadataName:@".DS_StoreAx1AKm"],
       "the temporary file a .DS_Store is saved through is internal");
  PASS(![FSNodeRep isInternalMetadataName:@".DS_Store copy"], "a longer name is not");

  NSArray *store = [NSArray arrayWithObjects:@".DS_Store", @".DS_StoreAx1AKm", nil];
  NSArray *item = [NSArray arrayWithObjects:@".DS_Store", @"Notes", nil];

  PASS([FSNodeRep namesAreAllInternalMetadata:store],
       "a change to a folder's .DS_Store only concerns its metadata");
  PASS(![FSNodeRep namesAreAllInternalMetadata:item], "a change that names an item does not");
  PASS(![FSNodeRep namesAreAllInternalMetadata:nil], "a change that names nothing does not");
  PASS(![FSNodeRep namesAreAllInternalMetadata:[NSArray array]], "nor does one with no names");

  [arp release];
  return 0;
}
