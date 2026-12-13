/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_FSNListCellSize.m - a list cell's size is the width that shows its whole
 * text, the room the cell keeps around the text and the icon included, so a
 * column fitted to its cells (a double click on its divider) shows every
 * entry uncut. */

#import "FSNListView.h"
#import "FSNTextCell.h"
#import "FSNode.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

/* What the cell keeps beside the text of a column other than Name, on both
 * sides, and before it as its own margin (FSNListView.m, FSNTextCell.m). */
static const CGFloat kColumnInsets = 14.0 + 13.0;
static const CGFloat kTextMargin = 2.0;

static CGFloat textWidth(NSCell *cell)
{
  return [[cell stringValue]
             sizeWithAttributes:[NSDictionary dictionaryWithObject:[cell font]
                                                            forKey:NSFontAttributeName]]
      .width;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *dir;
  NSScrollView *scroll;
  FSNListView *view;
  NSEnumerator *e;
  NSTableColumn *column;

  if (getenv("DISPLAY") == NULL) {
    printf("no DISPLAY, skipping\n");
    [arp release];
    return 0;
  }
  [NSApplication sharedApplication];

  dir = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString
                                         stringWithFormat:@"t_FSNListCellSize_%d", (int)getpid()]];
  [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
  [@"x" writeToFile:[dir stringByAppendingPathComponent:@"a.txt"] atomically:NO];

  scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 900, 400)];
  view = [[FSNListView alloc] initWithFrame:[[scroll contentView] bounds]
                            dataSourceClass:[FSNListViewDataSource class]];
  [scroll setDocumentView:view];
  [view showContentsOfNode:[FSNode nodeWithPath:dir]];

  START_SET("the columns beside Name")
  e = [[view tableColumns] objectEnumerator];
  while ((column = [e nextObject]) != nil) {
    NSCell *cell;

    if ([[column identifier] intValue] == FSNInfoNameType) {
      continue;
    }
    cell = AUTORELEASE([[column dataCell] copy]);
    [cell setStringValue:@"Zero bytes in a long text"];
    PASS([cell cellSize].width >= textWidth(cell) + kColumnInsets + kTextMargin,
         "column %d: the size %.0f holds the text %.0f and the room around it",
         [[column identifier] intValue], [cell cellSize].width, textWidth(cell));
  }
  END_SET("the columns beside Name")

  START_SET("the Name column")
  {
    FSNTextCell *cell = AUTORELEASE([[[view
        tableColumnWithIdentifier:[NSNumber numberWithInt:FSNInfoNameType]] dataCell] copy]);
    NSImage *icon = AUTORELEASE([[NSImage alloc] initWithSize:NSMakeSize(16, 16)]);
    CGFloat bare;

    [cell setStringValue:@"a rather long file name.txt"];
    bare = [cell cellSize].width;
    [cell setIcon:icon];
    PASS([cell cellSize].width >= bare + 16, "an icon adds its width (%.0f, %.0f without)",
         [cell cellSize].width, bare);
    PASS(bare >= textWidth(cell) + kTextMargin, "the size holds the name (%.0f for %.0f)", bare,
         textWidth(cell));
  }
  END_SET("the Name column")

  RELEASE(view);
  RELEASE(scroll);
  [fm removeItemAtPath:dir error:NULL];
  [arp release];
  return 0;
}
