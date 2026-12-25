/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWLiveMiniatures.h"
#import "DockMiniatures.h"

static NSString *const ListProperty = @"_WINDOW_LIVE_MINIATURES";
static NSString *const AnswerProperty = @"_WINDOW_LIVE_MINIATURE";

/* The X11 window server reads atom lists by name; without X11 there is no
 * such method and nothing is ever supported. */
@interface GWWindowServer (GWLiveMiniaturesAtoms)
- (NSArray *)atomNamesOfProperty:(NSString *)name window:(GWWindowID)window;
@end

@implementation GWLiveMiniatures {
  NSString *_displayName;
  GWWindowServer *_server;
  NSArray *_refused;
  /* Window -> the rectangle last written (NSValue); a window is answered
   * once it has an entry. */
  NSMutableDictionary *_placed;
}

- (instancetype)initWithDisplayName:(NSString *)displayName
{
  self = [super init];
  if (self != nil) {
    _displayName = [displayName copy];
    _listedWindows = @[];
    _shownWindows = @[];
    _refused = @[];
    _placed = [NSMutableDictionary dictionary];
  }
  return self;
}

- (void)dealloc
{
  [_server close];
}

- (BOOL)start
{
  if (_server != nil) {
    return YES;
  }
  _server = [[GWWindowServer alloc] initWithDisplayName:_displayName];
  if (!_server.connected) {
    _server = nil;
    return NO;
  }
  __weak GWLiveMiniatures *weakSelf = self;
  [_server watchPropertiesOfWindow:[_server rootWindow]
                           handler:^(GWWindowID window, NSString *property) {
                             if ([property isEqualToString:@"_NET_CLIENT_LIST"]) {
                               [weakSelf clientListChanged];
                             }
                             if ([property isEqualToString:@"_NET_ACTIVE_WINDOW"]) {
                               [weakSelf activeWindowChanged];
                             }
                             /* The window manager that starts later also
                              * writes _NET_SUPPORTED. */
                             if ([property isEqualToString:ListProperty] ||
                                 [property isEqualToString:@"_NET_SUPPORTED"]) {
                               [weakSelf reread];
                             }
                           }];
  [self reread];
  return YES;
}

- (void)stop
{
  [_server close];
  _server = nil;
  _listedWindows = @[];
  _shownWindows = @[];
  _refused = @[];
  [_placed removeAllObjects];
}

- (void)clientListChanged
{
  if ([_delegate respondsToSelector:@selector(clientListDidChange)]) {
    [_delegate clientListDidChange];
  }
}

- (void)activeWindowChanged
{
  if ([_delegate respondsToSelector:@selector(activeWindowDidChange)]) {
    [_delegate activeWindowDidChange];
  }
}

- (void)reread
{
  BOOL supported = NO;
  NSArray *listed = @[];
  if ([_server respondsToSelector:@selector(atomNamesOfProperty:window:)]) {
    supported = [[_server atomNamesOfProperty:@"_NET_SUPPORTED"
                                       window:[_server rootWindow]] containsObject:AnswerProperty];
  }
  if (supported) {
    NSMutableArray *windows = [NSMutableArray array];
    for (NSNumber *value in [_server longsOfProperty:ListProperty window:[_server rootWindow]]) {
      /* Window ids are unsigned; Xlib hands them out as longs. */
      NSNumber *window = @((unsigned long)[value longValue]);
      if ([window unsignedLongValue] != 0 && ![windows containsObject:window]) {
        [windows addObject:window];
      }
    }
    listed = windows;
  }
  if (supported == _supported && [listed isEqualToArray:_listedWindows]) {
    return;
  }
  _supported = supported;
  _listedWindows = [listed copy];
  /* A window that left the list is answered afresh if it comes back. */
  for (NSNumber *window in [_placed allKeys]) {
    if (![listed containsObject:window]) {
      [_placed removeObjectForKey:window];
    }
  }
  [_delegate liveMiniaturesDidChange:self];
}

- (NSArray *)windowsToShowWithLimit:(NSUInteger)limit
{
  NSArray *show = DockMiniaturesToShow(_listedWindows, _shownWindows, _refused, limit);
  /* Every listed window not shown now is left out until it leaves the
   * list: by then the window manager minimized it the old way. */
  NSMutableArray *refused = [NSMutableArray array];
  for (NSNumber *window in _listedWindows) {
    if (![show containsObject:window]) {
      [refused addObject:window];
    }
  }
  _refused = refused;
  _shownWindows = [show copy];
  for (NSNumber *window in [_placed allKeys]) {
    if (![show containsObject:window]) {
      [_placed removeObjectForKey:window];
    }
  }
  return _shownWindows;
}

- (BOOL)placeWindow:(GWWindowID)window atRect:(NSRect)rootRect aboveWindow:(GWWindowID)dockWindow
{
  NSNumber *key = @(window);
  if (_server == nil || dockWindow == 0 || ![_shownWindows containsObject:key]) {
    return NO;
  }
  NSRect rounded = GWRoundRectOutward(rootRect);
  NSValue *last = [_placed objectForKey:key];
  if (last != nil && NSEqualRects([last rectValue], rounded)) {
    return YES;
  }
  /* The rectangle first, so the window manager never sees the answer
   * while the window still holds the application icon's rectangle. */
  if (![_server setIconGeometry:rounded forWindow:window]) {
    return NO;
  }
  if (last == nil) {
    long value = (long)dockWindow;
    [_server setLongs:&value count:1 type:@"WINDOW" property:AnswerProperty window:window];
  }
  [_placed setObject:[NSValue valueWithRect:rounded] forKey:key];
  [_server synchronize];
  return YES;
}

- (NSString *)titleOfWindow:(GWWindowID)window
{
  NSString *title = [_server stringOfProperty:@"_NET_WM_NAME" window:window];
  if ([title length] == 0) {
    title = [_server stringOfProperty:@"WM_NAME" window:window];
  }
  return title;
}

@end
