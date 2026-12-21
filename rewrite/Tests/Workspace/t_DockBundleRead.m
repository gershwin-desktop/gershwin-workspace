/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Reading an application's property list for the Dock must not leave the
 * bundle in the toolkit's table of every bundle it ever opened, which is
 * never emptied (Q-B-0125, upstream U-B-09). */

#include "GWDockWindowMatch.m"
#import "Testing.h"

static BOOL Known(NSString *path)
{
  for (NSBundle *bundle in [NSBundle allBundles]) {
    if ([[bundle bundlePath] isEqual:path]) {
      return YES;
    }
  }
  return NO;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *files = [NSFileManager defaultManager];

  START_SET("Q-B-0125 reading a bundle's plist keeps no bundle")
  NSString *folder = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString
                                         stringWithFormat:@"t_DockBundleRead-%d", (int)getpid()]];
  NSString *classes = [folder stringByAppendingPathComponent:@"Classes.app"];
  NSString *quiet = [folder stringByAppendingPathComponent:@"Quiet.app"];
  for (NSString *bundle in @[ classes, quiet ]) {
    [files createDirectoryAtPath:[bundle stringByAppendingPathComponent:@"Resources"]
        withIntermediateDirectories:YES
                         attributes:nil
                              error:NULL];
  }
  [@{ @"GWWindowClass" : @"Navigator" }
      writeToFile:[classes stringByAppendingPathComponent:@"Resources/Info-gnustep.plist"]
       atomically:YES];
  [@{ @"GSSuppressAppIcon" : @"YES" }
      writeToFile:[quiet stringByAppendingPathComponent:@"Resources/Info-gnustep.plist"]
       atomically:YES];
  PASS(!Known(classes) && !Known(quiet), "neither bundle is known to start with");
  NSArray *names = GWWindowClassNamesOfBundle(classes);
  PASS([names containsObject:@"navigator"], "the declared window class is read");
  PASS(!Known(classes), "reading it leaves the bundle out of the toolkit's table");
  PASS(GWBundleAsksForNoDockTile(quiet), "the tile request is read");
  PASS(!Known(quiet), "and that leaves no bundle behind either");
  [files removeItemAtPath:folder error:NULL];
  END_SET("Q-B-0125 reading a bundle's plist keeps no bundle")

  [pool release];
  return 0;
}
