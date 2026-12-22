/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Q-B-0011: a file that is not named like an AppImage, and a folder, are
 * ruled out by name and kind alone: no look at the file, no background
 * work, the generic icon.  S-LOOK-411: an AppImage wears the icon its
 * image carries, read in the background without any outside tool. */

#import "AppImageFixture.h"
#import "GWAppImageIcons.m"
#import "Testing.h"
#include <unistd.h>

/* The icon of item once the background look has answered, or nil after
 * timeout seconds; the main run loop turns meanwhile, as in the
 * application. */
static NSImage *IconWhenRead(GWItem *item, NSTimeInterval timeout)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow:timeout];
  NSImage *icon = GWAppImageIconForItem(item, 48);
  while (icon == nil && [until timeIntervalSinceNow] > 0) {
    [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                             beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
    icon = GWAppImageIconForItem(item, 48);
  }
  return icon;
}

/* The colour in the middle of the image's picture (no display is needed
 * to read a bitmap). */
static NSColor *MiddleColour(NSImage *image)
{
  for (NSImageRep *rep in [image representations]) {
    if ([rep isKindOfClass:[NSBitmapImageRep class]]) {
      NSBitmapImageRep *bitmap = (NSBitmapImageRep *)rep;
      return [[bitmap colorAtX:[bitmap pixelsWide] / 2 y:[bitmap pixelsHigh] / 2]
          colorUsingColorSpaceName:NSCalibratedRGBColorSpace];
    }
  }
  return nil;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *root = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"gw-appimg-%d", getpid()]];
  NSFileManager *files = [NSFileManager defaultManager];
  NSString *text = [root stringByAppendingPathComponent:@"notes.txt"];
  NSString *folder = [root stringByAppendingPathComponent:@"Fake.AppImage"];

  [files createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:NULL];
  /* The AppImage magic under another name must not matter. */
  [[NSData dataWithBytes:"\x7f"
                         "ELF\2\1\1\0AI\2"
                  length:11] writeToFile:text atomically:NO];

  START_SET("Q-B-0011 ordinary names are ruled out at once")
  PASS(GWAppImageIconForItem([GWItem itemAtPath:text], 32) == nil,
       "a plain file with the magic but another name has the generic icon");
  PASS(GWAppImageIconForItem([GWItem itemAtPath:folder], 32) == nil,
       "a folder named like an AppImage has the generic icon");
  PASS(GWAppImageIconForItem([GWItem itemAtPath:[root stringByAppendingPathComponent:@"none"]],
                             32) == nil,
       "a path that does not exist has the generic icon");
  END_SET("Q-B-0011 ordinary names are ruled out at once")

  START_SET("S-LOOK-411 an AppImage wears its own icon")
  NSDictionary *tree = @{
    @".DirIcon" : @"tool.png",
    @"tool.png" : AIFSolidPNG(64, 255, 0, 255, 255),
    @"AppRun" : [@"#!/bin/sh\n" dataUsingEncoding:NSUTF8StringEncoding]
  };
  NSString *app = [root stringByAppendingPathComponent:@"Tool-x86_64.AppImage"];
  NSString *bare = [root stringByAppendingPathComponent:@"Bare.AppImage"];
  [AIFAppImage(AIFSquashFS(tree, YES)) writeToFile:app atomically:NO];
  [AIFAppImage(AIFSquashFS(tree, YES)) writeToFile:bare atomically:NO];
  chmod([app fileSystemRepresentation], 0755);
  /* Without the executable bit it is the same AppImage, with the same icon. */
  chmod([bare fileSystemRepresentation], 0644);
  NSImage *icon = IconWhenRead([GWItem itemAtPath:app], 10);
  NSColor *c = icon != nil ? MiddleColour(icon) : nil;
  PASS(icon != nil && [icon size].width == 48,
       "the icon the image carries arrives, at the size asked");
  PASS(c != nil && [c redComponent] > 0.9 && [c greenComponent] < 0.1 && [c blueComponent] > 0.9,
       "it is the image's own picture (middle %s)", [[c description] UTF8String]);
  PASS(IconWhenRead([GWItem itemAtPath:bare], 10) != nil,
       "an AppImage without the executable bit shows its icon too");
  END_SET("S-LOOK-411 an AppImage wears its own icon")

  [files removeItemAtPath:root error:NULL];
  [pool release];
  return 0;
}
