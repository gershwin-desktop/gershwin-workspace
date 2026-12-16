/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* T-013: NSOutlineView with a data source over 10,000 rows. */

#import "SpikeCommon.h"

@interface OutlineModel : NSObject
@property(nonatomic, strong) NSMutableArray *items;
@property(nonatomic) NSUInteger childCalls;
@property(nonatomic) NSUInteger valueCalls;
@end

@implementation OutlineModel

- (NSInteger)outlineView:(NSOutlineView *)ov numberOfChildrenOfItem:(id)item {
  return item == nil ? (NSInteger)[_items count] : (NSInteger)[[(SpikeItem *)item children] count];
}

- (id)outlineView:(NSOutlineView *)ov child:(NSInteger)index ofItem:(id)item {
  _childCalls++;
  return item == nil ? _items[(NSUInteger)index] : [(SpikeItem *)item children][(NSUInteger)index];
}

- (BOOL)outlineView:(NSOutlineView *)ov isItemExpandable:(id)item {
  return [(SpikeItem *)item children] != nil;
}

- (id)outlineView:(NSOutlineView *)ov
    objectValueForTableColumn:(NSTableColumn *)column
                       byItem:(id)item {
  NSString *ident = [column identifier];
  _valueCalls++;
  if ([ident isEqual:@"name"]) {
    return [(SpikeItem *)item name];
  }
  if ([ident isEqual:@"size"]) {
    return [NSString stringWithFormat:@"%llu", [(SpikeItem *)item size]];
  }
  return [[(SpikeItem *)item date] description];
}

- (void)outlineView:(NSOutlineView *)ov sortDescriptorsDidChange:(NSArray *)old {
  NSArray *sd = [ov sortDescriptors];
  if ([sd count] > 0) {
    [_items sortUsingDescriptors:sd];
  }
  [ov reloadData];
}

@end

int main(void) {
  @autoreleasepool {
    [NSApplication sharedApplication];
    NSLog(@"OutlineSpike: %lu items", (unsigned long)kSpikeItems);

    OutlineModel *model = [[OutlineModel alloc] init];
    model.items = SpikeMakeItems(kSpikeItems, @"");
    SpikeItem *folder = model.items[0];
    folder.children = SpikeMakeItems(kSpikeChildren, @"child ");

    long rss0 = SpikeRSSKB();
    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(50, 50, 700, 500)
                                                   styleMask:NSTitledWindowMask | NSResizableWindowMask
                                                     backing:NSBackingStoreBuffered
                                                       defer:NO];
    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:[[window contentView] bounds]];
    [scroll setHasVerticalScroller:YES];
    [scroll setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
    NSOutlineView *ov = [[NSOutlineView alloc] initWithFrame:[scroll bounds]];
    NSArray *cols = @[ @"name", @"size", @"date" ];
    for (NSString *ident in cols) {
      NSTableColumn *c = [[NSTableColumn alloc] initWithIdentifier:ident];
      [[c headerCell] setStringValue:ident];
      [c setWidth:ident.length == 4 && [ident isEqual:@"name"] ? 300 : 180];
      [c setEditable:NO];
      [c setSortDescriptorPrototype:[[NSSortDescriptor alloc]
                                        initWithKey:ident
                                          ascending:YES
                                           selector:[ident isEqual:@"name"] ? @selector(caseInsensitiveCompare:)
                                                                            : @selector(compare:)]];
      [ov addTableColumn:c];
    }
    [ov setOutlineTableColumn:[ov tableColumns][0]];
    [ov setAllowsMultipleSelection:YES];
    [scroll setDocumentView:ov];
    [window setContentView:scroll];
    [window makeKeyAndOrderFront:nil];
    [window display];

    printf("Outline spike, %d items, %d runs\n", kSpikeItems, kSpikeRuns);

    /* First display: a fresh data source attachment on an empty view. */
    SpikeMeasure(
        "first display", window,
        ^{
          [ov setDataSource:nil];
          [ov reloadData];
        },
        ^{
          [ov setDataSource:model];
          [ov reloadData];
        });
    long rss1 = SpikeRSSKB();

    SpikeMeasure("reloadData", window, NULL, ^{
      [ov reloadData];
    });

    __block BOOL asc = YES;
    SpikeMeasure("sort by size (resort+reload)", window, NULL, ^{
      NSSortDescriptor *sd = [[NSSortDescriptor alloc] initWithKey:@"size" ascending:asc];
      asc = !asc;
      [ov setSortDescriptors:@[ sd ]];
    });
    SpikeMeasure("sort by name (resort+reload)", window, NULL, ^{
      NSSortDescriptor *sd =
          [[NSSortDescriptor alloc] initWithKey:@"name"
                                      ascending:asc
                                       selector:@selector(caseInsensitiveCompare:)];
      asc = !asc;
      [ov setSortDescriptors:@[ sd ]];
    });

    /* One display pass per page, both ways.  Report total and per page. */
    NSRect visible = [scroll documentVisibleRect];
    NSUInteger pages = (NSUInteger)ceil([ov bounds].size.height / visible.size.height);
    SpikeMeasure("scroll end and back (total)", window, NULL, ^{
      for (NSUInteger p = 0; p <= pages; p++) {
        @autoreleasepool {
          [ov scrollPoint:NSMakePoint(0, p * visible.size.height)];
          [window display];
        }
      }
      for (NSUInteger p = pages + 1; p > 0; p--) {
        @autoreleasepool {
          [ov scrollPoint:NSMakePoint(0, (p - 1) * visible.size.height)];
          [window display];
        }
      }
    });
    printf("  rss after scrolling: %ld kB\n", SpikeRSSKB());
    printf("  pages: %lu, rows visible per page: %ld\n", (unsigned long)pages,
           (long)[ov rowsInRect:visible].length);
    {
      double t[kSpikeRuns];
      for (int i = 0; i < kSpikeRuns; i++) {
        @autoreleasepool {
          double s = SpikeNow();
          [ov scrollPoint:NSMakePoint(0, (i + 1) * 40 * visible.size.height)];
          [window display];
          t[i] = (SpikeNow() - s) * 1000.0;
        }
      }
      printf("%-34s median %8.1f ms\n", "one page scroll", SpikeMedian(t, kSpikeRuns));
    }
    [ov scrollRowToVisible:0];

    SpikeMeasure(
        "select all", window,
        ^{
          [ov deselectAll:nil];
        },
        ^{
          [ov selectAll:nil];
        });

    SpikeMeasure(
        "expand folder of 1k children", window,
        ^{
          [ov deselectAll:nil];
          [ov reloadData];
          [ov collapseItem:folder];
        },
        ^{
          [ov expandItem:folder];
        });

    long rss2 = SpikeRSSKB();
    printf("memory: rss before %ld kB, after first display %ld kB, at end %ld kB\n", rss0, rss1,
           rss2);
    printf("view delta after first display: %.1f MB (includes 10k model items)\n",
           (rss1 - rss0) / 1024.0);
    printf("calls: child %lu, objectValue %lu\n", (unsigned long)model.childCalls,
           (unsigned long)model.valueCalls);
  }
  return 0;
}
