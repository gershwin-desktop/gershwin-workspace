/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_GWImageFileWell - the desktop picture's preview takes one image file
 * dragged onto it, and nothing else: not several files, not a file that is
 * no picture. */

#import "GWImageFileWell.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

static NSPasteboard *filesBoard(NSArray *paths)
{
  NSPasteboard *pb = [NSPasteboard pasteboardWithUniqueName];

  [pb declareTypes:[NSArray arrayWithObject:NSFilenamesPboardType] owner:nil];
  [pb setPropertyList:paths forType:NSFilenamesPboardType];
  return pb;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSPasteboard *pb;

  [NSApplication sharedApplication];

  PASS_EQUAL([GWImageFileWell
                 imageFileOnPasteboard:filesBoard([NSArray arrayWithObject:@"/pics/sea.png"])],
             @"/pics/sea.png", "one image file is taken");
  PASS_EQUAL([GWImageFileWell
                 imageFileOnPasteboard:filesBoard([NSArray arrayWithObject:@"/pics/SEA.JPG"])],
             @"/pics/SEA.JPG", "the extension's case does not matter");
  PASS([GWImageFileWell
           imageFileOnPasteboard:filesBoard([NSArray arrayWithObject:@"/docs/notes.txt"])] == nil,
       "a file that is no picture is refused");
  PASS([GWImageFileWell imageFileOnPasteboard:filesBoard([NSArray
                                                  arrayWithObjects:@"/a.png", @"/b.png", nil])] ==
           nil,
       "several files are refused");

  pb = [NSPasteboard pasteboardWithUniqueName];
  [pb declareTypes:[NSArray arrayWithObject:NSStringPboardType] owner:nil];
  [pb setString:@"/pics/sea.png" forType:NSStringPboardType];
  PASS([GWImageFileWell imageFileOnPasteboard:pb] == nil, "a path dropped as text is refused");

  [arp release];
  return 0;
}
