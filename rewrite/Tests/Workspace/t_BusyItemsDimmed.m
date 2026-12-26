/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* An item of a running operation is drawn dimmed, as a cut item is, in the
 * list, column and icon views; the column view dims its name too, so the
 * item looks dimmed also without icons (S-OPS-007a, S-CORE-031).  Each view
 * is drawn into a bitmap with the item plain, cut and busy. */

#import "../Platform/ApplicationTestSupport.h"
#import "GWColumnLayout.h"
#import "GWIconLayout.h"
#import "GWItemCollectionController.h"
#import "GWListLayout.h"
#import "IconLayoutStubs.h"
#import "Testing.h"

static NSBitmapImageRep *Capture(NSView *view, NSWindow *window)
{
  [window setContentView:view];
  [window orderFront:nil];
  [view lockFocus];
  /* What the view leaves transparent reads as white, not as black. */
  [[NSColor whiteColor] set];
  NSRectFill([view bounds]);
  [view drawRect:[view bounds]];
  NSBitmapImageRep *rep =
      [[[NSBitmapImageRep alloc] initWithFocusedViewRect:[view bounds]] autorelease];
  [view unlockFocus];
  return rep;
}

/* The darkest grey of rect (bitmap rows from the top, as the flipped views
 * draw), logged so a failure in CI shows the numbers. */
static NSUInteger Darkest(NSBitmapImageRep *rep, NSRect rect, const char *what)
{
  NSUInteger darkest = 255 * 3;
  for (NSInteger y = (NSInteger)NSMinY(rect); y < (NSInteger)NSMaxY(rect); y++) {
    for (NSInteger x = (NSInteger)NSMinX(rect); x < (NSInteger)NSMaxX(rect); x++) {
      if (x < 0 || y < 0 || x >= [rep pixelsWide] || y >= [rep pixelsHigh]) {
        continue;
      }
      NSUInteger pixel[5] = { 0 };
      [rep getPixel:pixel atX:x y:y];
      darkest = MIN(darkest, pixel[0] + pixel[1] + pixel[2]);
    }
  }
  NSLog(@"%s: darkest %lu in %@", what, (unsigned long)darkest / 3, NSStringFromRect(rect));
  return darkest / 3;
}

static BOOL SameBitmaps(NSBitmapImageRep *a, NSBitmapImageRep *b)
{
  if ([a pixelsWide] != [b pixelsWide] || [a pixelsHigh] != [b pixelsHigh]) {
    return NO;
  }
  NSInteger length = [a bytesPerRow] * [a pixelsHigh];
  return [a bytesPerRow] == [b bytesPerRow] && memcmp([a bitmapData], [b bitmapData], length) == 0;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  START_SET("S-OPS-007a an item of a running operation is drawn dimmed")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  NSString *root = [[NSTemporaryDirectory()
      stringByAppendingPathComponent:[@"gwbusydim-"
                                         stringByAppendingString:[[NSProcessInfo processInfo]
                                                                     globallyUniqueString]]]
      stringByResolvingSymlinksInPath];
  [[NSFileManager defaultManager] createDirectoryAtPath:root
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  NSMutableArray *items = [NSMutableArray array];
  for (NSString *name in @[ @"HHHHHH.txt", @"other.txt" ]) {
    NSString *path = [root stringByAppendingPathComponent:name];
    [[NSMutableData dataWithLength:3] writeToFile:path atomically:NO];
    [items addObject:[GWItem itemAtPath:path]];
  }
  GWItem *item = [items objectAtIndex:0];
  GWItemCollectionController *collection = [[GWItemCollectionController alloc] init];
  collection.items = items;
  NSRect frame = NSMakeRect(0, 0, 600, 200);
  NSWindow *window = [[NSWindow alloc] initWithContentRect:frame
                                                 styleMask:NSBorderlessWindowMask
                                                   backing:NSBackingStoreBuffered
                                                     defer:NO];
  GWListLayout *list = [[GWListLayout alloc] initWithFrame:frame];
  list.collection = collection;
  [list reloadItems];
  GWColumnLayout *columns = [[GWColumnLayout alloc] initWithFrame:frame];
  columns.collection = collection;
  columns.rootPath = root;
  columns.folderPath = root;
  [columns reloadItems];
  GWIconLayout *icons = [[GWIconLayout alloc] initWithFrame:frame];
  icons.collection = collection;
  [icons tileForVisibleSize:frame.size];

  for (NSView<GWLayoutView> *view in @[ list, columns, icons ]) {
    const char *name = [[view className] UTF8String];
    NSRect part = [view rectOfPart:GWItemPartLabel forItem:item];
    part = NSIntersectionRect(part, [view bounds]);
    item.cut = NO;
    item.busy = NO;
    NSBitmapImageRep *plain = Capture(view, window);
    item.cut = YES;
    NSBitmapImageRep *cut = Capture(view, window);
    item.cut = NO;
    item.busy = YES;
    NSBitmapImageRep *busy = Capture(view, window);
    item.busy = NO;
    NSUInteger plainText = Darkest(plain, part, name);
    NSUInteger busyText = Darkest(busy, part, name);
    PASS(item.dimmed == NO, "the item is plain again");
    PASS(SameBitmaps(busy, cut), "%s draws a busy item exactly as a cut one", name);
    PASS(!SameBitmaps(busy, plain), "%s draws it differently from a plain one", name);
    /* Black text at 0.4 over a light background stays far from black. */
    PASS(plainText < 90 && busyText > plainText + 60,
         "%s draws its name dimmed (darkest %lu plain, %lu busy)", name, (unsigned long)plainText,
         (unsigned long)busyText);
    NSRect icon = NSIntersectionRect([view rectOfPart:GWItemPartIcon forItem:item], [view bounds]);
    NSUInteger plainIcon = Darkest(plain, icon, name);
    NSUInteger busyIcon = Darkest(busy, icon, name);
    PASS(busyIcon > plainIcon + 20, "%s draws its icon dimmed (darkest %lu plain, %lu busy)", name,
         (unsigned long)plainIcon, (unsigned long)busyIcon);
  }

  [[NSFileManager defaultManager] removeItemAtPath:root error:NULL];
  END_SET("S-OPS-007a an item of a running operation is drawn dimmed")
  [pool drain];
  return 0;
}
