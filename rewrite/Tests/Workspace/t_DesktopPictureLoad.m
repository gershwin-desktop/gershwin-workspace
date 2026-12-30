/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The desktop holds its picture only while it makes the renderings of the
 * monitors (S-DESK-054): the picture is read when the desktop is first
 * drawn, once for all monitors, and let go when each has its rendering.  A
 * decoded photo is several times the size of a monitor, and kept it was the
 * largest thing the application held at rest. */

#import "../Platform/ApplicationTestSupport.h"
#import "GWDesktopBackground.h"
#import "GWDesktopLayout.h"
#import "GWRenderingCache.h"
#import "IconLayoutStubs.h"
#import "Testing.h"

@interface GWDesktopLayout (Tested)
- (void)drawBackgroundInRect:(NSRect)rect;
@end

static NSImage *Photo(void)
{
  NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                                                  pixelsWide:16
                                                                  pixelsHigh:12
                                                               bitsPerSample:8
                                                             samplesPerPixel:3
                                                                    hasAlpha:NO
                                                                    isPlanar:NO
                                                              colorSpaceName:NSDeviceRGBColorSpace
                                                                 bytesPerRow:0
                                                                bitsPerPixel:0];
  memset([rep bitmapData], 200, (size_t)([rep bytesPerRow] * 12));
  NSImage *image = [[NSImage alloc] initWithSize:NSMakeSize(16, 12)];
  [image addRepresentation:rep];
  return image;
}

static void Draw(GWDesktopLayout *layout, NSRect rect)
{
  NSImage *canvas = [[NSImage alloc] initWithSize:NSMakeSize(80, 30)];
  [canvas lockFocus];
  [layout drawBackgroundInRect:rect];
  [canvas unlockFocus];
}

int main(void)
{
  @autoreleasepool {
    NSRect left = NSMakeRect(0, 0, 40, 30), right = NSMakeRect(40, 0, 40, 30);
    NSRect all = NSMakeRect(0, 0, 80, 30);

    START_SET("S-DESK-054 the picture is held only while renderings are made")
    /* Drawing needs the application, and so a display: a private one. */
    if (!StartApplicationServer()) {
      SKIP("no Xvfb could start")
    }
    GWDesktopLayout *layout = [[GWDesktopLayout alloc] initWithFrame:all];
    layout.monitorRects = @[ [NSValue valueWithRect:left], [NSValue valueWithRect:right] ];
    __block NSInteger reads = 0;
    layout.pictureLoader = ^NSImage * {
      reads++;
      return Photo();
    };
    PASS(reads == 0, "setting the picture reads nothing");
    Draw(layout, all);
    PASS(reads == 1, "the first drawing reads it once for both monitors");
    PASS([[layout valueForKey:@"_renderings"] count] == 2, "each monitor has its rendering");
    PASS([layout valueForKey:@"_source"] == nil, "and the picture itself is let go");
    Draw(layout, all);
    PASS(reads == 1, "drawing again reads nothing");

    layout.pictureStyle = GWBackgroundTile;
    Draw(layout, left);
    PASS(reads == 2, "a changed style reads it again");
    PASS([layout valueForKey:@"_source"] != nil,
         "and keeps it while a monitor still lacks its rendering");
    Draw(layout, right);
    PASS(reads == 2 && [layout valueForKey:@"_source"] == nil,
         "the second monitor takes the same reading, which then goes");

    layout.monitorRects = @[ [NSValue valueWithRect:all] ];
    Draw(layout, all);
    PASS(reads == 3, "a changed monitor reads it again");
    layout.backgroundColor = [NSColor redColor];
    Draw(layout, all);
    PASS(reads == 4, "and so does a changed colour, which is under the picture");
    END_SET("S-DESK-054 the picture is held only while renderings are made")

    START_SET("S-DESK-054 a picture that cannot be read is asked for once")
    if (NSApp == nil) {
      SKIP("no Xvfb could start")
    }
    GWDesktopLayout *layout = [[GWDesktopLayout alloc] initWithFrame:all];
    layout.monitorRects = @[ [NSValue valueWithRect:all] ];
    __block NSInteger reads = 0;
    layout.pictureLoader = ^NSImage * {
      reads++;
      return nil;
    };
    Draw(layout, all);
    Draw(layout, all);
    PASS(reads == 1, "not at every drawing");
    layout.pictureLoader = nil;
    Draw(layout, all);
    PASS(reads == 1, "no picture reads nothing");
    END_SET("S-DESK-054 a picture that cannot be read is asked for once")

    START_SET("S-SHELL-361 a rendering kept from an earlier start is not made again")
    if (NSApp == nil) {
      SKIP("no Xvfb could start")
    }
    NSString *root = [NSTemporaryDirectory()
        stringByAppendingPathComponent:[[NSProcessInfo processInfo] globallyUniqueString]];
    NSString *file = [root stringByAppendingPathComponent:@"picture"];
    [[NSFileManager defaultManager] createDirectoryAtPath:root
                              withIntermediateDirectories:YES
                                               attributes:nil
                                                    error:NULL];
    [@"one" writeToFile:file atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    GWSetRenderingFolder([root stringByAppendingPathComponent:@"kept"]);
    __block NSInteger reads = 0;
    GWDesktopLayout * (^start)(void) = ^{
      GWDesktopLayout *layout = [[GWDesktopLayout alloc] initWithFrame:all];
      layout.monitorRects = @[ [NSValue valueWithRect:all] ];
      layout.pictureSources = @[ file ];
      layout.pictureLoader = ^NSImage * {
        reads++;
        return Photo();
      };
      return layout;
    };
    GWDesktopLayout *first = start();
    Draw(first, all);
    GWWaitForKeptRenderings();
    PASS(reads == 1, "the first start reads the picture");
    GWDesktopLayout *second = start();
    Draw(second, all);
    PASS(reads == 1, "the next start reads nothing");
    PASS([[second valueForKey:@"_renderings"] count] == 1, "and has its rendering");
    NSImage *made = [[first valueForKey:@"_renderings"] objectForKey:NSStringFromRect(all)];
    NSImage *taken = [[second valueForKey:@"_renderings"] objectForKey:NSStringFromRect(all)];
    NSBitmapImageRep *a = nil, *b = nil;
    [made lockFocus];
    a = [[NSBitmapImageRep alloc] initWithFocusedViewRect:all];
    [made unlockFocus];
    [taken lockFocus];
    b = [[NSBitmapImageRep alloc] initWithFocusedViewRect:all];
    [taken unlockFocus];
    PASS(a != nil && [a pixelsWide] == [b pixelsWide] && [a pixelsHigh] == [b pixelsHigh] &&
             memcmp([a bitmapData], [b bitmapData], (size_t)([a bytesPerRow] * [a pixelsHigh])) ==
                 0,
         "which is the same picture, pixel for pixel");

    second.pictureStyle = GWBackgroundTile;
    Draw(second, all);
    PASS(reads == 2, "another style is not what was kept");
    GWWaitForKeptRenderings();
    second.backgroundColor = [NSColor redColor];
    Draw(second, all);
    PASS(reads == 3, "nor another color");
    GWWaitForKeptRenderings();
    second.monitorRects = @[ [NSValue valueWithRect:left] ];
    Draw(second, left);
    PASS(reads == 4, "nor a monitor of another size");
    GWWaitForKeptRenderings();

    [@"another picture" writeToFile:file atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    GWDesktopLayout *third = start();
    Draw(third, all);
    PASS(reads == 5, "a changed picture file is read again");
    GWWaitForKeptRenderings();
    [[NSFileManager defaultManager] removeItemAtPath:root error:NULL];
    END_SET("S-SHELL-361 a rendering kept from an earlier start is not made again")
  }
  return 0;
}
