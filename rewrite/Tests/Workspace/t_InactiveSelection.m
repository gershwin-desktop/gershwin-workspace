/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* A window that does not have the focus keeps its selection and draws it
 * grey (S-CORE-054, Q-A-0290).  The list view is drawn into a bitmap in a
 * window that is not key and a pixel of a selected row is read. */

#import "../Platform/ApplicationTestSupport.h"
#import "GWItemCollectionController.h"
#import "GWListLayout.h"
#import "IconLayoutStubs.h"
#import "Testing.h"

/* The stand-in collection knows no selection; this one holds one item. */
@interface SelectingCollection : GWItemCollectionController
@property (nonatomic, strong) GWItem *chosen;
@end

@implementation SelectingCollection
- (BOOL)isSelected:(GWItem *)item
{
  return item == _chosen;
}
@end

/* The pixels of the view as it draws in window; bitmap rows count from the
 * top like the view's own. */
static NSBitmapImageRep *Capture(NSView *view, NSWindow *window)
{
  [window setContentView:view];
  [window orderFront:nil];
  [view lockFocus];
  [view drawRect:[view bounds]];
  NSBitmapImageRep *rep =
      [[[NSBitmapImageRep alloc] initWithFocusedViewRect:[view bounds]] autorelease];
  [view unlockFocus];
  return rep;
}

static void Rgb(NSBitmapImageRep *rep, NSPoint at, NSUInteger out[3])
{
  NSUInteger pixel[5] = { 0 };
  [rep getPixel:pixel atX:(NSInteger)at.x y:(NSInteger)at.y];
  out[0] = pixel[0];
  out[1] = pixel[1];
  out[2] = pixel[2];
}

static BOOL Near(NSUInteger value, CGFloat component)
{
  return fabs((CGFloat)value - component * 255.0) <= 3;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  START_SET("S-CORE-054 Q-A-0290 an inactive window draws its selection grey")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  NSString *root = [[NSTemporaryDirectory()
      stringByAppendingPathComponent:[@"gwinactive-"
                                         stringByAppendingString:[[NSProcessInfo processInfo]
                                                                     globallyUniqueString]]]
      stringByResolvingSymlinksInPath];
  [[NSFileManager defaultManager] createDirectoryAtPath:root
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  NSMutableArray *items = [NSMutableArray array];
  for (NSString *name in @[ @"a.txt", @"b.txt", @"c.txt" ]) {
    NSString *path = [root stringByAppendingPathComponent:name];
    [[NSMutableData dataWithLength:3] writeToFile:path atomically:NO];
    [items addObject:[GWItem itemAtPath:path]];
  }
  SelectingCollection *collection = [[SelectingCollection alloc] init];
  collection.items = items;
  GWListLayout *list = [[GWListLayout alloc] initWithFrame:NSMakeRect(0, 0, 600, 200)];
  list.collection = collection;
  [list reloadItems];
  collection.chosen = [items objectAtIndex:1];
  NSRect row = [list rectOfPart:GWItemPartWhole forItem:[items objectAtIndex:1]];
  NSPoint probe = NSMakePoint(NSMaxX(row) - 4, NSMidY(row));

  /* A borderless window never becomes key. */
  NSWindow *inactive = [[NSWindow alloc] initWithContentRect:[list frame]
                                                   styleMask:NSBorderlessWindowMask
                                                     backing:NSBackingStoreBuffered
                                                       defer:NO];
  PASS(![inactive isKeyWindow], "the window does not have the focus");
  NSUInteger grey[3];
  Rgb(Capture(list, inactive), probe, grey);
  NSColor *expected = [[NSColor lightGrayColor] colorUsingColorSpaceName:NSCalibratedRGBColorSpace];
  PASS(Near(grey[0], [expected redComponent]) && Near(grey[1], [expected greenComponent]) &&
           Near(grey[2], [expected blueComponent]),
       "the selected row is drawn in the inactive grey");
  PASS([collection isSelected:[items objectAtIndex:1]],
       "the selection is kept while the window is inactive");

  /* No comparison with a window that has the focus: the theme this runs
   * under draws its own selection in the same grey, so the two cannot be
   * told apart by pixels there. */
  [[NSFileManager defaultManager] removeItemAtPath:root error:NULL];
  END_SET("S-CORE-054 Q-A-0290 an inactive window draws its selection grey")
  [pool drain];
  return 0;
}
