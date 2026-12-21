/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Model rules behind the Info window that t_ItemInfo.m does not name:
 * the special permission bits (S-INSP-109), the rows of the Unix section
 * (S-INSP-110), Stationery Pad for files only (S-INSP-207) and the hidden
 * extension flag (S-INSP-208). */

#import "CoreTestSupport.h"
#import "GWItem.h"
#import "GWItemInfo.h"
#import "GWSettings.h"
#import "Testing.h"
#import <Foundation/Foundation.h>

#include <sys/stat.h>
#include <unistd.h>

static NSString *Row(NSArray *rows, NSString *caption)
{
  for (NSArray *row in rows) {
    if ([[row objectAtIndex:0] isEqualToString:caption]) {
      return [row objectAtIndex:1];
    }
  }
  return nil;
}

int main(void)
{
  @autoreleasepool {
    NSString *folder = MakeTempFolder();
    NSString *file = [folder stringByAppendingPathComponent:@"tool"];
    NSString *error = nil;

    WriteFile(folder, @"tool", 100);
    MakeFolder(folder, @"Shared");
    NSString *shared = [folder stringByAppendingPathComponent:@"Shared"];

    START_SET("S-INSP-109 special bits and execute bits follow the mode on disk")
    PASS([GWItemInfo setMode:04755 ofPath:file error:&error], "setuid with execute is written");
    PASS([GWItemInfo infoForPath:file].mode == 04755, "and read back with the bit");
    PASS([GWItemInfo setMode:02750 ofPath:file error:&error] &&
             [GWItemInfo infoForPath:file].mode == 02750,
         "setgid, with no execute for others");
    PASS([GWItemInfo setMode:0700 ofPath:file error:&error] &&
             [GWItemInfo infoForPath:file].mode == 0700,
         "taking the special bits away clears them on disk");
    PASS([GWItemInfo setMode:01777 ofPath:shared error:&error] &&
             [GWItemInfo infoForPath:shared].mode == 01777,
         "sticky on a folder");
    PASS_EQUAL(GWOctalModeText([GWItemInfo infoForPath:shared].mode), @"1777",
               "the octal field shows the four digits");
    PASS_EQUAL(GWOctalModeText(04755), @"4755", "setuid is the leading digit");
    {
      unsigned parsed = 0;
      PASS(GWParseOctalMode(GWOctalModeText(02755), &parsed) && parsed == 02755,
           "the field's text parses back to the same mode");
    }
    END_SET("S-INSP-109 special bits and execute bits follow the mode on disk")

    START_SET("S-INSP-110 rows of the Unix section")
    {
      GWItemInfo *info = [GWItemInfo infoForPath:file];
      NSArray *rows = [info unixRows];
      NSMutableArray *captions = [NSMutableArray array];
      struct stat st;

      for (NSArray *row in rows) {
        [captions addObject:[row objectAtIndex:0]];
      }
      PASS([captions containsObject:@"Inode:"] && [captions containsObject:@"Device:"] &&
               [captions containsObject:@"Links:"] && [captions containsObject:@"Size:"] &&
               [captions containsObject:@"On disk:"] && [captions containsObject:@"Block size:"] &&
               [captions containsObject:@"Accessed:"] && [captions containsObject:@"Modified:"] &&
               [captions containsObject:@"Changed:"],
           "a file has inode, device, links, sizes, block size and three times");
      NSString *inode = nil;

      if (lstat([file fileSystemRepresentation], &st) == 0) {
        inode = [NSString stringWithFormat:@"%llu", (unsigned long long)st.st_ino];
      }
      PASS(inode != nil && [Row(rows, @"Inode:") isEqual:inode], "the values are those of lstat");
      PASS([Row(rows, @"On disk:") rangeOfString:@" bytes in "].location != NSNotFound,
           "size on disk reads N bytes in M blocks");
      PASS((Row(rows, @"Born:") != nil) == (info.creationDate != nil),
           "a birth time row only where the system records one");
      PASS(Row(rows, @"Device numbers:") == nil && Row(rows, @"Link target:") == nil,
           "no device numbers or link target for a plain file");
    }
    {
      GWItemInfo *null = [GWItemInfo infoForPath:@"/dev/null"];
      NSString *numbers = Row([null unixRows], @"Device numbers:");

      PASS(null != nil && numbers != nil && [numbers rangeOfString:@", "].location != NSNotFound,
           "a special file shows its device numbers");
    }
    {
      NSString *dangling = [folder stringByAppendingPathComponent:@"gone"];
      symlink("no/such/target", [dangling fileSystemRepresentation]);
      GWItemInfo *link = [GWItemInfo infoForPath:dangling];
      PASS(link != nil && [Row([link unixRows], @"Link target:") isEqual:@"no/such/target"],
           "a link shows its target as written, also when it leads nowhere");
    }
    END_SET("S-INSP-110 rows of the Unix section")

    START_SET("S-INSP-207 stationery exists for files only")
    {
      NSString *document = [folder stringByAppendingPathComponent:@"letter.txt"];
      WriteFile(folder, @"letter.txt", 10);
      if ([GWItemInfo setFinderFlag:GWFinderFlagStationery on:YES ofPath:document error:&error] &&
          [GWItemInfo setFinderFlag:GWFinderFlagStationery on:YES ofPath:shared error:&error]) {
        PASS([GWItemInfo infoForPath:document].stationery, "a file with the flag is stationery");
        PASS(![GWItemInfo infoForPath:shared].stationery,
             "a folder with the same flag is not shown as stationery");
      }
      else {
        SKIP("this file system keeps no Finder information")
      }
    }
    END_SET("S-INSP-207 stationery exists for files only")

    START_SET("S-INSP-208 hide extension changes the displayed name")
    {
      NSString *document = [folder stringByAppendingPathComponent:@"notes.txt"];
      WriteFile(folder, @"notes.txt", 10);
      if ([GWItemInfo setFinderFlag:GWFinderFlagExtensionHidden
                                 on:YES
                             ofPath:document
                              error:&error]) {
        PASS([GWItemInfo infoForPath:document].extensionHidden, "the flag is read back");
        /* What every window shows depends on the user's extension setting
         * (S-CORE-107); the flag decides only in the middle setting. */
        NSString *flagged = [[GWItem itemAtPath:document] displayName];
        [GWItemInfo setFinderFlag:GWFinderFlagExtensionHidden on:NO ofPath:document error:NULL];
        NSString *unflagged = [[GWItem itemAtPath:document] displayName];
        switch ([[GWSettings sharedSettings] extensionDisplayMode]) {
          case GWExtensionsShowAll:
            PASS_EQUAL(flagged, @"notes.txt", "with all extensions shown the flag changes nothing");
            break;
          case GWExtensionsHidePackagesAndFlagged:
            PASS_EQUAL(flagged, @"notes", "the displayed name drops the flagged extension");
            PASS_EQUAL(unflagged, @"notes.txt", "clearing the flag shows it again");
            break;
          case GWExtensionsHideAll:
            PASS_EQUAL(unflagged, @"notes", "with all extensions hidden the flag changes nothing");
            break;
        }
      }
      else {
        SKIP("this file system keeps no Finder information")
      }
    }
    END_SET("S-INSP-208 hide extension changes the displayed name")

    RemoveFolder(folder);
  }
  return 0;
}
