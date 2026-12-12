/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_GWLookInsideTextPage.m - a text in a column's preview is a picture of
 * its page: laid out at full size and shown at half, so that its glyphs
 * do not pile up as they do when a text view is drawn scaled down. */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import "Testing.h"
#include "../../Workspace/LookInside/GWLookInsidePreviewView.m"

/* Whether any pixel of the picture's top half is darker than paper. */
static BOOL hasInk(NSImage *picture)
{
  NSBitmapImageRep *rep = [NSBitmapImageRep imageRepWithData:[picture TIFFRepresentation]];
  NSInteger x, y;

  for (y = 0; y < [rep pixelsHigh] / 2; y++) {
    for (x = 0; x < [rep pixelsWide]; x++) {
      if ([[rep colorAtX:x y:y] brightnessComponent] < 0.5) {
        return YES;
      }
    }
  }
  return NO;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSString *file = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"t_GWLookInsideTextPage-%d.txt",
                                                                getpid()]];
  GWLookInsidePreviewView *preview;
  id page;
  NSImage *picture;

  [NSApplication sharedApplication];
  [@"Letter text content\nSecond line\n" writeToFile:file atomically:NO];

  preview = [[GWLookInsidePreviewView alloc] initWithFrame:NSMakeRect(0, 0, 200, 300)
                                                     style:GWLookInsidePreviewStyleCompact];
  [preview showPath:file];
  page = [preview valueForKey:@"_content"];
  PASS([preview showsTextPage], "a text in a column is shown as a page");
  PASS([page isKindOfClass:[GWLookInsideTextPage class]], "a picture of the page, not a text view");
  picture = [page picture];
  PASS(NSEqualSizes([picture size], NSMakeSize(NSWidth([page frame]) * 2,
                                               NSHeight([page frame]) * 2)),
       "laid out at twice the size it is shown at");
  PASS(hasInk(picture), "with the text on it");

  [preview setFrameSize:NSMakeSize(260, 360)];
  PASS(NSEqualSizes([[page picture] size], NSMakeSize(NSWidth([page frame]) * 2,
                                                      NSHeight([page frame]) * 2)),
       "and laid out again when the column changes size");

  [[NSFileManager defaultManager] removeItemAtPath:file error:NULL];
  [preview release];
  [arp release];
  return 0;
}
