/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Folder model rules that need only a folder of files: the identity taken
 * from the listing pass (S-CORE-003), the shown name computed once
 * (S-CORE-050), a folder that vanishes with its ancestor (S-CORE-045) and
 * the history limit's correction on read (S-CORE-107). */

#import "CoreTestSupport.h"
#import "GWHiddenPolicy.h"
#import "GWNavigationHistory.h"
#import "Testing.h"
#import <Foundation/Foundation.h>
#include <sys/stat.h>

int main(void)
{
  @autoreleasepool {
    FakeChangeSource *source = [[FakeChangeSource alloc] init];
    [GWFolderModel setChangeSource:source];
    NSString *root = MakeTempFolder();
    NSString *parent = [root stringByAppendingPathComponent:@"parent"];
    MakeFolder(root, @"parent");
    MakeFolder(parent, @"child");
    NSString *child = [parent stringByAppendingPathComponent:@"child"];
    WriteFile(child, @"one.txt", 3);
    MakeFolder(child, @"sub");
    [[NSFileManager defaultManager] createSymbolicLinkAtPath:[child stringByAppendingPathComponent:@"link"]
                                          withDestinationPath:@"one.txt"
                                                        error:NULL];

    GWFolderModel *model = [GWFolderModel modelForPath:child];
    [model applyHiddenPolicy:[[GWHiddenPolicy alloc] initWithHideDotFiles:NO hiddenPaths:nil]];
    GWItem *one = [model itemNamed:@"one.txt"];

    START_SET("S-CORE-003 identity and kind come from the listing pass")
    struct stat info;
    PASS(lstat([[child stringByAppendingPathComponent:@"one.txt"] fileSystemRepresentation],
               &info) == 0,
         "the fixture exists");
    PASS([one.identity isEqual:[GWItemIdentity identityWithDevice:(unsigned long long)info.st_dev
                                                            inode:(unsigned long long)info.st_ino]],
         "an item carries the device and inode of its entry");
    PASS([model itemNamed:@"sub"].kind == GWItemKindFolder &&
             [model itemNamed:@"link"].kind == GWItemKindSymbolicLink &&
             one.kind == GWItemKindFile,
         "the coarse kinds are folder, file and symbolic link");
    lstat([[child stringByAppendingPathComponent:@"link"] fileSystemRepresentation], &info);
    PASS([[model itemNamed:@"link"].identity
             isEqual:[GWItemIdentity identityWithDevice:(unsigned long long)info.st_dev
                                                  inode:(unsigned long long)info.st_ino]],
         "a symbolic link has its own identity, not its target's");
    END_SET("S-CORE-003 identity and kind come from the listing pass")

    START_SET("S-CORE-050 the shown name is computed once")
    PASS(one.displayName == one.displayName, "asking twice gives the same string, not a new one");
    END_SET("S-CORE-050 the shown name is computed once")

    START_SET("S-CORE-045 a folder vanishes with its ancestor")
    RecordingObserver *observer = [[RecordingObserver alloc] init];
    [model addObserver:observer];
    PASS(source.activeWatches == 1, "the folder is watched");
    [[NSFileManager defaultManager] removeItemAtPath:parent error:NULL];
    [source fire:nil forPath:child];
    SpinRunLoop(0.3);
    PASS(observer.vanishCount == 1, "removing the ancestor announces the folder as gone");
    PASS(source.activeWatches == 0, "and the watch is released");
    [model removeObserver:observer];
    END_SET("S-CORE-045 a folder vanishes with its ancestor")

    START_SET("S-CORE-107 the history limit is corrected on read")
    PASS(GWNavigationHistoryLimitFromDefault(nil) == 20, "absent reads as 20");
    PASS(GWNavigationHistoryLimitFromDefault(@3) == 20, "under 4 reads as 20");
    PASS(GWNavigationHistoryLimitFromDefault(@4) == 4, "4 is allowed");
    PASS(GWNavigationHistoryLimitFromDefault(@"50") == 50, "text is read as a number");
    END_SET("S-CORE-107 the history limit is corrected on read")

    RemoveFolder(root);
  }
  return 0;
}
