/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWViewerWindowRules.h"

id GWCloseWindowTarget(id keyWindow, id own)
{
  return keyWindow != nil ? keyWindow : own;
}

id GWDesktopCloseWindowTarget(id keyWindow, id desktopWindow, id frontViewerWindow)
{
  return GWCloseWindowTarget(keyWindow == desktopWindow ? nil : keyWindow, frontViewerWindow);
}

BOOL GWViewerOpensSpatial(NSInteger storedShowToolbar, BOOL defaultSpatial)
{
  return storedShowToolbar < 0 ? defaultSpatial : storedShowToolbar == 0;
}

BOOL GWViewerPathIsOnGoneMount(NSString *path, NSArray *mounts)
{
  for (NSString *mount in mounts) {
    /* The root never goes; and a name that merely starts alike is not inside. */
    if ([mount isEqualToString:@"/"]) {
      continue;
    }
    if ([path isEqualToString:mount] || [path hasPrefix:[mount stringByAppendingString:@"/"]]) {
      return YES;
    }
  }
  return NO;
}

NSRect GWViewerCloseTarget(NSString *path, NSArray<id<GWCloseTargetSource>> *sources)
{
  for (id<GWCloseTargetSource> source in sources) {
    if (![source closeTargetWindowIsShown]) {
      continue;
    }
    for (id item in [source protocolItems]) {
      if ([[item path] isEqualToString:path] && [source itemIsVisible:item]) {
        /* An icon without a rectangle is nothing to shrink into. */
        return [source iconScreenRectOfItem:item];
      }
    }
  }
  return NSZeroRect;
}

NSRect GWLookInsideIconRect(NSString *path, id source)
{
  /* The owner of a collection is a folder window or the desktop, which are
   * close targets too; any other owner gives nothing to zoom from. */
  SEL needed[] = {
    @selector(closeTargetWindowIsShown),
    @selector(protocolItems),
    @selector(itemIsVisible:),
    @selector(iconScreenRectOfItem:)
  };
  if (path == nil || source == nil) {
    return NSZeroRect;
  }
  for (size_t i = 0; i < sizeof(needed) / sizeof(needed[0]); i++) {
    if (![source respondsToSelector:needed[i]]) {
      return NSZeroRect;
    }
  }
  return GWViewerCloseTarget(path, [NSArray arrayWithObject:source]);
}
