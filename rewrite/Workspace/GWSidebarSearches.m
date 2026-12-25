/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWSidebarSearches.h"
#import "GWLocalization.h"
#import "GWSavedSearchCommands.h"

NSString *const GWSidebarSearchesDidChangeNotification = @"GWSidebarSearchesDidChange";

/* The stored key other versions read too (S-SRCH-505). */
static NSString *const ListKey = @"SidebarSmartFolders";

static NSArray *StoredPaths(void)
{
  NSArray *stored = [[NSUserDefaults standardUserDefaults] arrayForKey:ListKey];
  NSMutableArray *paths = [NSMutableArray array];
  for (id path in stored) {
    if ([path isKindOfClass:[NSString class]]) {
      [paths addObject:path];
    }
  }
  return paths;
}

static void StorePaths(NSArray *paths)
{
  [[NSUserDefaults standardUserDefaults] setObject:paths forKey:ListKey];
  [[NSUserDefaults standardUserDefaults] synchronize];
  [[NSNotificationCenter defaultCenter] postNotificationName:GWSidebarSearchesDidChangeNotification
                                                      object:nil];
}

NSArray *GWSidebarSavedSearchPaths(void)
{
  NSFileManager *fm = [NSFileManager defaultManager];
  NSMutableArray *paths = [NSMutableArray array];
  for (NSString *path in StoredPaths()) {
    /* A file that has gone stays stored, since a disk that comes back
     * brings it back. */
    if ([fm fileExistsAtPath:path]) {
      [paths addObject:path];
    }
  }
  return paths;
}

void GWSidebarAddSavedSearch(NSString *path)
{
  NSMutableArray *paths = [StoredPaths() mutableCopy];
  if ([paths containsObject:path]) {
    return;
  }
  [paths addObject:path];
  StorePaths(paths);
}

void GWSidebarRemoveSavedSearch(NSString *path)
{
  NSMutableArray *paths = [StoredPaths() mutableCopy];
  if (![paths containsObject:path]) {
    return;
  }
  [paths removeObject:path];
  StorePaths(paths);
}

void GWSidebarConvertLiveSearchFolders(void)
{
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  NSArray *earlier = [defaults arrayForKey:@"lsfolders_paths"];
  if (earlier == nil) {
    return;
  }
  NSString *folder = GWSavedSearchesFolder();
  [[NSFileManager defaultManager] createDirectoryAtPath:folder
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  for (NSString *path in [GWSavedSearch convertLiveSearchFolders:earlier intoFolder:folder]) {
    GWSidebarAddSavedSearch(path);
  }
  /* The list belonged to the live search folders; reading it once is the
   * conversion. */
  [defaults removeObjectForKey:@"lsfolders_paths"];
}

NSArray *GWSidebarBuiltInSearchTitles(void)
{
  return @[
    GWLocalizedNoop(@"Today", @"sidebar search"), GWLocalizedNoop(@"Yesterday", @"sidebar search"),
    GWLocalizedNoop(@"Past Week", @"sidebar search"),
    GWLocalizedNoop(@"All Images", @"sidebar search"),
    GWLocalizedNoop(@"All Movies", @"sidebar search"),
    GWLocalizedNoop(@"All Documents", @"sidebar search")
  ];
}

GWSearchSpec *GWSidebarBuiltInSearch(NSString *title, NSDate *now)
{
  NSDateComponents *back = [[NSDateComponents alloc] init];
  [back setDay:-1];
  NSDate *yesterday = [[NSCalendar currentCalendar] dateByAddingComponents:back
                                                                    toDate:now
                                                                   options:0];
  NSDictionary *rows = @{
    @"Today" : [GWSearchRow rowWithCriterion:GWSearchDateModified operator:GWSearchToday value:nil],
    @"Yesterday" : [GWSearchRow rowWithCriterion:GWSearchDateModified
                                        operator:GWSearchExactly
                                           value:yesterday],
    @"Past Week" : [GWSearchRow rowWithCriterion:GWSearchDateModified
                                        operator:GWSearchWithin
                                           value:@"1w"],
    @"All Images" : [GWSearchRow rowWithCriterion:GWSearchKind operator:GWSearchIs value:@"image"],
    @"All Movies" : [GWSearchRow rowWithCriterion:GWSearchKind operator:GWSearchIs value:@"movie"],
    @"All Documents" : [GWSearchRow rowWithCriterion:GWSearchKind
                                            operator:GWSearchIs
                                               value:@"document"],
  };
  GWSearchRow *row = [rows objectForKey:title];
  if (row == nil) {
    return nil;
  }
  GWSearchSpec *spec = [[GWSearchSpec alloc] init];
  /* The home folder: a walk of the whole disk is slow, and the files
   * people mean by these are theirs (S-SRCH-505). */
  spec.scope = NSHomeDirectory();
  spec.text = @"";
  spec.rows = @[ row ];
  return spec;
}
