/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* A disk on the desktop: the root or a mounted volume, named by its label
 * and drawn with a disk's picture (S-DESK-016, S-DESK-017).  Its name is
 * edited in place like a file's where its label can be written, and the
 * new name becomes the label (S-DESK-053). */

#import "GWIconLayout.h"
#import "GWItemCollectionController.h"
#import <GWCore/GWCore.h>

@interface GWDesktopVolumeItem : GWItem <GWItemPicture, GWItemRenaming>
- (instancetype)initWithMountPoint:(NSString *)path name:(NSString *)name;
@end
