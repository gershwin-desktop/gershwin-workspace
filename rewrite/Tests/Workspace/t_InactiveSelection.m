/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The window with the focus draws its selection in the colour of an active
 * selection, any other keeps it in light grey (S-CORE-054, Q-A-0290).  The
 * list, column and icon views are drawn into bitmaps in a window that says it
 * is key and in one that is not, and pixels of a selected item are read. */

#import "../Platform/ApplicationTestSupport.h"
#import "GWColumnLayout.h"
#import "GWIconLayout.h"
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

/* A window becomes key only under a window manager; this one says it is. */
@interface FocusedWindow : NSWindow
@end

@implementation FocusedWindow
- (BOOL)isKeyWindow
{
  return YES;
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
  /* A row may be wider than the view; the probe stays inside it. */
  NSPoint probe = NSMakePoint(MIN(NSMaxX(row), 600) - 4, NSMidY(row));

  NSRect frame = NSMakeRect(0, 0, 600, 200);
  GWListLayout *columns = (GWListLayout *)[[GWColumnLayout alloc] initWithFrame:frame];
  GWIconLayout *icons = [[GWIconLayout alloc] initWithFrame:frame];
  /* A borderless window never becomes key. */
  NSWindow *inactive = [[NSWindow alloc] initWithContentRect:frame
                                                   styleMask:NSBorderlessWindowMask
                                                     backing:NSBackingStoreBuffered
                                                       defer:NO];
  NSWindow *focused = [[FocusedWindow alloc] initWithContentRect:frame
                                                       styleMask:NSBorderlessWindowMask
                                                         backing:NSBackingStoreBuffered
                                                           defer:NO];
  PASS(![inactive isKeyWindow], "the window does not have the focus");
  NSUInteger grey[3];
  Rgb(Capture(list, inactive), probe, grey);
  PASS(Near(grey[0], 212.0 / 255) && Near(grey[1], 212.0 / 255) && Near(grey[2], 212.0 / 255),
       "the selected row is drawn light grey without the focus (%lu %lu %lu)",
       (unsigned long)grey[0], (unsigned long)grey[1], (unsigned long)grey[2]);
  PASS([collection isSelected:[items objectAtIndex:1]],
       "the selection is kept while the window is inactive");
  NSColor *expected = [GWSelectionColor(YES) colorUsingColorSpaceName:NSCalibratedRGBColorSpace];
  NSUInteger shown[3];
  Rgb(Capture(list, focused), probe, shown);
  PASS(Near(shown[0], [expected redComponent]) && Near(shown[1], [expected greenComponent]) &&
           Near(shown[2], [expected blueComponent]) && !Near(shown[0], 212.0 / 255),
       "with the focus it is drawn in the active colour (%lu %lu %lu, %s)", (unsigned long)shown[0],
       (unsigned long)shown[1], (unsigned long)shown[2], [[expected description] UTF8String]);
  GWItem *chosen = [items objectAtIndex:1];
  columns.collection = collection;
  ((GWColumnLayout *)columns).rootPath = root;
  ((GWColumnLayout *)columns).folderPath = root;
  [columns reloadItems];
  icons.collection = collection;
  [icons tileForVisibleSize:frame.size];
  for (NSView<GWLayoutView> *view in @[ columns, icons ]) {
    NSRect part = [view rectOfPart:view == icons ? GWItemPartLabel : GWItemPartWhole
                           forItem:chosen];
    /* Left of the text, inside the row or the pill. */
    NSPoint at = NSMakePoint(view == icons ? NSMinX(part) : NSMaxX(part) - 20, NSMidY(part));
    Rgb(Capture(view, focused), at, shown);
    PASS(Near(shown[0], [expected redComponent]) && Near(shown[2], [expected blueComponent]),
         "%s draws it in the active colour too (%lu %lu %lu)", [[view className] UTF8String],
         (unsigned long)shown[0], (unsigned long)shown[1], (unsigned long)shown[2]);
  }

  [[NSFileManager defaultManager] removeItemAtPath:root error:NULL];
  END_SET("S-CORE-054 Q-A-0290 an inactive window draws its selection grey")
  [pool drain];
  return 0;
}
