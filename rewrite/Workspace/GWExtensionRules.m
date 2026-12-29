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
    /* Asked once: MAX would ask for each of its uses. */
    NSInteger count = [extension extensionBadgeCountForPath:path];
    return MAX(0, count);
  }
  @catch (NSException *exception) {
    if (failed != NULL) {
      *failed = YES;
    }
    return 0;
  }
}

NSImage *GWExtensionEmblem(id extension, NSString *path, CGFloat side, BOOL *failed)
{
  if (![extension respondsToSelector:@selector(extensionEmblemForPath:side:)]) {
    return nil;
  }
  @try {
    id image = [extension extensionEmblemForPath:path side:side];
    return [image isKindOfClass:[NSImage class]] ? image : nil;
  }
  @catch (NSException *exception) {
    if (failed != NULL) {
      *failed = YES;
    }
    return nil;
  }
}

/* Measured on the shipping application's folder icons from 16 to 92
 * points: the disc is 0.48 of the side, its center at 0.52 of the side
 * across and 0.6 down, less half a pixel each way. */
NSRect GWExtensionEmblemRect(NSRect icon, BOOL flipped)
{
  CGFloat s = NSWidth(icon);
  CGFloat side = round(s * 0.48);
  CGFloat left = round(s * 0.52 + 0.5 - side / 2);
  CGFloat top = round(s * 0.6 - 0.5 - side / 2);
  CGFloat y = flipped ? NSMinY(icon) + top : NSMaxY(icon) - top - side;
  return NSMakeRect(NSMinX(icon) + left, y, side, side);
}

/* Measured on the shipping application's icons: no count below 48 points,
 * a pill of a third of the side, its text at about six tenths of the
 * pill's height and three quarters of that height narrower than the pill. */
const CGFloat GWExtensionCountSmallestIcon = 48;
static const CGFloat CountInset = 2;

static CGFloat CountHeight(NSRect icon)
{
  return round(NSWidth(icon) / 3);
}

NSFont *GWExtensionCountFont(NSRect icon)
{
  return [NSFont boldSystemFontOfSize:round(CountHeight(icon) * 0.62)];
}

NSString *GWExtensionCountText(NSInteger count)
{
  return count > 99 ? @"99+" : [NSString stringWithFormat:@"%ld", (long)count];
}

NSRect GWExtensionCountRect(NSRect icon, CGFloat textWidth, BOOL flipped)
{
  CGFloat height = CountHeight(icon);
  CGFloat width = MAX(height, ceil(textWidth) + round(height * 0.75));
  CGFloat y = flipped ? NSMinY(icon) + CountInset : NSMaxY(icon) - CountInset - height;
  return NSMakeRect(NSMaxX(icon) - CountInset - width, y, width, height);
}

void GWExtensionDrawCount(NSInteger count, NSRect icon, BOOL flipped)
{
  NSString *text = GWExtensionCountText(count);
  NSFont *font = GWExtensionCountFont(icon);
  NSDictionary *attributes =
      @{ NSFontAttributeName : font, NSForegroundColorAttributeName : [NSColor whiteColor] };
  NSSize size = [text sizeWithAttributes:attributes];
  NSRect pill = GWExtensionCountRect(icon, size.width, flipped);
  CGFloat radius = NSHeight(pill) / 2;
  [[NSColor colorWithCalibratedRed:1 green:0 blue:0 alpha:1] set];
  [[NSBezierPath bezierPathWithRoundedRect:pill xRadius:radius yRadius:radius] fill];
  /* The line from ascender to descender is centered, as the shipping
   * application does, on a fraction of a pixel where it falls there. */
  CGFloat line = [font ascender] - [font descender];
  CGFloat y = NSMidY(pill) - line / 2;
  [text drawAtPoint:NSMakePoint(round(NSMidX(pill) - size.width / 2), y) withAttributes:attributes];
}
