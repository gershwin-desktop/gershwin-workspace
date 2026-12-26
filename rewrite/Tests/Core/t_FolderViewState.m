/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Where a folder's view state is read from and written to (S-VIEW-325,
 * S-VIEW-326, S-VIEW-328, S-VIEW-036, S-VIEW-327). */

#import "CoreTestSupport.h"
#include "DSParse.inc"
#import "GWDSStore.h"
#import "GWFolderViewState.h"
#import "GWItemInfo.h"
#import "Testing.h"
#include <sys/stat.h>
#include <unistd.h>

static NSString *Store(NSString *folder)
{
  return [folder stringByAppendingPathComponent:@".DS_Store"];
}

int main(void)
{
  @autoreleasepool {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    NSString *root = MakeTempFolder();
    NSFileManager *fm = [NSFileManager defaultManager];

    START_SET("S-VIEW-333 the settings key encodes the kind of window and the path")
    NSString *keyBrowsing = [GWFolderViewState defaultsKeyForPath:@"/tmp/k" spatial:NO];
    NSString *keySpatial = [GWFolderViewState defaultsKeyForPath:@"/tmp/k" spatial:YES];
    PASS(![keyBrowsing isEqual:keySpatial], "a browsing and a spatial window have keys of their own")
    PASS([keyBrowsing hasSuffix:@"/tmp/k"] && [keySpatial hasSuffix:@"/tmp/k"],
         "and both carry the path")
    PASS(![keyBrowsing isEqual:[GWFolderViewState defaultsKeyForPath:@"/tmp/j" spatial:NO]],
         "another folder has another key")
    PASS_EQUAL([GWFolderViewState defaultsKeyForPath:@"/" spatial:NO uniqueNumber:0],
               [GWFolderViewState defaultsKeyForPath:@"/" spatial:NO],
               "the first window of a folder keeps the key it always had, so stored settings stay")
    NSString *extra1 = [GWFolderViewState defaultsKeyForPath:@"/" spatial:NO uniqueNumber:1];
    NSString *extra2 = [GWFolderViewState defaultsKeyForPath:@"/" spatial:NO uniqueNumber:2];
    PASS(![extra1 isEqual:extra2] && ![extra1 isEqual:[GWFolderViewState defaultsKeyForPath:@"/"
                                                                                    spatial:NO]],
         "an extra window of the same folder has a key of its own, one per number")
    PASS([extra1 hasPrefix:[GWFolderViewState defaultsKeyForPath:@"/" spatial:NO]],
         "which still starts with the plain key, so it names the kind and the path")
    PASS([GWFolderViewState uniqueNumberAvoiding:@[]] == 0, "no window yet: the first gets 0")
    PASS([GWFolderViewState uniqueNumberAvoiding:@[ @0 ]] == 1, "one open: the next gets 1")
    NSArray *busy = @[ @0, @1, @3 ];
    PASS([GWFolderViewState uniqueNumberAvoiding:busy] == 2,
         "the lowest number not in use is taken again once its window is closed")
    NSUserDefaults *uniqueDefaults = defaults;
    NSString *uniqueFolder = [MakeTempFolder() stringByAppendingPathComponent:@"u"];
    [fm createDirectoryAtPath:uniqueFolder
        withIntermediateDirectories:YES
                         attributes:nil
                              error:NULL];
    GWFolderViewState *first =
        [[[GWFolderViewState alloc] initWithFolder:uniqueFolder
                                           spatial:NO
                                      uniqueNumber:0
                                          defaults:uniqueDefaults] autorelease];
    GWFolderViewState *second =
        [[[GWFolderViewState alloc] initWithFolder:uniqueFolder
                                           spatial:NO
                                      uniqueNumber:1
                                          defaults:uniqueDefaults] autorelease];
    PASS(first.uniqueNumber == 0 && second.uniqueNumber == 1, "a state knows its number")
    first.viewType = @"list";
    [first saveWithBarSnapshot:nil];
    GWFolderViewState *again =
        [[[GWFolderViewState alloc] initWithFolder:uniqueFolder
                                           spatial:NO
                                      uniqueNumber:1
                                          defaults:uniqueDefaults] autorelease];
    PASS(![again.viewType isEqual:@"list"],
         "what the first window stored is not read by the extra one")
    END_SET("S-VIEW-333 the settings key encodes the kind of window and the path")

    START_SET("reading never writes")
    MakeFolder(root, @"k1");
    NSString *k1 = [root stringByAppendingPathComponent:@"k1"];
    WriteFile(k1, @"a.txt", 1);
    GWFolderViewState *s = [[[GWFolderViewState alloc] initWithFolder:k1
                                                              spatial:NO
                                                             defaults:defaults] autorelease];
    PASS(!s.hasStoredState && !s.dirty, "a fresh folder has no state and nothing to write")
    [s saveWithBarSnapshot:nil];
    PASS(![fm fileExistsAtPath:Store(root)] && ![fm fileExistsAtPath:Store(k1)],
         "S-VIEW-036 no store appears")
    END_SET("reading never writes")

    START_SET("the parent's store")
    NSString *k1 = [root stringByAppendingPathComponent:@"k1"];
    GWFolderViewState *s = [[[GWFolderViewState alloc] initWithFolder:k1
                                                              spatial:NO
                                                             defaults:defaults] autorelease];
    [s setWindowFrame:NSMakeRect(60, 100, 420, 300)];
    s.viewType = @"list";
    [s saveWithBarSnapshot:[NSDictionary dictionaryWithObject:[NSNumber numberWithBool:YES]
                                                       forKey:@"ShowPathbar"]];
    GWDSStore *parent = [GWDSStore storeAtPath:Store(root)];
    NSDictionary *bwsp = [parent plistForName:@"k1" code:@"bwsp"];
    PASS(bwsp != nil && [[bwsp objectForKey:@"ShowPathbar"] boolValue] &&
             [bwsp objectForKey:@"SidebarWidth"] != nil &&
             [[bwsp objectForKey:@"ShowToolbar"] boolValue],
         "the window record goes under the folder's name with Finder's full key set")
    PASS([[bwsp objectForKey:@"WindowBounds"] isEqual:@"{{60, 100}, {420, 300}}"],
         "S-VIEW-329 the bounds are written as {{x, y}, {w, h}} (%s)",
         [[[bwsp objectForKey:@"WindowBounds"] description] UTF8String])
    PASS([parent typeCodeForName:@"k1" code:@"vstl"] == nil,
         "no view style is written for a folder that had none")
    PASS(![fm fileExistsAtPath:Store(k1)], "the folder's own store is not touched")
    GWFolderViewState *again = [[[GWFolderViewState alloc] initWithFolder:k1
                                                                  spatial:NO
                                                                 defaults:defaults] autorelease];
    NSRect f = NSZeroRect;
    PASS([again getWindowFrame:&f] && NSEqualRects(f, NSMakeRect(60, 100, 420, 300)),
         "the frame reads back")
    PASS([again.viewType isEqual:@"list"], "the view type comes back from the remainder")
    PASS([again storedShowToolbar] == 1, "S-VIEW-302 a browsing window stored ShowToolbar 1")
    NSDictionary *rest = [defaults dictionaryForKey:[GWFolderViewState defaultsKeyForPath:k1
                                                                                  spatial:NO]];
    PASS(rest != nil && [rest objectForKey:@"frame"] == nil &&
             [rest objectForKey:@"geometry"] == nil,
         "the remainder is in the defaults without geometry")
    NSData *before = [NSData dataWithContentsOfFile:Store(root)];
    [again saveWithBarSnapshot:nil];
    PASS([before isEqual:[NSData dataWithContentsOfFile:Store(root)]],
         "an untouched save leaves the bytes")
    GWFolderViewState *switched = [[[GWFolderViewState alloc] initWithFolder:k1
                                                                     spatial:YES
                                                                    defaults:defaults] autorelease];
    [switched setWindowFrame:NSMakeRect(60, 100, 420, 300)];
    PASS(![switched isDirty], "the same frame alone changes nothing")
    [switched noteKindChosen];
    [switched saveWithBarSnapshot:nil];
    PASS([[[[GWFolderViewState alloc] initWithFolder:k1 spatial:NO
                                            defaults:defaults] autorelease] storedShowToolbar] == 0,
         "S-VIEW-304 a window switched to spatial stores ShowToolbar 0 with nothing else changed")
    END_SET("the parent's store")

    START_SET("read-only parent")
    MakeFolder(root, @"ro");
    NSString *ro = [root stringByAppendingPathComponent:@"ro"];
    MakeFolder(ro, @"child");
    NSString *child = [ro stringByAppendingPathComponent:@"child"];
    chmod([ro fileSystemRepresentation], 0555);
    if (geteuid() == 0) {
      SKIP("file permissions do not bind root")
    }
    GWFolderViewState *s = [[[GWFolderViewState alloc] initWithFolder:child
                                                              spatial:NO
                                                             defaults:defaults] autorelease];
    [s setWindowFrame:NSMakeRect(90, 150, 450, 330)];
    [s saveWithBarSnapshot:nil];
    PASS(![fm fileExistsAtPath:Store(ro)], "nothing is written into the read-only parent")
    GWFolderViewState *again = [[[GWFolderViewState alloc] initWithFolder:child
                                                                  spatial:NO
                                                                 defaults:defaults] autorelease];
    NSRect f = NSZeroRect;
    PASS([again getWindowFrame:&f] && NSEqualRects(f, NSMakeRect(90, 150, 450, 330)),
         "the per-volume cache restores the frame")
    chmod([ro fileSystemRepresentation], 0755);
    END_SET("read-only parent")

    START_SET("positions and legacy settings")
    MakeFolder(root, @"pos");
    NSString *pos = [root stringByAppendingPathComponent:@"pos"];
    WriteFile(pos, @"a.txt", 1);
    GWFolderViewState *s = [[[GWFolderViewState alloc] initWithFolder:pos
                                                              spatial:YES
                                                             defaults:defaults] autorelease];
    [s setIconPositions:[NSDictionary
                            dictionaryWithObjectsAndKeys:[NSValue
                                                             valueWithPoint:NSMakePoint(40, 50)],
                                                         @"a.txt",
                                                         [NSValue valueWithPoint:NSMakePoint(1, 1)],
                                                         @"ghost", nil]];
    [s saveWithBarSnapshot:nil];
    GWDSStore *own = [GWDSStore storeAtPath:Store(pos)];
    NSPoint p = NSZeroPoint;
    PASS([own getIconLocation:&p forName:@"a.txt"] && p.x == 40 && p.y == 50,
         "positions go to the folder's own store")
    PASS([own recordForName:@"ghost" code:@"Iloc"] == nil,
         "S-VIEW-034 names that are no child are not written")
    NSDictionary *legacy = [NSDictionary dictionaryWithObject:@"List" forKey:@"viewtype"];
    MakeFolder(root, @"old");
    NSString *old = [root stringByAppendingPathComponent:@"old"];
    [legacy writeToFile:[old stringByAppendingPathComponent:@".gwdir"] atomically:NO];
    GWFolderViewState *migrated = [[[GWFolderViewState alloc] initWithFolder:old
                                                                     spatial:YES
                                                                    defaults:defaults] autorelease];
    PASS([migrated.viewType isEqual:@"list"] &&
             ![fm fileExistsAtPath:[old stringByAppendingPathComponent:@".gwdir"]],
         "S-VIEW-327 the legacy settings fill in once and are deleted")
    END_SET("positions and legacy settings")

    START_SET("legacy window record")
    /* fwi0 of 10,20 300 x 400: top 20, left 10, bottom 420, right 310,
     * after the length word of the blob. */
    const unsigned char fwi0[] = { 0,   0,   0,   16,  0,   20,  0, 10, 1, 164,
                                   1,   54,  'N', 'l', 's', 'v', 0, 0,  0, 0 };
    NSData *blob = [NSData dataWithBytes:fwi0 length:sizeof(fwi0)];
    MakeFolder(root, @"legacy");
    NSString *legacyFolder = [root stringByAppendingPathComponent:@"legacy"];
    GWDSStore *own = [[[GWDSStore alloc] init] autorelease];
    [own setRecord:[[[GWDSRecord alloc] initWithName:@"."
                                                code:@"fwi0"
                                                type:@"blob"
                                               value:blob] autorelease]];
    [own writeToPath:Store(legacyFolder)];
    GWFolderViewState *s = [[[GWFolderViewState alloc] initWithFolder:legacyFolder
                                                              spatial:NO
                                                             defaults:defaults] autorelease];
    NSRect r = NSZeroRect;
    PASS(![s getWindowFrame:&r] && [s getLegacyWindowRect:&r] &&
             NSEqualRects(r, NSMakeRect(10, 20, 300, 400)),
         "S-VIEW-327 fwi0 alone gives the window rectangle, top left")
    PASS([s.viewType isEqual:@"list"], "S-VIEW-327 and the view style left open")
    [s setWindowFrame:NSMakeRect(1, 2, 300, 200)];
    PASS(![s getLegacyWindowRect:&r], "a modern frame wins over fwi0")
    [s saveWithBarSnapshot:nil];
    GWDSStore *after = [GWDSStore storeAtPath:Store(legacyFolder)];
    GWDSStore *parent = [GWDSStore storeAtPath:Store(root)];
    PASS([parent recordForName:@"legacy" code:@"fwi0"] == nil &&
             [after recordForName:@"." code:@"fwi0"] != nil,
         "fwi0 is never written, the one there stays")
    END_SET("legacy window record")

    START_SET("always open in (S-PREF-304)")
    MakeFolder(root, @"always");
    NSString *folder = [root stringByAppendingPathComponent:@"always"];
    GWFolderViewState *s = [[[GWFolderViewState alloc] initWithFolder:folder
                                                              spatial:NO
                                                             defaults:defaults] autorelease];
    PASS(!s.alwaysOpensInViewType, "a folder without a style is not set to always open in one")
    [s setWindowFrame:NSMakeRect(10, 10, 300, 200)];
    s.viewType = @"list";
    s.alwaysOpensInViewType = YES;
    [s saveWithBarSnapshot:nil];
    PASS([[[GWDSStore storeAtPath:Store(root)] typeCodeForName:@"always" code:@"vstl"]
             isEqual:@"Nlsv"],
         "ticking the box writes the style")
    GWFolderViewState *again = [[[GWFolderViewState alloc] initWithFolder:folder
                                                                  spatial:NO
                                                                 defaults:defaults] autorelease];
    PASS(again.alwaysOpensInViewType, "and reads back as ticked")
    again.alwaysOpensInViewType = NO;
    PASS(again.dirty, "unticking is a change")
    [again saveWithBarSnapshot:nil];
    GWDSStore *parent = [GWDSStore storeAtPath:Store(root)];
    PASS([parent typeCodeForName:@"always" code:@"vstl"] == nil &&
             [parent plistForName:@"always" code:@"bwsp"] != nil,
         "unticking drops the style and keeps the other records")
    PASS(!again.alwaysOpensInViewType, "and reads as unticked")
    END_SET("always open in (S-PREF-304)")

    START_SET("S-VIEW-373 the view a window shows a folder in")
    PASS_EQUAL([GWFolderViewState viewTypeForStoredStyle:@"list"
                                           shownViewType:@"icon"
                                      rememberedViewType:@"column"],
               @"list", "the folder's own style wins over the view the window shows")
    PASS_EQUAL([GWFolderViewState viewTypeForStoredStyle:nil
                                           shownViewType:@"flow"
                                      rememberedViewType:@"column"],
               @"flow", "without one, a window moving to the folder keeps its view")
    PASS_EQUAL([GWFolderViewState viewTypeForStoredStyle:nil
                                           shownViewType:nil
                                      rememberedViewType:@"column"],
               @"column", "a new window takes what its kind remembered for the folder")
    PASS_EQUAL([GWFolderViewState viewTypeForStoredStyle:nil
                                           shownViewType:nil
                                      rememberedViewType:nil],
               @"icon", "and shows icons when nothing chose a view")
    END_SET("S-VIEW-373 the view a window shows a folder in")

    START_SET("S-VIEW-373 the folder's own style, as another system stores it")
    MakeFolder(root, @"styles");
    NSString *styles = [root stringByAppendingPathComponent:@"styles"];
    NSArray *names = @[ @"column", @"flow", @"gallery", @"icon", @"list", @"plain" ];
    NSArray *codes = @[ @"clmv", @"Flwv", @"glyv", @"icnv", @"Nlsv" ];
    NSMutableArray *raws = [NSMutableArray array];
    for (NSUInteger i = 0; i < [names count]; i++) {
      MakeFolder(styles, [names objectAtIndex:i]);
      if (i < [codes count]) {
        /* A vstl record as the other system writes it: the code as a
         * four-letter "type" value. */
        NSData *code = [[codes objectAtIndex:i] dataUsingEncoding:NSASCIIStringEncoding];
        [raws addObject:[DSFile rawRecordNamed:[names objectAtIndex:i]
                                          code:@"vstl"
                                          type:@"type"
                                         value:code]];
      }
    }
    [[DSFile storeWithRawRecords:raws] writeToFile:Store(styles) atomically:NO];
    NSString * (^styleOf)(NSString *) = ^NSString *(NSString *name) {
      return
          [[[[GWFolderViewState alloc] initWithFolder:[styles stringByAppendingPathComponent:name]
                                              spatial:NO
                                             defaults:defaults] autorelease] storedViewStyle];
    };
    PASS_EQUAL(styleOf(@"list"), @"list", "Nlsv reads as the list view")
    PASS_EQUAL(styleOf(@"icon"), @"icon", "icnv reads as the icon view")
    PASS_EQUAL(styleOf(@"column"), @"column", "clmv reads as the column view")
    PASS_EQUAL(styleOf(@"flow"), @"flow", "Flwv reads as Item Flow")
    PASS(styleOf(@"gallery") == nil, "a style the views cannot show is none")
    PASS(styleOf(@"plain") == nil, "a folder without a record has no style")

    /* A view chosen in a window without the box is remembered for that kind
     * of window, but it is no style of the folder (S-PREF-304). */
    GWFolderViewState *plain =
        [[[GWFolderViewState alloc] initWithFolder:[styles stringByAppendingPathComponent:@"plain"]
                                           spatial:NO
                                          defaults:defaults] autorelease];
    [plain setWindowFrame:NSMakeRect(10, 10, 300, 200)];
    plain.viewType = @"list";
    PASS(plain.storedViewStyle == nil, "choosing a view does not give the folder a style")
    plain.alwaysOpensInViewType = YES;
    PASS_EQUAL(plain.storedViewStyle, @"list", "ticking Always open in does")
    plain.viewType = @"column";
    PASS_EQUAL(plain.storedViewStyle, @"column", "and a later choice then changes the style")
    [plain saveWithBarSnapshot:nil];
    DSRecord *written = [[DSFile fileAtPath:Store(styles)] recordNamed:@"plain" code:@"vstl"];
    PASS([[written type] isEqual:@"type"] &&
             [[written value] isEqual:[@"clmv" dataUsingEncoding:NSASCIIStringEncoding]],
         "the style is written as the other system writes it, a type record clmv")
    PASS([[DSFile fileAtPath:Store(styles)] recordNamed:@"list" code:@"vstl"] != nil &&
             [[DSFile fileAtPath:Store(styles)] recordNamed:@"gallery" code:@"vstl"] != nil,
         "the styles of the other folders stay, the one this program cannot show included")
    PASS_EQUAL(styleOf(@"plain"), @"column", "and reads back")
    GWFolderViewState *untick =
        [[[GWFolderViewState alloc] initWithFolder:[styles stringByAppendingPathComponent:@"plain"]
                                           spatial:NO
                                          defaults:defaults] autorelease];
    untick.alwaysOpensInViewType = NO;
    PASS(untick.storedViewStyle == nil, "unticked, the folder has no style")
    [untick saveWithBarSnapshot:nil];
    PASS(styleOf(@"plain") == nil, "also when read again")
    END_SET("S-VIEW-373 the folder's own style, as another system stores it")

    START_SET("S-VIEW-373 choosing a view stores the folder's style")
    MakeFolder(root, @"chosen");
    NSString *chosen = [root stringByAppendingPathComponent:@"chosen"];
    GWFolderViewState *s = [[[GWFolderViewState alloc] initWithFolder:chosen
                                                              spatial:NO
                                                             defaults:defaults] autorelease];
    [s setWindowFrame:NSMakeRect(10, 10, 300, 200)];
    [s chooseViewType:@"list"];
    PASS_EQUAL(s.storedViewStyle, @"list", "a view chosen for the folder is its style")
    PASS(s.alwaysOpensInViewType, "and Always open in reads as ticked")
    [s saveWithBarSnapshot:nil];
    DSRecord *written = [[DSFile fileAtPath:Store(root)] recordNamed:@"chosen" code:@"vstl"];
    PASS([[written type] isEqual:@"type"] &&
             [[written value] isEqual:[@"Nlsv" dataUsingEncoding:NSASCIIStringEncoding]],
         "it is written as the other system writes it, a type record Nlsv")
    GWFolderViewState *again = [[[GWFolderViewState alloc] initWithFolder:chosen
                                                                  spatial:NO
                                                                 defaults:defaults] autorelease];
    PASS_EQUAL(again.storedViewStyle, @"list", "and reads back")
    [again chooseViewType:@"icon"];
    [again saveWithBarSnapshot:nil];
    PASS([[[[DSFile fileAtPath:Store(root)] recordNamed:@"chosen" code:@"vstl"] value]
             isEqual:[@"icnv" dataUsingEncoding:NSASCIIStringEncoding]],
         "a later choice replaces it")
    END_SET("S-VIEW-373 choosing a view stores the folder's style")

    START_SET("S-VIEW-373 the style of a folder in a read-only parent")
    MakeFolder(root, @"rostyle");
    NSString *ro = [root stringByAppendingPathComponent:@"rostyle"];
    MakeFolder(ro, @"child");
    NSString *child = [ro stringByAppendingPathComponent:@"child"];
    chmod([ro fileSystemRepresentation], 0555);
    if (geteuid() == 0) {
      chmod([ro fileSystemRepresentation], 0755);
      SKIP("file permissions do not bind root")
    }
    GWFolderViewState *s = [[[GWFolderViewState alloc] initWithFolder:child
                                                              spatial:NO
                                                             defaults:defaults] autorelease];
    [s setWindowFrame:NSMakeRect(20, 20, 300, 200)];
    s.viewType = @"list";
    s.alwaysOpensInViewType = YES;
    [s saveWithBarSnapshot:nil];
    PASS(![fm fileExistsAtPath:Store(ro)], "nothing is written into the read-only parent")
    GWFolderViewState *again = [[[GWFolderViewState alloc] initWithFolder:child
                                                                  spatial:NO
                                                                 defaults:defaults] autorelease];
    PASS_EQUAL(again.storedViewStyle, @"list", "the per-volume cache keeps the style")
    chmod([ro fileSystemRepresentation], 0755);
    END_SET("S-VIEW-373 the style of a folder in a read-only parent")

    START_SET("stored options tell themselves from defaults (S-VIEW-349)")
    MakeFolder(root, @"stored");
    NSString *folder = [root stringByAppendingPathComponent:@"stored"];
    GWFolderViewState *s = [[[GWFolderViewState alloc] initWithFolder:folder
                                                              spatial:NO
                                                             defaults:defaults] autorelease];
    PASS([s option:@"iconSize" ofRecord:GWViewRecordIcons] != nil &&
             ![s hasStoredOption:@"iconSize" ofRecord:GWViewRecordIcons],
         "a folder without records has the default value but no stored one")
    PASS([s iconSizeWithDefault:48] == 48,
         "and shows the application's icon size, as the options panel does")
    PASS([[s option:@"useRelativeDates" ofRecord:GWViewRecordList] boolValue],
         "S-VIEW-118 a folder without list options shows relative dates")
    [s setWindowFrame:NSMakeRect(10, 10, 300, 200)];
    [s setOption:@96 forKey:@"iconSize" ofRecord:GWViewRecordIcons];
    PASS([s hasStoredOption:@"iconSize" ofRecord:GWViewRecordIcons], "a value set counts as stored")
    PASS([s iconSizeWithDefault:48] == 96, "a stored size wins over the application's")
    [s saveWithBarSnapshot:nil];
    GWFolderViewState *again = [[[GWFolderViewState alloc] initWithFolder:folder
                                                                  spatial:NO
                                                                 defaults:defaults] autorelease];
    PASS([again hasStoredOption:@"iconSize" ofRecord:GWViewRecordIcons] &&
             ![again hasStoredOption:@"textSize" ofRecord:GWViewRecordList],
         "after a reload only what the store holds counts")
    END_SET("stored options tell themselves from defaults (S-VIEW-349)")

    START_SET("S-VIEW-324 a state read for one kind of window becomes the other's")
    MakeFolder(root, @"kinds");
    NSString *kinds = [root stringByAppendingPathComponent:@"kinds"];
    NSString *browsingKey = [GWFolderViewState defaultsKeyForPath:kinds spatial:NO];
    NSString *spatialKey = [GWFolderViewState defaultsKeyForPath:kinds spatial:YES];
    [defaults setObject:[NSDictionary dictionaryWithObject:@"list" forKey:@"viewtype"]
                 forKey:browsingKey];
    GWFolderViewState *k = [[[GWFolderViewState alloc] initWithFolder:kinds
                                                              spatial:NO
                                                             defaults:defaults] autorelease];
    PASS([k.viewType isEqual:@"list"] && k.hasStoredState, "the browsing settings are read")
    [k adoptSpatial:YES];
    PASS(k.spatial && k.viewType == nil && !k.hasStoredState,
         "taken as spatial, the browsing settings no longer apply")
    [defaults setObject:[NSDictionary dictionaryWithObject:@"column" forKey:@"viewtype"]
                 forKey:spatialKey];
    [k adoptSpatial:NO];
    [k adoptSpatial:YES];
    PASS([k.viewType isEqual:@"column"] && k.hasStoredState,
         "and the spatial settings are the ones in force")
    [defaults removeObjectForKey:browsingKey];
    [defaults removeObjectForKey:spatialKey];
    END_SET("S-VIEW-324 a state read for one kind of window becomes the other's")

    START_SET("S-VIEW-325 the folder's Finder information gives the window bounds")
    MakeFolder(root, @"finderinfo");
    NSString *info = [root stringByAppendingPathComponent:@"finderinfo"];
    unsigned char raw[32] = { 0 };
    /* frRect top 100, left 50, bottom 400, right 650; frView list. */
    raw[1] = 100;
    raw[3] = 50;
    raw[4] = 0x01;
    raw[5] = 0x90;
    raw[6] = 0x02;
    raw[7] = 0x8a;
    raw[15] = 1;
    NSData *written = [NSData dataWithBytes:raw length:32];
    GWWriteFinderInfo(info, written);
    GWFolderViewState *fi = [[[GWFolderViewState alloc] initWithFolder:info
                                                               spatial:NO
                                                              defaults:defaults] autorelease];
    NSRect legacy = NSZeroRect;
    PASS([fi getLegacyWindowRect:&legacy] && NSEqualRects(legacy, NSMakeRect(50, 100, 600, 300)),
         "with no record the rectangle comes from the Finder information (%s)",
         [NSStringFromRect(legacy) UTF8String])
    PASS(fi.viewType == nil, "its view code chooses no view, as in the old application")
    [fi setWindowFrame:NSMakeRect(10, 20, 300, 222)];
    [fi saveWithBarSnapshot:nil];
    PASS([GWReadFinderInfo(info) isEqual:written], "a save leaves the Finder information alone")
    GWFolderViewState *fiAgain = [[[GWFolderViewState alloc] initWithFolder:info
                                                                    spatial:NO
                                                                   defaults:defaults] autorelease];
    PASS(![fiAgain getLegacyWindowRect:&legacy], "once a window record exists it wins")
    END_SET("S-VIEW-325 the folder's Finder information gives the window bounds")

    START_SET("S-VIEW-334 the background picture travels with the folder as an alias")
    MakeFolder(root, @"pictured");
    NSString *pictured = [root stringByAppendingPathComponent:@"pictured"];
    NSString *picture = [root stringByAppendingPathComponent:@"picture.png"];
    [[NSData dataWithBytes:"png" length:3] writeToFile:picture atomically:YES];
    GWFolderViewState *bg = [[[GWFolderViewState alloc] initWithFolder:pictured
                                                               spatial:NO
                                                              defaults:defaults] autorelease];
    PASS(bg.backgroundPicture == nil, "a folder has no picture to begin with")
    bg.backgroundPicture = picture;
    [bg saveWithBarSnapshot:nil];
    NSDictionary *icons = [[GWDSStore storeAtPath:Store(root)] plistForName:@"pictured"
                                                                       code:GWViewRecordIcons];
    PASS([[icons objectForKey:@"backgroundType"] intValue] == 2,
         "the icon options say picture (%s)", [[icons description] UTF8String])
    NSData *alias = [icons objectForKey:@"backgroundImageAlias"];
    PASS([alias isKindOfClass:[NSData class]] && [alias length] > 150,
         "and hold the alias record of the picture")
    NSDictionary *remainder =
        [defaults dictionaryForKey:[GWFolderViewState defaultsKeyForPath:bg.path spatial:NO]];
    PASS([remainder objectForKey:@"backgroundPicture"] == nil,
         "the picture is kept in the folder, not in the user's defaults")
    GWFolderViewState *bgAgain = [[[GWFolderViewState alloc] initWithFolder:pictured
                                                                    spatial:NO
                                                                   defaults:defaults] autorelease];
    PASS_EQUAL(bgAgain.backgroundPicture, [picture stringByResolvingSymlinksInPath],
               "a new window of the folder finds the picture through the alias")
    [fm removeItemAtPath:picture error:NULL];
    bgAgain = [[[GWFolderViewState alloc] initWithFolder:pictured spatial:NO
                                                defaults:defaults] autorelease];
    PASS(bgAgain.backgroundPicture == nil, "a picture that is gone is no picture")
    [bgAgain setOption:@64 forKey:@"iconSize" ofRecord:GWViewRecordIcons];
    [bgAgain saveWithBarSnapshot:nil];
    icons = [[GWDSStore storeAtPath:Store(root)] plistForName:@"pictured" code:GWViewRecordIcons];
    PASS([[icons objectForKey:@"backgroundImageAlias"] isEqual:alias] &&
             [[icons objectForKey:@"backgroundType"] intValue] == 2,
         "but its alias is written back unchanged, for the system it is on")
    bgAgain.backgroundPicture = nil;
    [bgAgain saveWithBarSnapshot:nil];
    icons = [[GWDSStore storeAtPath:Store(root)] plistForName:@"pictured" code:GWViewRecordIcons];
    PASS([[icons objectForKey:@"backgroundType"] intValue] == 0,
         "no picture is the default background")
    END_SET("S-VIEW-334 the background picture travels with the folder as an alias")

    START_SET("S-VIEW-326 DSDontWriteNetworkStores keeps stores off network volumes")
    NSUserDefaults *quiet = defaults;
    [quiet setBool:YES forKey:@"DSDontWriteNetworkStores"];
    PASS(![GWFolderViewState writesStoresOnFileSystemType:@"nfs" defaults:quiet] &&
             ![GWFolderViewState writesStoresOnFileSystemType:@"cifs" defaults:quiet] &&
             ![GWFolderViewState writesStoresOnFileSystemType:@"fuse.sshfs" defaults:quiet],
         "with the default set no store is written on a share")
    PASS([GWFolderViewState writesStoresOnFileSystemType:@"ext4" defaults:quiet],
         "a local disk still keeps its stores")
    [quiet setBool:NO forKey:@"DSDontWriteNetworkStores"];
    PASS([GWFolderViewState writesStoresOnFileSystemType:@"nfs" defaults:quiet],
         "without it shares keep stores as other folders do")
    [quiet removeObjectForKey:@"DSDontWriteNetworkStores"];
    END_SET("S-VIEW-326 DSDontWriteNetworkStores keeps stores off network volumes")

    RemoveFolder(root);
  }
  return 0;
}
