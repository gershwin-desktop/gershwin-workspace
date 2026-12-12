/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_FileOpInfoEndsOnce.m - after Stop, the executor ended the operation
 * again for every path its copy still went through, and once more at the
 * end of the batch: its progress row was hidden and its controller told
 * it had ended over and over. An operation now ends once. */

#import "FileOpInfo.h"
#import "Testing.h"
#import <AppKit/AppKit.h>
#import <Foundation/Foundation.h>

@interface EndCountingController : NSObject
{
@public
  int ends;
}
- (void)endOfFileOperation:(FileOpInfo *)op;
@end

@implementation EndCountingController
- (void)endOfFileOperation:(FileOpInfo *)op
{
  ends++;
}
@end

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  EndCountingController *controller = [EndCountingController new];
  NSString *tmp = NSTemporaryDirectory();
  FileOpInfo *op = [FileOpInfo operationOfType:NSWorkspaceCopyOperation
                                           ref:1
                                        source:tmp
                                   destination:tmp
                                         files:@[ @{ @"name" : @"a" } ]
                                  confirmation:NO
                                     usewindow:NO
                                    controller:controller];

  [op stop];
  [op endOperation];
  [op endOperation];
  [op endOperation];
  PASS(controller->ends == 1, "a stopped operation ends once however often it is ended");

  [controller release];
  [arp release];
  return 0;
}
