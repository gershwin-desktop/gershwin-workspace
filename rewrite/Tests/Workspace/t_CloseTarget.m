/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* S-VIEW-338: a closing window shrinks into its folder's icon in the first
 * shown window that shows it visibly, the desktop before any folder window,
 * and fades (an empty rectangle) when there is none. */

#include "GWViewerWindowRules.m"
#import "Testing.h"

/* One window that shows some folders: a desktop or a folder window. */
@interface Source : NSObject {
  NSArray *_paths;
  NSArray *_visible;
  NSRect _rect;
  BOOL _shown;
}
- (instancetype)initWithPaths:(NSArray *)paths
                      visible:(NSArray *)visible
                         rect:(NSRect)rect
                        shown:(BOOL)shown;
@end

@interface Entry : NSObject {
  NSString *_path;
}
- (NSString *)path;
@end

@implementation Entry
- (instancetype)initWithPath:(NSString *)path
{
  self = [super init];
  _path = [path copy];
  return self;
}
- (NSString *)path
{
  return _path;
}
@end

@implementation Source
- (instancetype)initWithPaths:(NSArray *)paths
                      visible:(NSArray *)visible
                         rect:(NSRect)rect
                        shown:(BOOL)shown
{
  self = [super init];
  _paths = [paths copy];
  _visible = [visible copy];
  _rect = rect;
  _shown = shown;
  return self;
}
- (BOOL)closeTargetWindowIsShown
{
  return _shown;
}
- (NSArray *)protocolItems
{
  NSMutableArray *items = [NSMutableArray array];
  for (NSString *path in _paths) {
    [items addObject:[[[Entry alloc] initWithPath:path] autorelease]];
  }
  return items;
}
- (BOOL)itemIsVisible:(id)item
{
  return [_visible containsObject:[item path]];
}
- (NSRect)iconScreenRectOfItem:(id)item
{
  return _rect;
}
@end

static Source *Make(NSArray *paths, NSArray *visible, NSRect rect, BOOL shown)
{
  return [[[Source alloc] initWithPaths:paths visible:visible rect:rect shown:shown] autorelease];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSArray *a = [NSArray arrayWithObject:@"/h/A"];
  NSRect desk = NSMakeRect(1, 2, 48, 48), viewer = NSMakeRect(5, 6, 48, 48);

  START_SET("S-VIEW-338 where a closing window shrinks to")
  PASS(NSEqualRects(GWViewerCloseTarget(@"/h/A", [NSArray array]), NSZeroRect),
       "no window shows the folder: a fade (empty rectangle)");
  PASS(NSEqualRects(GWViewerCloseTarget(@"/h/A", [NSArray arrayWithObject:Make(a, a, viewer, YES)]),
                    viewer),
       "the icon in a shown window");
  PASS(NSEqualRects(GWViewerCloseTarget(@"/h/A", [NSArray arrayWithObject:Make(a, a, viewer, NO)]),
                    NSZeroRect),
       "a hidden or minimized window is no target");
  PASS(NSEqualRects(GWViewerCloseTarget(
                        @"/h/A", [NSArray arrayWithObject:Make(a, [NSArray array], viewer, YES)]),
                    NSZeroRect),
       "an icon scrolled out of sight is no target");
  PASS(NSEqualRects(GWViewerCloseTarget(@"/h/B", [NSArray arrayWithObject:Make(a, a, viewer, YES)]),
                    NSZeroRect),
       "another folder's icon is no target");
  PASS(NSEqualRects(
           GWViewerCloseTarget(@"/h/A", [NSArray arrayWithObjects:Make(a, a, desk, YES),
                                                                  Make(a, a, viewer, YES), nil]),
           desk),
       "the first source that shows it wins (the desktop is listed first)");
  PASS(NSEqualRects(
           GWViewerCloseTarget(@"/h/A", [NSArray arrayWithObjects:Make(a, a, desk, NO),
                                                                  Make(a, a, viewer, YES), nil]),
           viewer),
       "a source that is not shown is skipped for the next");
  PASS(NSEqualRects(
           GWViewerCloseTarget(@"/h/A", [NSArray arrayWithObject:Make(a, a, NSZeroRect, YES)]),
           NSZeroRect),
       "an icon without a rectangle is a fade");
  END_SET("S-VIEW-338 where a closing window shrinks to")

  START_SET("S-DESK-051 which window Close Window closes")
  PASS_EQUAL(GWCloseWindowTarget(@"panel", @"viewer"), @"panel",
             "a key panel goes before the folder window");
  PASS_EQUAL(GWCloseWindowTarget(nil, @"viewer"), @"viewer", "with no key window, the own one");
  PASS(GWCloseWindowTarget(nil, nil) == nil, "and nothing when there is neither");
  PASS_EQUAL(GWDesktopCloseWindowTarget(@"prefs", @"desktop", nil), @"prefs",
             "with the Desktop behind and no folder window, the key panel");
  PASS_EQUAL(GWDesktopCloseWindowTarget(@"prefs", @"desktop", @"viewer"), @"prefs",
             "the key panel goes before the frontmost folder window");
  PASS_EQUAL(GWDesktopCloseWindowTarget(@"desktop", @"desktop", @"viewer"), @"viewer",
             "with the Desktop key, the frontmost folder window");
  PASS_EQUAL(GWDesktopCloseWindowTarget(nil, @"desktop", @"viewer"), @"viewer",
             "with nothing key, the frontmost folder window");
  PASS(GWDesktopCloseWindowTarget(@"desktop", @"desktop", nil) == nil,
       "and nothing with the Desktop key and no folder window");
  END_SET("S-DESK-051 which window Close Window closes")

  [pool drain];
  return 0;
}
