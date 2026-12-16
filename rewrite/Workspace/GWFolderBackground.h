/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The icon view of a folder window with the folder's background
 * (S-PREF-301, S-VIEW-334): white, a colour, or a picture drawn once from
 * the top left corner at its own size, scrolling with the icons. */

#import "GWIconLayout.h"

typedef NS_ENUM(NSInteger, GWFolderBackgroundType) {
  GWFolderBackgroundWhite = 0,
  GWFolderBackgroundColor = 1,
  GWFolderBackgroundPicture = 2
};

@interface GWFolderIconLayout : GWIconLayout
@property (nonatomic) GWFolderBackgroundType backgroundType;
@property (nonatomic, copy) NSColor *backgroundColor;
/* The picture's file; nil or unreadable paints white. */
@property (nonatomic, copy) NSString *backgroundPicturePath;
@end
