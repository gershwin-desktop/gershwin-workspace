/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Q-C-0015 (S-VIEW-327): an old settings file fills only what the stored
 * records left open, so a stale source never overwrites newer data. */

#import "CoreTestSupport.h"
#import "GWFolderViewState.h"
#import "Testing.h"
#include <unistd.h>

int main(void)
{
  @autoreleasepool {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    NSString *root = MakeTempFolder();
    NSFileManager *fm = [NSFileManager defaultManager];

    START_SET("Q-C-0015 S-VIEW-327 an old settings file never overwrites stored values")
    MakeFolder(root, @"kept");
    NSString *kept = [root stringByAppendingPathComponent:@"kept"];
    GWFolderViewState *first = [[[GWFolderViewState alloc] initWithFolder:kept
                                                                  spatial:YES
                                                                 defaults:defaults] autorelease];
    first.viewType = @"icon";
    first.alwaysOpensInViewType = YES;
    [first setOption:@64 forKey:@"iconSize" ofRecord:GWViewRecordIcons];
    [first saveWithBarSnapshot:nil];

    /* A stale file that disagrees with everything the store now holds. */
    NSDictionary *stale = @{@"viewtype" : @"List", @"iconsize" : @99};
    NSString *stalePath = [kept stringByAppendingPathComponent:@".gwdir"];
    [stale writeToFile:stalePath atomically:NO];
    GWFolderViewState *second = [[[GWFolderViewState alloc] initWithFolder:kept
                                                                   spatial:YES
                                                                  defaults:defaults] autorelease];
    PASS([second.viewType isEqual:@"icon"], "the stored view style wins over the old file");
    PASS([[second option:@"iconSize" ofRecord:GWViewRecordIcons] doubleValue] == 64,
         "the stored icon size wins over the old file");
    PASS(![fm fileExistsAtPath:stalePath], "the old file is still consumed, once");

    /* With nothing stored the same file does fill the open fields. */
    MakeFolder(root, @"fresh");
    NSString *fresh = [root stringByAppendingPathComponent:@"fresh"];
    [stale writeToFile:[fresh stringByAppendingPathComponent:@".gwdir"] atomically:NO];
    GWFolderViewState *third = [[[GWFolderViewState alloc] initWithFolder:fresh
                                                                  spatial:YES
                                                                 defaults:defaults] autorelease];
    PASS([third.viewType isEqual:@"list"], "a field nobody set is filled from the old file");
    PASS([[third option:@"iconSize" ofRecord:GWViewRecordIcons] doubleValue] == 99,
         "so is the icon size");
    END_SET("Q-C-0015 S-VIEW-327 an old settings file never overwrites stored values")

    RemoveFolder(root);
  }
  return 0;
}
