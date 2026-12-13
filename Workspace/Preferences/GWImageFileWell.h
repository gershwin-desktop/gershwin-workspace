/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* An image view that takes an image file dragged onto it, such as one from
 * a folder window.  The desktop's picture is kept as a path, so a dropped
 * file is useful where a picture dropped as data is not; NSImageView alone
 * takes only data. */

#import <AppKit/AppKit.h>

@interface GWImageFileWell : NSImageView {
  NSString *_droppedPath;
}

/* The path of the one image file pb names, or nil when it names none,
 * several, or a file that is not an image. */
+ (NSString *)imageFileOnPasteboard:(NSPasteboard *)pb;

/* The file the latest drop named, for the action the drop sends. */
- (NSString *)droppedPath;

@end
