/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The Dock's window controller, built from its own source with ARC like
 * the application, so a test reaches its static helpers and its tiles. */

#include "GWDockWindowController.m"
#import <objc/runtime.h>

BOOL ShimIsApplicationPath(NSString *path)
{
  return IsApplicationPath(path);
}

BOOL ShimIsPlainFolder(NSString *path)
{
  return IsPlainFolder(path);
}

NSString *ShimDefaultsKey(NSString *which)
{
  if ([which isEqualToString:@"position"]) {
    return PositionKey;
  }
  if ([which isEqualToString:@"hidden"]) {
    return HiddenKey;
  }
  if ([which isEqualToString:@"applications"]) {
    return ApplicationsKey;
  }
  return FoldersKey;
}

/* An icon service name of each Dock's own: the name is one per user, so
 * a Dock running in the session, or an earlier Dock of this test, would
 * otherwise hold it. */
NSString *ShimDockServiceName(void)
{
  static unsigned count;
  return [NSString stringWithFormat:@"GWDockTest-%d-%u", getpid(), ++count];
}

static NSArray *NoLaunchedApplications(id self, SEL _cmd)
{
  return @[];
}

static NSNotificationCenter *PrivateWorkspaceCenter(id self, SEL _cmd)
{
  static NSNotificationCenter *center;
  if (center == nil) {
    center = [[NSNotificationCenter alloc] init];
  }
  return center;
}

/* The list of running applications and their launch notices are shared
 * by the whole session: a Workspace running beside the test would show
 * up as a tile.  The test's Dock sees none of them. */
void ShimIsolateFromSession(void)
{
  Class workspace = [NSWorkspace class];
  method_setImplementation(class_getInstanceMethod(workspace, @selector(launchedApplications)),
                           (IMP)NoLaunchedApplications);
  method_setImplementation(class_getInstanceMethod(workspace, @selector(notificationCenter)),
                           (IMP)PrivateWorkspaceCenter);
}
