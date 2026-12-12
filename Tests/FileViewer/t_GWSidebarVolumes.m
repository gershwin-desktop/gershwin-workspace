/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* The sidebar's Volumes: the startup disk first, then every disk mounted
 * in a mount root, each once; a folder in a mount root that holds no disk
 * of its own is not a volume. */

#import "Testing.h"
#import <Foundation/Foundation.h>

#include "../../Workspace/FileViewer/GWSidebarVolumes.m"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *root = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"sbvol-%d", getpid()]];
  NSArray *vols;

  [fm createDirectoryAtPath:[root stringByAppendingPathComponent:@"Stub"]
      withIntermediateDirectories:YES
                       attributes:nil
                            error:NULL];

  START_SET("the startup disk");
  vols = GWSidebarVolumePaths([NSArray arrayWithObject:root], nil);
  PASS([vols count] > 0 && [[vols objectAtIndex:0] isEqual:@"/"], "comes first");
  PASS([vols count] == 1, "and a folder that holds no disk of its own is left out");
  vols = GWSidebarVolumePaths([NSArray arrayWithObjects:@"/", root, nil], nil);
  PASS([[vols objectAtIndex:0] isEqual:@"/"] &&
           [vols indexOfObject:@"/" inRange:NSMakeRange(1, [vols count] - 1)] == NSNotFound,
       "and is listed once, even when it is a mount root too");
  vols = GWSidebarVolumePaths([NSArray arrayWithObject:@"/no/such/root"], nil);
  PASS([vols count] == 1, "a mount root that is not there adds nothing");
  END_SET("the startup disk");

  [fm removeItemAtPath:root error:NULL];
  [arp release];
  return 0;
}
