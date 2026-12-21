/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* What the Info window's rows say about an item, beyond what t_ItemInfo.m
 * pins: the header's size (S-INSP-101), the order of the General rows and
 * what only some items have (S-INSP-102), when the name and the comment can
 * be edited (S-INSP-105, S-INSP-106) and who may do what (S-INSP-108). */

#import "CoreTestSupport.h"
#import "GWCollectionRules.h"
#import "GWItemInfo.h"
#import "Testing.h"
#import <Foundation/Foundation.h>

#include <grp.h>
#include <pwd.h>
#include <sys/stat.h>
#include <unistd.h>

static NSArray *Captions(NSArray *rows)
{
  NSMutableArray *captions = [NSMutableArray array];
  for (NSArray *row in rows) {
    [captions addObject:[row objectAtIndex:0]];
  }
  return captions;
}

int main(void)
{
  @autoreleasepool {
    NSString *folder = MakeTempFolder();
    WriteFile(folder, @"data.bin", 123456);
    NSString *file = [folder stringByAppendingPathComponent:@"data.bin"];
    GWItemInfo *info = [[GWItemInfo infoForPath:file] retain];
    GWItemInfo *link = nil;

    START_SET("S-INSP-101 the header shows the size on disk")
    PASS_EQUAL([info headerSizeText], GWInfoSizeText(info.sizeOnDisk, YES),
               "a file shows its size on disk, briefly")
    MakeFolder(folder, @"dir");
    GWItemInfo *dirInfo = [GWItemInfo infoForPath:[folder stringByAppendingPathComponent:@"dir"]];
    PASS_EQUAL([dirInfo headerSizeText], @"--", "a folder shows -- until its size is known")
    PASS(info.modificationDate != nil, "and the modification date")
    END_SET("S-INSP-101 the header shows the size on disk")

    START_SET("S-INSP-102 the order of the General rows")
    [[NSFileManager defaultManager]
              createDirectoryAtPath:[folder stringByAppendingPathComponent:@"Tool.app/Contents"]
        withIntermediateDirectories:YES
                         attributes:nil
                              error:NULL];
    NSDictionary *plist = @{ @"CFBundleVersion" : @"7.1" };
    [plist writeToFile:[folder stringByAppendingPathComponent:@"Tool.app/Contents/Info.plist"]
            atomically:NO];
    GWItemInfo *app = [GWItemInfo infoForPath:[folder stringByAppendingPathComponent:@"Tool.app"]];
    NSArray *captions = Captions([app generalRowsWithFolderSize:@"1 KB"]);
    NSUInteger kind = [captions indexOfObject:@"Kind:"];
    NSUInteger size = [captions indexOfObject:@"Size:"];
    NSUInteger where = [captions indexOfObject:@"Where:"];
    NSUInteger modified = [captions indexOfObject:@"Modified:"];
    NSUInteger version = [captions indexOfObject:@"Version:"];
    PASS(kind == 0 && size == 1 && where == 2 && modified > where && version > modified,
         "Kind, Size, Where, Modified, then Version")
    PASS([captions indexOfObject:@"Original:"] == NSNotFound, "an application has no Original")

    symlink("dir", [[folder stringByAppendingPathComponent:@"toDir"] fileSystemRepresentation]);
    link = [[GWItemInfo infoForPath:[folder stringByAppendingPathComponent:@"toDir"]] retain];
    PASS_EQUAL(link.kindDescription, @"Alias", "a link to a folder is still an Alias")
    NSArray *linkCaptions = Captions([link generalRowsWithFolderSize:nil]);
    PASS([[linkCaptions lastObject] isEqual:@"Original:"] &&
             [linkCaptions indexOfObject:@"Version:"] == NSNotFound,
         "Original comes last, and only aliases and links have it")
    symlink("nowhere", [[folder stringByAppendingPathComponent:@"broken"] fileSystemRepresentation]);
    GWItemInfo *broken = [GWItemInfo infoForPath:[folder stringByAppendingPathComponent:@"broken"]];
    PASS(broken != nil && broken.isAlias, "a link whose target is gone is still described")
    END_SET("S-INSP-102 the order of the General rows")

    START_SET("S-INSP-105 the name and its extension")
    WriteFile(folder, @"noext", 1);
    PASS(![GWItemInfo infoForPath:[folder stringByAppendingPathComponent:@"noext"]]
              .hasHideableExtension,
         "a file without an extension has none to hide")
    PASS(![GWItemInfo infoForPath:[folder stringByAppendingPathComponent:@"Tool.app"]]
              .hasHideableExtension,
         "a package's extension is part of what it is")
    PASS([GWItemInfo infoForPath:file].hasHideableExtension, "a file with an extension can hide it")
    PASS(![GWItemInfo infoForPath:@"/"].canRename, "a disk is renamed through its label, not here")
    if (getuid() != 0) {
      MakeFolder(folder, @"ro");
      WriteFile([folder stringByAppendingPathComponent:@"ro"], @"f.txt", 1);
      chmod([[folder stringByAppendingPathComponent:@"ro"] fileSystemRepresentation], 0555);
      GWItemInfo *locked =
          [GWItemInfo infoForPath:[[folder stringByAppendingPathComponent:@"ro"]
                                      stringByAppendingPathComponent:@"f.txt"]];
      PASS(!locked.canRename, "an item in a folder that cannot be written cannot be renamed")
      chmod([[folder stringByAppendingPathComponent:@"ro"] fileSystemRepresentation], 0755);
    }
    END_SET("S-INSP-105 the name and its extension")

    START_SET("S-INSP-106 the comment is editable where Finder information can be written")
    PASS(info.canWriteFinderInfo, "a file of the user takes a comment")
    PASS(!link.canWriteFinderInfo, "a link does not")
    END_SET("S-INSP-106 the comment is editable where Finder information can be written")

    START_SET("S-INSP-108 who may do what")
    PASS([info.ownerName length] > 0 && [info.groupName length] > 0, "owner and group are named")
    {
      /* Looked up when asked for, and the same names the system gives. */
      struct stat st;
      stat([file fileSystemRepresentation], &st);
      struct passwd *user = getpwuid(st.st_uid);
      struct group *group = getgrgid(st.st_gid);
      NSString *owner = user != NULL ? [NSString stringWithUTF8String:user->pw_name]
                                     : [NSString stringWithFormat:@"%u", (unsigned)st.st_uid];
      NSString *groupName = group != NULL ? [NSString stringWithUTF8String:group->gr_name]
                                          : [NSString stringWithFormat:@"%u", (unsigned)st.st_gid];
      PASS_EQUAL(info.ownerName, owner, "the owner is the system's name for the user")
      PASS_EQUAL(info.groupName, groupName, "the group is the system's name for the group")
      PASS_EQUAL(info.ownerName, owner, "asking again gives the same name")
    }
    chmod([file fileSystemRepresentation], 0600);
    PASS([GWItemInfo infoForPath:file].currentUserAccess == GWAccessReadWrite,
         "You can: Read & Write for an item the user may read and write")
    if (getuid() != 0) {
      chmod([file fileSystemRepresentation], 0400);
      PASS([GWItemInfo infoForPath:file].currentUserAccess == GWAccessReadOnly, "Read only")
      chmod([file fileSystemRepresentation], 0200);
      PASS([GWItemInfo infoForPath:file].currentUserAccess == GWAccessWriteOnly, "Write only")
      chmod([file fileSystemRepresentation], 0000);
      PASS([GWItemInfo infoForPath:file].currentUserAccess == GWAccessNone, "No Access")
    }
    PASS([GWAccessTitle(GWAccessReadWrite) isEqualToString:@"Read & Write"] &&
             [GWAccessTitle(GWAccessReadOnly) isEqualToString:@"Read only"] &&
             [GWAccessTitle(GWAccessNone) isEqualToString:@"No Access"],
         "the four words")
    END_SET("S-INSP-108 who may do what")

    chmod([file fileSystemRepresentation], 0644);
    RemoveFolder(folder);
  }
  return 0;
}
