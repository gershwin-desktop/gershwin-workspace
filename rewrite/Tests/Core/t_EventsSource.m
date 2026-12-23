/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The change source over the platform's change events (S-CORE-034,
 * S-CORE-037, S-CORE-038, S-CORE-040): what it hands the model, and that it
 * keeps working where the system cannot watch a folder. */

#import "CoreTestSupport.h"
#import "GWEventsChangeSource.h"
#import "GWStallGuard.h"
#import "Testing.h"
#import <Foundation/Foundation.h>

/* Runs the main loop until the test's condition holds or time is up. */
static void SpinUntil(NSTimeInterval limit, BOOL (^done)(void))
{
  NSDate *end = [NSDate dateWithTimeIntervalSinceNow:limit];
  while (!done() && [end timeIntervalSinceNow] > 0) {
    [[NSRunLoop mainRunLoop] runMode:NSDefaultRunLoopMode
                          beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
  }
}

int main(void)
{
  @autoreleasepool {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *folder = MakeTempFolder();
    GWEventsChangeSource *source = [[GWEventsChangeSource alloc] init];
    source.latency = 0.1;

    START_SET("events source")
    PASS([GWEventsChangeSource isAvailable] ==
             ([GWFolderModel changeSource] != nil &&
              [[GWFolderModel changeSource] isKindOfClass:[GWEventsChangeSource class]]),
         "the events source is the default exactly where the system has native events")
    if (![GWEventsChangeSource isAvailable]) {
      SKIP("no native change events on this system")
    }

    NSMutableArray *reports = [NSMutableArray array];
    id token = [source watchPath:folder
                         handler:^(NSSet *names) {
                           [reports addObject:names == nil ? (id)[NSNull null] : (id)names];
                         }];
    PASS(token != nil, "a watch is made")
    WriteFile(folder, @"one", 3);
    SpinUntil(3, ^BOOL {
      return [reports count] > 0;
    });
    PASS([reports count] == 1 && [reports firstObject] == [NSNull null],
         "a new file is reported as nil: compare the listing")

    [reports removeAllObjects];
    MakeFolder(folder, @"sub");
    SpinUntil(0.5, ^BOOL {
      return NO;
    });
    [reports removeAllObjects];
    WriteFile([folder stringByAppendingPathComponent:@"sub"], @"deep", 3);
    SpinUntil(0.6, ^BOOL {
      return NO;
    });
    PASS([reports count] == 0, "a change below the folder is not this folder's business")

    [reports removeAllObjects];
    for (int i = 0; i < 30; i++) {
      WriteFile(folder, [NSString stringWithFormat:@"burst%d", i], 1);
    }
    SpinUntil(1.0, ^BOOL {
      return NO;
    });
    PASS([reports count] >= 1 && [reports count] <= 3, "a burst of 30 changes is a few reports")

    [reports removeAllObjects];
    [source unwatch:token];
    WriteFile(folder, @"after", 1);
    SpinUntil(0.5, ^BOOL {
      return NO;
    });
    PASS([reports count] == 0, "an unwatched folder reports nothing")
    END_SET("events source")

    START_SET("the folder itself")
    if (![GWEventsChangeSource isAvailable]) {
      SKIP("no native change events on this system")
    }
    NSString *doomed = [folder stringByAppendingPathComponent:@"doomed"];
    MakeFolder(folder, @"doomed");
    NSMutableArray *reports = [NSMutableArray array];
    id token = [source watchPath:doomed
                         handler:^(NSSet *names) {
                           [reports addObject:names == nil ? (id)[NSNull null] : (id)names];
                         }];
    [fm removeItemAtPath:doomed error:NULL];
    SpinUntil(3, ^BOOL {
      return [reports count] > 0;
    });
    PASS([reports containsObject:[NSSet set]],
         "removing the watched folder is reported as an empty set, the folder itself")
    [source unwatch:token];
    END_SET("the folder itself")

    START_SET("a folder that cannot be watched")
    NSString *missing = [folder stringByAppendingPathComponent:@"missing"];
    NSMutableArray *reports = [NSMutableArray array];
    id token = [source watchPath:missing
                         handler:^(NSSet *names) {
                           [reports addObject:@1];
                         }];
    PASS(token != nil, "a watch is still made")
    MakeFolder(folder, @"missing");
    SpinUntil(4, ^BOOL {
      return [reports count] > 0;
    });
    PASS([reports count] > 0, "and it looks on a timer")
    [source unwatch:token];
    END_SET("a folder that cannot be watched")

    START_SET("a folder on a network share")
    /* The system reports only the changes made through this machine; one
     * the server makes shows too (sshfs to a local sftp server stands in
     * for a share another machine changes). */
    NSString *exported = MakeTempFolder();
    NSString *mount = MountShare(exported);
    if (mount == nil) {
      RemoveFolder(exported);
      SKIP("no sshfs, fusermount or sftp server here")
    }
    [GWStallGuard setVolumeResolver:^NSString *(NSString *path) {
      return [path isEqualToString:mount] || [path hasPrefix:[mount stringByAppendingString:@"/"]]
                 ? mount
                 : nil;
    }];
    NSMutableArray *reports = [NSMutableArray array];
    id token = [source watchPath:mount
                         handler:^(NSSet *names) {
                           [reports addObject:@1];
                         }];
    SpinUntil(1.0, ^BOOL {
      return NO;
    });
    [reports removeAllObjects];
    WriteFile(exported, @"from-the-server", 3);
    SpinUntil(10, ^BOOL {
      return [reports count] > 0;
    });
    PASS([reports count] > 0, "a file the server writes is reported")
    [source unwatch:token];
    [GWStallGuard setVolumeResolver:nil];
    UnmountShare(mount);
    RemoveFolder(exported);
    END_SET("a folder on a network share")

    RemoveFolder(folder);
  }
  return 0;
}
