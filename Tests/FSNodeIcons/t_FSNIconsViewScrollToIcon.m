/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* Showing an icon - one just selected, or brought in by a drop or a
 * duplicate - scrolls only when some of it is hidden, and then a little
 * beyond it so it does not end on the edge.  An icon the user can see in
 * full stays where it is: the window did not move under the copies an
 * Option-drag left near its bottom edge. */

#import "FSNIcon.h"
#import "FSNIconsView.h"
#import "FSNode.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

static const NSUInteger Count = 300;

/* Like the viewer's icon view: a browser view, top-down. */
@interface FlippedIconsView : FSNIconsView
@end

@implementation FlippedIconsView
- (BOOL)isFlipped
{
  return YES;
}
@end

static CGFloat scrolledY(NSScrollView *scroll)
{
  return NSMinY([[scroll contentView] bounds]);
}

static void userScrollsTo(NSScrollView *scroll, CGFloat y)
{
  NSClipView *clip = [scroll contentView];

  [clip scrollToPoint:[clip constrainScrollPoint:NSMakePoint(0, y)]];
  [scroll reflectScrolledClipView:clip];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *root = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"fsnscrolltoicon-%d", getpid()]];
  NSScrollView *scroll;
  FSNIconsView *view;
  FSNIcon *icon;
  CGFloat visibleHeight;
  CGFloat before;
  NSUInteger i;

  if (getenv("DISPLAY") == NULL) {
    printf("no DISPLAY, skipping\n");
    [arp release];
    return 0;
  }
  [NSApplication sharedApplication];

  [fm removeFileAtPath:root handler:nil];
  [fm createDirectoryAtPath:root attributes:nil];
  for (i = 0; i < Count; i++) {
    [@"" writeToFile:[root stringByAppendingPathComponent:[NSString stringWithFormat:@"f%04lu",
                                                                       (unsigned long)i]]
          atomically:NO];
  }

  /* -init (not -initWithFrame:) assigns the fsnodeRep ivar. */
  view = [[FlippedIconsView alloc] init];
  scroll = [[[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 600, 400)] autorelease];
  [scroll setHasVerticalScroller:YES];
  [scroll setDocumentView:view];
  [view showContentsOfNode:[FSNode nodeWithPath:root]];
  visibleHeight = NSHeight([view visibleRect]);
  icon = [[view icons] objectAtIndex:Count / 2];

  /* Its bottom 2 points above the bottom of the window. */
  userScrollsTo(scroll, NSMaxY([icon frame]) - visibleHeight + 2);
  before = scrolledY(scroll);
  PASS(NSContainsRect([view visibleRect], [icon frame]), "the icon is in full view");
  [view scrollIconToVisible:icon];
  PASS(scrolledY(scroll) == before, "an icon in full view is not scrolled to (%.0f, was %.0f)",
       scrolledY(scroll), before);

  /* Its bottom 10 points below the bottom of the window. */
  userScrollsTo(scroll, NSMaxY([icon frame]) - visibleHeight - 10);
  [view scrollIconToVisible:icon];
  PASS(NSContainsRect([view visibleRect], [icon frame]), "a partly hidden icon is scrolled into view");
  PASS(NSMaxY([view visibleRect]) > NSMaxY([icon frame]) + 1,
       "with some room beyond it (%.0f past its edge)",
       NSMaxY([view visibleRect]) - NSMaxY([icon frame]));

  [view release];
  [fm removeFileAtPath:root handler:nil];
  [arp release];
  return 0;
}
