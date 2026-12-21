/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Quirk cards about where a copy goes: Q-A-0333 (a destination whose file
 * system cannot be told counts as local) and Q-A-0334 (the class comes from
 * what the kernel already has, never from asking the destination). */

#import "GWDestination.h"
#import "Testing.h"
#import <Foundation/Foundation.h>

static GWDestinationMount *Mount(NSString *point, NSString *type, NSString *source, NSString *key)
{
  GWDestinationMount *mount = [[[GWDestinationMount alloc] init] autorelease];
  mount.mountPoint = point;
  mount.fileSystemType = type;
  mount.source = source;
  mount.deviceKey = key;
  return mount;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("Q-A-0333 a destination of unknown file system counts as local")
  PASS(GWDestinationMountOfPath(@[], @"/somewhere/deep") == nil,
       "with no mount table there is no mount holding the path")
  GWDestinationMount *odd = Mount(@"/odd", @"gw-no-such-fs", @"nowhere", @"0:1");
  PASS(GWDestinationClassOfMount(odd, nil) == GWDestinationLocal,
       "an unknown file system type is local, the plain fast path")
  PASS(GWDestinationClassOfMount(odd, @"/gw-no-such-sysfs-root") == GWDestinationLocal,
       "and so is a device whose sysfs entry cannot be read")
  END_SET("Q-A-0333 a destination of unknown file system counts as local")

  START_SET("Q-A-0334 the class is judged without asking the destination")
  /* Neither path exists: a classifier that stat()ed the destination, or
   * asked its server, would have nothing to ask. */
  NSString *missing = @"/gw-no-such-folder-q0334/a/b/c";
  GWDestinationClass first = GWDestinationClassOfPath(missing);
  PASS(first == GWDestinationClassOfPath(@"/"),
       "a path that does not exist is classified by the mount holding its place")
  PASS(GWDestinationClassOfPath(missing) == first, "and the answer is stable (cached per device)")
  GWDestinationMount *share = Mount(@"/net/dead", @"nfs4", @"server:/gone", @"0:77");
  PASS(GWDestinationClassOfMount(share, nil) == GWDestinationNetwork,
       "a share is known to be one from the mount table alone")
  END_SET("Q-A-0334 the class is judged without asking the destination")

  [pool release];
  return 0;
}
