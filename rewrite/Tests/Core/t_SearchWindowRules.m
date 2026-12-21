/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The rules a window keeps while it shows a search: its history
 * (S-SRCH-003), opening a saved search (S-SRCH-007) and the folder's own
 * sort and columns (S-SRCH-403). */

#import "GWCore.h"
#import "Testing.h"

int main(void)
{
  @autoreleasepool {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *root = [NSTemporaryDirectory()
        stringByAppendingPathComponent:[@"gwsearchwin-"
                                           stringByAppendingString:[[NSProcessInfo processInfo]
                                                                       globallyUniqueString]]];
    [fm createDirectoryAtPath:[root stringByAppendingPathComponent:@"a"]
        withIntermediateDirectories:YES
                         attributes:nil
                              error:NULL];
    [fm createDirectoryAtPath:[root stringByAppendingPathComponent:@"b"]
        withIntermediateDirectories:YES
                         attributes:nil
                              error:NULL];
    NSString *folderA = [root stringByAppendingPathComponent:@"a"];
    NSString *folderB = [root stringByAppendingPathComponent:@"b"];

    START_SET("S-SRCH-003 a search is one history step")
    GWNavigationHistory *history = [[[GWNavigationHistory alloc] init] autorelease];
    [history addItem:folderA maxCount:20];
    PASS(![history canStep:-1 searchActive:NO], "no folder before the first: Back is off")
    PASS([history canStep:-1 searchActive:YES],
         "with a search shown Back is on: it shows the folder again")
    PASS(![history canStep:1 searchActive:YES] && [history items].count == 1,
         "Forward is not offered into the search, which added no step")
    [history addItem:folderB maxCount:20];
    PASS([history canStep:-1 searchActive:NO] && ![history canStep:1 searchActive:NO],
         "without a search the steps are the history's own")
    END_SET("S-SRCH-003 a search is one history step")

    START_SET("S-SRCH-007 opening a saved search")
    NSString *file = [root stringByAppendingPathComponent:@"Big Files.savedSearch"];
    PASS([GWSavedSearch titleOfFile:file] != nil &&
             [[GWSavedSearch titleOfFile:file] isEqualToString:@"Big Files"],
         "the window title is the file's name without its extension")
    GWSearchSpec *spec = [[[GWSearchSpec alloc] init] autorelease];
    spec.scope = folderA;
    PASS([[GWSavedSearch openFolderForSpec:spec] isEqualToString:folderA],
         "the window opens over the folder the search looks through")
    spec.scope = [root stringByAppendingPathComponent:@"gone"];
    PASS([[GWSavedSearch openFolderForSpec:spec] isEqualToString:NSHomeDirectory()],
         "a folder that is gone opens over the home folder")
    spec.scope = GWSearchScopeComputer;
    PASS([[GWSavedSearch openFolderForSpec:spec] isEqualToString:NSHomeDirectory()],
         "a search of the computer opens over the home folder")
    END_SET("S-SRCH-007 opening a saved search")

    START_SET("S-SRCH-403 a search leaves the folder's sort and columns")
    GWFolderViewState *state = [[[GWFolderViewState alloc] initWithFolder:folderA
                                                                  spatial:NO
                                                                 defaults:nil] autorelease];
    NSDictionary *own = @{@"name" : @{ @"visible" : @YES, @"index" : @0 }};
    NSDictionary *results = @{@"where" : @{ @"visible" : @YES, @"index" : @100 }};
    PASS(![state storeListSortColumn:@"size" columns:results whileSearching:YES] &&
             ![state hasStoredOption:@"sortColumn" ofRecord:GWViewRecordList] &&
             ![state hasStoredOption:@"columns" ofRecord:GWViewRecordList],
         "sorting results stores nothing for the folder")
    PASS([state storeListSortColumn:@"kind" columns:own whileSearching:NO] &&
             [[state option:@"sortColumn" ofRecord:GWViewRecordList] isEqual:@"kind"] &&
             [[state option:@"columns" ofRecord:GWViewRecordList] isEqual:own],
         "sorting the folder stores its sort and columns")
    [state storeListSortColumn:@"size" columns:results whileSearching:YES];
    PASS([[state option:@"sortColumn" ofRecord:GWViewRecordList] isEqual:@"kind"] &&
             [[state option:@"columns" ofRecord:GWViewRecordList] isEqual:own],
         "they are as they were when the search is left")
    END_SET("S-SRCH-403 a search leaves the folder's sort and columns")

    [fm removeItemAtPath:root error:NULL];
  }
  return 0;
}
