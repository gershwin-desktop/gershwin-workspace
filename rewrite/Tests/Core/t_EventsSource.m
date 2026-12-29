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
#if defined(__linux__)
    /* S-CORE-140: where the system names the entry, so does the report,
     * and the model looks at that entry alone. */
    PASS([reports count] == 1 && [[reports firstObject] isEqual:[NSSet setWithObject:@"one"]],
         "a new file is reported by its name")
    [reports removeAllObjects];
    SpinUntil(0.4, ^BOOL {
      return NO;
    });
    [reports removeAllObjects];
    [fm moveItemAtPath:[folder stringByAppendingPathComponent:@"one"]
                toPath:[folder stringByAppendingPathComponent:@"two"]
                 error:NULL];
    SpinUntil(3, ^BOOL {
      return [reports count] > 0;
    });
    NSSet *both = [NSSet setWithObjects:@"one", @"two", nil];
    PASS([reports count] == 1 && [[reports firstObject] isEqual:both],
         "a rename is reported with both names at once")
    [reports removeAllObjects];
    SpinUntil(0.4, ^BOOL {
      return NO;
    });
    [reports removeAllObjects];
    [fm removeItemAtPath:[folder stringByAppendingPathComponent:@"two"] error:NULL];
    SpinUntil(3, ^BOOL {
      return [reports count] > 0;
    });
    PASS([reports count] == 1 && [[reports firstObject] isEqual:[NSSet setWithObject:@"two"]],
         "a removed file is reported by its name")
#else
    PASS([reports count] == 1 && [reports firstObject] == [NSNull null],
         "a new file is reported as nil: compare the listing")
#endif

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

    START_SET("S-CORE-035 the end of a burst is reported once the folder is quiet")
    if (![GWEventsChangeSource isAvailable]) {
      SKIP("no native change events on this system")
    }
    /* A long collecting time, so a report that waits it out is told apart
     * from one that follows the burst. */
    GWEventsChangeSource *slow = [[GWEventsChangeSource alloc] init];
    slow.latency = 0.6;
    NSMutableArray *times = [NSMutableArray array];
    id token = [slow watchPath:folder
                       handler:^(NSSet *names) {
                         [times addObject:[NSDate date]];
                       }];
    SpinUntil(0.8, ^BOOL {
      return NO;
    });
    [times removeAllObjects];
    WriteFile(folder, @"lead", 1);
    SpinUntil(1.0, ^BOOL {
      return [times count] > 0;
    });
    PASS([times count] == 1, "the first change after a quiet time is reported")
    /* More changes right after it: the rest of the burst. */
    SpinUntil(0.02, ^BOOL {
      return NO;
    });
    for (int i = 0; i < 20; i++) {
      WriteFile(folder, [NSString stringWithFormat:@"tail%d", i], 1);
    }
    NSDate *last = [NSDate date];
    SpinUntil(2.0, ^BOOL {
      return [times count] > 1;
    });
    NSTimeInterval after = [times count] > 1 ? [[times lastObject] timeIntervalSinceDate:last] : -1;
    printf("burst end reported %.3f s after its last change\n", after);
    PASS(after >= 0 && after < 0.3,
         "the rest of a burst is reported soon after its last change, not a collecting time later")
    SpinUntil(1.0, ^BOOL {
      return NO;
    });
    PASS([times count] == 2, "and in one report")

    /* Another program changing the folder every 20 ms never leaves it
     * quiet: reports still come, at most a collecting time apart. */
    [times removeAllObjects];
    NSString *script = [NSString
        stringWithFormat:@"cd '%@' && for i in $(seq 1 60); do echo $i > trickle$i; sleep 0.02; "
                         @"done &",
                         folder];
    PASS(system([script UTF8String]) == 0, "a program changes the folder steadily")
    SpinUntil(2.0, ^BOOL {
      return NO;
    });
    NSUInteger during = [times count];
    SpinUntil(0.8, ^BOOL {
      return NO;
    });
    printf("trickle: %lu reports while it lasted, %lu in all\n", (unsigned long)during,
           (unsigned long)[times count]);
    PASS(during >= 2 && [times count] <= 12,
         "a steady trickle of 60 changes shows progress in a few reports")
    [slow unwatch:token];
    [slow release];
    END_SET("S-CORE-035 the end of a burst is reported once the folder is quiet")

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
