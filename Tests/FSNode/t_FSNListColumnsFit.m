/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_FSNListColumnsFit.m - a list view shows all of its columns whenever
 * they can fit: Name keeps its width and every other column stays in sight,
 * instead of Name taking the whole width and the rest moving out of view.
 * Default columns wider than the view give up width, Description first
 * and Name next, but never below their minimum widths.  Widths a folder saved are the user's and stay
 * as they are. */

#import "FSNListView.h"
#import "FSNode.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

/* A list view in a scroll view of the given width, showing dir. */
static FSNListView *listIn(NSScrollView **scroll, CGFloat width, NSString *dir)
{
  FSNListView *view;

  *scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, width, 400)];
  [*scroll setHasVerticalScroller:YES];
  [*scroll setHasHorizontalScroller:YES];
  view = [[FSNListView alloc] initWithFrame:[[*scroll contentView] bounds]
                            dataSourceClass:[FSNListViewDataSource class]];
  [*scroll setDocumentView:view];
  [view showContentsOfNode:[FSNode nodeWithPath:dir]];
  [*scroll tile];
  return view;
}

static CGFloat visibleWidth(NSScrollView *scroll)
{
  return NSWidth([[scroll contentView] bounds]);
}

static CGFloat columnsEnd(FSNListView *view)
{
  return NSMaxX([view rectOfColumn:[view numberOfColumns] - 1]);
}

/* Whether the Type column shows a common kind name uncut. */
static BOOL kindFits(FSNListView *view, NSString *kind)
{
  NSEnumerator *e = [[view tableColumns] objectEnumerator];
  NSTableColumn *c;

  while ((c = [e nextObject]) != nil) {
    if ([[c identifier] intValue] == FSNInfoKindType) {
      NSCell *cell = [[[c dataCell] copy] autorelease];

      [cell setStringValue:kind];
      return [c width] >= [cell cellSize].width;
    }
  }
  return NO;
}

static BOOL noneUnderMinimum(FSNListView *view)
{
  NSEnumerator *e = [[view tableColumns] objectEnumerator];
  NSTableColumn *c;

  while ((c = [e nextObject]) != nil) {
    if ([c width] < [c minWidth] - 0.01) {
      return NO;
    }
  }
  return YES;
}

/* The saved columns of a folder whose Name the user made very wide. */
static NSDictionary *savedWideName(void)
{
  NSMutableDictionary *cols = [NSMutableDictionary dictionary];
  int ids[] = { FSNInfoNameType, FSNInfoDateType, FSNInfoSizeType, FSNInfoKindType };
  float widths[] = { 638, 120, 80, 90 };
  float mins[] = { 100, 120, 80, 80 };
  int i;

  for (i = 0; i < 4; i++) {
    [cols setObject:[NSDictionary
                        dictionaryWithObjectsAndKeys:[NSNumber numberWithInt:i], @"position",
                                                     [NSNumber numberWithInt:ids[i]], @"identifier",
                                                     [NSNumber numberWithFloat:widths[i]], @"width",
                                                     [NSNumber numberWithFloat:mins[i]],
                                                     @"minwidth", nil]
             forKey:[NSNumber numberWithInt:ids[i]]];
  }
  return [NSDictionary dictionaryWithObject:cols forKey:@"list_view_columns"];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *dir, *saved;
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
  saved = [dir stringByAppendingPathComponent:@"saved"];
  [fm createDirectoryAtPath:saved withIntermediateDirectories:YES attributes:nil error:NULL];
  [@"x" writeToFile:[dir stringByAppendingPathComponent:@"a.txt"] atomically:NO];

  START_SET("a wide view")
  view = listIn(&scroll, 900, dir);
  columns = [view tableColumns];
  last = [columns lastObject];
  visible = visibleWidth(scroll);

  PASS([columns count] > 1, "the list has more columns than Name");
  PASS([[[columns objectAtIndex:0] identifier] intValue] == FSNInfoNameType,
       "Name is the first column");
  PASS([[columns objectAtIndex:0] width] < visible / 2,
       "Name keeps its own width instead of taking the whole view");
  PASS(columnsEnd(view) <= visible + 0.5, "the last column ends inside the view");
  PASS([last width] >= [last minWidth], "the last column is at least as wide as it must be");
  PASS(kindFits(view, @"Plain Text Document") && kindFits(view, @"Rich Text Document"),
       "the Type column shows a document kind uncut");
  RELEASE(view);
  RELEASE(scroll);
  END_SET("a wide view")

  START_SET("a view narrower than the default columns")
  view = listIn(&scroll, 600, dir);
  PASS(columnsEnd(view) <= visibleWidth(scroll) + 0.5,
       "every column is in sight (they end at %.0f of %.0f)", columnsEnd(view),
       visibleWidth(scroll));
  PASS(noneUnderMinimum(view), "no column is narrower than its minimum");
  RELEASE(view);
  RELEASE(scroll);
  END_SET("a view narrower than the default columns")

  START_SET("a view a little narrower than the default columns")
  /* The size of a new window: the default columns fit once Description,
   * which most items leave empty, gives up its width; Name keeps all of
   * its own, so names are not cut while space is left under Description. */
  view = listIn(&scroll, 700, dir);
  PASS(columnsEnd(view) <= visibleWidth(scroll) + 0.5, "every column is in sight");
  PASS([[[view tableColumns] objectAtIndex:0] width] >= 260 - 0.5,
       "Name keeps its width (%.0f) while Description can give",
       [[[view tableColumns] objectAtIndex:0] width]);
  RELEASE(view);
  RELEASE(scroll);
  END_SET("a view a little narrower than the default columns")

  START_SET("a folder that saved a wide Name")
  [[NSUserDefaults standardUserDefaults]
      registerDefaults:[NSDictionary
                           dictionaryWithObject:savedWideName()
                                         forKey:[@"viewer_at_" stringByAppendingString:saved]]];
  view = listIn(&scroll, 700, saved);
  PASS([view numberOfColumns] >= 4, "it shows the columns it saved");
  PASS([[[view tableColumns] objectAtIndex:0] width] == 638,
       "Name keeps the width the user gave it (%.0f)",
       [[[view tableColumns] objectAtIndex:0] width]);
  PASS([[[view tableColumns] objectAtIndex:1] width] == 120, "and so do the other columns");
  RELEASE(view);
  RELEASE(scroll);
  END_SET("a folder that saved a wide Name")

  START_SET("a view too narrow for every column")
  view = listIn(&scroll, 300, dir);
  PASS(noneUnderMinimum(view), "no column goes under its minimum; the list scrolls instead");
  RELEASE(view);
  RELEASE(scroll);
  END_SET("a view too narrow for every column")

  [fm removeItemAtPath:dir error:NULL];
  [arp release];
  return 0;
}
