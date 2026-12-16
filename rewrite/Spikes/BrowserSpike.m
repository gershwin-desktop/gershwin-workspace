/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* T-013: NSBrowser with the item-based delegate over 10,000 items. */

#import "SpikeCommon.h"

@interface BrowserModel : NSObject
@property(nonatomic, strong) SpikeItem *root;
@property(nonatomic, strong) NSMutableDictionary *counts;
@end

@implementation BrowserModel

- (void)count:(NSString *)name {
  NSNumber *n = _counts[name];
  _counts[name] = @([n unsignedLongValue] + 1);
}

- (id)rootItemForBrowser:(NSBrowser *)browser {
  [self count:@"rootItemForBrowser:"];
  return _root;
}

- (NSInteger)browser:(NSBrowser *)browser numberOfChildrenOfItem:(id)item {
  [self count:@"numberOfChildrenOfItem:"];
  return (NSInteger)[[(SpikeItem *)item children] count];
}

- (id)browser:(NSBrowser *)browser child:(NSInteger)index ofItem:(id)item {
  [self count:@"child:ofItem:"];
  return [(SpikeItem *)item children][(NSUInteger)index];
}

- (BOOL)browser:(NSBrowser *)browser isLeafItem:(id)item {
  [self count:@"isLeafItem:"];
  return [(SpikeItem *)item children] == nil;
}

- (id)browser:(NSBrowser *)browser objectValueForItem:(id)item {
  [self count:@"objectValueForItem:"];
  /* The item itself: the browser passes the cell value back as the item. */
  return item;
}

@end

int main(void) {
  @autoreleasepool {
    [NSApplication sharedApplication];
    BrowserModel *model = [[BrowserModel alloc] init];
    model.counts = [NSMutableDictionary dictionary];
    SpikeItem *root = [[SpikeItem alloc] init];
    root.name = @"root";
    root.children = SpikeMakeItems(kSpikeItems, @"");
    SpikeItem *folder = root.children[0];
    folder.children = SpikeMakeItems(kSpikeChildren, @"child ");
    model.root = root;

    long rss0 = SpikeRSSKB();
    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(50, 50, 800, 450)
                                                   styleMask:NSTitledWindowMask | NSResizableWindowMask
                                                     backing:NSBackingStoreBuffered
                                                       defer:NO];
    NSBrowser *browser = [[NSBrowser alloc] initWithFrame:[[window contentView] bounds]];
    [browser setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
    [browser setMinColumnWidth:200];
    [browser setMaxVisibleColumns:3];
    [browser setSeparatesColumns:NO];
    [browser setAllowsMultipleSelection:YES];
    [window setContentView:browser];
    [window makeKeyAndOrderFront:nil];
    [window display];

    printf("Browser spike, %d items, %d runs\n", kSpikeItems, kSpikeRuns);

    SpikeMeasure(
        "first display (load 10k column)", window,
        ^{
          [browser setDelegate:nil];
          [browser loadColumnZero];
        },
        ^{
          [browser setDelegate:model];
          [browser loadColumnZero];
        });
    long rss1 = SpikeRSSKB();
    NSLog(@"delegate calls after first display: %@", model.counts);
    BOOL itemBased = [model.counts[@"child:ofItem:"] unsignedLongValue] > 0;
    printf("item-based delegate used: %s\n", itemBased ? "yes" : "NO");
    printf("column 0 rows: %ld\n", (long)[[browser matrixInColumn:0] numberOfRows]);

    SpikeMeasure("reloadColumn:0", window, NULL, ^{
      [browser reloadColumn:0];
    });

    SpikeMeasure(
        "select folder, show next column", window,
        ^{
          [browser selectRow:1 inColumn:0];
        },
        ^{
          [browser selectRow:0 inColumn:0];
        });
    printf("columns after select: last loaded %ld, rows in column 1: %ld\n",
           (long)[browser lastColumn], (long)[[browser matrixInColumn:1] numberOfRows]);

    SpikeMeasure("select file (no next column)", window, NULL, ^{
      [browser selectRow:5 inColumn:0];
    });

    {
      NSScrollView *sv = [[browser matrixInColumn:0] enclosingScrollView];
      NSView *doc = [sv documentView];
      NSRect vis = [sv documentVisibleRect];
      NSUInteger pages = (NSUInteger)ceil([doc bounds].size.height / vis.size.height);
      double t[kSpikeRuns];
      for (int i = 0; i < kSpikeRuns; i++) {
        @autoreleasepool {
          double s = SpikeNow();
          [doc scrollPoint:NSMakePoint(0, (i + 1) * 40 * vis.size.height)];
          [window display];
          t[i] = (SpikeNow() - s) * 1000.0;
        }
      }
      printf("%-34s median %8.1f ms  (pages: %lu)\n", "one page scroll in column 0",
             SpikeMedian(t, kSpikeRuns), (unsigned long)pages);
    }

    long rss2 = SpikeRSSKB();
    printf("memory: rss before %ld kB, after first display %ld kB, at end %ld kB\n", rss0, rss1,
           rss2);
    printf("view delta after first display: %.1f MB (includes 10k model items)\n",
           (rss1 - rss0) / 1024.0);
    printf("delegate calls: %s\n", [[model.counts description] UTF8String]);
  }
  return 0;
}
