/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_GWSearchControllerResults - the window showing a search hears each
 * time the number of results changes, so its status line can follow the
 * results as they arrive, not only the count when the search began. */

#import "GWSearchController.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

@interface FakeSearchWindow : NSObject <GWSearchControllerWindow> {
@public
  NSUInteger told;
}
@end

@implementation FakeSearchWindow
- (void)searchControllerNeedsLayout:(GWSearchController *)controller
{
}
- (void)searchControllerDidChangeTitle:(GWSearchController *)controller
{
}
- (void)searchControllerSave:(GWSearchController *)controller
{
}
- (void)searchControllerDidChangeResults:(GWSearchController *)controller
{
  told++;
}
@end

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  FakeSearchWindow *win = [[FakeSearchWindow new] autorelease];
  GWSearchQuery *query = [[GWSearchQuery new] autorelease];
  GWSearchController *controller;
  NSString *dir = NSTemporaryDirectory();

  [NSApplication sharedApplication];
  [query setFolderPath:dir];
  controller = [[[GWSearchController alloc] initWithQuery:query window:win] autorelease];

  START_SET("the window follows the results");
  win->told = 0;
  [controller
      searchEngine:nil
      didFindPaths:[NSArray arrayWithObjects:[dir stringByAppendingPathComponent:@"a"],
                                             [dir stringByAppendingPathComponent:@"b"], nil]];
  PASS(win->told == 1, "it hears when results arrive");
  win->told = 0;
  [controller searchEngine:nil
              didFindPaths:[NSArray arrayWithObject:[dir stringByAppendingPathComponent:@"a"]]];
  PASS(win->told == 0, "but not when a batch adds nothing new");
  win->told = 0;
  [controller restart];
  PASS(win->told >= 1, "and when a new search clears them");
  END_SET("the window follows the results");

  [controller invalidate];
  [arp release];
  return 0;
}
