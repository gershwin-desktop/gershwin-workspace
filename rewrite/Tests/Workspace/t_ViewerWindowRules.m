/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Which kind of window a folder opens in and which windows an unmount
 * closes (S-VIEW-302, S-VIEW-322). */

#include "GWViewerWindowRules.m"
#import "Testing.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("S-VIEW-302 the stored kind wins over the default")
  PASS(GWViewerOpensSpatial(0, NO), "a stored spatial window opens spatial")
  PASS(!GWViewerOpensSpatial(1, YES), "a stored browsing window opens browsing")
  PASS(GWViewerOpensSpatial(-1, YES) && !GWViewerOpensSpatial(-1, NO),
       "with nothing stored the default decides")
  END_SET("S-VIEW-302 the stored kind wins over the default")

  START_SET("S-VIEW-322 an unmount closes the windows on that volume")
  NSArray *gone = [NSArray arrayWithObject:@"/media/disk"];
  PASS(GWViewerPathIsOnGoneMount(@"/media/disk", gone), "the mount point itself")
  PASS(GWViewerPathIsOnGoneMount(@"/media/disk/a/b", gone), "a folder below it")
  PASS(!GWViewerPathIsOnGoneMount(@"/media/disk2", gone), "a name that merely starts alike")
  PASS(!GWViewerPathIsOnGoneMount(@"/media", gone), "the folder above")
  PASS(!GWViewerPathIsOnGoneMount(@"/home/u", [NSArray arrayWithObject:@"/"]),
       "the root never goes")
  PASS(!GWViewerPathIsOnGoneMount(@"/media/disk", nil), "nothing gone, nothing closes")
  END_SET("S-VIEW-322 an unmount closes the windows on that volume")

  [pool release];
  return 0;
}
