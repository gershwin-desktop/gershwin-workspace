/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWLowDiskWarning.h"
#import "GWLocalization.h"
#import <GWPlatform/GWPlatform.h>

#include <sys/statvfs.h>

static const double LowShare = 0.03;

NSString *GWLowDiskText(unsigned long long size, unsigned long long free)
{
  if (size == 0 || (double)free >= LowShare * (double)size) {
    return nil;
  }
  return
      [NSString stringWithFormat:GWLocalized(@"The startup disk has less than %d%% free space.\n\n"
                                             @"Only %.1f%% (%llu MB) available.",
                                             @"alert"),
                                 (int)(LowShare * 100), 100.0 * free / size, free / (1024 * 1024)];
}

BOOL GWStartupDiskIsWatched(NSString *type, BOOL readOnly)
{
  return !readOnly && ![type isEqualToString:@"overlay"];
}

NSString *GWStartupDiskLowText(void)
{
  struct statvfs root;
  if (statvfs("/", &root) != 0 ||
      !GWStartupDiskIsWatched(GWFileSystemTypeOfPath(@"/"), (root.f_flag & ST_RDONLY) != 0)) {
    return nil;
  }
  NSDictionary *disk = [[NSFileManager defaultManager] attributesOfFileSystemForPath:@"/"
                                                                               error:NULL];
  return GWLowDiskText([[disk objectForKey:NSFileSystemSize] unsignedLongLongValue],
                       [[disk objectForKey:NSFileSystemFreeSize] unsignedLongLongValue]);
}

@implementation GWLowDiskWatch {
  BOOL _low;
  BOOL _reading;
  NSTimer *_timer;
  void (^_show)(NSString *text);
}

- (instancetype)init
{
  self = [super init];
  if (self != nil) {
    _reader = ^NSString *(void) {
      return GWStartupDiskLowText();
    };
  }
  return self;
}

- (NSString *)noticeForText:(NSString *)text
{
  BOOL wasLow = _low;
  _low = text != nil;
  return wasLow ? nil : text;
}

- (void)startEvery:(NSTimeInterval)interval showing:(void (^)(NSString *text))show
{
  [self stop];
  _show = [show copy];
  _timer = [NSTimer scheduledTimerWithTimeInterval:interval
                                            target:self
                                          selector:@selector(check:)
                                          userInfo:nil
                                           repeats:YES];
  [self check:nil];
}

- (void)stop
{
  [_timer invalidate];
  _timer = nil;
  _show = nil;
}

- (void)check:(NSTimer *)timer
{
  /* A disk that answers slowly is not asked twice at once. */
  if (_reading) {
    return;
  }
  _reading = YES;
  [NSThread detachNewThreadSelector:@selector(read) toTarget:self withObject:nil];
}

- (void)read
{
  @autoreleasepool {
    [self performSelectorOnMainThread:@selector(took:) withObject:_reader() waitUntilDone:NO];
  }
}

- (void)took:(NSString *)text
{
  _reading = NO;
  NSString *notice = [self noticeForText:text];
  if (notice != nil && _show != nil) {
    _show(notice);
  }
}

@end
