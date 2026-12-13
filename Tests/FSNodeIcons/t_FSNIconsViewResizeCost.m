/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_FSNIconsViewResizeCost - a step of a window resize lays the icon view
 * out once, and lays out no icon that stays where it is.
 *
 * Resizing a folder window of a few thousand items took a second and more
 * of processor time for every second of dragging: each step laid the view
 * out twice (once as the clip view resized it, once more when the clip view
 * said it had changed), and each pass made every icon lay itself out again,
 * up to three times, although icons placed in a folder window do not move
 * when the window changes size. */

#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#import "Testing.h"
#import "FSNIconsView.h"
#import "FSNIcon.h"
#import "FSNode.h"

static NSUInteger layoutPasses;
static NSUInteger iconLayouts;
static IMP originalIconTile;

/* A view that keeps its icons where they are placed, like the icon view of
 * a folder window; it counts its layout passes. */
@interface PlacedIconsView : FSNIconsView
@end

@implementation PlacedIconsView
- (BOOL)isFlipped
{
  return YES;
}

- (void)layoutIcons
{
  layoutPasses++;
  [super layoutIcons];
}
@end

static void
countingIconTile(id icon, SEL cmd)
{
  iconLayouts++;
  ((void (*)(id, SEL))originalIconTile)(icon, cmd);
}

int
main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *dir;
  NSWindow *window;
  NSScrollView *scroll;
  PlacedIconsView *view;
  NSRect before;
  FSNIcon *first;
  NSUInteger i;

  /* Views and scroll views need a display server before AppKit makes any. */
  if (getenv("DISPLAY") == NULL)
    {
      printf("no DISPLAY, skipping\n");
      [arp release];
      return 0;
    }
  [NSApplication sharedApplication];

  dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"t_FSNIconsViewResizeCost_%d", (int)getpid()]];
  [fm removeFileAtPath: dir handler: nil];
  [fm createDirectoryAtPath: dir attributes: nil];
  for (i = 0; i < 40; i++)
    {
      [[NSData data] writeToFile: [dir stringByAppendingPathComponent:
                                    [NSString stringWithFormat: @"file%02lu", (unsigned long)i]]
                      atomically: NO];
    }

  window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 1000, 800)
                                       styleMask: NSBorderlessWindowMask
                                         backing: NSBackingStoreBuffered
                                           defer: YES];
  scroll = [[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 600, 400)];
  [scroll setHasVerticalScroller: YES];
  [scroll setHasHorizontalScroller: YES];
  [scroll setAutohidesScrollers: YES];
  [[window contentView] addSubview: scroll];

  view = [[PlacedIconsView alloc] init];
  [scroll setDocumentView: view];
  [view showContentsOfNode: [FSNode nodeWithPath: dir]];
  [view tile];
  PASS([[view reps] count] == 40, "the view shows every file");

  originalIconTile = method_setImplementation (
    class_getInstanceMethod ([FSNIcon class], @selector(tile)), (IMP)countingIconTile);

  first = [[view reps] objectAtIndex: 0];
  before = [first frame];
  layoutPasses = 0;
  iconLayouts = 0;

  /* One step of a live resize. */
  [scroll setFrameSize: NSMakeSize(603, 402)];

  PASS(layoutPasses == 1, "a step of a resize lays the view out once (%lu)",
       (unsigned long)layoutPasses);
  PASS(NSEqualRects(before, [first frame]), "the icons stay where they are");
  PASS(iconLayouts == 0, "no icon that stays where it is lays itself out again (%lu)",
       (unsigned long)iconLayouts);

  method_setImplementation (class_getInstanceMethod ([FSNIcon class], @selector(tile)),
                            originalIconTile);
  [view release];
  [scroll release];
  [window release];
  [fm removeFileAtPath: dir handler: nil];
  [arp release];
  return 0;
}
