/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* An unmount that fails because the volume is busy must fail, so the
 * person can be asked: a forced unmount drops what the open files still
 * hold, and a lazy one only hides the volume while it stays in use. Only
 * an explicit force may add "umount -f", and nothing adds "umount -l". */

#import <Foundation/Foundation.h>

#import "Testing.h"

#include "GWUnmountHelper.m"

/* Records each command instead of running it, and fails them all, as on
 * a volume that is in use. */
@interface RecordingUnmountHelper : GWUnmountHelper
@end

static NSMutableArray *commands;

@implementation RecordingUnmountHelper
+ (BOOL)runCommand:(NSString *)launchPath arguments:(NSArray *)arguments output:(NSString **)output
{
  PASS(launchPath != nil, "every command run names its program");
  if (launchPath == nil) {
    return NO;
  }
  [commands addObject:[[NSArray arrayWithObject:launchPath] arrayByAddingObjectsFromArray:arguments]];
  if (output) {
    *output = @"umount: /mnt/busy: target is busy.";
  }
  return NO;
}
@end

/* The same on a system without sudo, as the FreeBSD CI machine is. */
@interface NoSudoUnmountHelper : RecordingUnmountHelper
@end

@implementation NoSudoUnmountHelper
+ (NSString *)findSudoPath
{
  return nil;
}
@end

static BOOL anyCommandHas(NSString *flag)
{
  for (NSArray *command in commands) {
    if ([command containsObject:flag]) {
      return YES;
    }
  }
  return NO;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSString *error = nil;
  BOOL done;

  commands = [NSMutableArray new];
  done = [RecordingUnmountHelper unmountPath:@"/mnt/busy" devicePath:nil eject:NO error:&error];
  PASS(done == NO, "a busy volume is not reported as unmounted");
  PASS([commands count] > 0, "an unmount is attempted");
  PASS(anyCommandHas(@"-f") == NO, "a plain unmount never forces");
  PASS(anyCommandHas(@"-l") == NO, "a plain unmount never detaches lazily");
  PASS([error rangeOfString:@"busy"].location != NSNotFound, "the reason is passed on");

  [commands removeAllObjects];
  error = nil;
  done = [RecordingUnmountHelper unmountPath:@"/mnt/busy"
                                  devicePath:nil
                                       eject:NO
                                       force:YES
                                       error:&error];
  PASS(done == NO, "a forced unmount that fails is still a failure");
  PASS(anyCommandHas(@"-f"), "a confirmed unmount forces");
  PASS(anyCommandHas(@"-l") == NO, "even a forced unmount never detaches lazily");

  [commands removeAllObjects];
  error = nil;
  done = [NoSudoUnmountHelper unmountPath:@"/mnt/busy"
                               devicePath:nil
                                    eject:NO
                                    force:YES
                                    error:&error];
  PASS(done == NO, "without sudo a busy volume is still not unmounted");
  PASS(anyCommandHas(@"-f"), "and a confirmed unmount still forces");

  DESTROY(commands);
  [arp release];
  return 0;
}
