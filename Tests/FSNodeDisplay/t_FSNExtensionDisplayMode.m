/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* The filename extension display mode (GSFilenameExtensionDisplayMode) is
 * read as it is: a change shows at once, and no timer keeps the run loop
 * awake to look for one. */

#import "FSNFunctions.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSUserDefaults *defs = [NSUserDefaults standardUserDefaults];
  NSRunLoop *loop = [NSRunLoop currentRunLoop];
  NSDate *next;
  /* The test writes the preference in its own domain, so it puts back
   * whatever was there. */
  id own = [[defs persistentDomainForName:[[NSProcessInfo processInfo] processName]]
      objectForKey:@"GSFilenameExtensionDisplayMode"];

  [defs setInteger:GSFilenameExtensionDisplayAll forKey:@"GSFilenameExtensionDisplayMode"];
  PASS(GSCurrentExtensionDisplayMode() == GSFilenameExtensionDisplayAll, "the mode is the one set");

  [defs setInteger:GSFilenameExtensionHideAll forKey:@"GSFilenameExtensionDisplayMode"];
  PASS(GSCurrentExtensionDisplayMode() == GSFilenameExtensionHideAll,
       "a changed mode shows at once");

  [defs setInteger:99 forKey:@"GSFilenameExtensionDisplayMode"];
  PASS(GSCurrentExtensionDisplayMode() == GSFilenameExtensionHidePackageExtensions,
       "a mode out of range is the default");

  if (own != nil) {
    [defs setObject:own forKey:@"GSFilenameExtensionDisplayMode"];
  }
  else {
    [defs removeObjectForKey:@"GSFilenameExtensionDisplayMode"];
  }
  /* GNUstep's own housekeeping fires every 30 seconds; the old look for a
   * change ran every 2. */
  next = [loop limitDateForMode:NSDefaultRunLoopMode];
  PASS(next == nil || [next timeIntervalSinceNow] > 10.0, "no timer is left to look for a change");

  [arp release];
  return 0;
}
