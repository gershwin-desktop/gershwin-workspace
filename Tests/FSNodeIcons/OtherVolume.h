/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* A folder on another volume than the given path, or nil when the machine
 * has none.  Which system folders are volumes of their own differs: /proc
 * is one on Linux but an empty folder on FreeBSD and missing on OpenBSD, and
 * a missing folder would pass a volume test for the wrong reason.  So the
 * answer is looked up, not assumed. */

#import <Foundation/Foundation.h>
#include <sys/stat.h>

static inline NSString *OtherVolumeThan(NSString *path)
{
  NSArray *candidates = [NSArray arrayWithObjects:@"/dev", @"/proc", @"/sys", @"/tmp", @"/", nil];
  struct stat here;
  NSUInteger i;

  if (stat([path fileSystemRepresentation], &here) != 0) {
    return nil;
  }
  for (i = 0; i < [candidates count]; i++) {
    NSString *candidate = [candidates objectAtIndex:i];
    struct stat there;

    if (stat([candidate fileSystemRepresentation], &there) == 0 && there.st_dev != here.st_dev) {
      return candidate;
    }
  }
  return nil;
}
