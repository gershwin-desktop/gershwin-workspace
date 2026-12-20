/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Quirk cards about how items are named, ordered and kept apart from the
 * operation lock: Q-A-0203, Q-A-0252, Q-A-0271, Q-A-0275, Q-A-0288. */

#import "CoreTestSupport.h"
#import "GWDSStore.h"
#import "GWFolderViewState.h"
#import "GWItemInfo.h"
#import "GWSort.h"
#import "GWExtendedAttributes.h"
#import "Testing.h"
#import <Foundation/Foundation.h>
#include <sys/stat.h>
#include <utime.h>

/* Defaults that live in memory only, so the view state never writes to the
 * user's own. */
@interface QuirkDefaults : NSUserDefaults {
  NSMutableDictionary *_store;
}
@end

@implementation QuirkDefaults
- (NSMutableDictionary *)store
{
  if (_store == nil) {
    _store = [[NSMutableDictionary alloc] init];
  }
  return _store;
}
- (id)objectForKey:(NSString *)key
{
  return [[self store] objectForKey:key];
}
- (void)setObject:(id)value forKey:(NSString *)key
{
  [[self store] setObject:value forKey:key];
}
- (void)removeObjectForKey:(NSString *)key
{
  [[self store] removeObjectForKey:key];
}
- (BOOL)boolForKey:(NSString *)key
{
  return [[[self store] objectForKey:key] boolValue];
}
- (NSArray *)arrayForKey:(NSString *)key
{
  id value = [[self store] objectForKey:key];
  return [value isKindOfClass:[NSArray class]] ? value : nil;
}
- (NSDictionary *)dictionaryForKey:(NSString *)key
{
  id value = [[self store] objectForKey:key];
  return [value isKindOfClass:[NSDictionary class]] ? value : nil;
}
@end

static NSArray *Sorted(NSArray *names, NSString *folder, GWSortKey key, BOOL ascending)
{
  NSMutableArray *items = [NSMutableArray array];
  for (NSString *name in names) {
    [items addObject:[GWItem itemAtPath:[folder stringByAppendingPathComponent:name]]];
  }
  return NamesOf(GWSortedItems(items, key, ascending));
}

static void SetTimes(NSString *folder, NSString *name, time_t when)
{
  struct utimbuf times = { when, when };
  utime([[folder stringByAppendingPathComponent:name] fileSystemRepresentation], &times);
}

int main(void)
{
  @autoreleasepool {
    NSString *folder = MakeTempFolder();

    START_SET("Q-A-0252 equal values sorted by name in either direction")
    /* Three files of one size and one date, named out of order. */
    WriteFile(folder, @"c.txt", 10);
    WriteFile(folder, @"a.txt", 10);
    WriteFile(folder, @"b.txt", 10);
    NSArray *shuffled = @[ @"c.txt", @"a.txt", @"b.txt" ];
    NSArray *byName = @[ @"a.txt", @"b.txt", @"c.txt" ];
    SetTimes(folder, @"a.txt", 1000000000);
    SetTimes(folder, @"b.txt", 1000000000);
    SetTimes(folder, @"c.txt", 1000000000);
    PASS([Sorted(shuffled, folder, GWSortBySize, YES) isEqual:byName],
         "equal sizes ascending keep name order")
    PASS([Sorted(shuffled, folder, GWSortBySize, NO) isEqual:byName],
         "equal sizes descending still keep name order, not reversed")
    PASS([Sorted(shuffled, folder, GWSortByDateModified, YES) isEqual:byName],
         "equal dates ascending keep name order")
    PASS([Sorted(shuffled, folder, GWSortByDateModified, NO) isEqual:byName],
         "equal dates descending still keep name order, not reversed")
    PASS([Sorted(shuffled, folder, GWSortByKind, NO) isEqual:byName],
         "equal kinds descending still keep name order")
    END_SET("Q-A-0252 equal values sorted by name in either direction")

    START_SET("Q-A-0275 application sorted by the name without .app")
    /* "App2" sorts before "App.app" by full name (a digit sorts before
     * punctuation) but after "App" by the name that is shown. */
    MakeFolder(folder, @"App.app");
    MakeFolder(folder, @"Mid");
    WriteFile(folder, @"App2", 1);
    GWItem *app = [GWItem itemAtPath:[folder stringByAppendingPathComponent:@"App.app"]];
    PASS([[app displayName] isEqual:@"App"], "the shown name has no .app")
    NSArray *order = Sorted(@[ @"Mid", @"App2", @"App.app" ], folder, GWSortByName, YES);
    PASS([order isEqual:(@[ @"App.app", @"App2", @"Mid" ])],
         "the application sorts as App, before App2")
    order = Sorted(@[ @"Mid", @"App2", @"App.app" ], folder, GWSortByName, NO);
    PASS([order isEqual:(@[ @"Mid", @"App2", @"App.app" ])], "and last when the order is reversed")
    END_SET("Q-A-0275 application sorted by the name without .app")

    START_SET("Q-A-0203 extension dot belongs to the extension in the displayed name")
    MakeFolder(folder, @"Tool.app");
    MakeFolder(folder, @"Dotted.");
    GWItem *tool = [GWItem itemAtPath:[folder stringByAppendingPathComponent:@"Tool.app"]];
    PASS([[tool displayName] isEqual:@"Tool"], "the dot goes with .app, no trailing dot is left")
    GWItem *dotted = [GWItem itemAtPath:[folder stringByAppendingPathComponent:@"Dotted."]];
    PASS([[dotted displayName] isEqual:@"Dotted."],
         "a trailing dot is no extension, so the name is shown whole")
    END_SET("Q-A-0203 extension dot belongs to the extension in the displayed name")

    START_SET("Q-A-0271 name-locked bit separate from the operation lock")
    WriteFile(folder, @"fixed.txt", 1);
    WriteFile(folder, @"free.txt", 1);
    /* FinderInfo flags are the big-endian word at byte 8; 0x1000 locks the name. */
    unsigned char raw[32] = { 0 };
    raw[8] = 0x10;
    NSString *fixedPath = [folder stringByAppendingPathComponent:@"fixed.txt"];
    int wrote = GWXattrSet([fixedPath fileSystemRepresentation], "user.com.apple.FinderInfo", raw,
                           sizeof(raw));
    if (wrote != 0) {
      SKIP("this file system keeps no extended attributes")
    }
    GWItemInfo *fixed = [GWItemInfo infoForPath:[folder stringByAppendingPathComponent:@"fixed.txt"]];
    GWItemInfo *free = [GWItemInfo infoForPath:[folder stringByAppendingPathComponent:@"free.txt"]];
    PASS(!fixed.canRename && free.canRename, "a name-locked item cannot be renamed in place")
    PASS(!fixed.locked, "the name-locked bit does not set the operation lock")
    PASS([GWItem itemAtPath:[folder stringByAppendingPathComponent:@"fixed.txt"]].nameLocked,
         "the item model reports it too")
    END_SET("Q-A-0271 name-locked bit separate from the operation lock")

    START_SET("Q-A-0288 folder order stored in the folder itself")
    NSString *shown = [folder stringByAppendingPathComponent:@"shown"];
    MakeFolder(folder, @"shown");
    QuirkDefaults *defaults = [[QuirkDefaults alloc] init];
    GWFolderViewState *first = [[GWFolderViewState alloc] initWithFolder:shown
                                                                 spatial:NO
                                                                defaults:defaults];
    [first setWindowFrame:NSMakeRect(10, 10, 300, 200)];
    [first setOption:@"dateModified" forKey:@"arrangeBy" ofRecord:GWViewRecordIcons];
    [first saveWithBarSnapshot:nil];
    /* A second window on the same folder, with no state of its own. */
    GWFolderViewState *second = [[GWFolderViewState alloc] initWithFolder:shown
                                                                  spatial:NO
                                                                 defaults:[[QuirkDefaults alloc] init]];
    PASS([[second option:@"arrangeBy" ofRecord:GWViewRecordIcons] isEqual:@"dateModified"] &&
             [second hasStoredOption:@"arrangeBy" ofRecord:GWViewRecordIcons],
         "another window reads the order from the folder's record, not from a window")
    END_SET("Q-A-0288 folder order stored in the folder itself")

    START_SET("Q-A-0261 scroll position kept per folder")
    QuirkDefaults *defaults = [[QuirkDefaults alloc] init];
    NSString *one = [folder stringByAppendingPathComponent:@"scrolled"];
    NSString *two = [folder stringByAppendingPathComponent:@"unscrolled"];
    MakeFolder(folder, @"scrolled");
    MakeFolder(folder, @"unscrolled");
    GWFolderViewState *scrolled = [[GWFolderViewState alloc] initWithFolder:one
                                                                    spatial:NO
                                                                   defaults:defaults];
    [scrolled setWindowFrame:NSMakeRect(10, 10, 300, 200)];
    [scrolled setOption:@12.5 forKey:@"scrollPositionX" ofRecord:GWViewRecordList];
    [scrolled setOption:@345 forKey:@"scrollPositionY" ofRecord:GWViewRecordList];
    [scrolled saveWithBarSnapshot:nil];
    GWFolderViewState *again = [[GWFolderViewState alloc] initWithFolder:one
                                                                 spatial:NO
                                                                defaults:defaults];
    PASS([[again option:@"scrollPositionX" ofRecord:GWViewRecordList] doubleValue] == 12.5 &&
             [[again option:@"scrollPositionY" ofRecord:GWViewRecordList] doubleValue] == 345,
         "the scrolled position comes back for the folder, from the left and the top")
    GWFolderViewState *other = [[GWFolderViewState alloc] initWithFolder:two
                                                                 spatial:NO
                                                                defaults:defaults];
    PASS([[other option:@"scrollPositionY" ofRecord:GWViewRecordList] doubleValue] == 0,
         "another folder is not scrolled")
    END_SET("Q-A-0261 scroll position kept per folder")

    RemoveFolder(folder);
  }
  return 0;
}
