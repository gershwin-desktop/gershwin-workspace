/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_FSNListColumnsFit.m - a list view that is wider than its columns shows
 * all of them: Name keeps its width and every other column stays in sight,
 * instead of Name taking the whole width and the rest moving out of view. */

#import "FSNListView.h"
#import "FSNode.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *dir;
  NSScrollView *scroll;
  FSNListView *view;
  NSArray *columns;
  NSTableColumn *last;
  CGFloat visible;

  /* Views and a scroll view are all this needs, but AppKit wants a display
   * server before it will make any of them. */
  if (getenv("DISPLAY") == NULL) {
    printf("no DISPLAY, skipping\n");
    [arp release];
    return 0;
  }
  [NSApplication sharedApplication];

  dir = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"t_FSNListColumnsFit_%d",
                                                                (int)getpid()]];
  [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
  [@"x" writeToFile:[dir stringByAppendingPathComponent:@"a.txt"] atomically:NO];

  scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 900, 400)];
  [scroll setHasVerticalScroller:YES];
  [scroll setHasHorizontalScroller:YES];
  view = [[FSNListView alloc] initWithFrame:[[scroll contentView] bounds]
                            dataSourceClass:[FSNListViewDataSource class]];
  [scroll setDocumentView:view];
  [view showContentsOfNode:[FSNode nodeWithPath:dir]];
  [scroll tile];

  columns = [view tableColumns];
  last = [columns lastObject];
  visible = NSWidth([[scroll contentView] bounds]);

  PASS([columns count] > 1, "the list has more columns than Name");
  PASS([[[columns objectAtIndex:0] identifier] intValue] == FSNInfoNameType,
       "Name is the first column");
  PASS([[columns objectAtIndex:0] width] < visible / 2,
       "Name keeps its own width instead of taking the whole view");
  PASS(NSMaxX([view rectOfColumn:[columns count] - 1]) <= visible + 0.5,
       "the last column ends inside the view");
  PASS([last width] >= [last minWidth], "the last column is at least as wide as it must be");

  [fm removeItemAtPath:dir error:NULL];
  RELEASE(view);
  RELEASE(scroll);
  [arp release];
  return 0;
}
