/* t_FModuleDates.m - the date modules of the search share one source; each
 * still compares its own date of the file, created or modified.
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "Testing.h"
#import <Foundation/Foundation.h>

#include "../../Workspace/Finder/Modules/FModuleCrDate/FModuleCrDate.m"
#include "../../Workspace/Finder/Modules/FModuleModDate/FModuleModDate.m"

/* "within the last day" */
static NSDictionary *withinADay(void)
{
  return
      [NSDictionary dictionaryWithObjectsAndKeys:[NSNumber numberWithInt:WITHIN], @"how",
                                                 [NSNumber numberWithDouble:DAY_TI], @"limit", nil];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSDate *now = [NSDate date];
  NSDate *longAgo = [now addTimeInterval:-3 * 365 * DAY_TI];
  NSDictionary *newFile = [NSDictionary
      dictionaryWithObjectsAndKeys:now, NSFileCreationDate, now, NSFileModificationDate, nil];
  NSDictionary *oldFileChangedToday = [NSDictionary
      dictionaryWithObjectsAndKeys:longAgo, NSFileCreationDate, now, NSFileModificationDate, nil];
  id created = [[FModuleCrDate alloc] initWithSearchCriteria:withinADay() searchTool:nil];
  id modified = [[FModuleModDate alloc] initWithSearchCriteria:withinADay() searchTool:nil];

  PASS([created checkPath:@"/x" withAttributes:newFile],
       "a file created today is found by its creation date");
  PASS([modified checkPath:@"/x" withAttributes:newFile], "and by its modification date");
  PASS([created checkPath:@"/x" withAttributes:oldFileChangedToday] == NO,
       "an old file changed today is not found by its creation date");
  PASS([modified checkPath:@"/x" withAttributes:oldFileChangedToday],
       "but by its modification date");
  PASS([[created moduleName] isEqual:@"date created"], "the creation date module has its name");
  PASS([[modified moduleName] isEqual:@"date modified"],
       "the modification date module has its name");

  [created release];
  [modified release];
  [pool release];
  return 0;
}
