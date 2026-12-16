/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWCustomIcons.h"

#include <unistd.h>

NSString *const GWIconFamilyPboardType = @"com.apple.icns";

/* Pictures at the sizes drawn, by path and size; dropped on any change. */
static NSMutableDictionary *Sized(void)
{
  static NSMutableDictionary *sized;
  if (sized == nil) {
    sized = [NSMutableDictionary dictionary];
  }
  return sized;
}

static NSMutableDictionary *Cache(void)
{
  static NSMutableDictionary *cache;
  if (cache == nil) {
    cache = [NSMutableDictionary dictionary];
    /* A change anywhere is drawn anew everywhere (S-INSP-303). */
    [[NSNotificationCenter defaultCenter] addObserverForName:GWCustomIconDidChangeNotification
                                                      object:nil
                                                       queue:nil
                                                  usingBlock:^(NSNotification *note) {
                                                    [cache removeObjectForKey:[note object]];
                                                    [Sized() removeAllObjects];
                                                    for (NSWindow *window in [NSApp windows]) {
                                                      [[window contentView] setNeedsDisplay:YES];
                                                    }
                                                  }];
  }
  return cache;
}

/* The family's picture, or NSNull when it has none that can be read. */
static id PictureAtPath(NSString *path)
{
  NSMutableDictionary *cache = Cache();
  id picture = [cache objectForKey:path];
  if (picture == nil) {
    NSData *png = GWLargestPNGInIconFamily([GWCustomIcon iconFamilyAtPath:path]);
    picture = png != nil ? [[NSImage alloc] initWithData:png] : nil;
    if (picture == nil) {
      picture = [NSNull null];
    }
    [cache setObject:picture forKey:path];
  }
  return picture;
}

NSImage *GWCustomIconForItem(GWItem *item, CGFloat size)
{
  if (item.path == nil || item.isAlias || !item.hasCustomIcon) {
    return nil;
  }
  id picture = PictureAtPath(item.path);
  if (picture == [NSNull null]) {
    return nil;
  }
  NSString *key = [NSString stringWithFormat:@"%@\n%d", item.path, (int)size];
  NSImage *image = [Sized() objectForKey:key];
  if (image == nil) {
    image = [picture copy];
    [image setSize:NSMakeSize(size, size)];
    [Sized() setObject:image forKey:key];
  }
  return image;
}

BOOL GWCanChangeCustomIcon(NSString *path)
{
  GWItemInfo *info = [GWItemInfo infoForPath:path];
  if (info == nil || info.isVolumeRoot || info.isAlias || !info.canWriteFinderInfo) {
    return NO;
  }
  /* A folder's icon is a file inside it. */
  NSString *file = info.isFolder ? path : [path stringByDeletingLastPathComponent];
  return access([path fileSystemRepresentation], W_OK) == 0 &&
         access([file fileSystemRepresentation], W_OK) == 0;
}

static void Announce(NSString *path)
{
  [Cache() removeObjectForKey:path];
  [Sized() removeAllObjects];
  [[NSNotificationCenter defaultCenter] postNotificationName:GWCustomIconDidChangeNotification
                                                      object:path];
}

static NSData *PNGOfImage(NSImage *image, CGFloat side)
{
  NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                                                  pixelsWide:(NSInteger)side
                                                                  pixelsHigh:(NSInteger)side
                                                               bitsPerSample:8
                                                             samplesPerPixel:4
                                                                    hasAlpha:YES
                                                                    isPlanar:NO
                                                              colorSpaceName:NSDeviceRGBColorSpace
                                                                 bytesPerRow:0
                                                                bitsPerPixel:0];
  if (rep == nil) {
    return nil;
  }
  memset([rep bitmapData], 0, (size_t)[rep bytesPerRow] * (size_t)side);
  [NSGraphicsContext saveGraphicsState];
  NSGraphicsContext *context = [NSGraphicsContext graphicsContextWithBitmapImageRep:rep];
  if (context == nil) {
    [NSGraphicsContext restoreGraphicsState];
    return nil;
  }
  [NSGraphicsContext setCurrentContext:context];
  /* The picture keeps its proportions, centred in the square. */
  NSSize size = [image size];
  CGFloat scale =
      (size.width > 0 && size.height > 0) ? MIN(side / size.width, side / size.height) : 1;
  NSRect target = NSMakeRect((side - size.width * scale) / 2, (side - size.height * scale) / 2,
                             size.width * scale, size.height * scale);
  [image drawInRect:target fromRect:NSZeroRect operation:NSCompositeSourceOver fraction:1.0];
  [NSGraphicsContext restoreGraphicsState];
  return [rep representationUsingType:NSPNGFileType properties:@{}];
}

static BOOL WriteFamily(NSString *path, NSData *family, NSString **error)
{
  __block NSString *reason = nil;
  /* A locked item is unlocked for the write (S-INSP-206). */
  BOOL written = [GWItemInfo performUnlocked:path
                                       block:^BOOL {
                                         NSString *why = nil;
                                         BOOL done = [GWCustomIcon setIconFamily:family
                                                                          atPath:path
                                                                           error:&why];
                                         reason = why;
                                         return done;
                                       }];
  if (error != NULL) {
    *error = reason;
  }
  if (written) {
    Announce(path);
  }
  return written;
}

BOOL GWPasteCustomIcon(NSString *path, NSPasteboard *board, NSString **error)
{
  if (error != NULL) {
    *error = nil;
  }
  NSData *family = [board dataForType:GWIconFamilyPboardType];
  if (GWLargestPNGInIconFamily(family) == nil) {
    family = nil;
    NSImage *picture = nil;
    NSArray *files = [board propertyListForType:NSFilenamesPboardType];
    if ([files isKindOfClass:[NSArray class]] && [files count] == 1) {
      /* One file gives its icon: its own custom one, else the icon it is
       * shown with. */
      NSString *file = [files firstObject];
      family = [GWCustomIcon iconFamilyAtPath:file];
      if (GWLargestPNGInIconFamily(family) == nil) {
        family = nil;
        picture = [[NSWorkspace sharedWorkspace] iconForFile:file];
      }
    }
    else if ([files count] == 0) {
      picture = [[NSImage alloc] initWithPasteboard:board];
    }
    if (family == nil && picture != nil) {
      NSData *small = PNGOfImage(picture, 128);
      NSData *big = PNGOfImage(picture, 256);
      if (small != nil && big != nil) {
        family = GWIconFamilyWithPNGs(@{@128 : small, @256 : big});
      }
    }
  }
  if (family == nil) {
    return NO;
  }
  return WriteFamily(path, family, error);
}

BOOL GWCopyCustomIcon(NSString *path, NSPasteboard *board)
{
  NSData *family = [GWCustomIcon iconFamilyAtPath:path];
  NSData *png = GWLargestPNGInIconFamily(family);
  NSImage *picture = png != nil ? [[NSImage alloc] initWithData:png] : nil;
  if (picture == nil) {
    return NO;
  }
  [board declareTypes:@[ GWIconFamilyPboardType, NSTIFFPboardType ] owner:nil];
  [board setData:family forType:GWIconFamilyPboardType];
  [board setData:[picture TIFFRepresentation] forType:NSTIFFPboardType];
  return YES;
}

BOOL GWRemoveCustomIcon(NSString *path, NSString **error)
{
  return WriteFamily(path, nil, error);
}
