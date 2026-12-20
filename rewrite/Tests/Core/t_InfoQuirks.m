/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Small rules behind the Info window and the store and copy code that
 * the larger tests do not name (Q-A-0029, Q-A-0073, Q-A-0083, Q-A-0084,
 * Q-A-0087). */

#import "CoreTestSupport.h"
#import "GWDSStore.h"
#import "GWFileCopier.h"
#import "GWItemInfo.h"
#import "Testing.h"
#import <Foundation/Foundation.h>

#include <sys/stat.h>
#include <sys/time.h>

int main(void)
{
  @autoreleasepool {
    NSString *folder = MakeTempFolder();

    START_SET("Q-A-0029 store records are never changed in place")
    GWDSStore *store = [[[GWDSStore alloc] init] autorelease];
    [store setIconLocation:NSMakePoint(10, 20) forName:@"a.txt"];
    GWDSRecord *before = [store recordForName:@"a.txt" code:@"Iloc"];
    NSData *beforeValue = [[before.value copy] autorelease];
    [store setIconLocation:NSMakePoint(30, 40) forName:@"a.txt"];
    GWDSRecord *after = [store recordForName:@"a.txt" code:@"Iloc"];
    PASS(after != before, "a changed value is a new record");
    PASS_EQUAL(before.value, beforeValue, "the record another holder has is unchanged");
    PASS(![after.value isEqual:beforeValue], "the new record holds the new value");
    END_SET("Q-A-0029 store records are never changed in place")

    START_SET("Q-A-0073 birth time only where recorded")
    WriteFile(folder, @"born.txt", 10);
    GWItemInfo *born = [GWItemInfo infoForPath:[folder stringByAppendingPathComponent:@"born.txt"]];
    NSDate *created = born.creationDate;
    /* Where the system keeps no birth time the date is left out rather
     * than guessed from another time stamp. */
    PASS(created == nil || fabs([created timeIntervalSinceNow]) < 120,
         "a new file has no birth time or a plausible one");
    NSString *stamped = [folder stringByAppendingPathComponent:@"old.txt"];
    WriteFile(folder, @"old.txt", 10);
    /* A later time: on the BSDs a modification time before the birth time
     * moves the birth time back with it, by design of the file system. */
    struct timeval times[2] = { { (time_t)time(NULL) + 86400, 0 },
                                { (time_t)time(NULL) + 86400, 0 } };
    utimes([stamped fileSystemRepresentation], times);
    GWItemInfo *old = [GWItemInfo infoForPath:stamped];
    PASS(old.creationDate == nil || fabs([old.creationDate timeIntervalSinceNow]) < 120,
         "setting the modification time does not move the birth time");
    END_SET("Q-A-0073 birth time only where recorded")

    START_SET("Q-A-0083 name is the on-disk name")
    WriteFile(folder, @"Report v2.final.txt", 3);
    GWItemInfo *named =
        [GWItemInfo infoForPath:[folder stringByAppendingPathComponent:@"Report v2.final.txt"]];
    PASS_EQUAL(named.name, @"Report v2.final.txt", "the extension is part of the name");
    PASS_EQUAL(named.displayName, @"Report v2.final.txt", "and nothing is translated");
    END_SET("Q-A-0083 name is the on-disk name")

    START_SET("Q-A-0084 an unchanged item is the same state")
    NSString *path = [folder stringByAppendingPathComponent:@"born.txt"];
    GWItemInfo *one = [GWItemInfo infoForPath:path];
    GWItemInfo *two = [GWItemInfo infoForPath:path];
    PASS([one isSameStateAs:two], "reading twice gives the same state");
    struct timeval later[2] = { { 1100000000, 0 }, { 1100000000, 0 } };
    utimes([path fileSystemRepresentation], later);
    PASS(![one isSameStateAs:[GWItemInfo infoForPath:path]], "a changed item is another state");
    PASS(![one isSameStateAs:nil], "nothing is no state");
    END_SET("Q-A-0084 an unchanged item is the same state")

#if defined(__linux__)
    START_SET("Q-A-0087 copy falls back when the kernel cannot copy")
    /* The kernel refuses to copy out of the process file system, so the
     * plain loop must still produce the file. */
    NSData *version = [NSData dataWithContentsOfFile:@"/proc/version"];
    NSString *target = [folder stringByAppendingPathComponent:@"version"];
    NSError *error = nil;
    BOOL ok = GWCopyFileData(@"/proc/version", target, nil, nil, NULL, &error);
    PASS(version == nil || ok, "a pseudo file is copied (%s)", [[error description] UTF8String]);
    PASS(version == nil || [[NSData dataWithContentsOfFile:target] isEqual:version],
         "with all its data");
    END_SET("Q-A-0087 copy falls back when the kernel cannot copy")
#endif

    RemoveFolder(folder);
  }
  return 0;
}
