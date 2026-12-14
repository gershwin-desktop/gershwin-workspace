/* SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 *
 * t_GWLookInsideFolderSizer - the preview adds up a folder's size in the
 * background, emptying its autorelease pool every few hundred entries.
 * The directory enumerator lived in that pool, so a folder of more
 * entries than that freed the enumerator it was still reading.
 */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import "Testing.h"
#include "../../Workspace/LookInside/GWLookInsidePreviewView.m"

@interface SizeTarget : NSObject
{
@public
  BOOL done;
  unsigned long long size;
}
@end

@implementation SizeTarget
- (void)folderSizer:(GWLookInsideFolderSizer *)sizer didFinishWithSize:(unsigned long long)s
{
  done = YES;
  size = s;
}
@end

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *dir = [NSTemporaryDirectory()
    stringByAppendingPathComponent: [NSString stringWithFormat: @"t_GWLookInsideFolderSizer-%d",
                                                               getpid()]];
  NSData *bytes = [NSData dataWithBytes: "abc" length: 3];
  SizeTarget *target = [SizeTarget new];
  GWLookInsideFolderSizer *sizer;
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow: 20.0];
  int i;

  [fm createDirectoryAtPath: dir withIntermediateDirectories: YES attributes: nil error: NULL];
  for (i = 0; i < 2000; i++) {
    [bytes writeToFile: [dir stringByAppendingPathComponent: [NSString stringWithFormat: @"%d", i]]
            atomically: NO];
  }

  sizer = [[GWLookInsideFolderSizer alloc] initWithPath: dir target: target];
  [sizer start];
  while (target->done == NO && [limit timeIntervalSinceNow] > 0) {
    [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode
                             beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.1]];
  }
  PASS(target->done, "the size of a folder of thousands of files arrives");
  PASS(target->size == 6000, "and adds up every file in it");

  [fm removeFileAtPath: dir handler: nil];
  [sizer release];
  [target release];
  [arp release];
  return 0;
}
