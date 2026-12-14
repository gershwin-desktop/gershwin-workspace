/* SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "DBKIndexingDefaults.h"

NSArray *DBKIndexedPaths(NSArray *configured)
{
  NSFileManager *fm;
  NSMutableArray *paths;
  NSString *library;

  if (configured != nil)
    {
      return configured;
    }
  fm = [NSFileManager defaultManager];
  paths = [NSMutableArray arrayWithObject: NSHomeDirectory()];
  [paths addObjectsFromArray:
	   NSSearchPathForDirectoriesInDomains(NSAllApplicationsDirectory, NSAllDomainsMask, YES)];
  for (library in NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSAllDomainsMask, YES))
    {
      NSString *headers = [library stringByAppendingPathComponent: @"Headers"];
      NSString *documentation = [library stringByAppendingPathComponent: @"Documentation"];

      if ([fm fileExistsAtPath: headers])
	{
	  [paths addObject: headers];
	}
      if ([fm fileExistsAtPath: documentation])
	{
	  [paths addObject: documentation];
	}
    }
  return paths;
}

NSArray *DBKExcludedSuffixes(NSArray *configured)
{
  if (configured != nil)
    {
      return configured;
    }
  return [NSArray arrayWithObjects: @"a", @"d", @"dylib", @"er1", @"err", @"extinfo",
		  @"frag", @"la", @"log", @"o", @"out", @"part", @"sed", @"so",
		  @"status", @"temp", @"tmp", nil];
}
