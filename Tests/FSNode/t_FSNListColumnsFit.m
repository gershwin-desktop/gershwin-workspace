/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_FSNListColumnsFit.m - a list view shows all of its columns whenever
 * they can fit: Name keeps its width and every other column stays in sight,
 * instead of Name taking the whole width and the rest moving out of view.
 * Default columns wider than the view give up width, Description first
 * and Name next, but never below their minimum widths.  Widths a folder saved are the user's and
 * stay as they are. */

#import "FSNFunctions.h"
#import "FSNListView.h"
#import "FSNTextCell.h"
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

/* Whether the column of the given type shows text uncut. */
static BOOL textFits(FSNListView *view, int type, NSString *text)
{
  NSEnumerator *e = [[view tableColumns] objectEnumerator];
  NSTableColumn *c;

  while ((c = [e nextObject]) != nil) {
    if ([[c identifier] intValue] == type) {
      NSCell *cell = [[[c dataCell] copy] autorelease];

      [cell setStringValue:text];
      return [c width] >= [cell cellSize].width;
    }
  }
  return NO;
}

/* The longest a date gets in a list: a two digit hour of a past afternoon,
 * named or numeric. */
static BOOL datesFit(FSNListView *view)
{
  NSCalendarDate *now = [NSCalendarDate calendarDate];
  NSCalendarDate *before = [now dateByAddingYears:0 months:0 days:-1 hours:0 minutes:0 seconds:0];
  NSCalendarDate *yesterday = [NSCalendarDate dateWithYear:[before yearOfCommonEra]
                                                     month:[before monthOfYear]
                                                       day:[before dayOfMonth]
                                                      hour:12
                                                    minute:58
                                                    second:0
                                                  timeZone:[NSTimeZone localTimeZone]];
  NSCalendarDate *older = [NSCalendarDate dateWithYear:2026
                                                 month:12
                                                   day:28
                                                  hour:12
                                                minute:58
                                                second:0
                                              timeZone:[NSTimeZone localTimeZone]];
  Class ds = [FSNListViewDataSource class];

  return textFits(view, FSNInfoDateType,
                  [ds descriptionOfDate:yesterday relativeTo:now relativeNames:YES]) &&
         textFits(view, FSNInfoDateType,
                  [ds descriptionOfDate:older relativeTo:now relativeNames:YES]);
}

/* The longest sizes: an empty file, a few hundred bytes, three digits of a
 * unit and a fraction of one. */
static BOOL sizesFit(FSNListView *view)
{
  unsigned long long sizes[] = {0, 999, 999000, 99900000};
  NSUInteger i;

  for (i = 0; i < sizeof(sizes) / sizeof(sizes[0]); i++) {
    if (!textFits(view, FSNInfoSizeType, FSNFinderSizeDescription(sizes[i], nil))) {
      return NO;
    }
  }
  return YES;
}

/* Whether every column is wide enough for its title. */
static BOOL titlesFit(FSNListView *view)
{
  NSEnumerator *e = [[view tableColumns] objectEnumerator];
  NSTableColumn *c;

  while ((c = [e nextObject]) != nil) {
    if ([c width] < [[c headerCell] cellSize].width - 0.5) {
      return NO;
    }
  }
  return YES;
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
  NSTableColumn *date;
  NSScrollView *scroll;
  FSNListView *view;
  NSArray *columns;
  NSTableColumn *last, *name, *description;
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
  PASS(textFits(view, FSNInfoKindType, @"Plain Text Document") &&
           textFits(view, FSNInfoKindType, @"Rich Text Document"),
       "the Type column shows a document kind uncut");
  PASS([[[[view tableColumnWithIdentifier:[NSNumber numberWithInt:FSNInfoKindType]] headerCell]
           stringValue] isEqual:@"Kind"],
       "the kind column is titled Kind, as View Options and Get Info name it");
  PASS(datesFit(view), "the Date Modified column shows a date with its time");
  PASS(sizesFit(view), "the Size column shows every size uncut");
  PASS([(FSNTextCell *)[[view tableColumnWithIdentifier:[NSNumber numberWithInt:FSNInfoKindType]]
           dataCell] cutsAtEnd] &&
           ![(FSNTextCell *)[[columns objectAtIndex:0] dataCell] cutsAtEnd],
       "a kind too long is shortened at its end, a name in its middle");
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
  /* The size of a new window: Description, which most items leave empty,
   * gives up its width before Name gives any, so names are not cut while
   * space is left under Description. */
  view = listIn(&scroll, 700, dir);
  name = [[view tableColumns] objectAtIndex:0];
  description = [view tableColumnWithIdentifier:[NSNumber numberWithInt:FSNInfoDescriptionType]];
  PASS(columnsEnd(view) <= visibleWidth(scroll) + 0.5, "every column is in sight");
  PASS([name width] >= 260 - 0.5 || [description width] <= [description minWidth] + 0.5,
       "Name (%.0f) gives only once Description (%.0f) is at its minimum", [name width],
       [description width]);
  PASS([name width] >= 200, "and Name keeps most of its width (%.0f)", [name width]);
  PASS(sizesFit(view), "and Size still shows every size uncut, \"Zero bytes\" too");
  PASS(titlesFit(view), "and every column shows its whole title, Description too");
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
  /* A saved width narrower than the column's title gives way to the title,
   * which takes more room in some fonts than in others. */
  date = [[view tableColumns] objectAtIndex:1];
  PASS([date width] == MAX(120, ceil([[date headerCell] cellSize].width)),
       "and so do the other columns, as far as their titles allow (%.0f)", [date width]);
  RELEASE(view);
  RELEASE(scroll);
  END_SET("a folder that saved a wide Name")

  START_SET("a folder with more items than the view shows")
  /* The list scrolls, so the view loses the width of its vertical scroller
   * once the rows are in: the columns are fitted to what is left, and no
   * horizontal scroller is needed. */
  {
    NSString *many = [dir stringByAppendingPathComponent:@"many"];
    int i;

    [fm createDirectoryAtPath:many withIntermediateDirectories:YES attributes:nil error:NULL];
    for (i = 0; i < 60; i++) {
      [@"x" writeToFile:[many stringByAppendingPathComponent:[NSString stringWithFormat:@"f%d", i]]
             atomically:NO];
    }
    scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 700, 400)];
    [scroll setHasVerticalScroller:YES];
    [scroll setHasHorizontalScroller:YES];
    [scroll setAutohidesScrollers:YES];
    view = [[FSNListView alloc] initWithFrame:[[scroll contentView] bounds]
                              dataSourceClass:[FSNListViewDataSource class]];
    [scroll setDocumentView:view];
    [view showContentsOfNode:[FSNode nodeWithPath:many]];
    [scroll tile];
    PASS([[scroll verticalScroller] isHidden] == NO, "the list scrolls");
    PASS(columnsEnd(view) <= visibleWidth(scroll) + 0.5,
         "every column is in sight beside the scroller (%.0f of %.0f)", columnsEnd(view),
         visibleWidth(scroll));
    RELEASE(view);
    RELEASE(scroll);
  }
  END_SET("a folder with more items than the view shows")

  START_SET("rows that come in after the list is shown")
  /* Search results arrive after the list is up: once they make it scroll,
   * the columns are fitted again, unless the user has resized them. */
  {
    NSString *empty = [dir stringByAppendingPathComponent:@"empty"];
    NSString *many = [dir stringByAppendingPathComponent:@"many"];
    NSMutableArray *nodes = [NSMutableArray array];
    FSNListViewDataSource *ds;
    int i;

    [fm createDirectoryAtPath:empty withIntermediateDirectories:YES attributes:nil error:NULL];
    for (i = 0; i < 60; i++) {
      [nodes
          addObject:[FSNode
                        nodeWithPath:[many
                                         stringByAppendingPathComponent:[NSString
                                                                            stringWithFormat:@"f%d",
                                                                                             i]]]];
    }
    scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 700, 400)];
    [scroll setHasVerticalScroller:YES];
    [scroll setHasHorizontalScroller:YES];
    [scroll setAutohidesScrollers:YES];
    view = [[FSNListView alloc] initWithFrame:[[scroll contentView] bounds]
                              dataSourceClass:[FSNListViewDataSource class]];
    [scroll setDocumentView:view];
    [view showContentsOfNode:[FSNode nodeWithPath:empty]];
    ds = (FSNListViewDataSource *)[view dataSource];
    [ds addRowsForNodes:[nodes subarrayWithRange:NSMakeRange(0, 30)]];
    [ds addRowsForNodes:[nodes subarrayWithRange:NSMakeRange(30, 30)]];
    [scroll tile];
    PASS(columnsEnd(view) <= visibleWidth(scroll) + 0.5,
         "every column is in sight beside the scroller (%.0f of %.0f)", columnsEnd(view),
         visibleWidth(scroll));
    RELEASE(view);
    RELEASE(scroll);

    scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 700, 400)];
    [scroll setHasVerticalScroller:YES];
    [scroll setHasHorizontalScroller:YES];
    [scroll setAutohidesScrollers:YES];
    view = [[FSNListView alloc] initWithFrame:[[scroll contentView] bounds]
                              dataSourceClass:[FSNListViewDataSource class]];
    [scroll setDocumentView:view];
    [view showContentsOfNode:[FSNode nodeWithPath:empty]];
    ds = (FSNListViewDataSource *)[view dataSource];
    [[[view tableColumns] objectAtIndex:0] setWidth:400];
    [ds addRowsForNodes:nodes];
    PASS([[[view tableColumns] objectAtIndex:0] width] == 400,
         "a width the user set stays as it is");
    RELEASE(view);
    RELEASE(scroll);
  }
  END_SET("rows that come in after the list is shown")

  START_SET("columns as fitted")
  /* Widths the view chose are not the user's: a folder keeps none of them,
   * and is fitted afresh to the window it is next shown in. */
  view = listIn(&scroll, 500, dir);
  PASS([[view updateNodeInfo:NO] objectForKey:@"list_view_columns"] == nil,
       "a folder does not keep the widths its columns were fitted to");
  [[[view tableColumns] objectAtIndex:1] setWidth:200];
  PASS([[view updateNodeInfo:NO] objectForKey:@"list_view_columns"] != nil,
       "it keeps the widths the user gave them");
  RELEASE(view);
  RELEASE(scroll);
  END_SET("columns as fitted")

  START_SET("a view that grows")
  /* A window opens small and is then made larger: the room it gains goes
   * back to the columns that gave it up, Name first, not to the empty
   * Description at the end. */
  view = listIn(&scroll, 500, dir);
  [scroll setFrameSize:NSMakeSize(900, 400)];
  [scroll tile];
  name = [[view tableColumns] objectAtIndex:0];
  PASS([name width] >= 260 - 0.5, "Name is as wide again as it would be in a wide view (%.0f)",
       [name width]);
  PASS(columnsEnd(view) <= visibleWidth(scroll) + 0.5, "every column is still in sight");
  RELEASE(view);
  RELEASE(scroll);
  END_SET("a view that grows")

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
