/* t_FileOpInfoStopIsPerOperation.m - pressing Stop for one file operation
 * stops that one alone; the others keep going (the stop request used to be
 * one flag for the whole application).
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */
#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import "Testing.h"
#import "FileOpInfo.h"

static FileOpInfo *
makeOperation(int ref)
{
  NSString *tmp = NSTemporaryDirectory();

  return [FileOpInfo operationOfType: NSWorkspaceCopyOperation
                                 ref: ref
                              source: tmp
                         destination: tmp
                               files: @[ @{ @"name": @"a" } ]
                        confirmation: NO
                           usewindow: NO
                             winrect: NSZeroRect
                          controller: nil];
}

int
main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  FileOpInfo *first = makeOperation(1);
  FileOpInfo *second = makeOperation(2);

  PASS([first control] != nil && [first control] != [second control],
       "each operation has its own stop control");

  [first stop: nil];
  PASS([[first control] isStopped], "Stop stops the operation it belongs to");
  PASS([[second control] isStopped] == NO, "Stop leaves another operation running");

  [arp release];
  return 0;
}
