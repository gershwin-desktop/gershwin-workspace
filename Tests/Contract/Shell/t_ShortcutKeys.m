/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_ShortcutKeys.m - the Command-Shift shortcuts, and Command-K, pressed on
 * the real keyboard with xdotool (S-DESK-047).  A menu item whose key
 * equivalent is the lower-case letter is listed like any other and even
 * matches a synthetic event, but never a real press. */

#import "ShellHelpers.h"
#import "Testing.h"
#import "WTPExpect.h"
#import <Foundation/Foundation.h>

static NSDictionary *Viewer(WTPClient *c, NSNumber *number)
{
  for (NSDictionary *w in ShWindows(c)) {
    if ([[w objectForKey:WTPWindowNumber] isEqual:number]) {
      return w;
    }
  }
  return nil;
}

/* Names the user sees in a folder.  The application may also write hidden
 * bookkeeping files there (window layout and the like) at its own pace, so
 * counting every entry would measure that instead of the alias. */
static NSArray *Visible(NSString *dir)
{
  NSMutableArray *out = [NSMutableArray array];

  for (NSString *name in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:dir
                                                                             error:NULL]) {
    if (![name hasPrefix:@"."]) {
      [out addObject:name];
    }
  }
  return out;
}

static void Press(WTPClient *c, NSString *chord)
{
  ShX([@"key " stringByAppendingString:chord]);
  [NSThread sleepForTimeInterval:1.0];
  [c waitUntilIdle:10.0];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("shortcuts on the real keyboard")
  client = [WTPClient connectWithTimeout:30.0];
  if (client == nil) {
    SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
  }
  if ([ShX(@"getdisplaygeometry") length] == 0) {
    SKIP("xdotool cannot reach the display of the application")
  }
  [client waitUntilIdle:20.0];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *root = ShFixture(@"keys");
  ShWrite([root stringByAppendingPathComponent:@"a.txt"], @"a");

  Press(client, @"alt+n");
  NSArray *viewers = ShWindowsOfKind(client, WTPKindViewer);
  NSNumber *w = [[viewers lastObject] objectForKey:WTPWindowNumber];
  PASS(w != nil, "Command-N opens a folder window");

  NSString *home = [ShHome() stringByResolvingSymlinksInPath];
  /* The window goes to the place. */
  NSDictionary *places = @{
    @"alt+shift+h" : home,
    @"alt+shift+d" : [home stringByAppendingPathComponent:@"Desktop"],
    @"alt+shift+a" : @"/System/Applications",
    @"alt+shift+c" : @"/"
  };
  for (NSString *chord in [[places allKeys] sortedArrayUsingSelector:@selector(compare:)]) {
    [client.app openFolder:root newBrowser:NO];
    [client waitUntilIdle:10.0];
    NSNumber *here = [[client windowForPath:root] objectForKey:WTPWindowNumber];
    [client.app selectItems:@[] inWindow:here];
    [client waitUntilIdle:10.0];
    Press(client, chord);
    PASS_EQUAL([Viewer(client, here) objectForKey:WTPWindowPath], [places objectForKey:chord],
               "S-DESK-047 %s goes to its place", [chord UTF8String]);
    [client.app closeWindow:here];
    [client waitUntilIdle:10.0];
  }
  /* The applications keep the folder of network services in different
   * places; both windows carry its name. */
  Press(client, @"alt+shift+k");
  PASS([[ShWindowsOfKind(client, WTPKindViewer) valueForKey:WTPWindowTitle]
           containsObject:@"Network"],
       "S-DESK-047 Command-Shift-K shows the network");

  [client.app openFolder:root newBrowser:NO];
  [client waitUntilIdle:10.0];
  w = [[client windowForPath:root] objectForKey:WTPWindowNumber];
  [client.app selectItems:@[] inWindow:w];
  Press(client, @"alt+shift+n");
  NSString *made = [root stringByAppendingPathComponent:@"New Folder"];
  PASS([fm fileExistsAtPath:made], "S-DESK-047 Command-Shift-N makes a folder");
  Press(client, @"Escape");

  /* Redo: undo and redo an alias. */
  [client.app selectItems:@[ @"a.txt" ] inWindow:w];
  [client waitUntilIdle:10.0];
  NSUInteger before = [Visible(root) count];
  Press(client, @"alt+l");
  NSUInteger linked = [Visible(root) count];
  Press(client, @"alt+z");
  NSUInteger undone = [Visible(root) count];
  Press(client, @"alt+shift+z");
  NSUInteger redone = [Visible(root) count];
  PASS(linked == before + 1 && undone == before && redone == linked,
       "S-DESK-047 Command-Z undoes and Command-Shift-Z redoes (%d %d %d %d)", (int)before,
       (int)linked, (int)undone, (int)redone);

  /* Command-K asks for a server; it opens no folder window. */
  NSUInteger shown = [ShWindowsOfKind(client, WTPKindViewer) count];
  NSSet *before2 = [NSSet setWithArray:[ShWindows(client) valueForKey:WTPWindowNumber]];
  Press(client, @"alt+k");
  NSDictionary *asked = nil;
  for (NSDictionary *window in ShWindows(client)) {
    if (![before2 containsObject:[window objectForKey:WTPWindowNumber]] &&
        [[window objectForKey:WTPWindowKey] boolValue]) {
      asked = window;
    }
  }
  PASS(asked != nil && ![[asked objectForKey:WTPWindowKind] isEqual:WTPKindViewer] &&
           [ShWindowsOfKind(client, WTPKindViewer) count] == shown,
       "S-DESK-047 Command-K opens Connect to Server and no folder window");
  if (asked != nil) {
    Press(client, @"Escape");
  }
  ShCloseViewersUnder(client, root);
  [fm removeItemAtPath:root error:NULL];
  END_SET("shortcuts on the real keyboard")

  [pool release];
  return 0;
}
