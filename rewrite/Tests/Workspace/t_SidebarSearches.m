/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The searches the sidebar lists (S-SRCH-505): the saved searches the user
 * chose, in order and without the ones whose file has gone, the notice
 * that tells every sidebar, and the six built-in searches. */

#include "GWSidebarSearches.m"
#import "Testing.h"

/* The saved searches folder belongs to the command code, which needs the
 * application; the list under test does not use it. */
NSString *GWSavedSearchesFolder(void)
{
  return [NSTemporaryDirectory() stringByAppendingPathComponent:@"gw-sidebar-searches"];
}

@interface Counter : NSObject {
@public
  NSUInteger count;
}
- (void)note:(NSNotification *)note;
@end

@implementation Counter
- (void)note:(NSNotification *)note
{
  count++;
}
@end

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  /* The files of this test live in a folder of its own. */
  NSString *home = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"gw-sidebar-%@",
                                                                [[NSProcessInfo processInfo]
                                                                    globallyUniqueString]]];
  [[NSFileManager defaultManager] createDirectoryAtPath:home
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  /* The list is a defaults key of this tool's own domain; it starts and
   * ends empty. */
  [defaults removeObjectForKey:@"SidebarSmartFolders"];

  START_SET("S-SRCH-505 the saved searches the sidebar lists")
  NSString *one = [home stringByAppendingPathComponent:@"One.savedSearch"];
  NSString *two = [home stringByAppendingPathComponent:@"Two.savedSearch"];
  NSString *gone = [home stringByAppendingPathComponent:@"Gone.savedSearch"];
  [@"x" writeToFile:one atomically:NO encoding:NSUTF8StringEncoding error:NULL];
  [@"x" writeToFile:two atomically:NO encoding:NSUTF8StringEncoding error:NULL];
  Counter *counter = [[Counter new] autorelease];
  [[NSNotificationCenter defaultCenter] addObserver:counter
                                           selector:@selector(note:)
                                               name:GWSidebarSearchesDidChangeNotification
                                             object:nil];
  GWSidebarAddSavedSearch(one);
  GWSidebarAddSavedSearch(gone);
  GWSidebarAddSavedSearch(two);
  GWSidebarAddSavedSearch(one);
  PASS([[defaults arrayForKey:@"SidebarSmartFolders"] isEqual:(@[ one, gone, two ])],
       "the list is kept in the defaults key SidebarSmartFolders as paths, in order");
  PASS([GWSidebarSavedSearchPaths() isEqual:(@[ one, two ])],
       "a path whose file has gone is not listed");
  PASS(counter->count == 3, "adding posts a change notice, and adding one twice posts none");
  GWSidebarRemoveSavedSearch(one);
  PASS([GWSidebarSavedSearchPaths() isEqual:@[ two ]] && counter->count == 4,
       "removing one posts a change notice and the list follows");
  [[NSNotificationCenter defaultCenter] removeObserver:counter];
  END_SET("S-SRCH-505 the saved searches the sidebar lists")

  START_SET("S-SRCH-505 the built-in searches")
  PASS([GWSidebarBuiltInSearchTitles()
           isEqual:(@[
             @"Today", @"Yesterday", @"Past Week", @"All Images", @"All Movies", @"All Documents"
           ])],
       "six searches under Search For, in order");
  BOOL home_ok = YES;
  for (NSString *title in GWSidebarBuiltInSearchTitles()) {
    GWSearchSpec *spec = GWSidebarBuiltInSearch(title, [NSDate date]);
    home_ok = home_ok && spec != nil && [spec.scope isEqual:NSHomeDirectory()] &&
              [spec.rows count] == 1 && [spec hasSomethingToFind];
  }
  PASS(home_ok, "each looks through the user's home folder and has something to find");
  PASS(GWSidebarBuiltInSearch(@"Nonsense", [NSDate date]) == nil, "a title that is none is nil");
  GWSearchSpec *yesterday = GWSidebarBuiltInSearch(@"Yesterday", [NSDate date]);
  NSDate *start = nil, *end = nil;
  GWSearchDateRange([yesterday.rows firstObject], [NSDate date], &start, &end);
  PASS(start != nil && end != nil && [end timeIntervalSinceDate:start] >= 23 * 3600 &&
           [end timeIntervalSinceNow] <= 0,
       "Yesterday is the one calendar day before today");
  END_SET("S-SRCH-505 the built-in searches")

  [defaults removeObjectForKey:@"SidebarSmartFolders"];
  [defaults synchronize];
  [[NSFileManager defaultManager] removeItemAtPath:home error:NULL];
  [pool release];
  return 0;
}
