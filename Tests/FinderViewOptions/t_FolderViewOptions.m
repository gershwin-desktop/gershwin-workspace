/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

/* Finder's per-folder icon and list options (from the stores the Mac wrote,
 * Tests/GWMetadata/interop/fixtures/finder106) moved onto real FSNIconsView
 * and FSNListView objects and back by GWFolderViewOptions.  Needs a
 * display. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "DSStore.h"
#import "DSStoreInfo.h"
#import "GWFolderViewOptions.h"
#import "GWViewerGeometry.h"
#import "FSNIconsView.h"
#import "FSNListView.h"
#import "FSNode.h"
#import "FSNAlias.h"
#include <unistd.h>

/* The stores Finder 10.6.8 wrote, kept with the Scout's evidence. */
static NSString *const GWFinderFixtures = @"../GWMetadata/interop/fixtures/finder106";

static NSString *root;
static NSFileManager *fm;
static DSStore *e8;
static DSStore *e1;

@interface PostCounter : NSObject
{
@public
  int posts;
}
@end

@implementation PostCounter
- (void)changed:(NSNotification *)n
{
  posts++;
}
@end

static DSStore *
fixture(NSString *name)
{
  DSStore *s = [DSStore storeWithPath:
                  [[[fm currentDirectoryPath] stringByAppendingPathComponent: GWFinderFixtures]
                    stringByAppendingPathComponent: name]];

  return [s load] ? s : nil;
}

/* What DSStoreInfo reads for folder @p name out of a Mac parent store. */
static DSStoreInfo *
finderInfo(DSStore *store, NSString *name)
{
  DSStoreInfo *info = [[[DSStoreInfo alloc] initWithDirectoryPath:
                          [root stringByAppendingPathComponent: name]] autorelease];

  [info takeDirectoryRecordsFromStore: store key: name];
  [info markAsLoaded];
  return info;
}

static FSNIconsView *
iconsView(void)
{
  FSNIconsView *view = [[[FSNIconsView alloc] init] autorelease];
  NSScrollView *scroll = [[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)];

  [scroll setHasVerticalScroller: YES];
  [scroll setDocumentView: view];
  [view showContentsOfNode: [FSNode nodeWithPath: root]];
  return view;
}

static FSNListViewDataSource *
listDataSource(void)
{
  FSNListView *view = [[FSNListView alloc] initWithFrame: NSMakeRect(0, 0, 800, 300)
                                         dataSourceClass: [FSNListViewDataSource class]];

  [view showContentsOfNode: [FSNode nodeWithPath: root]];
  return (FSNListViewDataSource *)[view dataSource];
}

int
main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  Class O = [GWFolderViewOptions class];
  BOOL snaps;
  int i;

  START_SET("arrangeBy and Arrange By [F:E8, G: S11]")
    PASS([O arrangementForArrangeBy: @"grid" snapsToGrid: &snaps] == FSNIconsArrangeNone && snaps,
         "MI-IV-47 grid is snap to grid without an arrangement");
    PASS([O arrangementForArrangeBy: @"none" snapsToGrid: &snaps] == FSNIconsArrangeNone && !snaps,
         "MI-IV-48 none is neither");
    PASS([O arrangementForArrangeBy: @"kind" snapsToGrid: &snaps] == FSNIconsArrangeKind && !snaps
         && [O arrangementForArrangeBy: @"dateModified" snapsToGrid: &snaps]
            == FSNIconsArrangeDateModified
         && [O arrangementForArrangeBy: @"label" snapsToGrid: &snaps] == FSNIconsArrangeLabel,
         "MI-IV-49 the other values are arrangements");
    PASS([[O arrangeByForArrangement: FSNIconsArrangeNone snapsToGrid: YES] isEqual: @"grid"]
         && [[O arrangeByForArrangement: FSNIconsArrangeSize snapsToGrid: YES] isEqual: @"size"]
         && [[O arrangeByForArrangement: FSNIconsArrangeNone snapsToGrid: NO] isEqual: @"none"],
         "MI-IV-50 and back; an arrangement wins over snap");
  END_SET("arrangeBy and Arrange By [F:E8, G: S11]")

  START_SET("toolbar and window kind [decision A]")
    DSStoreInfo *info = [[[DSStoreInfo alloc] initWithDirectoryPath: @"/nonexistent"] autorelease];

    PASS([O opensSpatially: info byDefault: YES] && ![O opensSpatially: info byDefault: NO],
         "MI-IV-95 without a stored ShowToolbar the default kind is used");
    info.showToolbar = NO;
    info.hasShowToolbar = YES;
    PASS([O opensSpatially: info byDefault: NO], "MI-IV-96 ShowToolbar 0 opens a spatial window");
    info.showToolbar = YES;
    PASS(![O opensSpatially: info byDefault: YES], "MI-IV-97 ShowToolbar 1 a browsing window");

    {
      DSStoreInfo *sp = [[[DSStoreInfo alloc] initWithDirectoryPath: @"/nonexistent"] autorelease];
      DSStoreInfo *br = [[[DSStoreInfo alloc] initWithDirectoryPath: @"/nonexistent"] autorelease];

      /* The default kind equals the window's: Finder's own default of
       * ShowToolbar=YES must not turn a toolbar-less window into a browsing one. */
      [O takeWindowKindOfSpatial: YES into: sp];
      PASS(sp.hasShowToolbar && !sp.showToolbar && [O opensSpatially: sp byDefault: NO],
           "MI-IV-121 a spatial window records ShowToolbar 0 even when spatial is the default kind");
      [O takeWindowKindOfSpatial: NO into: br];
      PASS(br.hasShowToolbar && br.showToolbar && ![O opensSpatially: br byDefault: YES],
           "MI-IV-122 a browsing window records ShowToolbar 1 even when browsing is the default");

      /* Through the store: the bwsp a spatial window leaves behind must
       * reopen it spatially, not as the browsing window Finder's default
       * ShowToolbar would make of it. */
      {
        DSStore *store = [DSStore storeWithPath:
                            [root stringByAppendingPathComponent: @"kind.DS_Store"]];
        DSStoreInfo *back = [[[DSStoreInfo alloc] initWithDirectoryPath: root] autorelease];

        sp.windowFrame = NSMakeRect(100, 100, 400, 300);
        sp.hasWindowFrame = YES;
        [DSStoreInfo writeFinderViewRecordsForInfo: sp key: @"kind" toStore: store];
        [back takeDirectoryRecordsFromStore: store key: @"kind"];
        PASS([O opensSpatially: back byDefault: NO],
             "MI-IV-123 a spatial window's written bwsp reopens it spatially");
      }
    }
  END_SET("toolbar and window kind [decision A]")

  START_SET("a closed window adds no default icvp [O:E33]")
    DSStoreInfo *info = [[[DSStoreInfo alloc] initWithDirectoryPath: @"/nonexistent"] autorelease];
    NSDictionary *prefs = @{ @"iconsize" : @48, @"iconspos" : @"bottom", @"iconsarr" : @"none",
                             @"labeltxtsize" : @12, @"viewtype" : @"Browser",
                             @"geometry" : @"{{10, 10}, {600, 400}}", @"sidebarwidth" : @180 };

    [info markAsLoaded];
    [info takeValuesFromViewerPrefs: [O folderPrefsFromViewerPrefs: prefs]];
    PASS([info iconViewOptionsChanged] == NO,
         "MI-IV-116 a view's own icon prefs do not count as changed icon view options");
    PASS(info.hasWindowFrame && info.hasViewStyle && info.hasSidebarWidth,
         "MI-IV-117 the window's geometry, view type and sidebar width still do");
  END_SET("a closed window adds no default icvp [O:E33]")

  START_SET("a column view window has no resize increments [E33]")
    NSSize browser = GWViewerResizeIncrements(GWViewTypeBrowser, 150);
    NSSize icons = GWViewerResizeIncrements(GWViewTypeIcon, 150);

    PASS(browser.width == 1 && browser.height == 1,
         "MI-IV-118 the column view resizes freely: its columns are 205 points, not 150");
    PASS(icons.width == 150 && icons.height == 1,
         "MI-IV-119 the icon and list views keep the configured increment");
    PASS(GWViewerBrowserInitialColumns > 0,
         "MI-IV-120 the column view starts with a fixed number of empty columns");
  END_SET("a column view window has no resize increments [E33]")

  START_SET("a background picture as Finder resolves it [O:E12]")
    NSData *alias = [O backgroundImageAliasForPath: @"/srv/pics/bg.png"];
    NSString *bytes = [[[NSString alloc] initWithData: alias
                                             encoding: NSISOLatin1StringEncoding] autorelease];

    PASS(alias != nil && [bytes rangeOfString: @"Macintosh HD:srv:pics:bg.png"].location
                         != NSNotFound,
         "MI-IV-85 the alias carries the HFS path on the root volume [G: volume name]");
    PASS([[[[FSNAlias alloc] initWithData: alias] autorelease] version] == 2,
         "MI-IV-86 and is a version 2 alias record");
  END_SET("a background picture as Finder resolves it [O:E12]")

  if (getenv("DISPLAY") == NULL)
    {
      printf("no DISPLAY, skipping the view tests\n");
      [arp release];
      return 0;
    }
  [NSApplication sharedApplication];

  fm = [NSFileManager defaultManager];
  root = [[NSTemporaryDirectory() stringByAppendingPathComponent:
             [NSString stringWithFormat: @"t_FolderViewOptions-%d", (int)getpid()]] retain];
  [fm createDirectoryAtPath: root withIntermediateDirectories: YES attributes: nil error: NULL];
  for (i = 0; i < 60; i++)
    {
      [[NSData dataWithBytes: "x" length: 1]
        writeToFile: [root stringByAppendingPathComponent:
                             [NSString stringWithFormat: @"f%02d.txt", i]]
         atomically: NO];
    }
  [fm createDirectoryAtPath: [root stringByAppendingPathComponent: @"sub"] attributes: nil];
  e8 = [fixture(@"E8-option-matrix.parent.DS_Store") retain];
  e1 = [fixture(@"E1-parent-icvp-bwsp.DS_Store") retain];

  START_SET("icvp onto an icon view")
    FSNIconsView *v;

    v = iconsView();
    [O applyIconViewOptionsOf: finderInfo(e1, @"eA") toIconsView: v includingScrollPosition: NO];
    PASS([v iconSize] == 96, "MI-IV-51 icon size");
    v = iconsView();
    [O applyIconViewOptionsOf: finderInfo(e8, @"m_ts") toIconsView: v includingScrollPosition: NO];
    PASS([v labelTextSize] == 11, "MI-IV-52 text size");
    v = iconsView();
    [O applyIconViewOptionsOf: finderInfo(e8, @"m_lp") toIconsView: v includingScrollPosition: NO];
    PASS([v iconPosition] == NSImageLeft, "MI-IV-53 label on the right");
    v = iconsView();
    [O applyIconViewOptionsOf: finderInfo(e8, @"m_arr") toIconsView: v includingScrollPosition: NO];
    PASS([v snapsToGrid] && [v arrangement] == FSNIconsArrangeNone, "MI-IV-54 snap to grid");
    v = iconsView();
    [O applyIconViewOptionsOf: finderInfo(e8, @"m_info") toIconsView: v includingScrollPosition: NO];
    PASS([v showsItemInfo], "MI-IV-55 item info");
    v = iconsView();
    [O applyIconViewOptionsOf: finderInfo(e8, @"m_prev") toIconsView: v includingScrollPosition: NO];
    PASS([v showsIconPreview] == NO, "MI-IV-56 icon preview off");
  END_SET("icvp onto an icon view")

  START_SET("text sizes outside Finder's range")
    FSNIconsView *v = iconsView();
    DSStoreInfo *info = finderInfo(e8, @"m_ts");

    info.iconTextSize = 40;
    [O applyIconViewOptionsOf: info toIconsView: v includingScrollPosition: NO];
    PASS([v labelTextSize] == 16, "MI-IV-57 are clamped to 16 points");
  END_SET("text sizes outside Finder's range")

  START_SET("the scroll position only when asked")
    FSNIconsView *v = iconsView();
    DSStoreInfo *info = finderInfo(e8, @"m_ts");

    info.scrollPosition = NSMakePoint(0, 40);
    info.hasScrollPosition = YES;
    [O applyIconViewOptionsOf: info toIconsView: v includingScrollPosition: NO];
    PASS([v scrollPosition].y == 0, "MI-IV-58 not when a window only comes to the front");
    [O applyIconViewOptionsOf: info toIconsView: v includingScrollPosition: YES];
    PASS([v scrollPosition].y == 40, "MI-IV-59 when the folder is opened");
  END_SET("the scroll position only when asked")

  START_SET("an icon view back into icvp")
    FSNIconsView *v = iconsView();
    DSStoreInfo *info = [[[DSStoreInfo alloc] initWithDirectoryPath: root] autorelease];

    [v setIconSize: 64];
    [v setLabelTextSize: 14];
    [v setShowsItemInfo: YES];
    [v setArrangement: FSNIconsArrangeKind];
    [O takeIconViewOptionsOf: v into: info];
    PASS(info.iconSize == 64 && info.iconTextSize == 14 && info.showItemInfo
         && info.hasShowIconPreview && info.showIconPreview,
         "MI-IV-60 every option the view has");
    PASS([info.arrangeBy isEqual: @"kind"], "MI-IV-61 the arrangement as arrangeBy");

    info.arrangeBy = @"dateAdded";
    [v setArrangement: FSNIconsArrangeNone];
    [O takeIconViewOptionsOf: v into: info];
    PASS([info.arrangeBy isEqual: @"dateAdded"],
         "MI-IV-62 a value the view has no arrangement for is kept while untouched");
    [v setSnapsToGrid: YES];
    [O takeIconViewOptionsOf: v into: info];
    PASS([info.arrangeBy isEqual: @"grid"], "MI-IV-63 and replaced once the user changes it");
  END_SET("an icon view back into icvp")

  START_SET("lsvp onto a list [F:E8]")
    FSNListViewDataSource *ds;
    PostCounter *counter = [[PostCounter new] autorelease];
    NSArray *order = @[ @"name", @"dateModified", @"size", @"kind" ];

    [[NSNotificationCenter defaultCenter] addObserver: counter
                                             selector: @selector(changed:)
                                                 name: FSNListViewOptionsDidChangeNotification
                                               object: nil];
    ds = listDataSource();
    [O applyListViewOptionsOf: finderInfo(e8, @"m_lsort") toDataSource: ds];
    PASS([[ds columnOrder] isEqual: order], "MI-IV-64 the visible columns in Finder's order");
    PASS([[ds sortColumnId] isEqual: @"size"] && [ds sortAscending] == NO,
         "MI-IV-65 sort column and direction");
    PASS((int)[ds columnWidthForColumnId: @"kind"] == 115, "MI-IV-66 widths");
    PASS([ds usesRelativeDates], "MI-IV-67 relative dates");
    PASS(counter->posts == 0, "MI-IV-68 applying posts no user change");

    ds = listDataSource();
    [O applyListViewOptionsOf: finderInfo(e8, @"m_lts") toDataSource: ds];
    PASS((int)[ds textSize] == 10, "MI-IV-69 text size");
    ds = listDataSource();
    [O applyListViewOptionsOf: finderInfo(e8, @"m_lis") toDataSource: ds];
    PASS([ds listIconSize] == 32, "MI-IV-70 icon size");
    ds = listDataSource();
    [O applyListViewOptionsOf: finderInfo(e8, @"m_lrd") toDataSource: ds];
    PASS([ds usesRelativeDates] == NO, "MI-IV-71 relative dates off");
    ds = listDataSource();
    [O applyListViewOptionsOf: finderInfo(e8, @"m_lcs") toDataSource: ds];
    PASS([ds calculatesAllSizes], "MI-IV-72 calculate all sizes");
    [ds setCalculatesAllSizes: NO];
    ds = listDataSource();
    [O applyListViewOptionsOf: finderInfo(e8, @"m_lcv") toDataSource: ds];
    PASS([ds isColumnVisible: @"comments"], "MI-IV-73 the legacy lsvo too [F:E8 m_lcv]");
    [[NSNotificationCenter defaultCenter] removeObserver: counter];
  END_SET("lsvp onto a list [F:E8]")

  START_SET("a list with no saved options")
    PASS([listDataSource () usesRelativeDates], "MI-IV-124 names today and yesterday");
  END_SET("a list with no saved options")

  START_SET("a list back into lsvp")
    FSNListViewDataSource *ds = listDataSource();
    DSStoreInfo *info = finderInfo(e8, @"m_lsort");
    NSArray *order = @[ @"name", @"kind", @"size" ];

    [O applyListViewOptionsOf: info toDataSource: ds];
    [ds setColumn: @"dateModified" visible: NO];
    [ds setColumnOrder: @[ @"name", @"kind", @"size" ]];
    [ds setSortColumnId: @"kind" ascending: NO];
    [O takeListViewOptionsOf: ds into: info];
    PASS([[info listColumnOrder] isEqual: order], "MI-IV-74 visibility and order");
    PASS([info.sortColumn isEqual: @"kind"] && info.sortAscending == NO,
         "MI-IV-75 sort column and its direction");
    PASS([[[info.listColumns objectForKey: @"comments"] objectForKey: @"index"] intValue] == 7,
         "MI-IV-76 a hidden column keeps its place");
    PASS([[[info.listColumns objectForKey: @"size"] objectForKey: @"ascending"] boolValue] == NO,
         "MI-IV-77 the other columns keep their own direction");

  END_SET("a list back into lsvp")

  START_SET("every column keeps its own direction in lsvp [F:E8]")
    FSNListViewDataSource *ds = listDataSource();
    DSStoreInfo *info = finderInfo(e8, @"m_lsort");

    [O applyListViewOptionsOf: info toDataSource: ds];
    [ds setSortColumnId: @"kind" ascending: NO];
    [ds setSortColumnId: @"name" ascending: YES];
    [O takeListViewOptionsOf: ds into: info];
    PASS([[[info.listColumns objectForKey: @"kind"] objectForKey: @"ascending"] boolValue] == NO,
         "MI-IV-101 a column sorted before keeps the direction it was sorted in");
    PASS([[[info.listColumns objectForKey: @"name"] objectForKey: @"ascending"] boolValue],
         "MI-IV-102 the sort column its own");
  END_SET("every column keeps its own direction in lsvp [F:E8]")

  START_SET("the list's scroll position [O:E11]")
    FSNListView *list = [[FSNListView alloc] initWithFrame: NSMakeRect(0, 0, 400, 2000)
                                           dataSourceClass: [FSNListViewDataSource class]];
    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 400, 120)];
    DSStoreInfo *info = finderInfo(e8, @"m_lsort");
    DSStoreInfo *back = finderInfo(e8, @"m_lsort");

    [scroll setHasVerticalScroller: YES];
    [scroll setDocumentView: list];
    [list showContentsOfNode: [FSNode nodeWithPath: root]];
    info.listScrollPosition = NSMakePoint(0, 60);
    info.hasListScrollPosition = YES;
    [O applyListScrollPositionOf: info toListView: list];
    PASS([list scrollPosition].y == 60, "MI-IV-103 is restored from lsvp");
    [list setScrollPosition: NSMakePoint(0, 40)];
    [O takeListScrollPositionOf: list into: back];
    PASS(back.hasListScrollPosition && back.listScrollPosition.y == 40,
         "MI-IV-104 and taken back");
    [scroll release];
  END_SET("the list's scroll position [O:E11]")

  START_SET("icvp gridSpacing [F:E8]")
    FSNIconsView *v = iconsView();
    DSStoreInfo *info = finderInfo(e8, @"m_ts");
    DSStoreInfo *back = [[[DSStoreInfo alloc] initWithDirectoryPath: root] autorelease];

    info.gridSpacing = 140;
    [O applyIconViewOptionsOf: info toIconsView: v includingScrollPosition: NO];
    PASS([v gridSpacing] == 140, "MI-IV-105 reaches the icon view");
    [v setGridSpacing: 120];
    [O takeIconViewOptionsOf: v into: back];
    PASS(back.hasGridSpacing && back.gridSpacing == 120, "MI-IV-106 and comes back");
    back.gridSpacing = 100;
    [v setGridSpacing: 0];
    [O takeIconViewOptionsOf: v into: back];
    PASS(back.gridSpacing == 100, "MI-IV-107 an automatic spacing leaves the stored one alone");
  END_SET("icvp gridSpacing [F:E8]")

  [fm removeFileAtPath: root handler: nil];
  [arp release];
  return 0;
}
