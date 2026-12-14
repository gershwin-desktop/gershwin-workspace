/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */
#import <Foundation/Foundation.h>
#import "Testing.h"
#import "MDKFSFilter.h"
#include <unistd.h>

#define DAY (60.0 * 60 * 24)

static BOOL
passes(Class cls, MDKOperatorType type, id value, FSNode *node)
{
  MDKFSFilter *filter = [[cls alloc] initWithSearchValue: value operatorType: type];
  BOOL result = [filter filterNode: node];

  RELEASE (filter);
  return result;
}

int main(void)
{
  CREATE_AUTORELEASE_POOL(arp);
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *path = [NSTemporaryDirectory()
    stringByAppendingPathComponent: [NSString stringWithFormat: @"mdkfsfilter-%d", getpid()]];
  /* Noon of a day, so the day's midnight is half a day earlier. */
  NSTimeInterval midnight = floor([NSDate timeIntervalSinceReferenceDate] / DAY) * DAY - 10 * DAY;
  NSDate *noon = [NSDate dateWithTimeIntervalSinceReferenceDate: midnight + DAY / 2];
  NSNumber *day = [NSNumber numberWithDouble: midnight];
  NSNumber *dayBefore = [NSNumber numberWithDouble: midnight - DAY];
  NSNumber *dayAfter = [NSNumber numberWithDouble: midnight + DAY];
  FSNode *node;
  Class cls;

  [[NSMutableData dataWithLength: 3000] writeToFile: path atomically: NO];
  [fm changeFileAttributes: [NSDictionary dictionaryWithObject: noon
                                                        forKey: NSFileModificationDate]
                    atPath: path];
  node = [FSNode nodeWithPath: path];

  cls = [MDKFSFilterOwner class];
  PASS (passes(cls, MDKEqualToOperatorType, [node owner], node), "owner equal");
  PASS (passes(cls, MDKEqualToOperatorType, @"nobody-here", node) == NO, "owner differs");
  PASS (passes(cls, MDKNotEqualToOperatorType, @"nobody-here", node), "owner not equal");
  PASS (passes(cls, MDKNotEqualToOperatorType, [node owner], node) == NO, "owner not unequal");

  cls = [MDKFSFilterOwnerId class];
  PASS (passes(cls, MDKEqualToOperatorType, [[node ownerId] stringValue], node), "uid equal");
  PASS (passes(cls, MDKNotEqualToOperatorType, @"-7", node), "uid not equal");
  PASS (passes(cls, MDKNotEqualToOperatorType, [[node ownerId] stringValue], node) == NO,
        "uid not unequal");

  cls = [MDKFSFilterGroup class];
  PASS (passes(cls, MDKEqualToOperatorType, [node group], node), "group equal");
  PASS (passes(cls, MDKNotEqualToOperatorType, [node group], node) == NO, "group not unequal");

  cls = [MDKFSFilterGroupId class];
  PASS (passes(cls, MDKEqualToOperatorType, [[node groupId] stringValue], node), "gid equal");
  PASS (passes(cls, MDKNotEqualToOperatorType, @"-7", node), "gid not equal");

  /* Sizes compare in KiB: 3000 bytes is 2. */
  cls = [MDKFSFilterSize class];
  PASS (passes(cls, MDKEqualToOperatorType, @"2", node), "size equal");
  PASS (passes(cls, MDKEqualToOperatorType, @"3", node) == NO, "size differs");
  PASS (passes(cls, MDKLessThanOperatorType, @"3", node), "size less");
  PASS (passes(cls, MDKLessThanOperatorType, @"2", node) == NO, "size not less");
  PASS (passes(cls, MDKGreaterThanOperatorType, @"1", node), "size greater");
  PASS (passes(cls, MDKGreaterThanOperatorType, @"2", node) == NO, "size not greater");

  /* Dates compare whole days. */
  cls = [MDKFSFilterModDate class];
  PASS (passes(cls, MDKEqualToOperatorType, day, node), "on the day");
  PASS (passes(cls, MDKEqualToOperatorType, dayBefore, node) == NO, "not on the day before");
  PASS (passes(cls, MDKLessThanOperatorType, dayAfter, node), "before the next day");
  PASS (passes(cls, MDKLessThanOperatorType, day, node) == NO, "not before its own day");
  PASS (passes(cls, MDKGreaterThanOperatorType, dayBefore, node), "after the day before");
  PASS (passes(cls, MDKGreaterThanOperatorType, day, node) == NO, "not after its own day");
  PASS (passes(cls, MDKGreaterThanOrEqualToOperatorType, day, node), "on or after the day");
  PASS (passes(cls, MDKGreaterThanOrEqualToOperatorType, dayAfter, node) == NO,
        "not on or after the next day");

  cls = [MDKFSFilterCrDate class];
  day = [NSNumber numberWithDouble:
    floor([[node creationDate] timeIntervalSinceReferenceDate] / DAY) * DAY];
  PASS (passes(cls, MDKEqualToOperatorType, day, node), "created on the day");
  PASS (passes(cls, MDKGreaterThanOrEqualToOperatorType, day, node), "created on or after");
  PASS (passes(cls, MDKLessThanOperatorType, day, node) == NO, "not created before");

  [fm removeFileAtPath: path handler: nil];
  RELEASE (arp);
  return 0;
}
