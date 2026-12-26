/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWDiskImageOpen.h"
#import "GWAppDelegate.h"
#import "GWClassicOpen.h"
#import "GWLauncher.h"
#import "GWCommandTable.h"
#import "GWLocalization.h"
#import "GWOperations.h"
#import "GWOperationsQuestion.h"
#import <GWPlatform/GWPlatform.h>

static GWDiskImageAttacher *attacher;
/* Images and archives being attached: a second open of one waits for the
 * first. */
static NSMutableSet *attaching;

static void MakeAttacher(void)
{
  if (attacher == nil) {
    attacher = [[GWDiskImageAttacher alloc] init];
    attaching = [NSMutableSet set];
  }
}

static void OpenMountPoint(NSString *mountPoint)
{
  id delegate = [NSApp delegate];
  if ([delegate respondsToSelector:@selector(openFolderAtPath:newBrowser:)]) {
    [(GWAppDelegate *)delegate openFolderAtPath:mountPoint newBrowser:NO];
  }
}

BOOL GWIsExtractableItem(GWItem *item)
{
  return item != nil && item.kind == GWItemKindFile && GWIsArchivePath(item.path);
}

BOOL GWOpenArchiveItem(GWItem *item)
{
  if (!GWIsExtractableItem(item)) {
    return NO;
  }
  [GWOperations extractPaths:@[ item.path ]];
  return YES;
}

BOOL GWIsMountableArchivePath(NSString *path)
{
  /* A compressed file holds no folder to show. */
  return GWArchiveKindOfPath(path) == GWArchiveKindArchive;
}

void GWMountArchiveAtPath(NSString *path)
{
  MakeAttacher();
  if (path == nil || [attaching containsObject:path]) {
    return;
  }
  [attaching addObject:path];
  [attacher attachArchive:path
                    named:GWArchiveFolderName(path)
               completion:^(NSString *mountPoint, NSString *message) {
                 [attaching removeObject:path];
                 if (mountPoint == nil) {
                   [GWOperationsQuestion
                       tellTitle:[NSString stringWithFormat:GWLocalized(
                                                                @"The archive \u201c%@\u201d could "
                                                                @"not be mounted.",
                                                                @"alert title"),
                                                            [path lastPathComponent]]
                            text:message ?: @""];
                   return;
                 }
                 OpenMountPoint(mountPoint);
               }];
}

BOOL GWOpenDiskImageItem(GWItem *item)
{
  /* An image only the classic environment can read is its to mount. */
  if (item.kind == GWItemKindFile && GWIsClassicDiskImage(item.path) &&
      GWClassicApplication() != nil) {
    [GWLauncher openFile:item.path];
    return YES;
  }
  if (item.kind != GWItemKindFile || !GWIsAttachableImagePath(item.path)) {
    return NO;
  }
  MakeAttacher();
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
                     tellTitle:[NSString
                                   stringWithFormat:GWLocalized(
                                                        @"The disk image \u201c%@\u201d could "
                                                        @"not be opened.",
                                                        @"alert title"),
                                                    [image lastPathComponent]]
                          text:message ?: @""];
                 return;
               }
               OpenMountPoint(mountPoint);
             }];
  return YES;
}

NSArray *GWArchiveMenuPaths(NSArray *items, NSString *firstName)
{
  GWItem *only = [items count] == 1 ? [items firstObject] : nil;
  if (GWIsExtractableItem(only)) {
    /* An archive is not compressed again from its menu, as before. */
    return GWIsMountableArchivePath(only.path) ? @[ @"File > Extract", @"File > Mount" ]
                                               : @[ @"File > Extract" ];
  }
  return @[ [GWCommandTable compressTitleForCount:[items count] firstName:firstName] ];
}
