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
  GWDiskImageAttacher *attacher = [[[GWDiskImageAttacher alloc] init] autorelease];
  attacher.mountFolder = folder;
  attacher.retries = 1;
  attacher.retryDelay = 0.01;
  attacher.toolLocator = ^NSString *(NSString *name) {
    return installed == nil || [installed containsObject:name]
               ? [@"/usr/bin" stringByAppendingPathComponent:name]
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
  /* Every tool installed. */
  GWDiskImageAttacher *attacher = Attacher(folder, nil);
  NSArray *commands = [attacher commandsForImage:@"/x/Disc.iso" mountPoint:@"/m/Disc"];
  PASS([commands isEqual:(@[ @[ @"/usr/bin/fuseiso", @"/x/Disc.iso", @"/m/Disc" ] ])],
       "only the FUSE program, no disk service, whatever else is installed (PLAN 7)")
  commands = [Attacher(folder, @[ @"darling-dmg", @"apfs-fuse" ]) commandsForImage:@"/x/Disk.dmg"
                                                                        mountPoint:@"/m/Disk"];
  PASS([commands count] == 2 &&
           [[[commands objectAtIndex:0] firstObject] isEqual:@"/usr/bin/darling-dmg"] &&
           [[[commands objectAtIndex:1] firstObject] isEqual:@"/usr/bin/apfs-fuse"],
       "the tools of a kind are tried in order")
  PASS([[Attacher(folder, @[]) commandsForImage:@"/x/Disc.iso" mountPoint:@"/m"] count] == 0,
       "only installed tools are tried")
  END_SET("S-PLAT-609 which images and tools")

  START_SET("S-PLAT-609 attaching")
  NSString *message = nil;
  /* The first program fails, the second mounts the image. */
  NSString *point = [folder stringByAppendingPathComponent:@"Disk"];
  [answers setObject:@[ @1, @"darling-dmg: bad image" ] forKey:@"darling-dmg"];
  [answers setObject:@[ @0, @"" ] forKey:@"apfs-fuse"];
  table = @[ [[[GWMountEntry alloc] initWithMountPoint:point
                                                device:@"apfs-fuse"
                                        fileSystemType:@"fuse.apfs-fuse"
                                               options:@"ro"] autorelease] ];
  GWDiskImageAttacher *attacher = Attacher(folder, @[ @"darling-dmg", @"apfs-fuse" ]);
  NSString *mounted = [attacher attachImage:@"/x/Disk.dmg" error:&message];
  PASS([mounted isEqual:point], "a later tool succeeds after a quiet failure")
  PASS([ran isEqual:(@[ @"darling-dmg", @"apfs-fuse" ])], "the tools are tried in turn")

  [ran removeAllObjects];
  [answers setObject:@[ @1, @"apfs-fuse: not an APFS volume" ] forKey:@"apfs-fuse"];
  table = @[];
  mounted = [attacher attachImage:@"/x/Disk.dmg" error:&message];
  PASS(mounted == nil && [message rangeOfString:@"bad image"].location != NSNotFound &&
           [message rangeOfString:@"not an APFS volume"].location != NSNotFound,
       "when every tool failed one combined reason is given")
  PASS(![[NSFileManager defaultManager] fileExistsAtPath:point],
       "the empty folder of a failed mount is removed")

  /* Contents that appear without a table entry count as a mount. */
  attacher = Attacher(folder, @[ @"fuseiso" ]);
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
