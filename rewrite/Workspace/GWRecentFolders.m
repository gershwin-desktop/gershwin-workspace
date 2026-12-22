/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWRecentFolders.h"
#import "GWSidebar.h"
#import <GWCore/GWStallGuard.h>

static NSString *const RecentFoldersKey = @"GWRecentFolders";
/* As many as the classic Go menu offers. */
static const NSUInteger RecentFoldersLimit = 10;

NSString *GWRecentFolderTitle(NSString *path)
{
  return [path isEqualToString:@"/"] ? GWSystemDiskTitle()
                                     : [[NSFileManager defaultManager] displayNameAtPath:path];
}

@implementation GWRecentFolders {
  __weak NSMenu *_menu;
}

+ (GWRecentFolders *)sharedRecentFolders
{
  static GWRecentFolders *shared;
  if (shared == nil) {
    shared = [[GWRecentFolders alloc] init];
  }
  return shared;
}

- (NSArray *)paths
{
  NSArray *stored = [[NSUserDefaults standardUserDefaults] arrayForKey:RecentFoldersKey];
  return stored ?: @[];
}

- (void)storePaths:(NSArray *)paths
{
  [[NSUserDefaults standardUserDefaults] setObject:paths forKey:RecentFoldersKey];
}

- (void)attachToMenu:(NSMenu *)menu
{
  _menu = menu;
  /* The Go menu, not the list itself, asks for the update: GNUstep's
   * -performKeyEquivalent: counts a menu's items before it lets the
   * delegate update that menu, so a list that shrinks there (Q-B-0096)
   * would be walked past its end.  The Go menu keeps its count, and the
   * list is current before the walk or the eye reaches it.  GNUstep's
   * NSMenuDelegate marks every method required, so the class does not
   * adopt the protocol; the menu only asks menuNeedsUpdate:. */
  [[menu supermenu] setDelegate:(id<NSMenuDelegate>)self];
  [self rebuild];
}

- (void)noteFolder:(NSString *)path
{
  if ([path length] == 0) {
    return;
  }
  NSMutableArray *paths = [[self paths] mutableCopy];
  [paths removeObject:path];
  [paths insertObject:path atIndex:0];
  while ([paths count] > RecentFoldersLimit) {
    [paths removeLastObject];
  }
  [self storePaths:paths];
  [self rebuild];
}

- (void)clear
{
  [self storePaths:@[]];
  [self rebuild];
}

- (void)menuNeedsUpdate:(NSMenu *)goMenu
{
  [self rebuild];
}

- (void)rebuild
{
  NSMenu *menu = _menu;
  if (menu == nil) {
    return;
  }
  /* Folders that are gone are forgotten rather than offered (Q-B-0096).
   * One on a share that does not answer is kept: it is not known to be
   * gone, and the menu must not wait for it. */
  NSMutableArray *alive = [NSMutableArray array];
  for (NSString *path in [self paths]) {
    BOOL folder = NO;
    BOOL known = YES;
    if ((GWGuardedFileExists(path, &folder, &known) && folder) || !known) {
      [alive addObject:path];
    }
  }
  if (![alive isEqualToArray:[self paths]]) {
    [self storePaths:alive];
  }
  /* Everything above Clear Menu is rebuilt, so opening the submenu again
   * neither grows nor reorders it. */
  while ([menu numberOfItems] > 1) {
    [menu removeItemAtIndex:0];
  }
  NSInteger index = 0;
  for (NSString *path in alive) {
    NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:GWRecentFolderTitle(path)
                                                  action:@selector(openRecentFolder:)
                                           keyEquivalent:@""];
    [item setRepresentedObject:path];
    [menu insertItem:item atIndex:index++];
  }
  if (index > 0) {
    [menu insertItem:[NSMenuItem separatorItem] atIndex:index];
  }
}

@end
