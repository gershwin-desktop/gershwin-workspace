/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Q-C-0067 (S-VIEW-312): the places under the user's header are the
 * Desktop, the home folder and the standard user folders; a missing folder
 * is left out, and the home folder is always listed. */

#import "GWSidebar.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

/* What GWSidebar.m takes from the rest of the application. */
NSImage *GWIconForItem(GWItem *item, CGFloat size)
{
  return nil;
}

BOOL GWOpenSavedSearchItem(GWItem *item)
{
  return NO;
}

NSArray *GWSidebarBuiltInSearchTitles(void)
{
  return [NSArray array];
}

GWSearchSpec *GWSidebarBuiltInSearch(NSString *title, NSDate *now)
{
  return nil;
}

NSArray *GWSidebarSavedSearchPaths(void)
{
  return [NSArray array];
}

void GWSidebarRemoveSavedSearch(NSString *path) {}

NSString *const GWSidebarSearchesDidChangeNotification = @"GWSidebarSearchesDidChange";

static NSArray *UserPaths(void)
{
  for (NSDictionary *section in GWSidebarSections()) {
    if ([[section objectForKey:@"title"] isEqual:@"LOCAL USER"]) {
      return [[section objectForKey:@"rows"] valueForKey:@"path"];
    }
  }
  return nil;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *files = [NSFileManager defaultManager];
  NSString *home = NSHomeDirectory();

  /* The home folder cannot be redirected (the toolkit reads it from the
   * account), so the real one is only looked at, never written. */
  START_SET("Q-C-0067 S-VIEW-312 the places of the user's header")
  NSArray *paths = UserPaths();
  PASS([paths containsObject:home], "the home folder is always listed");
  NSArray *order = @[
    @"Desktop", @"", @"Applications", @"Documents", @"Downloads", @"Music", @"Pictures", @"Videos"
  ];
  NSMutableArray *want = [NSMutableArray array];
  for (NSString *name in order) {
    NSString *path = [name length] > 0 ? [home stringByAppendingPathComponent:name] : home;
    BOOL folder = NO;
    if ([name length] == 0 || ([files fileExistsAtPath:path isDirectory:&folder] && folder)) {
      [want addObject:path];
    }
  }
  PASS([paths isEqual:want],
       "the Desktop, the home folder and the standard folders in that order, the missing left out");
  END_SET("Q-C-0067 S-VIEW-312 the places of the user's header")

  [pool release];
  return 0;
}
