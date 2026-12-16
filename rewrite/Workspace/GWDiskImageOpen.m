/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWDiskImageOpen.h"
#import "GWAppDelegate.h"
#import "GWOperationsQuestion.h"
#import <GWPlatform/GWPlatform.h>

BOOL GWOpenDiskImageItem(GWItem *item)
{
  if (item.kind != GWItemKindFile || !GWIsAttachableImagePath(item.path)) {
    return NO;
  }
  static GWDiskImageAttacher *attacher;
  /* Images being attached: a second open of one waits for the first. */
  static NSMutableSet *attaching;
  if (attacher == nil) {
    attacher = [[GWDiskImageAttacher alloc] initWithSystem:GWCurrentSystem()];
    attaching = [NSMutableSet set];
  }
  NSString *image = item.path;
  if ([attaching containsObject:image]) {
    return YES;
  }
  [attaching addObject:image];
  [attacher attachImage:image
             completion:^(NSString *mountPoint, NSString *message) {
               [attaching removeObject:image];
               if (mountPoint == nil) {
                 /* Alerts are queued, never run from this performer. */
                 [GWOperationsQuestion
                     tellTitle:[NSString stringWithFormat:@"The disk image “%@” could "
                                                          @"not be opened.",
                                                          [image lastPathComponent]]
                          text:message ?: @""];
                 return;
               }
               id delegate = [NSApp delegate];
               if ([delegate respondsToSelector:@selector(openFolderAtPath:newBrowser:)]) {
                 [(GWAppDelegate *)delegate openFolderAtPath:mountPoint newBrowser:NO];
               }
             }];
  return YES;
}
