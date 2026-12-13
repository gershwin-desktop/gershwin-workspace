/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* The sidebar's user places: the Desktop first, then the home folder and
 * the folders in it that are there. */

#import "Testing.h"
#import <Foundation/Foundation.h>

#include "../../Workspace/FileViewer/GWSidebarPlaces.m"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *home = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"sbplaces-%d", getpid()]];
  NSString *desktop = [home stringByAppendingPathComponent:@"Desktop"];
  NSString *documents = [home stringByAppendingPathComponent:@"Documents"];
  NSArray *places;
  NSArray *expected;

  [fm createDirectoryAtPath:home withIntermediateDirectories:YES attributes:nil error:NULL];
  places = GWSidebarPlacePaths(home);
  PASS([places isEqual:[NSArray arrayWithObject:home]],
       "a home folder with nothing in it is the only place");

  [fm createDirectoryAtPath:desktop withIntermediateDirectories:YES attributes:nil error:NULL];
  [fm createDirectoryAtPath:documents withIntermediateDirectories:YES attributes:nil error:NULL];
  places = GWSidebarPlacePaths(home);
  expected = [NSArray arrayWithObjects:desktop, home, documents, nil];
  PASS([places isEqual:expected],
       "the Desktop comes first, then the home folder and the folders in it");

  [fm removeItemAtPath:home error:NULL];
  [arp release];
  return 0;
}
