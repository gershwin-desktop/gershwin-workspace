/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* A browsing window's list view can outlive its viewer in the closed
 * window, and a defaults change still reloads it; its reload reported to the
 * freed viewer and crashed Workspace.  The viewer now tells the view it is
 * going away. */

#import "GWViewerListView.h"
#import "GWViewersManager.h"
#import "Testing.h"
#import "Workspace.h"
#import <AppKit/AppKit.h>

/* GWViewerListView.m talks to these only from event handlers this test
 * never sends; they are here so the class can be linked on its own. */
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wincomplete-implementation"
#pragma clang diagnostic ignored "-Wprotocol"
@implementation GWViewersManager
+ (GWViewersManager *)viewersManager
{
  return nil;
}
@end

@implementation Workspace
+ (Workspace *)gworkspace
{
  return nil;
}
@end
#pragma clang diagnostic pop

#include "../../Workspace/FileViewer/GWViewerListView.m"

@interface FakeViewer : NSObject {
@public
  NSUInteger reloads;
}
@end

@implementation FakeViewer
- (void)listViewDidReloadData
{
  reloads++;
}
@end

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  FakeViewer *viewer = [[FakeViewer new] autorelease];
  GWViewerListView *view;

  [NSApplication sharedApplication];
  view = [[GWViewerListView alloc] initWithFrame:NSMakeRect(0, 0, 300, 200) forViewer:viewer];
  [view reloadData];
  PASS(viewer->reloads == 1, "a reload is reported to the viewer");
  [view viewerWillDeallocate];
  [view reloadData];
  PASS(viewer->reloads == 1, "once the viewer is going away, it hears of no reload");

  [view release];
  [pool release];
  return 0;
}
