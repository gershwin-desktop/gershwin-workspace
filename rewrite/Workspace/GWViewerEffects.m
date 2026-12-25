/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWViewerEffects.h"
#import <GWCore/GWCore.h>
#import <GWPlatform/GWWindowServer.h>

/* The names the Gershwin window manager reads and writes (S-PLAT-307). */
static NSString *const SpatialPathProperty = @"_GW_SPATIAL_PATH";
static NSString *const NavigationProperty = @"_GW_SPATIAL_NAVIGATE";
/* Longer than the window manager's 0.2 s zoom, so the window outlives it. */
static const NSTimeInterval CloseHold = 0.5;

static NSValue *ArmedBirth;
static NSMutableSet *ClosingWindows;

/* A connection of its own: the navigation request is read from its socket
 * in the run loop (S-PLAT-307), and the close request goes out on it
 * (S-PLAT-310).  Opened on first use, kept for the life of the process. */
static GWWindowServer *OwnConnection(void)
{
  static GWWindowServer *server;
  if (server == nil) {
    server = [[GWWindowServer alloc] initWithDisplayName:nil];
    server.spatialPathProperty = SpatialPathProperty;
    server.navigationRequestProperty = NavigationProperty;
  }
  return server;
}

/* Window frames and the rectangles the toolkit converts to the screen are
 * device pixels already (S-PLAT-206). */
static NSRect RootRect(NSRect screen)
{
  return GWRootRectFromScreenRect(screen, [[GWWindowServer sharedServer] rootSize].height);
}

@implementation GWViewerEffects {
  __weak NSWindow *_window;
  void (^_handler)(NSString *);
  GWWindowID _windowID;
  NSString *_path;
}

+ (BOOL)setFullScreen:(BOOL)fullScreen ofWindow:(NSWindow *)window
{
  GWWindowServer *server = [GWWindowServer sharedServer];
  return [server setFullScreen:fullScreen forWindow:[server windowIDForWindow:window]];
}

+ (void)activateWindow:(NSWindow *)window
{
  GWWindowServer *server = [GWWindowServer sharedServer];
  [window makeKeyAndOrderFront:nil];
  [server activateWindow:[server windowIDForWindow:window]];
}

+ (void)bringForward:(NSWindow *)window overFullScreenOf:(NSArray *)windows
{
  GWWindowServer *server = [GWWindowServer sharedServer];
  GWWindowID owner = 0;
  for (NSWindow *other in windows) {
    GWWindowID candidate = [server windowIDForWindow:other];
    if (other != window && [other isVisible] && [server isFullScreen:candidate]) {
      owner = candidate;
      break;
    }
  }
  /* A window shown for the first time has no window of its own yet. */
  if (owner != 0 && [server windowIDForWindow:window] == 0) {
    [window orderFront:nil];
  }
  GWWindowID own = [server windowIDForWindow:window];
  /* The window manager reads the mark on every raise, so it is in place
   * before the raise below. */
  if (owner != 0 && own != 0) {
    long value = (long)owner;
    [server setLongs:&value count:1 type:@"WINDOW" property:@"WM_TRANSIENT_FOR" window:own];
    /* Only until the user turns to another window: kept, the mark would
     * pin window above the folder window for good, even after it left
     * full screen. */
    __block id token = [[NSNotificationCenter defaultCenter]
        addObserverForName:NSWindowDidResignKeyNotification
                    object:window
                     queue:nil
                usingBlock:^(NSNotification *note) {
                  [server deleteProperty:@"WM_TRANSIENT_FOR" window:own];
                  [[NSNotificationCenter defaultCenter] removeObserver:token];
                  token = nil;
                }];
  }
  [self activateWindow:window];
}

+ (void)armBirthFromScreenRect:(NSRect)rect
{
  ArmedBirth = NSIsEmptyRect(rect) ? nil : [NSValue valueWithRect:rect];
}

+ (void)disarmBirth
{
  ArmedBirth = nil;
}

+ (BOOL)prepareBirthOfWindow:(NSWindow *)window
{
  NSValue *source = ArmedBirth;
  ArmedBirth = nil;
  return source != nil && [self prepareBirthOfWindow:window fromScreenRect:[source rectValue]];
}

+ (BOOL)prepareBirthOfWindow:(NSWindow *)window fromScreenRect:(NSRect)source
{
  if (NSIsEmptyRect(source) || [window isVisible]) {
    return NO;
  }
  GWWindowServer *server = [GWWindowServer sharedServer];
  return [server requestBirthAnimationFrom:RootRect(source)
                                        to:RootRect([window frame])
                                      type:0
                                 forWindow:[server windowIDForWindow:window]];
}

+ (void)closeWindow:(NSWindow *)window intoScreenRect:(NSRect)target
{
  GWWindowServer *server = OwnConnection();
  GWWindowID windowID = [[GWWindowServer sharedServer] windowIDForWindow:window];
  if (windowID == 0 || ![window isVisible] ||
      ![server
          requestCloseAnimationOfWindow:windowID
                                     to:NSIsEmptyRect(target) ? NSZeroRect : RootRect(target)]) {
    return;
  }
  /* The window manager scales the live window: it must stay alive and keep
   * its size until the zoom is over (S-VIEW-338). */
  if (ClosingWindows == nil) {
    ClosingWindows = [NSMutableSet set];
  }
  [ClosingWindows addObject:window];
  [self performSelector:@selector(releaseClosedWindow:) withObject:window afterDelay:CloseHold];
}

+ (void)releaseClosedWindow:(NSWindow *)window
{
  [ClosingWindows removeObject:window];
}

- (instancetype)initWithWindow:(NSWindow *)window
             navigationHandler:(void (^)(NSString *path))handler
{
  self = [super init];
  if (self != nil) {
    _window = window;
    _handler = [handler copy];
  }
  return self;
}

- (void)publishPath:(NSString *)path
{
  _path = [path copy];
  /* Shortly after mapping, when the window reference is valid (Q-C-0152). */
  [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(writePath) object:nil];
  [self performSelector:@selector(writePath) withObject:nil afterDelay:0.1];
}

- (void)writePath
{
  NSWindow *window = _window;
  GWWindowServer *server = OwnConnection();
  if (window == nil || _path == nil || !server.connected) {
    return;
  }
  GWWindowID windowID = [[GWWindowServer sharedServer] windowIDForWindow:window];
  if (windowID == 0) {
    return;
  }
  [server setSpatialPath:_path forWindow:windowID];
  if (windowID != _windowID) {
    _windowID = windowID;
    __weak GWViewerEffects *weakSelf = self;
    [server watchPropertiesOfWindow:windowID
                            handler:^(GWWindowID changed, NSString *property) {
                              if ([property isEqualToString:NavigationProperty]) {
                                [weakSelf takeNavigationRequest];
                              }
                            }];
  }
  [server synchronize];
}

- (void)takeNavigationRequest
{
  if (_windowID == 0) {
    return;
  }
  NSString *request = [OwnConnection() takeNavigationRequestOfWindow:_windowID];
  if ([request length] > 0 && _handler != nil) {
    _handler(request);
  }
}

- (void)stop
{
  [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(writePath) object:nil];
  _handler = nil;
}

@end
