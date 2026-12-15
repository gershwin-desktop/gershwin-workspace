/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* A navigation request the WM writes to _GW_SPATIAL_NAVIGATE on a spatial
 * viewer's window reaches the viewer as soon as it arrives, each one once. */

#import "Testing.h"
#import <AppKit/AppKit.h>

#include "../../Workspace/FileViewer/GWX11SpatialPath.m"

@interface TestSpatialPath : GWX11SpatialPath {
@public
  NSMutableArray *requests;
}
@end

@implementation TestSpatialPath
- (void)navigateToPath:(NSString *)targetPath
{
  [requests addObject:targetPath];
}
@end

static void runFor(NSTimeInterval seconds, TestSpatialPath *sp, NSUInteger count)
{
  NSDate *end = [NSDate dateWithTimeIntervalSinceNow:seconds];

  while ([end timeIntervalSinceNow] > 0 && [sp->requests count] < count) {
    [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                             beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
  }
}

static void request(Display *dpy, Window xid, const char *path)
{
  XChangeProperty(dpy, xid, XInternAtom(dpy, GW_ATOM_SPATIAL_NAVIGATE, False),
                  XInternAtom(dpy, "UTF8_STRING", False), 8, PropModeReplace,
                  (const unsigned char *)path, (int)strlen(path));
  XFlush(dpy);
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSWindow *window;
  TestSpatialPath *sp;
  Display *wm;
  Window xid;

  [NSApplication sharedApplication];
  window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 200, 150)
                                       styleMask:NSTitledWindowMask
                                         backing:NSBackingStoreBuffered
                                           defer:NO];
  [window orderFront:nil];
  sp = [[TestSpatialPath alloc] initWithWindow:window path:@"/tmp"];
  sp->requests = [NSMutableArray new];
  /* Past the delay after which the object starts watching. */
  runFor(0.5, sp, 1);

  wm = XOpenDisplay(NULL);
  xid = (Window)[window windowRef];

  request(wm, xid, "/usr");
  runFor(0.3, sp, 1);
  PASS_EQUAL(sp->requests, [NSArray arrayWithObject:@"/usr"],
             "a request arrives as soon as the WM writes it");

  request(wm, xid, "/var");
  runFor(0.3, sp, 2);
  PASS_EQUAL(sp->requests, ([NSArray arrayWithObjects:@"/usr", @"/var", nil]),
             "a second request arrives too, and the first one only once");

  [sp invalidate];
  request(wm, xid, "/etc");
  runFor(0.3, sp, 3);
  PASS([sp->requests count] == 2, "no request arrives after invalidate");

  XCloseDisplay(wm);
  [sp->requests release];
  [sp release];
  [window close];
  [arp release];
  return 0;
}
