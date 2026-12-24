/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Pins for Search.md rules that no other test names: the overview grid
 * (S-LOOK-007), a thumbnail stamp (S-LOOK-403), the change notice of the
 * thumbnail store (S-LOOK-409) and the preferences records (S-PREF-100 to
 * S-PREF-110, S-PREF-402). */

#import "CoreTestSupport.h"
#import "GWLookInsideModel.h"
#import "GWPreferencesDescriptions.h"
#import "GWThumbnailStore.h"
#import "Testing.h"
#import <Foundation/Foundation.h>
#include <sys/stat.h>
#include <sys/time.h>

/* A valid 1x1 PNG. */
static NSData *TinyPNG(void)
{
  static const unsigned char bytes[] = {
    0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0x00, 0x00, 0x00, 0x0d, 0x49, 0x48, 0x44,
    0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, 0x08, 0x06, 0x00, 0x00, 0x00, 0x1f,
    0x15, 0xc4, 0x89, 0x00, 0x00, 0x00, 0x0d, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9c, 0x63, 0x60,
    0x00, 0x02, 0x00, 0x00, 0x05, 0x00, 0x01, 0xe9, 0xfa, 0xdc, 0xd8, 0x00, 0x00, 0x00, 0x00,
    0x49, 0x45, 0x4e, 0x44, 0xae, 0x42, 0x60, 0x82
  };
  return [NSData dataWithBytes:bytes length:sizeof(bytes)];
}

@interface Recorder : NSObject {
 @public
  NSMutableArray *notes;
}
- (void)note:(NSNotification *)note;
@end

@implementation Recorder
- (instancetype)init
{
  self = [super init];
  notes = [NSMutableArray array];
  return self;
}
- (void)note:(NSNotification *)note
{
  [notes addObject:note];
}
@end

static GWSettingDescription *Setting(NSString *key)
{
  return [GWPreferencesDescriptions descriptionForKey:key];
}

int main(void)
{
  @autoreleasepool {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    NSString *domain = [[NSProcessInfo processInfo] processName];
    [defaults removePersistentDomainForName:domain];

    START_SET("S-LOOK-007 overview grid")
    NSArray *cells = GWLookInsideOverviewCells(5, NSMakeSize(1000, 600));
    NSRect all = NSZeroRect;
    BOOL square = YES;
    for (NSValue *v in cells) {
      NSRect r = [v rectValue];
      all = NSEqualRects(all, NSZeroRect) ? r : NSUnionRect(all, r);
      square = square && NSWidth(r) == NSHeight(r) && NSWidth(r) <= 256;
    }
    PASS([cells count] == 5 && square, "five square cells, none larger than 256")
    PASS(fabs(NSMidX(all) - 500) < 1.5 && fabs(NSMidY(all) - 300) < 1.5,
         "the grid is centered in the bounds")
    NSRect last = [[cells lastObject] rectValue];
    NSRect first = [[cells firstObject] rectValue];
    PASS(NSMinY(last) >= NSMinY(first), "reading order runs downwards in the y-down system")
    PASS([GWLookInsideOverviewCells(0, NSMakeSize(1000, 600)) count] == 0, "no items, no cells")
    PASS(GWLookInsideStep(0, 1, 3) == 1 && GWLookInsideStep(1, -1, 3) == 0, "stepping both ways")
    END_SET("S-LOOK-007 overview grid")

    START_SET("S-LOOK-403 a source that changed gets no old thumbnail")
    NSString *root = MakeTempFolder();
    NSString *folder = [root stringByAppendingPathComponent:@"Thumbnails"];
    NSString *source = [root stringByAppendingPathComponent:@"photo.png"];
    [TinyPNG() writeToFile:source atomically:NO];
    GWThumbnailStore *store = [[GWThumbnailStore alloc] initWithFolder:folder writable:YES];
    store.writeDelay = 0;
    PASS([store storePNG:TinyPNG() forSource:source kind:GWThumbnailKindThumbnail], "stored")
    struct stat before;
    stat([source fileSystemRepresentation], &before);
    /* Same size, later time. */
    struct timeval times[2];
    times[0].tv_sec = times[1].tv_sec = before.st_mtime + 100;
    times[0].tv_usec = times[1].tv_usec = 0;
    utimes([source fileSystemRepresentation], times);
    PASS([store imagePathForSource:source] == nil, "a later modification time drops the entry")
    utimes([source fileSystemRepresentation], (struct timeval[2]){ { before.st_mtime, 0 },
                                                                  { before.st_mtime, 0 } });
    PASS([store imagePathForSource:source] != nil, "the old time makes it valid again")
    /* Same time, other size. */
    NSMutableData *longer = [TinyPNG() mutableCopy];
    [longer appendBytes:"x" length:1];
    [longer writeToFile:source atomically:NO];
    utimes([source fileSystemRepresentation], (struct timeval[2]){ { before.st_mtime, 0 },
                                                                  { before.st_mtime, 0 } });
    PASS([store imagePathForSource:source] == nil, "another size drops the entry")
    PASS([GWThumbnailStore stampOfPath:[root stringByAppendingPathComponent:@"none"]] == nil,
         "a source that cannot be stamped has no stamp")
    PASS(![store storePNG:TinyPNG()
                forSource:[root stringByAppendingPathComponent:@"none"]
                     kind:GWThumbnailKindThumbnail],
         "and is never stored")
    RemoveFolder(root);
    END_SET("S-LOOK-403 a source that changed gets no old thumbnail")

    START_SET("S-LOOK-409 the store announces entries that appear or go")
    NSString *root = MakeTempFolder();
    NSString *folder = [root stringByAppendingPathComponent:@"Thumbnails"];
    NSString *source = [root stringByAppendingPathComponent:@"photo.png"];
    [TinyPNG() writeToFile:source atomically:NO];
    GWThumbnailStore *store = [[GWThumbnailStore alloc] initWithFolder:folder writable:YES];
    store.writeDelay = 0;
    Recorder *recorder = [[Recorder alloc] init];
    [[NSNotificationCenter defaultCenter] addObserver:recorder
                                             selector:@selector(note:)
                                                 name:GWThumbnailsDidChangeNotification
                                               object:nil];
    [store storePNG:TinyPNG() forSource:source kind:GWThumbnailKindThumbnail];
    [store flush];
    NSDictionary *info = [[recorder->notes lastObject] userInfo];
    PASS([[info objectForKey:GWThumbnailCreatedKey] containsObject:source],
         "the created source path is announced")
    [store removeEntriesUnderPaths:@[ source ]];
    [store flush];
    info = [[recorder->notes lastObject] userInfo];
    PASS([[info objectForKey:GWThumbnailDeletedKey] containsObject:source],
         "the deleted source path is announced")
    [[NSNotificationCenter defaultCenter] removeObserver:recorder];
    RemoveFolder(root);
    END_SET("S-LOOK-409 the store announces entries that appear or go")

    START_SET("S-PREF-100 editor")
    GWSettingDescription *editor = Setting(@"defaulteditor");
    PASS(editor.type == GWSettingApplication && [editor.pane isEqual:@"Editor"] &&
             [editor.notification isEqual:@"GWDefaultEditorChangedNotification"] &&
             !editor.distributed,
         "the editor is an application setting with a local notice")
    Recorder *r = [[Recorder alloc] init];
    [[NSNotificationCenter defaultCenter] addObserver:r
                                             selector:@selector(note:)
                                                 name:@"GWDefaultEditorChangedNotification"
                                               object:nil];
    [GWPreferencesDescriptions setValue:@"TextEdit" of:editor in:defaults];
    PASS_EQUAL([defaults objectForKey:@"defaulteditor"], @"TextEdit", "stored as the editor's name")
    PASS([r->notes count] == 1, "the change posts the notice")
    [[NSNotificationCenter defaultCenter] removeObserver:r];
    END_SET("S-PREF-100 editor")

    START_SET("S-PREF-101 terminal")
    PASS(Setting(@"terminal_services").type == GWSettingBool &&
             [Setting(@"terminal_services").defaultValue isEqual:@NO],
         "the service switch")
    PASS([Setting(@"defxterm").dependsOn isEqual:@"!terminal_services"] &&
             [Setting(@"defaultxtermargs").dependsOn isEqual:@"!terminal_services"],
         "the fields are off while the service is used")
    PASS_EQUAL(Setting(@"defxterm").defaultValue, @"xterm", "the program defaults to xterm")
    PASS([GWPreferencesDescriptions setValue:@"urxvt" of:Setting(@"defxterm") in:defaults],
         "a one-word program is accepted")
    PASS(![GWPreferencesDescriptions setValue:@"" of:Setting(@"defxterm") in:defaults],
         "an empty program is refused")
    END_SET("S-PREF-101 terminal")

    START_SET("S-PREF-102 browser column width")
    GWSettingDescription *width = Setting(@"browserColsWidth");
    PASS(width.minimum == 120 && width.maximum == 362 && [width.defaultValue isEqual:@150],
         "120 to 362, default 150")
    PASS([width.notification isEqual:@"GWBrowserColumnWidthChangedNotification"] &&
             !width.distributed,
         "a local notice re-tiles the columns")
    [GWPreferencesDescriptions setValue:@50 of:width in:defaults];
    PASS_EQUAL([defaults objectForKey:@"browserColsWidth"], @"120", "a low value is clamped")
    [defaults setObject:@"wide" forKey:@"browserColsWidth"];
    PASS([[GWPreferencesDescriptions valueOf:width in:defaults] isEqual:@150], "a stored value that is no number reads 150")
    END_SET("S-PREF-102 browser column width")

    START_SET("S-PREF-103 sorting order")
    GWSettingDescription *sort = Setting(@"default_sortorder");
    PASS_EQUAL(sort.choiceTitles, (@[ @"Name", @"Type", @"Date", @"Size", @"Owner" ]),
               "five choices in order")
    PASS(sort.distributed && [sort.notification isEqual:@"GWSortTypeDidChangeNotification"],
         "a distributed notice")
    [GWPreferencesDescriptions setValue:@3 of:sort in:defaults];
    PASS_EQUAL([defaults objectForKey:@"default_sortorder"], @3, "size is 3")
    [defaults setObject:@9 forKey:@"default_sortorder"];
    PASS([[GWPreferencesDescriptions valueOf:sort in:defaults] isEqual:@0],
         "an unknown choice reads as name")
    END_SET("S-PREF-103 sorting order")

    START_SET("S-PREF-104 icons")
    PASS([Setting(@"use_thumbnails").defaultValue isEqual:@YES] &&
             [Setting(@"FSNWrapsIconLabels").defaultValue isEqual:@YES],
         "both default on")
    PASS([[GWPreferencesDescriptions descriptionsForPane:@"Icons"] count] == 3,
         "three settings: thumbnails, long names and the icon size")
    GWSettingDescription *size = Setting(@"iconsize");
    PASS(size.type == GWSettingInteger && [size.defaultValue isEqual:@48] && size.minimum == 16 &&
             size.maximum == 128 && size.step == 4,
         "the icon size: 16 to 128 in steps of 4, default 48")

    END_SET("S-PREF-104 icons")

    START_SET("S-PREF-105 spring-loading")
    GWSettingDescription *delay = Setting(@"SpringLoadedFoldersDelay");
    PASS(delay.minimum == 0.1 && delay.maximum == 2.0 && [delay.defaultValue isEqual:@0.5],
         "0.1 to 2.0, default 0.5")
    PASS([delay.dependsOn isEqual:@"SpringLoadedFolders"], "the slider is disabled with the box")
    PASS_EQUAL(delay.rangeTitles, (@[ @"Short", @"Long" ]), "the ends are Short and Long")
    PASS([Setting(@"SpringLoadedFolders").defaultValue isEqual:@YES], "on by default")
    END_SET("S-PREF-105 spring-loading")

    START_SET("S-PREF-106 hidden files")
    GWSettingDescription *dirs = Setting(@"hiddendirs");
    PASS(dirs.type == GWSettingPathList && [dirs.pane isEqual:@"Hidden Files"], "a path list")
    [GWPreferencesDescriptions setValue:@[ @"/a", @"/b" ] of:dirs in:defaults];
    PASS_EQUAL([GWPreferencesDescriptions valueOf:dirs in:defaults], (@[ @"/a", @"/b" ]),
               "the list reads back")
    END_SET("S-PREF-106 hidden files")

    START_SET("S-PREF-108 file operations")
    NSArray *keys = @[ @"moveConfirm", @"copyConfirm", @"linkConfirm", @"recycleConfirm",
                       @"duplicateConfirm", @"destroyConfirm" ];
    for (NSString *key in keys) {
      GWSettingDescription *d = Setting(key);
      [GWPreferencesDescriptions setValue:@YES of:d in:defaults];
      PASS([[defaults objectForKey:key] boolValue] == NO,
           "%s ticked (asks) is stored as false", [key UTF8String])
      [GWPreferencesDescriptions setValue:@NO of:d in:defaults];
      PASS([[defaults objectForKey:key] boolValue] == YES,
           "%s unticked (skips) is stored as true", [key UTF8String])
      PASS([d.group isEqual:@"Confirmation"], "%s sits in the Confirmation group",
           [key UTF8String])
      /* Only what cannot be undone asks out of the box (S-OPS-008). */
      PASS([d.defaultValue isEqual:@([key isEqual:@"destroyConfirm"])], "%s is %s by default",
           [key UTF8String], [key isEqual:@"destroyConfirm"] ? "ticked" : "unticked")
    }
    END_SET("S-PREF-108 file operations")

    START_SET("S-PREF-109 history")
    GWSettingDescription *history = Setting(@"history_cache");
    PASS(history.minimum == 4 && history.maximum == 10000 && history.belowMinimumIsDefault,
         "4 to 10000, below reads as the default")
    Recorder *h = [[Recorder alloc] init];
    [[NSNotificationCenter defaultCenter] addObserver:h
                                             selector:@selector(note:)
                                                 name:@"GWHistoryCacheDidChangeNotification"
                                               object:nil];
    [GWPreferencesDescriptions setValue:@50000 of:history in:defaults];
    PASS_EQUAL([defaults objectForKey:@"history_cache"], @10000, "written on change, clamped")
    PASS([h->notes count] == 1, "every window is told at once")
    [[NSNotificationCenter defaultCenter] removeObserver:h];
    END_SET("S-PREF-109 history")

    START_SET("S-PREF-110 menu-only settings are not panes")
    PASS(Setting(@"defaultViewerType") == nil && Setting(@"GSFileBrowserHideDotFiles") == nil,
         "view type and dot-file display have no preferences record")
    END_SET("S-PREF-110 menu-only settings are not panes")

    START_SET("S-PREF-200 one description per setting")
    NSMutableSet *seen = [NSMutableSet set];
    for (GWSettingDescription *d in [GWPreferencesDescriptions allDescriptions]) {
      PASS(![seen containsObject:d.key], "%s is described once", [d.key UTF8String]);
      [seen addObject:d.key];
      PASS([d.label length] > 0 && d.defaultValue != nil, "%s has a label and a default",
           [d.key UTF8String]);
    }
    END_SET("S-PREF-200 one description per setting")

    START_SET("S-PREF-402 editor and terminal are separate")
    PASS(![Setting(@"defaulteditor").pane isEqual:Setting(@"defxterm").pane],
         "they live in separate panes with separate keys")
    END_SET("S-PREF-402 editor and terminal are separate")

    [defaults removePersistentDomainForName:domain];
  }
  return 0;
}
