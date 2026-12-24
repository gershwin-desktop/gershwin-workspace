/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The Progress window and its rows (S-OPS-203, S-OPS-204): width, how many
 * rows show before a scroller appears, the top edge that stays, the window's
 * make, and what a row holds. */

#import "../Platform/ApplicationTestSupport.h"
#import "GWOperationsProgress.h"
#import "Testing.h"
#import <GWCore/GWCore.h>

static NSString *P(NSString *a, NSString *b)
{
  return [a stringByAppendingPathComponent:b];
}

/* The views of a window's rows, top to bottom. */
static NSArray *RowsOf(NSWindow *window)
{
  for (NSView *view in [[window contentView] subviews]) {
    if ([view isKindOfClass:[NSScrollView class]]) {
      return [[(NSScrollView *)view documentView] subviews];
    }
  }
  return @[];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *files = [NSFileManager defaultManager];
  NSString *root = [[NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"gwprogwin-%@",
                                                                [[NSProcessInfo processInfo]
                                                                    globallyUniqueString]]]
      stringByResolvingSymlinksInPath];
  GWTrash *trash = [[[GWTrash alloc] initWithPath:P(root, @"Trash")] autorelease];
  GWOperationQueue *queue = [[[GWOperationQueue alloc] initWithTrash:trash] autorelease];
  queue.protectedPaths = @[];
  queue.postsDistributedNotifications = NO;
  queue.defaults = [[[NSUserDefaults alloc] init] autorelease];
  NSMutableArray *operations = [NSMutableArray array];
  for (int i = 0; i < 5; i++) {
    NSString *name = [NSString stringWithFormat:@"f%d.txt", i];
    /* Each operation has its own folders, as the queue serializes those that
     * share a destination. */
    NSString *src = P(root, [NSString stringWithFormat:@"src%d", i]);
    NSString *dst = P(root, [NSString stringWithFormat:@"dst%d", i]);
    [files createDirectoryAtPath:src withIntermediateDirectories:YES attributes:nil error:NULL];
    [files createDirectoryAtPath:dst withIntermediateDirectories:YES attributes:nil error:NULL];
    [[NSMutableData dataWithLength:4] writeToFile:P(src, name) atomically:NO];
    NSError *refusal = nil;
    GWOperation *operation =
        [queue addRequest:[GWOperationRequest requestWithKind:GWOperationKindCopy
                                                       source:src
                                                  destination:dst
                                                        names:@[ name ]]
                 delegate:nil
                    error:&refusal];
    if (operation == nil) {
      NSLog(@"refused: %@", refusal);
    }
    if (operation != nil) {
      [operations addObject:operation];
    }
  }

  START_SET("S-OPS-203 the window is 460 wide and as tall as its rows, four at most")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  GWOperationsProgress *progress = [GWOperationsProgress sharedProgress];
  PASS([operations count] == 5, "five operations to show");
  [progress addOperation:[operations objectAtIndex:0]];
  NSPanel *window = progress.window;
  PASS(window != nil, "the first row makes the window");
  NSRect content = [window contentRectForFrameRect:[window frame]];
  PASS(NSWidth(content) == 460 && NSHeight(content) == 64, "one row is 460 by 64 points");
  /* Well inside the screen, so nothing keeps the frame from where it is put. */
  [window setFrameTopLeftPoint:NSMakePoint(100, 600)];
  CGFloat top = NSMaxY([window frame]);
  [progress addOperation:[operations objectAtIndex:1]];
  content = [window contentRectForFrameRect:[window frame]];
  PASS(NSHeight(content) == 2 * 64 + 1, "two rows are two rows and a separating point");
  PASS(NSMaxY([window frame]) == top, "the top edge stays where it is as rows come");
  [progress addOperation:[operations objectAtIndex:2]];
  [progress addOperation:[operations objectAtIndex:3]];
  content = [window contentRectForFrameRect:[window frame]];
  PASS(NSHeight(content) == 4 * 64 + 3 && NSWidth(content) == 460,
       "four rows are shown whole, with no scroller");
  [progress addOperation:[operations objectAtIndex:4]];
  content = [window contentRectForFrameRect:[window frame]];
  PASS(NSHeight(content) == 4 * 64 + 3 && NSWidth(content) > 460,
       "a fifth row keeps the height and brings a scroller beside the rows");
  PASS(NSMaxY([window frame]) == top, "and the top edge still stays");
  [progress removeOperation:[operations objectAtIndex:4]];
  content = [window contentRectForFrameRect:[window frame]];
  PASS(NSWidth(content) == 460, "the scroller goes with the fifth row");
  END_SET("S-OPS-203 the window is 460 wide and as tall as its rows, four at most")

  START_SET("S-OPS-203 the window is titled, closable, miniaturizable and does not float")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  NSPanel *panel = [GWOperationsProgress sharedProgress].window;
  NSUInteger mask = [panel styleMask];
  PASS((mask & NSTitledWindowMask) && (mask & NSClosableWindowMask) &&
           (mask & NSMiniaturizableWindowMask),
       "titled, closable and miniaturizable");
  PASS(![panel isFloatingPanel] && ![panel hidesOnDeactivate] && [panel becomesKeyOnlyIfNeeded],
       "does not float, stays when the application is deactivated, takes the key only if needed");
  END_SET("S-OPS-203 the window is titled, closable, miniaturizable and does not float")

  START_SET("S-OPS-204 a row holds a 32 point icon, a bar, two lines and a 14 point Stop button")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  NSArray *rows = RowsOf([GWOperationsProgress sharedProgress].window);
  PASS([rows count] == 4, "four rows are in the window");
  PASS([[[rows objectAtIndex:0] superview] isOpaque],
       "the rows stand on an opaque ground, so a changed line leaves nothing behind");
  NSView *row = [rows objectAtIndex:0];
  NSImageView *icon = nil;
  NSButton *stop = nil;
  NSUInteger fields = 0;
  NSUInteger bars = 0;
  for (NSView *view in [row subviews]) {
    if ([view isKindOfClass:[NSImageView class]]) {
      icon = (NSImageView *)view;
    }
    else if ([view isKindOfClass:[NSButton class]]) {
      stop = (NSButton *)view;
    }
    else if ([view isKindOfClass:[NSTextField class]]) {
      fields++;
    }
    else if ([view isKindOfClass:[NSProgressIndicator class]]) {
      bars++;
    }
  }
  PASS(icon != nil && NSWidth([icon frame]) == 32 && NSHeight([icon frame]) == 32,
       "the icon is 32 points square");
  PASS(fields == 2 && bars == 1, "a title line, a status line and a bar");
  PASS(stop != nil && NSWidth([stop frame]) == 14 && NSHeight([stop frame]) == 14 &&
           [[stop toolTip] isEqual:@"Stop"],
       "the Stop button is 14 points square with the tooltip Stop");
  PASS(NSMinX([icon frame]) < NSMinX([stop frame]) && [rows count] > 0,
       "the icon is at the left and the Stop button at the right");
  END_SET("S-OPS-204 a row holds a 32 point icon, a bar, two lines and a 14 point Stop button")

  START_SET("S-OPS-201 the window of a later operation holds its row again")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  GWOperationsProgress *progress = [GWOperationsProgress sharedProgress];
  for (GWOperation *operation in operations) {
    [progress removeOperation:operation];
  }
  PASS(![progress.window isVisible], "the window goes with its last row");
  [progress addOperation:[operations objectAtIndex:1]];
  [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.2]];
  NSArray *rows = RowsOf(progress.window);
  NSString *title = nil;
  BOOL stops = NO;
  for (NSView *view in [[rows lastObject] subviews]) {
    if ([view isKindOfClass:[NSButton class]]) {
      stops = [(NSButton *)view isEnabled] && [[view toolTip] isEqual:@"Stop"];
    }
    else if ([view isKindOfClass:[NSTextField class]] &&
             [[(NSTextField *)view stringValue] rangeOfString:@"f1.txt"].length > 0) {
      title = [(NSTextField *)view stringValue];
    }
  }
  PASS([rows count] == 1 && title != nil && stops, "with its title and its Stop button");
  END_SET("S-OPS-201 the window of a later operation holds its row again")

  /* The window is always shown: the old "Show status window" switch is not
   * offered, and a stored "not shown" is not read. */
  START_SET("S-OPS-201 S-PREF-108 the window shows whatever an old setting says")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  [defaults registerDefaults:@{@"fopstatusnotshown" : @YES}];
  if (![defaults boolForKey:@"fopstatusnotshown"]) {
    SKIP("this account stores the window as shown")
  }
  GWOperationsProgress *progress = [GWOperationsProgress sharedProgress];
  [progress addOperation:[operations objectAtIndex:2]];
  PASS([RowsOf(progress.window) count] == 2,
       "an operation gets its row although fopstatusnotshown is true (%lu rows)",
       (unsigned long)[RowsOf(progress.window) count]);
  END_SET("S-OPS-201 S-PREF-108 the window shows whatever an old setting says")

  /* Let the copies end before the folder goes. */
  [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:1.0]];
  [files removeItemAtPath:root error:NULL];
  [pool drain];
  return 0;
}
