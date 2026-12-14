/* SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 *
 * Workspace finds its thumbnailers and FSNode its file information modules
 * as bundles of their own extension in a folder.
 */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "FSNFunctions.h"

int
main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *dir = [NSString stringWithFormat: @"%@/fsnbundles_t_%d",
			    NSTemporaryDirectory(), (int)getpid()];
  NSString *name;
  NSArray *found;

  for (name in [NSArray arrayWithObjects: @"Images.thumb", @"Text.thumb", @"Other.extinfo", nil])
    {
      [fm createDirectoryAtPath: [dir stringByAppendingPathComponent: name]
    withIntermediateDirectories: YES attributes: nil error: NULL];
    }

  found = FSNBundlesWithExtension(@"thumb", dir);
  PASS([found count] == 2, "the bundles of the extension are found");
  PASS([found containsObject: [dir stringByAppendingPathComponent: @"Images.thumb"]]
       && [found containsObject: [dir stringByAppendingPathComponent: @"Text.thumb"]],
       "by their full paths");
  PASS([FSNBundlesWithExtension(@"thumb", [dir stringByAppendingPathComponent: @"none"]) count] == 0,
       "a folder that does not exist holds none");
  PASS([FSNBundlesWithExtension(@"thumb", [dir stringByAppendingPathComponent: @"Images.thumb"])
	 count] == 0, "a bundle holds no bundles of its own");

  [fm removeItemAtPath: dir error: NULL];
  [arp release];
  return 0;
}
