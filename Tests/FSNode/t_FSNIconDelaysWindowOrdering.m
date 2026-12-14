/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* A press into a folder window behind others raises that window at once,
 * unless the view under the pointer asks the window to wait for the release
 * (-shouldDelayWindowOrderingForEvent:).  An icon has to ask: the press may
 * become a drag into the window in front, which the raised window would
 * cover.  Empty space must not ask, so a click there still brings the window
 * forward on the press.  The window finds the view the way the click ordering
 * does, with -hitTest: from the frame view. */

#import "FSNIcon.h"
#import "FSNIconsView.h"
#import "FSNode.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

static NSEvent *pressAt(NSPoint windowPoint, NSWindow *window)
{
  return [NSEvent mouseEventWithType:NSLeftMouseDown
                            location:windowPoint
                       modifierFlags:0
                           timestamp:0
                        windowNumber:[window windowNumber]
                             context:nil
                         eventNumber:0
                          clickCount:1
                            pressure:1.0];
}

/* Whether the view a press at windowPoint reaches asks its window to wait. */
static BOOL delaysAt(NSPoint windowPoint, NSWindow *window, NSView **hit)
{
  NSView *frameView = [[window contentView] superview];

  *hit = [frameView hitTest:windowPoint];
  return [*hit shouldDelayWindowOrderingForEvent:pressAt(windowPoint, window)];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *dir;
  NSString *path;
  NSWindow *window;
  FSNIconsView *view;
  FSNIcon *icon;
  NSView *hit = nil;
  NSRect r;
  NSPoint p;
  NSPoint corners[4];
  BOOL foundPadding = NO;
  NSUInteger i;

  /* Views need a display server before AppKit will make any of them. */
  if (getenv("DISPLAY") == NULL) {
    printf("no DISPLAY, skipping\n");
    [arp release];
    return 0;
  }
  [NSApplication sharedApplication];

  dir = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"t_FSNIconDelaysWindowOrdering_%d",
                                                                (int)getpid()]];
  [fm removeFileAtPath:dir handler:nil];
  [fm createDirectoryAtPath:dir attributes:nil];
  path = [dir stringByAppendingPathComponent:@"A.txt"];
  [@"a" writeToFile:path atomically:YES];

  window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 400, 300)
                                       styleMask:NSTitledWindowMask
                                         backing:NSBackingStoreBuffered
                                           defer:YES];
  view = [[FSNIconsView alloc] init];
  [view setFrame:NSMakeRect(0, 0, 400, 300)];
  [window setContentView:view];
  [view showContentsOfNode:[FSNode nodeWithPath:dir]];

  icon = [view repOfSubnodePath:path];
  PASS(icon != nil, "the icon of the file is in the view");

  r = [icon iconBounds];
  p = [icon convertPoint:NSMakePoint(NSMidX(r), NSMidY(r)) toView:nil];
  PASS(delaysAt(p, window, &hit) && hit == icon, "a press on the icon image waits for the release");

  r = [icon nameFieldRect];
  p = [icon convertPoint:NSMakePoint(NSMidX(r), NSMidY(r)) toView:nil];
  PASS(delaysAt(p, window, &hit) && hit == icon, "a press on the icon name waits for the release");

  r = [icon frame];
  p = [view convertPoint:NSMakePoint(NSMaxX(r) + 50, NSMidY(r)) toView:nil];
  PASS(delaysAt(p, window, &hit) == NO && hit == view,
       "a press on empty space raises the window at once");

  /* The icon's frame is larger than its image and name; a press on that
   * padding goes on to the view as a press on empty space. */
  r = [icon bounds];
  corners[0] = NSMakePoint(NSMinX(r) + 1, NSMinY(r) + 1);
  corners[1] = NSMakePoint(NSMaxX(r) - 1, NSMinY(r) + 1);
  corners[2] = NSMakePoint(NSMinX(r) + 1, NSMaxY(r) - 1);
  corners[3] = NSMakePoint(NSMaxX(r) - 1, NSMaxY(r) - 1);
  for (i = 0; i < 4; i++) {
    if ([icon pointIsOnNode:corners[i]] == NO) {
      p = [icon convertPoint:corners[i] toView:nil];
      foundPadding = YES;
      break;
    }
  }
  PASS(foundPadding, "the icon has padding around its image and name");
  PASS(foundPadding && delaysAt(p, window, &hit) == NO && hit == icon,
       "a press on the padding of an icon raises the window at once");

  [view release];
  [window release];
  [fm removeFileAtPath:dir handler:nil];
  [arp release];
  return 0;
}
