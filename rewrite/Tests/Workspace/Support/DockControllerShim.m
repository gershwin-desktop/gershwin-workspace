/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The Dock's window controller, built from its own source with ARC like
 * the application, so a test reaches its static helpers and its tiles. */

#include "GWDockWindowController.m"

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
