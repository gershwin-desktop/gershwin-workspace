/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWKeyFocus.h"
#import "GWKeyHandover.h"
#import <GWPlatform/GWWindowServer.h>

static NSString *const ActiveWindowProperty = @"_NET_ACTIVE_WINDOW";

@implementation GWKeyFocus {
  GWWindowServer *_server;
}

- (instancetype)initWithServer:(GWWindowServer *)server
{
  self = [super init];
  if (self != nil) {
    _server = server;
  }
  return self;
}

- (void)start
{
  __weak GWKeyFocus *weakSelf = self;
  [_server watchPropertiesOfWindow:[_server rootWindow]
                           handler:^(GWWindowID window, NSString *property) {
                             if ([property isEqualToString:ActiveWindowProperty]) {
                               [weakSelf followWindowManager];
                             }
                           }];
}

- (NSWindow *)windowWithID:(GWWindowID)windowID
{
  GWWindowServer *toolkit = [GWWindowServer sharedServer];
  for (NSWindow *window in [NSApp windows]) {
    if ([toolkit windowIDForWindow:window] == windowID) {
      return window;
    }
  }
  return nil;
}

- (NSWindow *)followWindowManager
{
  /* The active window as it is now, not as the event named it: the
   * application may have made another window key meanwhile. */
  GWWindowID active =
      [[[_server longsOfProperty:ActiveWindowProperty
                          window:[_server rootWindow]] firstObject] unsignedLongValue];
  if (active == 0 || [NSApp isHidden]) {
    return nil;
  }
  NSWindow *window = [self windowWithID:active];
  if (window == nil || [window isKeyWindow] || ![window isVisible] || [window isMiniaturized] ||
      ![window canBecomeKeyWindow]) {
    return nil;
  }
  /* A modal panel keeps the keyboard, as the toolkit's own focus handling
   * has it. */
  NSWindow *modal = [NSApp modalWindow];
  if (modal != nil && modal != window && ![window worksWhenModal]) {
    return nil;
  }
  /* Named active but without the keyboard, the window manager has not
   * focused it (yet, or it declined); the keyboard decides. */
  if (![_server inputFocusIsInWindow:active]) {
    return nil;
  }
  /* During a handover this is the window manager's late focus of a window
   * other than the taker, refused here as its focus offer is (S-VIEW-337):
   * made key, the window would also end the handover, and the offer that
   * follows would take the keyboard for good. */
  if ([[GWKeyHandover sharedHandover] refusesOfferTo:window at:[GWKeyHandover now]]) {
    return nil;
  }
  /* In the toolkit's order for a focus request it acts on. */
  [window makeKeyWindow];
  if ([window canBecomeMainWindow]) {
    [window makeMainWindow];
  }
  [NSApp activateIgnoringOtherApps:YES];
  return [window isKeyWindow] ? window : nil;
}

+ (GWKeyFocus *)startShared
{
  /* The property events are read from a connection of their own: the
   * toolkit reads its own connection, and an event taken from it would be
   * lost to it. */
  GWWindowServer *server = [[GWWindowServer alloc] initWithDisplayName:nil];
  if (!server.connected) {
    return nil;
  }
  GWKeyFocus *focus = [[GWKeyFocus alloc] initWithServer:server];
  [focus start];
  return focus;
}

@end
