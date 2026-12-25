/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_PanelPlace.m - where the small command dialogs open (near the top of the
 * screen, centered, like Run) and that Escape leaves an Info window alone.
 * The dialogs are modal and do not answer the test protocol, so they are
 * looked at from the X side (S-DESK-048, S-NET-201, S-INSP-006). */

#import "ShellHelpers.h"
#import "Testing.h"
#import "WTPExpect.h"
#import <Foundation/Foundation.h>

/* The application's visible windows. */
static NSArray *XWindows(void)
{
  NSString *out = ShX([NSString stringWithFormat:@"search --onlyvisible --pid %@", ShAppPid()]);
  NSMutableArray *ids = [NSMutableArray array];
  for (NSString *line in [out componentsSeparatedByString:@"\n"]) {
    if ([line length] > 0) {
      [ids addObject:line];
    }
  }
  return ids;
}

/* The geometry of window wid in root coordinates. */
static NSRect XRect(NSString *wid)
{
  NSString *geometry = ShX([NSString stringWithFormat:@"getwindowgeometry --shell %@", wid]);
  NSMutableDictionary *values = [NSMutableDictionary dictionary];
  for (NSString *line in [geometry componentsSeparatedByString:@"\n"]) {
    NSArray *pair = [line componentsSeparatedByString:@"="];
    if ([pair count] == 2) {
      [values setObject:[pair objectAtIndex:1] forKey:[pair objectAtIndex:0]];
    }
  }
  return NSMakeRect([[values objectForKey:@"X"] intValue], [[values objectForKey:@"Y"] intValue],
                    [[values objectForKey:@"WIDTH"] intValue],
                    [[values objectForKey:@"HEIGHT"] intValue]);
}

/* Waits for a small window that is not in before (a command may also open a
 * folder window); answers its id or nil. */
static NSString *XNewWindow(NSArray *before)
{
  int tries;
  for (tries = 0; tries < 50; tries++) {
    for (NSString *wid in XWindows()) {
      if (![before containsObject:wid] && NSWidth(XRect(wid)) <= 520 &&
          NSHeight(XRect(wid)) <= 420) {
        [NSThread sleepForTimeInterval:0.7];
        return wid;
      }
    }
    [NSThread sleepForTimeInterval:0.1];
  }
  return nil;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("Shell: panel placement")
  NSString *root;
  NSString *screenText;
  CGFloat screenWidth;
  NSDictionary *w;
  NSUInteger i;
  struct {
    NSString *key;
    NSString *title;
    const char *spec;
  } dialogs[] = { { @"alt+shift+g", @"Go to Folder", "S-DESK-048" },
                  { nil, @"Connect to Server", "S-NET-201" } };

  client = [WTPClient connectWithTimeout:3.0];
  if (client == nil) {
    SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
  }
  screenText = [ShX(@"getdisplaygeometry")
      stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
  if ([screenText length] == 0) {
    SKIP("xdotool cannot reach the display of the application")
  }
  screenWidth = [[[screenText componentsSeparatedByString:@" "] firstObject] floatValue];
  [client waitUntilIdle:20.0];
  root = ShFixture(@"panelplace");
  ShWrite([root stringByAppendingPathComponent:@"a.txt"], @"x");
  [client.app openFolder:root newBrowser:YES];
  [client waitUntilIdle:10.0];
  w = ShViewerFor(client, root, 5.0);
  PASS(w != nil, "a viewer is open")

  for (i = 0; i < 2; i++) {
    NSArray *before = XWindows();
    if (dialogs[i].key != nil) {
      ShX([NSString stringWithFormat:@"key %@", dialogs[i].key]);
    }
    else {
      /* The application does not answer while its dialog is modal. */
      ShSetReplyTimeout(client, 2.0);
      NS_DURING
      [client.app performMenuItem:@"Go > Connect to Server..."];
      NS_HANDLER
      NS_ENDHANDLER
      ShSetReplyTimeout(client, 30.0);
    }
    NSString *wid = XNewWindow(before);
    NSRect r = wid != nil ? XRect(wid) : NSZeroRect;
    PASS(wid != nil && NSMinY(r) <= 110 && fabs(NSMidX(r) - screenWidth / 2) <= 3,
         "%s %s opens near the top, centered (%s)", dialogs[i].spec, WTPStr(dialogs[i].title),
         WTPStr(NSStringFromRect(r)))
    ShX(@"key Escape");
    [NSThread sleepForTimeInterval:1.0];
    [client waitUntilIdle:10.0];
  }

  /* S-INSP-006: Escape does not close an Info window. */
  [client.app selectItems:@[ @"a.txt" ] inWindow:[w objectForKey:WTPWindowNumber]];
  {
    NSArray *before = XWindows();
    ShX(@"key alt+i");
    NSString *wid = XNewWindow(before);
    [client waitUntilIdle:10.0];
    PASS(wid != nil, "an Info window opens")
    [NSThread sleepForTimeInterval:1.0];
    ShX(@"key Escape");
    [NSThread sleepForTimeInterval:1.5];
    PASS([XWindows() containsObject:wid], "S-INSP-006 Escape leaves the Info window open")
    for (NSDictionary *panel in ShWindowsOfKind(client, WTPKindPanel)) {
      [client.app closeWindow:[panel objectForKey:WTPWindowNumber]];
    }
  }
  /* S-PREF-001: the Preferences window shows whole, between the menu bar and
   * the Dock's tiles, wherever its place was remembered. */
  {
    NSDictionary *prefs = nil;
    CGFloat dockTop = 0;
    int tries;
    [client.app performMenuItem:@"Workspace > Preferences..."];
    for (tries = 0; tries < 50 && prefs == nil; tries++) {
      [client waitUntilIdle:5.0];
      for (NSDictionary *window in WTPPlain([client.app windows])) {
        if ([[window objectForKey:WTPWindowTitle] isEqual:@"Workspace Preferences"]) {
          prefs = window;
        }
      }
      if (prefs == nil) {
        [NSThread sleepForTimeInterval:0.1];
      }
    }
    for (NSDictionary *tile in WTPPlain([client.app dockTiles])) {
      dockTop = MAX(dockTop, NSMaxY(NSRectFromString([tile objectForKey:WTPTileFrame])));
    }
    NSRect frame = prefs != nil ? NSRectFromString([prefs objectForKey:WTPWindowFrame]) : NSZeroRect;
    double screenHeight = [[[[ShX(@"getdisplaygeometry")
        stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]]
        componentsSeparatedByString:@" "] lastObject] doubleValue];
    PASS(prefs != nil && screenHeight > 0 && NSMaxY(frame) <= screenHeight - 22 + 1,
         "S-PREF-001 the Preferences window's top is under the menu bar (%s, screen %g tall)",
         WTPStr(NSStringFromRect(frame)), screenHeight)
    PASS(prefs != nil && NSMinY(frame) >= dockTop - 1,
         "S-PREF-001 its bottom clears the Dock's tiles (%s, tiles up to %g)",
         WTPStr(NSStringFromRect(frame)), dockTop)
    if (prefs != nil) {
      [client.app closeWindow:[prefs objectForKey:WTPWindowNumber]];
    }
  }
  ShCloseViewersUnder(client, root);
  [[NSFileManager defaultManager] removeItemAtPath:root error:NULL];
  END_SET("Shell: panel placement")
  [pool release];
  return 0;
}
