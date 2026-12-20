/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWLowDiskWarning.h"

static const double LowShare = 0.03;

NSString *GWLowDiskText(unsigned long long size, unsigned long long free)
{
  if (size == 0 || (double)free >= LowShare * (double)size) {
    return nil;
  }
  return [NSString stringWithFormat:@"The startup disk has less than %d%% free space.\n\n"
                                    @"Only %.1f%% (%llu MB) available.",
                                    (int)(LowShare * 100), 100.0 * free / size,
                                    free / (1024 * 1024)];
}

@implementation GWLowDiskWarning {
  BOOL _warned;
}

+ (instancetype)sharedWarning
{
  static GWLowDiskWarning *shared;
  if (shared == nil) {
    shared = [[self alloc] init];
  }
  return shared;
}

- (NSString *)textForSize:(unsigned long long)size free:(unsigned long long)free
{
  NSString *text = GWLowDiskText(size, free);
  if (text == nil) {
    _warned = NO;
    return nil;
  }
  if (_warned) {
    return nil;
  }
  _warned = YES;
  return text;
}

- (NSString *)textForStartupDisk
{
  NSDictionary *disk = [[NSFileManager defaultManager] attributesOfFileSystemForPath:@"/"
                                                                               error:NULL];
  return [self textForSize:[[disk objectForKey:NSFileSystemSize] unsignedLongLongValue]
                      free:[[disk objectForKey:NSFileSystemFreeSize] unsignedLongLongValue]];
}

@end
