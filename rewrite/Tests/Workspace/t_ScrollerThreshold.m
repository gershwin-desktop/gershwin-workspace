/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The icon view in a scroll view that hides its scrollers, at the sizes
 * where the vertical scroller comes and goes (S-VIEW-382).  Content that
 * fits only without the scroller must not lay out for one width, show the
 * scroller, lay out for the other and hide it again: every size settles
 * within two layouts, and a second pass at the same size changes nothing. */

#import "../Platform/ApplicationTestSupport.h"
#import "GWLayoutHost.h"
#import "Testing.h"

#import "GWIconLayout.h"
#import "GWItemCollectionController.h"
#import "IconLayoutStubs.h"

/* Counts how deep the layout calls itself back and stops a runaway loop, so
 * the test reports it instead of running out of stack. */
@interface DepthIconLayout : GWIconLayout {
@public
  NSUInteger _depth;
  NSUInteger _deepest;
}
@end

@implementation DepthIconLayout
- (void)tileForVisibleSize:(NSSize)size
{
  if (_depth >= 12) {
    return;
  }
  _depth++;
  _deepest = MAX(_deepest, _depth);
  [super tileForVisibleSize:size];
  _depth--;
}
@end

static NSUInteger Reloads(GWIconLayout *layout)
{
  return [[layout valueForKey:@"_reloadCount"] unsignedIntegerValue];
}

static NSArray *Pictures(NSUInteger count)
{
  NSMutableArray *items = [NSMutableArray array];
  for (NSUInteger i = 0; i < count; i++) {
    NSString *name =
        [NSString stringWithFormat:@"Screenshot 2026-12-24 at 10.%02lu.17.png", (unsigned long)i];
    [items addObject:[[[GWItem alloc] initWithFolder:@"/nonexistent-gw-threshold"
                                                name:name
                                                kind:GWItemKindFile
                                            identity:[GWItemIdentity identityWithName:name]]
                         autorelease]];
  }
  return items;
}

/* The viewer's scroll view: both scrollers, hidden when not needed. */
static NSScrollView *ScrollWith(DepthIconLayout **layout, NSArray *items)
{
  NSScrollView *scroll =
      [[[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 500, 400)] autorelease];
  [scroll setHasVerticalScroller:YES];
  [scroll setHasHorizontalScroller:YES];
  [scroll setAutohidesScrollers:YES];
  DepthIconLayout *view =
      [[[DepthIconLayout alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)] autorelease];
  view.wideCells = YES;
  GWItemCollectionController *collection = [[[GWItemCollectionController alloc] init] autorelease];
  collection.items = items;
  view.collection = collection;
  [scroll setDocumentView:view];
  *layout = view;
  return scroll;
}

/* Resizes the scroll view as the viewer does, and tiles the layout for it. */
static void Resize(NSScrollView *scroll, GWIconLayout *layout, NSSize size)
{
  [scroll setFrame:NSMakeRect(0, 0, size.width, size.height)];
  [layout tileForVisibleSize:[scroll contentSize]];
}

/* The height of the content at a width with nothing to scroll, laid out by
 * a view of its own outside any scroll view. */
static CGFloat ContentHeight(GWIconLayout *alone, CGFloat width)
{
  [alone tileForVisibleSize:NSMakeSize(width, 1)];
  return NSHeight([alone frame]);
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("S-VIEW-382 the icon view settles where the scroller comes and goes")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  NSArray *items = Pictures(25);
  DepthIconLayout *layout = nil;
  NSScrollView *scroll = ScrollWith(&layout, items);
  NSUInteger sizes = 0, runaway = 0, slow = 0, unstable = 0, wrong = 0, wide = 0, tight = 0;
  NSString *first = nil;
  GWIconLayout *alone =
      [[[GWIconLayout alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)] autorelease];
  alone.wideCells = YES;
  alone.collection = layout.collection;
  /* Small icons put many to a row, so the scroller's width often costs a column. */
  CGFloat iconSizes[2] = { 32, 64 };
  for (int k = 0; k < 2; k++) {
    layout.iconSize = iconSizes[k];
    alone.iconSize = iconSizes[k];
    for (CGFloat width = 300; width <= 760; width += 1) {
      NSAutoreleasePool *step = [NSAutoreleasePool new];
      /* The scroll view's height at which the content just fits with nothing
       * to scroll, give or take a few points. */
      NSSize full = [NSScrollView contentSizeForFrameSize:NSMakeSize(width, 100)
                                    hasHorizontalScroller:NO
                                      hasVerticalScroller:NO
                                               borderType:[scroll borderType]];
      NSSize narrow = [NSScrollView contentSizeForFrameSize:NSMakeSize(width, 100)
                                      hasHorizontalScroller:NO
                                        hasVerticalScroller:YES
                                                 borderType:[scroll borderType]];
      CGFloat fits = ContentHeight(alone, full.width) + (100 - full.height);
      CGFloat fitsNarrow = ContentHeight(alone, narrow.width) + (100 - full.height);
      /* Around the height the content needs at the full width, and around the
       * one it needs beside the scroller. */
      for (CGFloat height = fits - 3; height <= fitsNarrow + 4; height += 1) {
        if (height > fits + 4 && height < fitsNarrow - 3) {
          height = fitsNarrow - 3;
        }
        NSSize size = NSMakeSize(width, height);
        layout->_deepest = 0;
        NSUInteger before = Reloads(layout);
        Resize(scroll, layout, size);
        NSUInteger passes = Reloads(layout) - before;
        NSRect frame = [layout frame];
        sizes++;
        if (layout->_deepest >= 12) {
          runaway++;
        }
        if (passes > 2) {
          slow++;
        }
        /* A second pass at the same size gives the same frame and lays out nothing. */
        before = Reloads(layout);
        Resize(scroll, layout, size);
        if (!NSEqualRects(frame, [layout frame]) || Reloads(layout) != before) {
          unstable++;
        }
        /* The scroller is shown exactly when the document is taller than the room. */
        NSSize room = [scroll contentSize];
        BOOL needs = NSHeight([layout frame]) > room.height;
        if (needs != ([scroll hasVerticalScroller] && ![[scroll verticalScroller] isHidden])) {
          wrong++;
        }
        /* The case that matters: the content fits only without the scroller. */
        if (!needs && height < fitsNarrow - 1) {
          tight++;
        }
        /* Icons on the grid never need the horizontal scroller (S-VIEW-342). */
        if (NSWidth([layout frame]) > room.width) {
          wide++;
        }
        if (first == nil &&
            (layout->_deepest >= 12 || passes > 2 || needs != [scroll hasVerticalScroller])) {
          first = [[NSString alloc]
              initWithFormat:@"%@ passes %lu depth %lu doc %@ room %@", NSStringFromSize(size),
                             (unsigned long)passes, (unsigned long)layout->_deepest,
                             NSStringFromSize([layout frame].size), NSStringFromSize(room)];
        }
      }
      [step release];
    }
  }
  PASS(sizes > 2000, "%lu sizes around the threshold were tried", (unsigned long)sizes);
  PASS(tight > 50, "%lu of them fit only without the scroller", (unsigned long)tight);
  PASS(runaway == 0, "no size lays out in a loop (%lu did; first %s)", (unsigned long)runaway,
       [first UTF8String]);
  PASS(slow == 0, "every size settles within two layouts (%lu took more)", (unsigned long)slow);
  PASS(unstable == 0, "a second pass at the same size changes nothing (%lu changed)",
       (unsigned long)unstable);
  PASS(wrong == 0, "the vertical scroller shows exactly when the content is taller (%lu wrong)",
       (unsigned long)wrong);
  PASS(wide == 0, "the grid never needs the horizontal scroller (%lu did)", (unsigned long)wide);
  END_SET("S-VIEW-382 the icon view settles where the scroller comes and goes")

  [pool release];
  return 0;
}
