/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The facts a folder's preview shows (S-LOOK-106, S-LOOK-010): the count
 * leaves out names a folder window hides, and the size added up on a
 * worker thread is dropped when the view has gone.  The page of a text
 * file in the preview column and pane can be read (S-LOOK-202). */

#import "../Platform/ApplicationTestSupport.h"
#import "GWLookInsidePreview.h"
#import "Testing.h"
#import <objc/runtime.h>

/* What the preview takes from the rest of the application; nothing is drawn here. */
NSImage *GWIconForItem(GWItem *item, CGFloat size)
{
  return nil;
}

/* The page inside a text file's compact preview, in its view. */
@interface NSView (TextPage)
- (NSRect)pageRect;
@end

/* The lines of a file's facts. */
@interface NSView (FactLines)
- (NSArray *)lines;
@end

static id FieldOf(id object, const char *name)
{
  Ivar ivar = class_getInstanceVariable([object class], name);
  return ivar != NULL ? object_getIvar(object, ivar) : nil;
}

/* The facts view in a preview, itself or one inside it. */
static NSView *FactsIn(NSView *view)
{
  if ([view respondsToSelector:@selector(lines)]) {
    return view;
  }
  for (NSView *sub in [view subviews]) {
    NSView *found = FactsIn(sub);
    if (found != nil) {
      return found;
    }
  }
  return nil;
}

static NSString *MakeFolderWith(NSArray *names)
{
  NSString *root = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"gw-facts-%d-%lu", getpid(),
                                                                (unsigned long)random()]];
  [[NSFileManager defaultManager] createDirectoryAtPath:root
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  for (NSString *name in names) {
    [[NSData dataWithBytes:"0123456789" length:10]
        writeToFile:[root stringByAppendingPathComponent:name]
         atomically:NO];
  }
  return root;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  if (!StartApplicationServer()) {
    printf("SKIP: no private X server\n");
    return 0;
  }
  NSString *root = MakeFolderWith(@[ @"a.txt", @"b.txt", @".hidden", @".DS_Store" ]);
  NSRect frame = NSMakeRect(0, 0, 200, 200);

  START_SET("Q-C-0214 the folder preview lists no dot files")
  NSView *view = [GWLookInsidePreview viewForPath:root frame:frame style:GWPreviewStyleCompact];
  PASS_EQUAL(FieldOf(view, "_count"), @"2 items", "only the two visible names are counted");
  END_SET("Q-C-0214 the folder preview lists no dot files")

  START_SET("S-LOOK-107 the facts name the item in full")
  [[NSUserDefaults standardUserDefaults] setInteger:2 forKey:@"GSFilenameExtensionDisplayMode"];
  NSString *other = [root stringByAppendingPathComponent:@"data.qqq"];
  [[NSData dataWithBytes:"\0\1\2\3" length:4] writeToFile:other atomically:NO];
  NSView *facts = FactsIn([GWLookInsidePreview viewForPath:other
                                                     frame:frame
                                                     style:GWPreviewStyleFull]);
  PASS(
      [facts respondsToSelector:@selector(lines)] &&
          [[[facts lines] firstObject] isEqual:@"data.qqq"],
      "the name keeps its extension while the windows hide every extension (%s)",
      [[[facts respondsToSelector:@selector(lines)] ? [facts lines] : nil description] UTF8String]);
  [[NSUserDefaults standardUserDefaults] removeObjectForKey:@"GSFilenameExtensionDisplayMode"];
  [[NSFileManager defaultManager] removeItemAtPath:other error:NULL];
  END_SET("S-LOOK-107 the facts name the item in full")

  START_SET("Q-C-0208 a folder size that arrives late is dropped")
  NSView *gone = [GWLookInsidePreview viewForPath:root frame:frame style:GWPreviewStyleCompact];
  PASS_EQUAL(FieldOf(gone, "_size"), @"--", "the size is not known at first");
  /* The view leaves its window: the result of the worker must not show. */
  NSWindow *window = [[NSWindow alloc] initWithContentRect:frame
                                                 styleMask:NSBorderlessWindowMask
                                                   backing:NSBackingStoreBuffered
                                                     defer:YES];
  [[window contentView] addSubview:gone];
  [gone removeFromSuperview];
  [window release];
  [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.5]];
  PASS_EQUAL(FieldOf(gone, "_size"), @"--", "a cancelled view keeps showing no size");

  NSView *shown = [GWLookInsidePreview viewForPath:root frame:frame style:GWPreviewStyleCompact];
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:5];
  while ([FieldOf(shown, "_size") isEqual:@"--"] && [limit timeIntervalSinceNow] > 0) {
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
  }
  PASS(![FieldOf(shown, "_size") isEqual:@"--"], "a view that stays gets the size from the worker");
  END_SET("Q-C-0208 a folder size that arrives late is dropped")

  START_SET("S-LOOK-202 the page of a text file shows its lines apart")
  NSString *note = [root stringByAppendingPathComponent:@"note.txt"];
  /* No letter reaches below the line, so lines stay apart in any font. */
  [@"hello world\nThe cat ate the bread on the mat\nLast line of the file\n"
      writeToFile:note
       atomically:NO
         encoding:NSUTF8StringEncoding
            error:NULL];
  /* The picture area of a column 205 points wide. */
  NSRect area = NSMakeRect(0, 0, 204, 189);
  NSView *page = [GWLookInsidePreview viewForPath:note frame:area style:GWPreviewStyleCompact];
  NSWindow *host = [[NSWindow alloc] initWithContentRect:area
                                               styleMask:NSBorderlessWindowMask
                                                 backing:NSBackingStoreBuffered
                                                   defer:NO];
  [[host contentView] addSubview:page];
  [page lockFocus];
  [[NSColor whiteColor] set];
  NSRectFill([page bounds]);
  [page drawRect:[page bounds]];
  NSBitmapImageRep *rep =
      [[[NSBitmapImageRep alloc] initWithFocusedViewRect:[page bounds]] autorelease];
  [page unlockFocus];
  /* Only the inside of the page, not its frame and shadow; ink is what is
   * at least half as dark as the darkest of it, whatever font and
   * smoothing the machine draws with. */
  NSRect sheet = NSInsetRect([(id)page pageRect], 2, 2);
  NSInteger width = [rep pixelsWide], height = [rep pixelsHigh];
  CGFloat *light = calloc(width * height, sizeof(CGFloat));
  CGFloat darkest = 1;
  for (NSInteger y = NSMinY(sheet); y < NSMaxY(sheet) && y < height; y++) {
    for (NSInteger x = NSMinX(sheet); x < NSMaxX(sheet) && x < width; x++) {
      NSColor *c = [[rep colorAtX:x y:y] colorUsingColorSpaceName:NSCalibratedRGBColorSpace];
      light[y * width + x] = ([c redComponent] + [c greenComponent] + [c blueComponent]) / 3;
      darkest = MIN(darkest, light[y * width + x]);
    }
  }
  CGFloat inkBelow = (darkest + 1) / 2;
  NSInteger left = NSIntegerMax, right = -1, bands = 0, lastInk = -10;
  NSMutableString *rows = [NSMutableString string];
  for (NSInteger y = NSMinY(sheet); y < NSMaxY(sheet) && y < height; y++) {
    BOOL ink = NO;
    for (NSInteger x = NSMinX(sheet); x < NSMaxX(sheet) && x < width; x++) {
      if (light[y * width + x] < inkBelow) {
        ink = YES;
        left = MIN(left, x);
        right = MAX(right, x);
      }
    }
    if (ink) {
      [rows appendFormat:@" %ld", (long)y];
      if (y > lastInk + 1) {
        bands++;
      }
      lastInk = y;
    }
  }
  free(light);
  NSLog(@"text page %@: darkest %.2f, ink x %ld to %ld, rows%@", NSStringFromRect(sheet),
        (double)darkest, (long)left, (long)right, rows);
  PASS(darkest < 0.5, "the text is drawn dark on the page (darkest %.2f)", (double)darkest);
  PASS(right - left >= NSWidth(sheet) * 0.45 && right - left < NSWidth(sheet),
       "the longest line is set large enough to read: %ld points of a %g point page",
       (long)(right - left), (double)NSWidth(sheet));
  PASS(bands == 3, "the three lines stand apart (%ld bands of ink)", (long)bands);
  [page removeFromSuperview];
  [host release];
  END_SET("S-LOOK-202 the page of a text file shows its lines apart")

  [[NSFileManager defaultManager] removeItemAtPath:root error:NULL];
  [pool release];
  return 0;
}
