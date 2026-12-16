/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Attaching disk images (S-PLAT-609) with injected tools and mount
 * tables: nothing is attached. */

#import "GWDiskImages.h"
#import "Testing.h"
#include <unistd.h>

static NSMutableArray *ran;
static NSMutableDictionary *answers; /* tool name -> @[status, output] */
static NSArray *table;

static GWDiskImageAttacher *Attacher(NSString *folder, NSArray *installed)
{
  GWDiskImageAttacher *attacher =
      [[[GWDiskImageAttacher alloc] initWithSystem:GWSystemLinux] autorelease];
  attacher.mountFolder = folder;
  attacher.retries = 1;
  attacher.retryDelay = 0.01;
  attacher.toolLocator = ^NSString *(NSString *name) {
    return [installed containsObject:name] ? [@"/usr/bin" stringByAppendingPathComponent:name]
                                           : nil;
  };
  attacher.runner = ^int(NSString *tool, NSArray *arguments, NSString **output) {
    [ran addObject:[tool lastPathComponent]];
    NSArray *answer = [answers objectForKey:[tool lastPathComponent]];
    if (output != NULL) {
      *output = answer != nil ? [answer objectAtIndex:1] : @"";
    }
    return answer != nil ? [[answer objectAtIndex:0] intValue] : 1;
  };
  attacher.tableReader = ^NSArray * {
    return table;
  };
  return attacher;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *root = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"diskimages-%d", (int)getpid()]];
  NSString *folder = [root stringByAppendingPathComponent:@"images"];
  ran = [NSMutableArray array];
  answers = [NSMutableDictionary dictionary];
  table = @[];

  START_SET("S-PLAT-609 which images and tools")
  PASS(GWIsAttachableImagePath(@"/a/Disc.ISO") && GWIsAttachableImagePath(@"/a/b.dmg") &&
           !GWIsAttachableImagePath(@"/a/b.txt"),
       "disk images are known by their extension")
  GWDiskImageAttacher *attacher = Attacher(folder, @[ @"fuseiso", @"udisksctl" ]);
  NSArray *commands = [attacher commandsForImage:@"/x/Disc.iso" mountPoint:@"/m/Disc"];
  PASS([commands count] == 2 &&
           [[[commands objectAtIndex:0] firstObject] isEqual:@"/usr/bin/fuseiso"] &&
           [[[commands objectAtIndex:1] firstObject] isEqual:@"/usr/bin/udisksctl"],
       "the FUSE program goes first, then the disk service")
  PASS([[Attacher(folder, @[]) commandsForImage:@"/x/Disc.iso" mountPoint:@"/m"] count] == 0,
       "only installed tools are tried")
  END_SET("S-PLAT-609 which images and tools")

  START_SET("S-PLAT-609 attaching")
  NSString *message = nil;
  /* The FUSE program fails, the disk service maps the image and mounts
   * its partition. */
  [answers setObject:@[ @1, @"fuseiso: bad image" ] forKey:@"fuseiso"];
  [answers setObject:@[ @0, @"Mapped file /x/Disc.iso as /dev/loop7." ] forKey:@"udisksctl"];
  table = @[ [[[GWMountEntry alloc] initWithMountPoint:@"/run/media/u/DISC"
                                                device:@"/dev/loop7p1"
                                        fileSystemType:@"iso9660"
                                               options:@"ro"] autorelease] ];
  GWDiskImageAttacher *attacher = Attacher(folder, @[ @"fuseiso", @"udisksctl" ]);
  NSString *mounted = [attacher attachImage:@"/x/Disc.iso" error:&message];
  PASS([mounted isEqual:@"/run/media/u/DISC"], "a later tool succeeds after a quiet failure")
  PASS([ran isEqual:(@[ @"fuseiso", @"udisksctl" ])], "the tools are tried in turn")
  PASS(![[NSFileManager defaultManager]
           fileExistsAtPath:[folder stringByAppendingPathComponent:@"Disc"]],
       "the empty folder of the failed FUSE mount is removed")

  [ran removeAllObjects];
  [answers setObject:@[ @1, @"udisksctl: not authorized" ] forKey:@"udisksctl"];
  table = @[];
  mounted = [attacher attachImage:@"/x/Disc.iso" error:&message];
  PASS(mounted == nil && [message rangeOfString:@"bad image"].location != NSNotFound &&
           [message rangeOfString:@"not authorized"].location != NSNotFound,
       "when every tool failed one combined reason is given")

  /* Contents that appear without a table entry count as a mount. */
  [answers setObject:@[ @0, @"" ] forKey:@"fuseiso"];
  attacher.runner = ^int(NSString *tool, NSArray *arguments, NSString **output) {
    NSString *point = [arguments lastObject];
    [@"x" writeToFile:[point stringByAppendingPathComponent:@"README"]
           atomically:NO
             encoding:NSUTF8StringEncoding
                error:NULL];
    return 0;
  };
  mounted = [attacher attachImage:@"/x/Disc.iso" error:&message];
  PASS([mounted isEqual:[folder stringByAppendingPathComponent:@"Disc"]],
       "contents that appear count as success")

  __block NSString *handed = nil;
  __block BOOL onMain = NO;
  attacher.runner = ^int(NSString *tool, NSArray *arguments, NSString **output) {
    return 1;
  };
  [attacher attachImage:@"/x/Other.iso"
             completion:^(NSString *mountPoint, NSString *reason) {
               handed = [reason copy];
               onMain = [NSThread isMainThread];
             }];
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:10];
  while (handed == nil && [limit timeIntervalSinceNow] > 0) {
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
  }
  PASS(handed != nil && onMain, "the result is handed to the main thread")
  END_SET("S-PLAT-609 attaching")

  [[NSFileManager defaultManager] removeItemAtPath:root error:NULL];
  [pool release];
  return 0;
}
