/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWLowDiskWarning.h"
#import "GWLocalization.h"
#import <GWPlatform/GWPlatform.h>

#include <sys/statvfs.h>

static const double LowShare = 0.03;

NSString *GWLowDiskText(unsigned long long size, unsigned long long free)
{
  if (size == 0 || (double)free >= LowShare * (double)size) {
    return nil;
  }
  return
      [NSString stringWithFormat:GWLocalized(@"The startup disk has less than %d%% free space.\n\n"
                                             @"Only %.1f%% (%llu MB) available.",
                                             @"alert"),
                                 (int)(LowShare * 100), 100.0 * free / size, free / (1024 * 1024)];
}

BOOL GWStartupDiskIsWatched(NSString *type, BOOL readOnly)
{
  return !readOnly && ![type isEqualToString:@"overlay"];
}

NSString *GWStartupDiskLowText(void)
{
  struct statvfs root;
  if (statvfs("/", &root) != 0 ||
      !GWStartupDiskIsWatched(GWFileSystemTypeOfPath(@"/"), (root.f_flag & ST_RDONLY) != 0)) {
    return nil;
  }
  NSDictionary *disk = [[NSFileManager defaultManager] attributesOfFileSystemForPath:@"/"
                                                                               error:NULL];
  return GWLowDiskText([[disk objectForKey:NSFileSystemSize] unsignedLongLongValue],
                       [[disk objectForKey:NSFileSystemFreeSize] unsignedLongLongValue]);
}
