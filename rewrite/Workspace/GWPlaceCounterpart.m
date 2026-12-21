/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWPlaceCounterpart.h"

static NSString *ApplicationsIn(NSSearchPathDomainMask domain)
{
  return [NSSearchPathForDirectoriesInDomains(NSApplicationDirectory, domain, YES) firstObject];
}

NSString *GWUserApplicationsPath(void)
{
  return ApplicationsIn(NSUserDomainMask);
}

NSString *GWSystemApplicationsPath(void)
{
  return ApplicationsIn(NSSystemDomainMask);
}

static BOOL Same(NSString *a, NSString *b)
{
  return a != nil && b != nil &&
         [[a stringByStandardizingPath] isEqual:[b stringByStandardizingPath]];
}

NSString *GWPlaceCounterpart(NSString *path, NSString *home, NSString *userApplications,
                             NSString *systemApplications)
{
  if (path == nil) {
    return nil;
  }
  /* A home folder that is the root would pair the folder with itself. */
  if (home != nil && !Same(home, @"/")) {
    if (Same(path, home)) {
      return @"/";
    }
    if (Same(path, @"/")) {
      return home;
    }
  }
  if (Same(userApplications, systemApplications)) {
    return nil;
  }
  if (Same(path, systemApplications)) {
    return userApplications;
  }
  if (Same(path, userApplications)) {
    return systemApplications;
  }
  return nil;
}

NSString *GWPlaceAfterOption(NSString *path, BOOL option, NSString *home,
                             NSString *userApplications, NSString *systemApplications)
{
  if (!option) {
    return path;
  }
  NSString *other = GWPlaceCounterpart(path, home, userApplications, systemApplications);
  BOOL folder = NO;
  /* A counterpart that is not there is not a place to go to; the place
   * itself opens, so the choice never does nothing. */
  if (other != nil && [[NSFileManager defaultManager] fileExistsAtPath:other isDirectory:&folder] &&
      folder) {
    return other;
  }
  return path;
}

NSString *GWPlaceCounterpartOfPath(NSString *path)
{
  return GWPlaceCounterpart(path, NSHomeDirectory(), GWUserApplicationsPath(),
                            GWSystemApplicationsPath());
}

NSString *GWPlaceForOption(NSString *path, BOOL option)
{
  return GWPlaceAfterOption(path, option, NSHomeDirectory(), GWUserApplicationsPath(),
                            GWSystemApplicationsPath());
}
