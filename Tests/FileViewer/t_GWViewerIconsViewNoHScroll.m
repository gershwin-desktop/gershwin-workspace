/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_GWViewerIconsViewNoHScroll - the scrollers of a browsing window in
 * icon view hold still while the window is resized.  At a fractional scale
 * factor the visible width is a fraction of a unit, and the last column of
 * icons, whose frames are whole units, ended that fraction past it: the
 * view took that as overflow and made itself a margin wider, which brought
 * up the horizontal scroller, which the next step took away again.  The
 * scrollers blinked all through a resize.
 *
 * The test resizes a real GWViewerIconsView in a real scroll view, by whole
 * screen pixels at scale factors 1 and 1.2, narrower and wider again, and
 * counts how often a scroller is turned on or off.  Arranged icons fill the
 * width and need no scroller in either direction here; icons that keep their
 * places need the horizontal scroller once, from the width they no longer
 * fit in. */

#import "FSNIcon.h"
#import "FSNode.h"
#import "GWViewerIconsView.h"
#import "GWViewersManager.h"
#import "Testing.h"
#import "Workspace.h"
#import <AppKit/AppKit.h>

/* GWViewerIconsView.m talks to these only from event handlers this test
 * never sends; they are here so the class can be linked on its own. */
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wincomplete-implementation"
#pragma clang diagnostic ignored "-Wprotocol"
@implementation GWViewersManager
+ (GWViewersManager *)viewersManager
{
  return nil;
}
@end

@implementation Workspace
+ (Workspace *)gworkspace
{
  return nil;
}
@end
#pragma clang diagnostic pop

BOOL GWForeignWindowIsUnderPointer(void)
{
  return NO;
}

#include "../../Workspace/FileViewer/GWViewerIconsView.m"

/* A scroll view that counts how often it turns a scroller on or off: more
 * than once in one resize step is a scroller that blinks. */
@interface NSScrollView (AutohidePrivate)
- (void)_setHasVertScroller:(BOOL)flag;
- (void)_setHasHorizScroller:(BOOL)flag;
@end

@interface CountingScrollView : NSScrollView {
@public
  NSUInteger switches;
}
@end

@implementation CountingScrollView
- (void)_setHasVertScroller:(BOOL)flag
{
  if (flag != [self hasVerticalScroller]) {
    switches++;
  }
  [super _setHasVertScroller:flag];
}

- (void)_setHasHorizScroller:(BOOL)flag
{
  if (flag != [self hasHorizontalScroller]) {
    switches++;
  }
  [super _setHasHorizScroller:flag];
}
@end

/* What a live resize narrower and wider again showed. */
typedef struct {
  NSUInteger steps;
  NSUInteger blinks;     /* steps that turned a scroller off and on again, or on and off */
  NSUInteger switches;   /* scroller changes over the whole resize */
  NSUInteger mismatches; /* steps that ended with a scroller the document does not need */
  NSUInteger unlike;     /* sizes whose scrollers differ on the way back */
} Sweep;

static Sweep sweep(GWViewerIconsView *view, CountingScrollView *scroll, CGFloat scale)
{
  Sweep s = { 0, 0, 0, 0, 0 };
  BOOL down[91][2];
  NSInteger pass;
  NSInteger i;
  /* Window units per screen pixel: a live resize moves the window by whole
   * pixels, which are fractions of a unit at a scale factor above 1. */
  CGFloat unit = 1.0 / scale;

  for (pass = 0; pass < 2; pass++) {
    for (i = 0; i <= 90; i++) {
      NSInteger k = (pass == 0) ? i : 90 - i;
      NSClipView *clip = [scroll contentView];
      NSSize doc, area;
      BOOL needsH, needsV;

      scroll->switches = 0;
      [scroll setFrameSize:NSMakeSize(480.0 - k * 2.0 * unit, 360.0 - k * unit)];
      if (scroll->switches > 1) {
        s.blinks++;
      }
      s.switches += scroll->switches;

      doc = [view frame].size;
      area = [clip bounds].size;
      needsH = doc.width > area.width + 1.0;
      needsV = doc.height > area.height + 1.0;
      if (([scroll hasHorizontalScroller] && !needsH && doc.width <= area.width &&
           [scroll hasVerticalScroller] == needsV) ||
          ([scroll hasVerticalScroller] && !needsV && doc.height <= area.height &&
           [scroll hasHorizontalScroller] == needsH)) {
        s.mismatches++;
      }
      if (pass == 0) {
        down[k][0] = [scroll hasHorizontalScroller];
        down[k][1] = [scroll hasVerticalScroller];
      } else if (down[k][0] != [scroll hasHorizontalScroller]
                 || down[k][1] != [scroll hasVerticalScroller]) {
        s.unlike++;
      }
      s.steps++;
    }
  }
  return s;
}

static void report(NSString *what, Sweep s)
{
  NSLog(@"%@: %lu steps, %lu blinking, %lu scroller changes, %lu with a needless scroller, "
        @"%lu unlike on the way back",
        what, (unsigned long)s.steps, (unsigned long)s.blinks, (unsigned long)s.switches,
        (unsigned long)s.mismatches, (unsigned long)s.unlike);
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSArray *names =
      [NSArray arrayWithObjects:@"Bundles", @"ColorPickers", @"CoreServices", @"Documentation",
                                @"DTDs", @"Fonts", @"Headers", @"Images", @"KeyBindings",
                                @"Makefiles", @"MenuExtras", @"PostScript", @"Preferences",
                                @"Services", @"Sounds", @"Themes", @"Tools", @"WebKit", @"Bundles2",
                                @"Frameworks", @"Libraries", @"Keyboards", @"Scripts", nil];
  NSString *dir;
  NSWindow *window;
  CountingScrollView *scroll;
  GWViewerIconsView *view;
  Sweep unplaced, arranged;
  NSUInteger i;

  if (getenv("DISPLAY") == NULL) {
    printf("no DISPLAY, skipping\n");
    [arp release];
    return 0;
  }
  [NSApplication sharedApplication];

  dir = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"t_GWViewerIconsViewNoHScroll_%d",
                                                                (int)getpid()]];
  [fm removeFileAtPath:dir handler:nil];
  [fm createDirectoryAtPath:dir attributes:nil];
  for (i = 0; i < [names count]; i++) {
    [fm createDirectoryAtPath:[dir stringByAppendingPathComponent:[names objectAtIndex:i]]
                   attributes:nil];
  }

  window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 900, 700)
                                       styleMask:NSBorderlessWindowMask
                                         backing:NSBackingStoreBuffered
                                           defer:YES];
  /* Configured as GWViewer configures the scroll view of an icon view. */
  scroll = [[CountingScrollView alloc] initWithFrame:NSMakeRect(0, 40, 480, 360)];
  [scroll setHasHorizontalScroller:YES];
  [scroll setHasVerticalScroller:YES];
  [scroll setAutohidesScrollers:YES];
  [[window contentView] addSubview:scroll];

  view = [[GWViewerIconsView alloc] initForViewer:nil];
  [scroll setDocumentView:view];
  [view showContentsOfNode:[FSNode nodeWithPath:dir]];

  for (i = 0; i < 2; i++) {
    CGFloat scale = (i == 0) ? 1.0 : 1.2;

    [view setArrangement:FSNIconsArrangeNone];
    unplaced = sweep(view, scroll, scale);
    report([NSString stringWithFormat:@"free, scale %.1f", scale], unplaced);
    PASS(unplaced.blinks == 0 && unplaced.switches <= 2,
         "icons that keep their places: the horizontal scroller comes once and goes once "
         "(scale %.1f)",
         scale);
    PASS(unplaced.mismatches == 0, "and none is left up that is not needed (scale %.1f)", scale);

    [view setArrangement:FSNIconsArrangeName];
    arranged = sweep(view, scroll, scale);
    report([NSString stringWithFormat:@"arranged, scale %.1f", scale], arranged);
    PASS(arranged.blinks == 0 && arranged.switches == 0,
         "icons arranged by name: no scroller comes or goes (scale %.1f)", scale);
    PASS(arranged.mismatches == 0, "and none is left up that is not needed (scale %.1f)", scale);
  }

  [view release];
  [scroll release];
  [window release];
  [fm removeFileAtPath:dir handler:nil];
  [arp release];
  return 0;
}
