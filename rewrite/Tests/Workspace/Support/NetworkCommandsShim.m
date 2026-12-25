/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The network commands' own source, built with ARC like the application, so
 * a test reaches the class that holds the Connect to Server panel and the
 * hand-over of a mount.  The application delegate is a stand-in: only the
 * class must exist for the commands' category; so are the sidebar's hooks. */

#include "GWNetworkCommands.m"

#import <objc/runtime.h>

#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wincomplete-implementation"
#pragma clang diagnostic ignored "-Wprotocol"
@implementation GWAppDelegate
@end
#pragma clang diagnostic pop

/* The sidebar's hooks: no sidebar is built in. */
NSString *const GWSidebarServerEjectRequestNotification = @"GWSidebarServerEjectRequest";
NSString *const GWSidebarEjectPathKey = @"GWSidebarEjectPath";
void GWSidebarSetServerMountsSource(NSArray * (^mountsOfServer)(NSString *server)) {}

Class ShimCommands(void)
{
  return [GWNetworkCommands class];
}

static NSMutableDictionary *Originals(void)
{
  static NSMutableDictionary *originals;
  if (originals == nil) {
    originals = [NSMutableDictionary dictionary];
  }
  return originals;
}

/* Replaces a class method of the commands by a function, keeping the original
 * for ShimRestore. */
void ShimReplace(SEL selector, IMP replacement)
{
  Class meta = object_getClass([GWNetworkCommands class]);
  Method method = class_getInstanceMethod(meta, selector);
  NSString *key = NSStringFromSelector(selector);
  if ([Originals() objectForKey:key] == nil) {
    [Originals() setObject:[NSValue valueWithPointer:(void *)method_getImplementation(method)]
                    forKey:key];
  }
  method_setImplementation(method, replacement);
}

void ShimRestore(SEL selector)
{
  Class meta = object_getClass([GWNetworkCommands class]);
  NSString *key = NSStringFromSelector(selector);
  NSValue *original = [Originals() objectForKey:key];
  if (original != nil) {
    method_setImplementation(class_getInstanceMethod(meta, selector), (IMP)[original pointerValue]);
    [Originals() removeObjectForKey:key];
  }
}
