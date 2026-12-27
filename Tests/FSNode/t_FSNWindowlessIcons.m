/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_FSNWindowlessIcons.m - the icons and pictures the views keep hold no
 * X window of their own.
 *
 * GNUstep keeps every image drawn with a cache, and every image drawn
 * into, in an unmapped X window (a GSCacheW) for as long as the image
 * lives.  The previews of a folder of pictures were kept per file, so
 * browsing folder after folder of photos piled those windows up into
 * the hundreds; resized icons and badged icons held one each as well.
 * The pictures must look exactly as before. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "FSNodeRep.h"
#import "FSNode.h"
#import "FSNFunctions.h"
#import "FSNBitmap.h"
#import "FSNIconPreview.h"

/* The windows GNUstep keeps images in, once autoreleased objects are gone. */
static NSUInteger CacheWindows(void)
{
  Class cacheWindow = NSClassFromString(@"GSCacheW");
  NSArray *windows = [NSApp windows];
  NSUInteger i, n = 0;

  for (i = 0; i < [windows count]; i++)
    {
      if ([[windows objectAtIndex: i] isKindOfClass: cacheWindow])
        {
          n++;
        }
    }
  return n;
}

static BOOL HoldsWindow(NSImage *image)
{
  NSArray *reps = [image representations];
  NSUInteger i;

  for (i = 0; i < [reps count]; i++)
    {
      if ([[reps objectAtIndex: i] isKindOfClass: [NSCachedImageRep class]])
        {
          return YES;
        }
    }
  return NO;
}

/* A bitmap of w x h pixels with a pattern no two rows or columns share,
 * partly transparent so that blending shows. */
static NSBitmapImageRep *Pattern(NSInteger w, NSInteger h)
{
  NSBitmapImageRep *rep = FSNRGBABitmap(w, h, YES);
  unsigned char *p = [rep bitmapData];
  NSInteger x, y;

  for (y = 0; y < h; y++)
    {
      for (x = 0; x < w; x++)
        {
          unsigned char *px = p + y * [rep bytesPerRow] + x * 4;
          unsigned char a = (unsigned char)(128 + (x * 7 + y * 3) % 128);

          px[0] = (unsigned char)((x * 13 + y * 5) % 256) * a / 255;
          px[1] = (unsigned char)((x * 3 + y * 17) % 256) * a / 255;
          px[2] = (unsigned char)((x * 29 + y * 11) % 256) * a / 255;
          px[3] = a;
        }
    }
  return rep;
}

static NSImage *PatternImage(NSInteger w, NSInteger h)
{
  NSImage *image = [[[NSImage alloc] initWithSize: NSMakeSize(w, h)] autorelease];

  [image addRepresentation: Pattern(w, h)];
  return image;
}

/* What a view shows of image drawn at its size over grey, as a bitmap. */
static NSData *Shown(NSImage *image)
{
  NSSize size = [image size];
  NSRect r = NSMakeRect(0, 0, 64, 64);
  NSImage *canvas = [[NSImage alloc] initWithSize: r.size];
  NSBitmapImageRep *drawn;

  [canvas lockFocus];
  [[NSColor colorWithCalibratedWhite: 0.5 alpha: 1.0] set];
  NSRectFill(r);
  [image drawInRect: NSMakeRect(3, 5, size.width, size.height)
           fromRect: NSZeroRect
          operation: NSCompositeSourceOver
           fraction: 1.0];
  drawn = [[[NSBitmapImageRep alloc] initWithFocusedViewRect: r] autorelease];
  [canvas unlockFocus];
  [canvas release];
  return [NSData dataWithBytes: [drawn bitmapData]
                        length: [drawn bytesPerRow] * [drawn pixelsHigh]];
}

/* The resized icon as it was made before: drawn into an image focused
 * for drawing, which also kept the bitmap read back from it. */
static NSImage *ResizedTheOldWay(NSImage *icon, NSSize size)
{
  NSRect r = NSMakeRect(0, 0, size.width, size.height);
  NSImage *image = [[[NSImage alloc] initWithSize: size] autorelease];
  NSBitmapImageRep *rep;

  [image lockFocus];
  [[[icon representations] objectAtIndex: 0] drawInRect: r];
  rep = [[[NSBitmapImageRep alloc] initWithFocusedViewRect: r] autorelease];
  [image addRepresentation: rep];
  [image unlockFocus];
  return image;
}

/* A PNG of w x h pixels. */
static NSData *PNG(NSInteger w, NSInteger h)
{
  return [Pattern(w, h) representationUsingType: NSPNGFileType properties: nil];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("FSNWindowlessIcons")
    FSNodeRep *rep;
    NSAutoreleasePool *arp;
    NSMutableArray *kept = [NSMutableArray array];
    NSString *dir;
    NSImage *resized, *image;
    NSUInteger before, i;
    int k;

    NS_DURING
      [NSApplication sharedApplication];
    NS_HANDLER
      SKIP("needs a display")
    NS_ENDHANDLER
    rep = [FSNodeRep sharedInstance];

    /* A resized icon. */
    arp = [NSAutoreleasePool new];
    before = CacheWindows();
    resized = [rep resizedIcon: PatternImage(96, 80) ofSize: 48];
    [kept addObject: resized];
    Shown(resized);
    [arp release];
    PASS(HoldsWindow(resized) == NO && [resized cacheMode] == NSImageCacheNever,
         "a resized icon is a bitmap drawn without a cache");
    PASS(CacheWindows() == before,
         "a resized icon, drawn, holds no X window (%lu before, %lu after)",
         (unsigned long)before, (unsigned long)CacheWindows());
    PASS([Shown(resized) isEqual:
            Shown(ResizedTheOldWay(PatternImage(96, 80), [resized size]))],
         "a resized icon looks exactly as it did");

    /* Darker, link-badged and git-badged icons. */
    arp = [NSAutoreleasePool new];
    before = CacheWindows();
    image = [rep darkerIcon: PatternImage(48, 48)];
    [kept addObject: image];
    Shown(image);
    image = FSNLinkBadgedImage(PatternImage(48, 40));
    [kept addObject: image];
    Shown(image);
    image = FSNGitBadgedImage(PatternImage(48, 48), PatternImage(16, 16));
    [kept addObject: image];
    Shown(image);
    [arp release];
    for (i = 0; i < [kept count]; i++)
      {
        PASS(HoldsWindow([kept objectAtIndex: i]) == NO
             && [[kept objectAtIndex: i] cacheMode] == NSImageCacheNever,
             "derived icon %lu is a bitmap drawn without a cache", (unsigned long)i);
      }
    PASS(CacheWindows() == before,
         "darker and badged icons, drawn, hold no X window (%lu before, %lu after)",
         (unsigned long)before, (unsigned long)CacheWindows());

    /* The previews of a folder of pictures, smaller and larger than the
     * icon, shown as the views show them. */
    dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
             [NSString stringWithFormat: @"t_FSNWindowlessIcons-%d",
                       [[NSProcessInfo processInfo] processIdentifier]]];
    [[NSFileManager defaultManager] createDirectoryAtPath: dir
                              withIntermediateDirectories: YES
                                               attributes: nil
                                                    error: NULL];
    for (k = 0; k < 200; k++)
      {
        [PNG(40 + k % 20, 30 + k / 20) writeToFile:
           [dir stringByAppendingPathComponent: [NSString stringWithFormat: @"p%03d.png", k]]
                                        atomically: NO];
      }
    arp = [NSAutoreleasePool new];
    before = CacheWindows();
    for (k = 0; k < 200; k++)
      {
        NSString *path = [dir stringByAppendingPathComponent:
                                [NSString stringWithFormat: @"p%03d.png", k]];

        Shown([FSNIconPreview iconForNode: [FSNode nodeWithPath: path]
                                     size: 48
                             showsPreview: YES]);
      }
    [arp release];
    PASS(CacheWindows() <= before + 2,
         "200 pictures shown leave no X window for each (%lu before, %lu after)",
         (unsigned long)before, (unsigned long)CacheWindows());
    image = [FSNIconPreview iconForNode: [FSNode nodeWithPath:
                                           [dir stringByAppendingPathComponent: @"p005.png"]]
                                   size: 48
                           showsPreview: YES];
    PASS(image != nil && HoldsWindow(image) == NO && [image cacheMode] == NSImageCacheNever,
         "a picture smaller than the icon is drawn without a cache");
    PASS([Shown(image) isEqual: Shown([[[NSImage alloc] initWithContentsOfFile:
                                         [dir stringByAppendingPathComponent: @"p005.png"]]
                                        autorelease])],
         "a picture smaller than the icon looks exactly as it did");
    [[NSFileManager defaultManager] removeItemAtPath: dir error: NULL];
  END_SET("FSNWindowlessIcons")

  [pool release];
  return 0;
}
