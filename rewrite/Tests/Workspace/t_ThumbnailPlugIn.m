/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* S-LOOK-303: a file type that an outside previewer serves gets a thumbnail
 * from it, by the same registry as the preview; a previewer that fails or is
 * too slow leaves the type icon.  The bundle lookup is replaced, as in
 * t_LookInsidePlugIn, since the Library domains of a test cannot be
 * redirected. */

#import "../Platform/ApplicationTestSupport.h"
#import "GWPreviewPlugIns.h"
#import "GWThumbnails.h"
#import "Testing.h"
#import <objc/runtime.h>
#include <sys/stat.h>
#include <unistd.h>

@interface PlugInGood : NSObject <GWPreviewPlugIn>
@end
@implementation PlugInGood
- (NSImage *)previewImageForPath:(NSString *)path maximumSize:(NSSize)size
{
  /* Made without a window, as a worker has none to draw into. */
  NSBitmapImageRep *rep =
      [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                               pixelsWide:8
                                               pixelsHigh:8
                                            bitsPerSample:8
                                          samplesPerPixel:4
                                                 hasAlpha:YES
                                                 isPlanar:NO
                                           colorSpaceName:NSCalibratedRGBColorSpace
                                              bytesPerRow:32
                                             bitsPerPixel:32] autorelease];
  memset([rep bitmapData], 0xc0, 8 * 32);
  NSImage *image = [[[NSImage alloc] initWithSize:NSMakeSize(8, 8)] autorelease];
  [image addRepresentation:rep];
  return image;
}
@end

@interface PlugInSlow : NSObject <GWPreviewPlugIn>
@end
@implementation PlugInSlow
- (NSImage *)previewImageForPath:(NSString *)path maximumSize:(NSSize)size
{
  [NSThread sleepForTimeInterval:2.4];
  return [[[NSImage alloc] initWithSize:NSMakeSize(8, 8)] autorelease];
}
@end

@interface PlugInBroken : NSObject <GWPreviewPlugIn>
@end
@implementation PlugInBroken
- (NSImage *)previewImageForPath:(NSString *)path maximumSize:(NSSize)size
{
  [NSException raise:@"BrokenPlugIn" format:@"cannot preview"];
  return nil;
}
@end

static NSDictionary *PlugIns;

static id PlugInForExtension(id self, SEL _cmd, NSString *extension)
{
  return [PlugIns objectForKey:extension];
}

/* Runs the loop until the thumbnail is there or seconds pass. */
static NSImage *Thumbnail(GWItem *item, NSTimeInterval seconds)
{
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:seconds];
  NSImage *image = GWThumbnailForItem(item, 64);
  while (image == nil && [limit timeIntervalSinceNow] > 0) {
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
    image = GWThumbnailForItem(item, 64);
  }
  return image;
}

int main(void)
{
  char home[64];
  snprintf(home, sizeof(home), "/tmp/gw-thumbplug-home-%d", getpid());
  mkdir(home, 0700);
  setenv("HOME", home, 1);
  setenv("GNUSTEP_USER_DEFAULTS_DIR", home, 1);
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  if (!StartApplicationServer()) {
    printf("SKIP: no private X server\n");
    return 0;
  }

  START_SET("S-LOOK-303 an outside previewer makes thumbnails")
  PlugIns = [[NSDictionary alloc]
      initWithObjectsAndKeys:[[[PlugInGood alloc] init] autorelease], @"gwgood",
                             [[[PlugInSlow alloc] init] autorelease], @"gwslow",
                             [[[PlugInBroken alloc] init] autorelease], @"gwbroken", nil];
  Method lookup = class_getClassMethod([GWPreviewPlugIns class], @selector(plugInForExtension:));
  IMP original = method_setImplementation(lookup, (IMP)PlugInForExtension);
  NSString *folder = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"gw-thumbplug-%d", getpid()]];
  [[NSFileManager defaultManager] createDirectoryAtPath:folder
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  for (NSString *extension in @[ @"gwgood", @"gwslow", @"gwbroken", @"gwother" ]) {
    [[NSMutableData dataWithLength:64]
        writeToFile:[folder
                        stringByAppendingPathComponent:[@"item." stringByAppendingString:extension]]
         atomically:NO];
  }
  NSImage *good =
      Thumbnail([GWItem itemAtPath:[folder stringByAppendingPathComponent:@"item.gwgood"]], 10);
  PASS(good != nil && [good size].width == 64,
       "the picture of the previewer is the thumbnail, in the square asked for");
  PASS(Thumbnail([GWItem itemAtPath:[folder stringByAppendingPathComponent:@"item.gwbroken"]], 1) ==
           nil,
       "a previewer that raises leaves the type icon");
  PASS(Thumbnail([GWItem itemAtPath:[folder stringByAppendingPathComponent:@"item.gwslow"]], 4) ==
           nil,
       "an answer later than two seconds is ignored");
  PASS(Thumbnail([GWItem itemAtPath:[folder stringByAppendingPathComponent:@"item.gwother"]], 1) ==
           nil,
       "a type no previewer lists has no thumbnail");
  method_setImplementation(lookup, original);
  [[NSFileManager defaultManager] removeItemAtPath:folder error:NULL];
  END_SET("S-LOOK-303 an outside previewer makes thumbnails")

  [[NSFileManager defaultManager] removeItemAtPath:[NSString stringWithUTF8String:home] error:NULL];
  [pool release];
  return 0;
}
