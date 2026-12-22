/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_ParityMenus.m - which menu items are on offer, as the old application
 * answers them: the application and window commands with a folder window
 * key (S-DESK-047a), Workspace Help, Paste only with something to paste,
 * Open as Folder and Print for a selected folder or application, the
 * commands the Trash does not offer (S-VIEW-306), Recent Folders naming the
 * root, Look Inside in the context menu of a disk on the Desktop and Open as
 * Folder for it. */

#import "ShellHelpers.h"
#import "Testing.h"
#import "WTPExpect.h"
#import <AppKit/AppKit.h>
#import <Foundation/Foundation.h>

static BOOL Enabled(WTPClient *c, NSString *path)
{
  return [[[ShMenuItem(c, path) objectForKey:WTPMenuEnabled] description] boolValue];
}

/* The context menu at the middle of the named item, or of empty space when
 * name is nil, as title -> enabled. */
static NSDictionary *Context(WTPClient *c, NSNumber *win, NSString *name, NSString *spot)
{
  NSString *where = spot;
  NSMutableDictionary *result = [NSMutableDictionary dictionary];
  NSArray *items;
  NSUInteger i;

  if (name != nil) {
    NSRect r = NSRectFromString([ShItemNamed(c, win, name) objectForKey:WTPItemFrame]);

    where = NSStringFromPoint(NSMakePoint(NSMidX(r), NSMidY(r)));
  }
  items = ShPlain([c.app contextMenuItemsAtPoint:where inWindow:win]);
  for (i = 0; i < [items count]; i++) {
    NSDictionary *d = [items objectAtIndex:i];

    [result setObject:[d objectForKey:WTPMenuEnabled] forKey:[d objectForKey:WTPMenuTitle]];
  }
  return result;
}

static BOOL On(NSDictionary *context, NSString *title)
{
  return [[context objectForKey:title] boolValue];
}

static void Select(WTPClient *c, NSNumber *win, NSString *name)
{
  [c.app selectItems:name != nil ? [NSArray arrayWithObject:name] : [NSArray array] inWindow:win];
  [c waitUntilIdle:10.0];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("parity menus")
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *root;
  NSString *trash = [ShHome() stringByAppendingPathComponent:@".Trash"];
  NSNumber *n, *tn;
  NSArray *recents;
  NSString *empty;
  NSUInteger i;
  BOOL listed = NO;

  client = [WTPClient connectWithTimeout:3.0];
  if (client == nil) {
    SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
  }
  [client waitUntilIdle:20.0];
  root = ShFixture(@"parity");
  ShWrite([root stringByAppendingPathComponent:@"f.txt"], @"12345678");
  [fm createDirectoryAtPath:[root stringByAppendingPathComponent:@"dir"]
      withIntermediateDirectories:YES
                       attributes:nil
                            error:NULL];
  [fm createDirectoryAtPath:[root stringByAppendingPathComponent:@"X.app"]
      withIntermediateDirectories:YES
                       attributes:nil
                            error:NULL];
  [client.app openFolder:root newBrowser:YES];
  [client waitUntilIdle:10.0];
  n = [ShViewerFor(client, root, 5.0) objectForKey:WTPWindowNumber];
  Select(client, n, nil);

  /* Application and window commands, with a folder window key. */
  PASS(Enabled(client, @"Workspace > Hide Workspace") &&
           Enabled(client, @"Workspace > Hide Others") && Enabled(client, @"Workspace > Show All"),
       "S-DESK-047a Hide, Hide Others and Show All are on offer with a folder window key")
  PASS(Enabled(client, @"Window > Minimize") && Enabled(client, @"Window > Zoom") &&
           Enabled(client, @"Window > Bring All to Front"),
       "S-DESK-047a Minimize, Zoom and Bring All to Front are on offer with a folder window key")
  {
    NSArray *window = ShMenu(client, @"Window");

    for (i = 0; i < [window count]; i++) {
      NSDictionary *it = [window objectAtIndex:i];

      if ([[it objectForKey:WTPMenuTitle] isEqual:[root lastPathComponent]]) {
        listed = [[[it objectForKey:WTPMenuEnabled] description] boolValue];
      }
    }
    PASS(listed, "S-DESK-047a the folder window's entry in the Window menu is on offer")
  }
  PASS(Enabled(client, @"Help > Workspace Help"), "S-DESK-047a Workspace Help is on offer")

  /* Paste waits for something cut or copied.  The pasteboard is shared with
   * every earlier test, so it is cleared from here first. */
  [[NSPasteboard generalPasteboard] declareTypes:[NSArray arrayWithObject:NSStringPboardType]
                                           owner:nil];
  [[NSPasteboard generalPasteboard] setString:@"nothing to paste" forType:NSStringPboardType];
  [NSThread sleepForTimeInterval:0.5];
  PASS(!Enabled(client, @"Edit > Paste"), "S-DESK-047a Paste is dimmed with nothing to paste")
  {
    NSString *middle = NSStringFromPoint(NSMakePoint(400, 300));
    NSDictionary *bg = Context(client, n, nil, middle);

    PASS([bg objectForKey:@"Paste"] != nil || [bg count] > 0, "the empty-space menu opens (%s)",
         WTPStr([bg description]))
    PASS(![[bg objectForKey:@"Paste"] boolValue], "S-DESK-047a and so is its Paste item")
    Select(client, n, @"f.txt");
    [client.app performMenuItem:@"Edit > Copy"];
    [client waitUntilIdle:10.0];
    Select(client, n, nil);
    PASS(Enabled(client, @"Edit > Paste"), "S-DESK-047a Paste is on offer once something is copied")
    bg = Context(client, n, nil, middle);
    PASS([[bg objectForKey:@"Paste"] boolValue], "S-DESK-047a and so is its Paste item")
  }

  /* Open as Folder and Print. */
  Select(client, n, @"dir");
  PASS(Enabled(client, @"File > Open as Folder") && Enabled(client, @"File > Print"),
       "Open as Folder and Print are on offer for a selected folder")
  Select(client, n, @"X.app");
  PASS(Enabled(client, @"File > Open as Folder") && Enabled(client, @"File > Print"),
       "Open as Folder and Print are on offer for a selected application")
  Select(client, n, @"f.txt");
  PASS(!Enabled(client, @"File > Open as Folder") && Enabled(client, @"File > Print"),
       "Open as Folder waits for a folder; Print is on offer for a file")

  /* The Trash. */
  ShWrite([trash stringByAppendingPathComponent:@"g.txt"], @"g");
  [fm createDirectoryAtPath:[trash stringByAppendingPathComponent:@"tdir"]
      withIntermediateDirectories:YES
                       attributes:nil
                            error:NULL];
  [client.app openFolder:trash newBrowser:YES];
  [client waitUntilIdle:10.0];
  [NSThread sleepForTimeInterval:1.0];
  tn = [ShViewerFor(client, trash, 5.0) objectForKey:WTPWindowNumber];
  Select(client, tn, @"g.txt");
  PASS(!Enabled(client, @"File > Open") && !Enabled(client, @"File > Duplicate") &&
           !Enabled(client, @"File > Make Alias") && !Enabled(client, @"File > New Folder"),
       "S-VIEW-306 Open, Duplicate, Make Alias and New Folder are dimmed in the Trash")
  PASS(Enabled(client, @"Edit > Cut") && Enabled(client, @"Edit > Copy"),
       "S-VIEW-306 Cut and Copy are on offer in the Trash")
  {
    NSDictionary *ctx = Context(client, tn, @"g.txt", nil);

    PASS([ctx objectForKey:@"Open"] != nil && !On(ctx, @"Open") && !On(ctx, @"Duplicate") &&
             !On(ctx, @"Make Alias"),
         "S-VIEW-306 and in the context menu of an item there (%s)", WTPStr([ctx description]))
  }
  Select(client, tn, @"tdir");
  PASS(Enabled(client, @"File > Open as Folder"),
       "S-VIEW-306 Open as Folder is on offer for a folder in the Trash")
  Select(client, tn, nil);
  empty = ShSh([NSString stringWithFormat:@"ls -A '%@'", trash], NULL);
  PASS([WTPClient succeeded:[client.app pressButton:@"Empty" inWindow:tn]],
       "S-VIEW-306 the Trash window has an Empty button (%s)", WTPStr(empty))
  [client waitUntilIdle:10.0];
  [NSThread sleepForTimeInterval:1.0];
  {
    NSArray *panels = ShWindowsOfKind(client, WTPKindPanel);
    BOOL asked = NO;

    for (i = 0; i < [panels count]; i++) {
      NSDictionary *p = [panels objectAtIndex:i];

      if ([[p objectForKey:WTPWindowModal] boolValue]) {
        asked = YES;
        [client.app pressButton:@"Cancel" inWindow:[p objectForKey:WTPWindowNumber]];
      }
    }
    PASS(asked, "S-VIEW-306 and it asks before emptying the Trash")
  }
  [NSThread sleepForTimeInterval:1.0];
  [client waitUntilIdle:10.0];
  PASS([fm fileExistsAtPath:[trash stringByAppendingPathComponent:@"g.txt"]],
       "S-VIEW-306 Cancel leaves the Trash as it was")
  [client.app closeWindow:tn];
  [fm removeItemAtPath:[trash stringByAppendingPathComponent:@"g.txt"] error:NULL];
  [fm removeItemAtPath:[trash stringByAppendingPathComponent:@"tdir"] error:NULL];

  /* Recent Folders names the root as the System Disk. */
  [client.app openFolder:@"/" newBrowser:YES];
  [client waitUntilIdle:10.0];
  recents = ShMenu(client, @"Go > Recent Folders");
  listed = NO;
  for (i = 0; i < [recents count]; i++) {
    if ([[[recents objectAtIndex:i] objectForKey:WTPMenuTitle] isEqual:@"System Disk"]) {
      listed = YES;
    }
  }
  PASS(listed, "S-DESK-047a Recent Folders names the root \"System Disk\" (%s)",
       WTPStr([[recents valueForKey:WTPMenuTitle] description]))

  /* A disk on the Desktop: Look Inside in its context menu, with no folder
   * window in the way. */
  {
    NSArray *viewers = ShWindowsOfKind(client, WTPKindViewer);
    NSNumber *dn =
        [[ShWindowsOfKind(client, WTPKindDesktop) objectAtIndex:0] objectForKey:WTPWindowNumber];
    NSDictionary *ctx;

    for (i = 0; i < [viewers count]; i++) {
      [client.app closeWindow:[[viewers objectAtIndex:i] objectForKey:WTPWindowNumber]];
    }
    [client waitUntilIdle:10.0];
    ctx = Context(client, dn, @"System Disk", nil);
    PASS([ctx objectForKey:@"Look Inside"] != nil && On(ctx, @"Look Inside"),
         "Look Inside is on offer in the context menu of a disk (%s)", WTPStr([ctx description]))
  }
  /* With the Desktop key, Open as Folder takes a disk, not a file. */
  {
    NSNumber *dn =
        [[ShWindowsOfKind(client, WTPKindDesktop) objectAtIndex:0] objectForKey:WTPWindowNumber];

    ShSh(
        [NSString stringWithFormat:@"DISPLAY=%@; export DISPLAY; xdotool mousemove 300 300 click 1",
                                   ShDisplay()],
        NULL);
    [NSThread sleepForTimeInterval:1.0];
    Select(client, dn, @"System Disk");
    PASS(Enabled(client, @"File > Open as Folder"),
         "Open as Folder is on offer for a selected disk on the Desktop")
    Select(client, dn, nil);
  }
  [fm removeItemAtPath:root error:NULL];
  END_SET("parity menus")
  [pool release];
  return 0;
}
