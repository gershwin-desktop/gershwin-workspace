/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "WTPItemSelection.h"

/* What is used of a window's item view (an icon, list or column view, or
 * the desktop), of the items it shows and of the viewer around it. */
@protocol WTPShownItems <NSObject>
- (NSArray *)reps;
- (id)node;
- (NSString *)name;
- (NSString *)path;
- (void)selectRepsOfPaths:(NSArray *)paths;
- (id)shownFolderNode;
- (void)reloadNodeContents;
@end

/* The path of the item named as the view shows it; nil when it shows none. */
static NSString *ShownPath(id<WTPShownItems> view, NSString *name)
{
  NSArray *reps = [view respondsToSelector:@selector(reps)] ? [view reps] : nil;
  NSUInteger i;

  for (i = 0; i < [reps count]; i++) {
    id<WTPShownItems> rep = [reps objectAtIndex:i];

    if ([rep respondsToSelector:@selector(node)] && [[[rep node] name] isEqual:name]) {
      return [[rep node] path];
    }
  }
  return nil;
}

NSArray *WTPSelectNamedItems(id itemView, id viewer, NSArray *names)
{
  id<WTPShownItems> view = itemView;
  id<WTPShownItems> shower = viewer;
  NSString *folder = [[shower shownFolderNode] path];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSMutableArray *paths = [NSMutableArray array];
  BOOL reloaded = NO;
  NSUInteger i;

  for (i = 0; i < [names count]; i++) {
    NSString *name = [names objectAtIndex:i];
    /* Items are named as the window shows them; on the desktop that is the
     * only way to find the root disk and volumes, which are not in its
     * folder. */
    NSString *path = ShownPath(view, name);

    /* An item created a moment ago is in the folder before the window
     * shows it: the folder watcher tells the window from another
     * process, after the caller may already have found the application
     * idle.  A selection made then selected nothing, and what the caller
     * did next with it (File > Open) found it disabled.  The window
     * reads its folder as it would when told, once for all the names. */
    if (path == nil && folder != nil && reloaded == NO &&
        [fm fileExistsAtPath:[folder stringByAppendingPathComponent:name]]) {
      [shower reloadNodeContents];
      reloaded = YES;
      path = ShownPath(view, name);
    }
    /* A view that does not list all it shows is given the path in the
     * shown folder. */
    if (path == nil && folder != nil) {
      path = [folder stringByAppendingPathComponent:name];
    }
    if (path != nil) {
      [paths addObject:path];
    }
  }
  [view selectRepsOfPaths:paths];
  return paths;
}
