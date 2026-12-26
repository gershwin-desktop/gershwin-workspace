/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWClassicOpen.h"
#import <AppKit/AppKit.h>
#import <GWCore/GWCore.h>

NSString *GWClassicApplication(void)
{
  NSString *path = [[NSWorkspace sharedWorkspace] fullPathForApplication:@"Blue"];
  return path != nil && [[NSFileManager defaultManager] fileExistsAtPath:path] ? @"Blue" : nil;
}

BOOL GWOpensInClassicEnvironment(NSString *path)
{
  if (GWClassicApplication() == nil) {
    return NO;
  }
  if (GWIsClassicDiskImage(path)) {
    return YES;
  }
  /* "SimpleText 1.4" has an extension in name only. */
  NSString *extension = [path pathExtension];
  if ([extension length] > 0) {
    NSString *claimed = [[NSWorkspace sharedWorkspace] getBestAppInRole:nil forExtension:extension];
    if (claimed != nil && ![claimed hasPrefix:@"Blue"]) {
      return NO;
    }
  }
  return GWClassicRoleOfFile(path) != GWClassicRoleNone;
}
