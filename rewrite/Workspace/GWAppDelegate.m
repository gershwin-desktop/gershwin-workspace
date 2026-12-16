/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWAppDelegate.h"
#import "GWCommandTable.h"
#import "GWDesktopWindowController.h"
#import "GWTestProtocolServer.h"

@implementation GWAppDelegate {
  NSMutableArray *_viewers;
  GWViewerWindowController *_active;
  GWTestProtocolServer *_server;
  NSUInteger _opened;
}

@synthesize desktop = _desktop;

- (instancetype)init
{
  self = [super init];
  if (self != nil) {
    _viewers = [NSMutableArray array];
  }
  return self;
}

- (NSArray *)viewers
{
  return [_viewers copy];
}

- (GWViewerWindowController *)activeViewer
{
  NSWindow *key = [NSApp keyWindow];
  for (GWViewerWindowController *viewer in _viewers) {
    if ([viewer window] == key) {
      return viewer;
    }
  }
  return _active;
}

#pragma mark - Launch

- (void)applicationWillFinishLaunching:(NSNotification *)note
{
  [NSApp setMainMenu:[GWCommandTable buildMainMenu]];
}

- (void)applicationDidFinishLaunching:(NSNotification *)note
{
  _desktop = [[GWDesktopWindowController alloc] init];
  [[_desktop window] orderBack:nil];

  if ([[[NSProcessInfo processInfo] arguments] containsObject:@"-d"]) {
    _server = [[GWTestProtocolServer alloc] initWithDelegate:self];
    if (![_server start]) {
      NSLog(@"WorkspaceNext: the test protocol name is taken");
    }
  }
}

#pragma mark - Viewers

- (GWViewerWindowController *)openFolderAtPath:(NSString *)path
{
  NSString *standard = [path stringByStandardizingPath];
  for (GWViewerWindowController *viewer in _viewers) {
    if ([viewer.path isEqualToString:standard]) {
      [[viewer window] makeKeyAndOrderFront:nil];
      _active = viewer;
      return viewer;
    }
  }
  GWViewerWindowController *viewer = [[GWViewerWindowController alloc] initWithPath:standard
                                                                         frameIndex:_opened++];
  viewer.viewerOwner = self;
  [_viewers addObject:viewer];
  [[viewer window] makeKeyAndOrderFront:nil];
  _active = viewer;
  return viewer;
}

- (void)viewerDidBecomeActive:(GWViewerWindowController *)viewer
{
  _active = viewer;
}

- (void)viewerWillClose:(GWViewerWindowController *)viewer
{
  if (_active == viewer) {
    _active = nil;
  }
  [_viewers removeObject:viewer];
}

- (void)viewer:(GWViewerWindowController *)viewer openFolderAtPath:(NSString *)path
{
  [self openFolderAtPath:path];
}

#pragma mark - Window commands, forwarded to the active viewer

- (BOOL)respondsToSelector:(SEL)selector
{
  if ([super respondsToSelector:selector]) {
    return YES;
  }
  for (GWCommand *command in [GWCommandTable commands]) {
    if (command.action == selector) {
      return [[self activeViewer] respondsToSelector:selector];
    }
  }
  return NO;
}

- (id)forwardingTargetForSelector:(SEL)selector
{
  return [self activeViewer];
}

- (BOOL)validateMenuItem:(NSMenuItem *)item
{
  GWViewerWindowController *viewer = [self activeViewer];
  if (viewer != nil && [viewer respondsToSelector:[item action]]) {
    return [viewer validateMenuItem:item];
  }
  return [item action] == @selector(terminate:);
}

@end
