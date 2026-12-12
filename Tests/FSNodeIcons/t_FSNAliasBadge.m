/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* An alias file shows the icon of its original with the alias arrow on its
 * lower left corner, in every view, as its own icon in a Finder does. */

#import "FSNAlias.h"
#import "FSNAliasIcon.h"
#import "FSNode.h"
#import "FSNodeRep.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

/* The color of the pixel at x, y (from the top left) of an image drawn at
 * side by side pixels. */
static NSColor *pixel(NSImage *image, int side, int x, int y)
{
  NSRect r = NSMakeRect(0, 0, side, side);
  NSImage *canvas = [[[NSImage alloc] initWithSize:r.size] autorelease];
  NSBitmapImageRep *rep;

  [canvas lockFocus];
  [[NSColor clearColor] set];
  NSRectFill(r);
  [image drawInRect:r fromRect:NSZeroRect operation:NSCompositeSourceOver fraction:1.0];
  rep = [[[NSBitmapImageRep alloc] initWithFocusedViewRect:r] autorelease];
  [canvas unlockFocus];
  return [[rep colorAtX:x y:y] colorUsingColorSpaceName:NSDeviceRGBColorSpace];
}

static BOOL sameColor(NSColor *a, NSColor *b)
{
  return fabs([a redComponent] - [b redComponent]) < 0.05 &&
         fabs([a greenComponent] - [b greenComponent]) < 0.05 &&
         fabs([a blueComponent] - [b blueComponent]) < 0.05 &&
         fabs([a alphaComponent] - [b alphaComponent]) < 0.05;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *root = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"fsnbadge-%d", (int)getpid()]];
  NSString *original = [root stringByAppendingPathComponent:@"Notes.txt"];
  NSString *alias;
  FSNodeRep *rep;
  NSImage *plain;
  NSImage *badged;
  NSImage *white;
  /* The middle of the badge, and a point of the icon far from it. */
  int bx = (int)(0.27 * 48);
  int by = (int)(0.74 * 48);

  [NSApplication sharedApplication];
  [fm createDirectoryAtPath:root withIntermediateDirectories:YES attributes:nil error:NULL];
  [@"notes" writeToFile:original atomically:NO encoding:NSUTF8StringEncoding error:NULL];
  alias = [FSNAlias writeAliasFileForPath:original inDirectory:root];

  START_SET("the badge");
  white = [[[NSImage alloc] initWithSize:NSMakeSize(48, 48)] autorelease];
  [white lockFocus];
  [[NSColor whiteColor] set];
  NSRectFill(NSMakeRect(0, 0, 48, 48));
  [white unlockFocus];
  badged = [FSNAliasIcon badgedImage:white];
  PASS(badged != nil && NSEqualSizes([badged size], [white size]),
       "a badged image keeps the size of the image");
  PASS(sameColor(pixel(badged, 48, bx, by), pixel(white, 48, bx, by)) == NO,
       "the arrow sits on the lower left");
  PASS(sameColor(pixel(badged, 48, 44, 4), pixel(white, 48, 44, 4)),
       "the rest of the image is left as it is");
  END_SET("the badge");

  START_SET("the icon of an alias file");
  rep = [FSNodeRep sharedInstance];
  plain = [rep iconOfSize:48 forNode:[FSNode nodeWithPath:original]];
  badged = [rep iconOfSize:48 forNode:[FSNode nodeWithPath:alias]];
  PASS(badged != nil, "an alias file has an icon");
  PASS(sameColor(pixel(badged, 48, bx, by), pixel(plain, 48, bx, by)) == NO,
       "it carries the alias arrow");
  PASS(sameColor(pixel(badged, 48, 30, 10), pixel(plain, 48, 30, 10)),
       "on the icon of its original");
  END_SET("the icon of an alias file");

  [fm removeItemAtPath:root error:NULL];
  [arp release];
  return 0;
}
