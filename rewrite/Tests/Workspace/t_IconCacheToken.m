/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Which items share a cached picture (T-040): the root, the home folder
 * and the folders in them may wear a disk or a special folder's picture,
 * so none of them may lend its picture to a plain folder. */

#import "GWLayoutHost.h"
#import "Testing.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  START_SET("T-040 icon cache keys")
  NSString *home = NSHomeDirectory();
  NSString *plain = GWIconCacheToken(@"/tmp/some/folder", YES);
  PASS([GWIconCacheToken(@"/tmp/other/folder", YES) isEqual:plain],
       "plain folders share one picture");
  PASS([GWIconCacheToken(@"/a.txt", NO) isEqual:GWIconCacheToken(@"/tmp/b.TXT", NO)],
       "files share the picture of their extension");
  PASS(![GWIconCacheToken(@"/", YES) isEqual:plain], "the root has a picture of its own");
  PASS(![GWIconCacheToken(home, YES) isEqual:plain], "so has the home folder");
  PASS(![GWIconCacheToken([home stringByAppendingPathComponent:@"Documents"], YES)
           isEqual:plain] &&
           ![GWIconCacheToken(@"/Applications", YES) isEqual:plain],
       "and each folder in them");
  PASS(![GWIconCacheToken(@"/tmp/A.app", YES) isEqual:GWIconCacheToken(@"/tmp/B.app", YES)],
       "every application bundle has its own");
  END_SET("T-040 icon cache keys")
  [pool release];
  return 0;
}
