/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWExtensionRules.h"

NSArray *GWExtensionSearchFolders(void)
{
  NSMutableArray *folders = [NSMutableArray array];
  /* The order of the domains is the user's, then the local, network and
   * system ones, so a user's copy of an extension wins (S-EXT-002). */
  for (NSString *library in NSSearchPathForDirectoriesInDomains(NSLibraryDirectory,
                                                                NSAllDomainsMask, YES)) {
    NSString *folder = [[library stringByAppendingPathComponent:@"WorkspaceNext"]
        stringByAppendingPathComponent:@"Extensions"];
    if (![folders containsObject:folder]) {
      [folders addObject:folder];
    }
  }
  return folders;
}

NSArray *GWExtensionBundlePaths(NSArray *folders, NSArray *disabled)
{
  NSFileManager *files = [NSFileManager defaultManager];
  NSMutableDictionary *byName = [NSMutableDictionary dictionary];
  for (NSString *folder in folders) {
    for (NSString *entry in [files contentsOfDirectoryAtPath:folder error:NULL]) {
      if (![[entry pathExtension] isEqualToString:@"gwext"]) {
        continue;
      }
      NSString *name = [entry stringByDeletingPathExtension];
      NSString *path = [folder stringByAppendingPathComponent:entry];
      BOOL directory = NO;
      if ([byName objectForKey:name] != nil || [disabled containsObject:name] ||
          !([files fileExistsAtPath:path isDirectory:&directory] && directory)) {
        continue;
      }
      [byName setObject:path forKey:name];
    }
  }
  /* By name, not by folder, so the menu order does not depend on where
   * an extension was installed (S-EXT-003). */
  NSMutableArray *paths = [NSMutableArray array];
  for (NSString *name in [[byName allKeys] sortedArrayUsingSelector:@selector(compare:)]) {
    [paths addObject:[byName objectForKey:name]];
  }
  return paths;
}

BOOL GWExtensionClassIsUsable(Class principal)
{
  return principal != Nil && [principal conformsToProtocol:@protocol(GWWorkspaceExtension)];
}

BOOL GWExtensionAppendItems(id extension, NSMenu *menu, NSArray *paths, NSString **failure)
{
  if (![extension respondsToSelector:@selector(extensionAppendToContextMenu:forPaths:)]) {
    return YES;
  }
  /* The extension fills a menu of its own; its items reach the real menu
   * only when the whole call went through (S-EXT-011). */
  NSMenu *scratch = [[NSMenu alloc] initWithTitle:@""];
#if !__has_feature(objc_arc)
  [scratch autorelease];
#endif
  @try {
    if ([extension respondsToSelector:@selector(extensionCanHandlePaths:)] &&
        ![extension extensionCanHandlePaths:paths]) {
      return YES;
    }
    [extension extensionAppendToContextMenu:scratch forPaths:paths];
  }
  @catch (NSException *exception) {
    if (failure != NULL) {
      *failure = [NSString stringWithFormat:@"%@: %@", [exception name], [exception reason]];
    }
    return NO;
  }
  NSArray *items = [[scratch itemArray] copy];
#if !__has_feature(objc_arc)
  [items autorelease];
#endif
  if ([items count] == 0) {
    return YES;
  }
  NSMenuItem *last = [[menu itemArray] lastObject];
  if (last != nil && ![last isSeparatorItem]) {
    [menu addItem:(NSMenuItem *)[NSMenuItem separatorItem]];
  }
  for (NSMenuItem *item in items) {
    /* An item belongs to one menu at a time. */
    [scratch removeItem:item];
    [menu addItem:item];
  }
  return YES;
}

NSImage *GWExtensionBadgeImage(id extension, NSString *path, BOOL *failed)
{
  if (![extension respondsToSelector:@selector(extensionBadgeImageForPath:)]) {
    return nil;
  }
  @try {
    id image = [extension extensionBadgeImageForPath:path];
    return [image isKindOfClass:[NSImage class]] ? image : nil;
  }
  @catch (NSException *exception) {
    if (failed != NULL) {
      *failed = YES;
    }
    return nil;
  }
}

NSInteger GWExtensionBadgeCount(id extension, NSString *path, BOOL *failed)
{
  if (![extension respondsToSelector:@selector(extensionBadgeCountForPath:)]) {
    return 0;
  }
  @try {
    return MAX(0, [extension extensionBadgeCountForPath:path]);
  }
  @catch (NSException *exception) {
    if (failed != NULL) {
      *failed = YES;
    }
    return 0;
  }
}
