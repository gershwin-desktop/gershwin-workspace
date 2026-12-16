/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWLookInsideModel.h"

#include <sys/stat.h>

static NSSet *Extensions(NSString *list)
{
  return [NSSet setWithArray:[list componentsSeparatedByString:@" "]];
}

BOOL GWSampleIsText(NSData *sample)
{
  const unsigned char *b = [sample bytes];
  NSUInteger n = [sample length];
  NSUInteger i = 0;
  while (i < n) {
    unsigned char c = b[i];
    if (c == 0) {
      return NO;
    }
    NSUInteger follow = c < 0x80           ? 0
                        : (c >> 5) == 0x6  ? 1
                        : (c >> 4) == 0xE  ? 2
                        : (c >> 3) == 0x1E ? 3
                                           : 9;
    if (follow == 9) {
      return NO;
    }
    if (i + follow >= n && follow > 0) {
      /* A character cut off by the end of the sample is fine. */
      for (NSUInteger k = i + 1; k < n; k++) {
        if ((b[k] & 0xC0) != 0x80) {
          return NO;
        }
      }
      return YES;
    }
    for (NSUInteger k = 1; k <= follow; k++) {
      if ((b[i + k] & 0xC0) != 0x80) {
        return NO;
      }
    }
    i += follow + 1;
  }
  return YES;
}

GWPreviewKind GWPreviewKindOfPath(NSString *path, NSSet *imageExtensions)
{
  struct stat st;
  if (path == nil || stat([path fileSystemRepresentation], &st) != 0) {
    return GWPreviewKindNone;
  }
  NSString *extension = [[path pathExtension] lowercaseString];
  /* An rtfd is a folder but one document. */
  if ([extension isEqualToString:@"rtf"] || [extension isEqualToString:@"rtfd"]) {
    return GWPreviewKindRichText;
  }
  if (S_ISDIR(st.st_mode)) {
    return GWPreviewKindFolder;
  }
  if ([extension isEqualToString:@"pdf"]) {
    return GWPreviewKindPDF;
  }
  if ([imageExtensions containsObject:extension]) {
    return GWPreviewKindImage;
  }
  if ([Extensions(@"mp3 m4a aac wav aif aiff flac ogg oga opus wma mid midi")
          containsObject:extension]) {
    return GWPreviewKindAudio;
  }
  if ([Extensions(@"mov mp4 m4v avi mkv mpg mpeg webm ogv wmv flv 3gp") containsObject:extension]) {
    return GWPreviewKindVideo;
  }
  NSFileHandle *file = [NSFileHandle fileHandleForReadingAtPath:path];
  NSData *sample = [file readDataOfLength:4096];
  [file closeFile];
  if (sample != nil && [sample length] > 0 && GWSampleIsText(sample)) {
    return GWPreviewKindText;
  }
  return GWPreviewKindGeneric;
}

GWLookInsideToggle GWLookInsideToggleFor(BOOL panelOpen, NSUInteger selectedCount)
{
  /* Closing always wins, whatever is selected now. */
  if (panelOpen) {
    return GWLookInsideToggleClose;
  }
  return selectedCount > 0 ? GWLookInsideToggleOpen : GWLookInsideToggleNothing;
}

NSUInteger GWLookInsideStep(NSUInteger index, NSInteger step, NSUInteger count)
{
  if (count == 0) {
    return 0;
  }
  NSInteger next = ((NSInteger)index + step) % (NSInteger)count;
  if (next < 0) {
    next += (NSInteger)count;
  }
  return (NSUInteger)next;
}

NSArray *GWLookInsideOverviewCells(NSUInteger count, NSSize bounds)
{
  NSMutableArray *cells = [NSMutableArray array];
  if (count == 0 || bounds.width <= 0 || bounds.height <= 0) {
    return cells;
  }
  /* The fewest rows whose square cells fit, so cells are as large as can be. */
  NSUInteger columns = count, rows = 1;
  CGFloat side = 0;
  for (NSUInteger c = 1; c <= count; c++) {
    NSUInteger r = (count + c - 1) / c;
    CGFloat s = MIN(MIN(bounds.width / c, bounds.height / r), 256);
    if (s > side) {
      side = s;
      columns = c;
      rows = r;
    }
  }
  CGFloat left = (bounds.width - columns * side) / 2;
  CGFloat top = (bounds.height - rows * side) / 2;
  for (NSUInteger i = 0; i < count; i++) {
    NSUInteger row = i / columns, column = i % columns;
    [cells addObject:[NSValue valueWithRect:NSMakeRect(left + column * side, top + row * side, side,
                                                       side)]];
  }
  return cells;
}

NSRect GWLookInsidePanelFrame(NSRect usable, NSSize stored)
{
  NSSize size = stored;
  if (size.width <= 0 || size.height <= 0) {
    size = NSMakeSize(NSWidth(usable) * 0.8, NSHeight(usable) * 0.8);
  }
  size.width = MIN(size.width, NSWidth(usable));
  size.height = MIN(size.height, NSHeight(usable));
  size.width = MAX(size.width, MIN(420, NSWidth(usable)));
  size.height = MAX(size.height, MIN(300, NSHeight(usable)));
  return NSMakeRect(floor(NSMidX(usable) - size.width / 2), floor(NSMidY(usable) - size.height / 2),
                    size.width, size.height);
}
