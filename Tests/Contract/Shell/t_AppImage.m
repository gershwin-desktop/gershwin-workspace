/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_AppImage.m - an AppImage shows the icon it carries, as an application
 * does (S-LOOK-411), in the icon and the list view, with and without the
 * executable bit, and its kind reads "AppImage Application".  The icon is
 * found on the screen: the fixture's icon is pure magenta, which nothing
 * else in a window is.  The AppImages are written by the test (no squashfs
 * tools needed): a real program (xclock) with the AppImage magic and a
 * squashfs image behind it, so a double click on one with the executable
 * bit runs it.  A double click on one without the bit is answered sanely
 * (the application stays responsive and shows no folder for it); what it
 * offers then belongs to the opening tests. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "WTPExpect.h"
#import "ShellHelpers.h"
#import "AppImageFixture.h"
#include <sys/stat.h>

static int height;

/* The share of pure magenta pixels the screen shows in the icon frame of
 * item, from 0 to 1; -1 when there is no frame. */
static double MagentaShare(NSDictionary *item, NSString *tag)
{
  NSRect r = NSRectFromString([item objectForKey: WTPItemIconFrame]);
  NSString *shot = [NSTemporaryDirectory() stringByAppendingPathComponent:
                      [NSString stringWithFormat: @"wtp-appimage-%@-%d.png", tag, (int)getpid()]];
  NSString *keep = [[[NSProcessInfo processInfo] environment] objectForKey: @"CONTRACT_KEEP"];
  NSString *out;

  if (item == nil || NSWidth(r) < 4 || NSHeight(r) < 4)
    {
      return -1;
    }
  ShSh([NSString stringWithFormat: @"import -window root '%@'", shot], NULL);
  out = ShSh([NSString stringWithFormat:
      @"convert '%@' -crop %dx%d+%d+%d +repage -alpha off -fuzz 12%% -fill black +opaque '#ff00ff' "
      @"-fill white -opaque '#ff00ff' -colorspace Gray -format '%%[fx:mean]' info:",
      shot, (int)NSWidth(r), (int)NSHeight(r), (int)NSMinX(r), height - (int)NSMaxY(r)], NULL);
  if (keep != nil)
    {
      ShSh([NSString stringWithFormat: @"cp '%@' '%@/'", shot, keep], NULL);
    }
  [[NSFileManager defaultManager] removeItemAtPath: shot error: NULL];
  return [out length] > 0 ? [out doubleValue] : -1;
}

/* The share once the icon had time to arrive: the first sighting may show
 * the generic icon until the background read is done. */
static double MagentaShareWhenRead(WTPClient *client, NSNumber *window, NSString *name,
                                   NSString *tag)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: 10.0];
  double share;

  do
    {
      [client waitUntilIdle: 10.0];
      share = MagentaShare(ShItemNamed(client, window, name), tag);
      if (share > 0.25)
        {
          break;
        }
      [NSThread sleepForTimeInterval: 0.5];
    }
  while ([until timeIntervalSinceNow] > 0);
  return share;
}

static void DoubleClick(WTPClient *client, NSNumber *window, NSString *name)
{
  NSRect frame = NSRectFromString([ShItemNamed(client, window, name) objectForKey: WTPItemIconFrame]);

  [client.app mouse: [NSDictionary dictionaryWithObjectsAndKeys:
                         @"click", WTPMouseKind,
                         NSStringFromPoint(NSMakePoint(NSMidX(frame), NSMidY(frame))), WTPMousePoint,
                         [NSNumber numberWithInt: 2], WTPMouseClicks, nil]
           inWindow: window];
}

static BOOL WaitWindow(NSString *search, BOOL present, NSTimeInterval timeout)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: timeout];

  do
    {
      NSString *out = ShX([@"search --onlyvisible " stringByAppendingString: search]);

      if (([out length] > 0) == present)
        {
          return YES;
        }
      [NSThread sleepForTimeInterval: 0.2];
    }
  while ([deadline timeIntervalSinceNow] > 0);
  return NO;
}

/* The application's modal question, if one is up (the test protocol
 * answers inside a modal session); when gone is YES, waits instead for it
 * to go, and answers nil once it has.  A press on a button happens after
 * the answer to it is sent, so the panel goes a moment later. */
static NSNumber *ModalWindow(WTPClient *c, BOOL gone, NSTimeInterval timeout)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: timeout];
  NSNumber *found;

  do
    {
      NSArray *all = WTPPlain([c.app windows]);
      NSUInteger i;

      found = nil;
      for (i = 0; i < [all count] && found == nil; i++)
        {
          NSDictionary *d = [all objectAtIndex: i];

          if ([[d objectForKey: WTPWindowModal] boolValue])
            {
              found = [d objectForKey: WTPWindowNumber];
            }
        }
      if ((found == nil) == gone)
        {
          return found;
        }
      [NSThread sleepForTimeInterval: 0.2];
    }
  while ([deadline timeIntervalSinceNow] > 0);
  return found;
}

/* The numbers of the panels the application shows. */
static NSSet *PanelNumbers(WTPClient *c)
{
  NSArray *panels = ShWindowsOfKind(c, WTPKindPanel);
  NSMutableSet *out = [NSMutableSet set];
  NSUInteger i;

  for (i = 0; i < [panels count]; i++)
    {
      [out addObject: [[panels objectAtIndex: i] objectForKey: WTPWindowNumber]];
    }
  return out;
}

/* Closes the panels that were not up before the test (the old application
 * opens its View Options panel for a view option set through the protocol;
 * left open, it would change the menus later tests read), and answers
 * whether none is left. */
static BOOL ClosePanelsNotIn(WTPClient *c, NSSet *before)
{
  NSMutableSet *left = [NSMutableSet set];
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: 5.0];
  NSEnumerator *e;
  NSNumber *p;

  [left setSet: PanelNumbers(c)];
  [left minusSet: before];
  e = [left objectEnumerator];
  while ((p = [e nextObject]) != nil)
    {
      [c.app closeWindow: p];
    }
  [c waitUntilIdle: 10.0];
  do
    {
      [left setSet: PanelNumbers(c)];
      [left minusSet: before];
      if ([left count] == 0)
        {
          return YES;
        }
      [NSThread sleepForTimeInterval: 0.2];
    }
  while ([deadline timeIntervalSinceNow] > 0);
  return NO;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("S-LOOK-411 an AppImage shows its own icon")
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *root, *program, *tool, *bare, *kind;
    NSDictionary *tree, *w;
    NSData *image;
    NSNumber *n;
    double share;
    NSNumber *question;
    NSSet *panels;
    NSString *viewType;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];
    panels = PanelNumbers(client);
    height = [[[ShX(@"getdisplaygeometry") componentsSeparatedByString: @" "] lastObject] intValue];
    program = [ShSh(@"command -v xclock", NULL)
                 stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    tree = [NSDictionary dictionaryWithObjectsAndKeys:
              @"usr/share/icons/wtpai.png", @".DirIcon",
              [NSDictionary dictionaryWithObject:
                 [NSDictionary dictionaryWithObject:
                    [NSDictionary dictionaryWithObject: AIFSolidPNG(256, 255, 0, 255, 255)
                                                forKey: @"wtpai.png"]
                                             forKey: @"icons"]
                                          forKey: @"share"], @"usr",
              [@"[Desktop Entry]\nType=Application\nName=wtpai\nIcon=wtpai\nExec=wtpai\n"
                 dataUsingEncoding: NSUTF8StringEncoding], @"wtpai.desktop",
              nil];
    image = [program length] > 0 ? AIFAppImageOfProgram(program, AIFSquashFS(tree, YES)) : nil;
    if (image == nil)
      {
        SKIP("no xclock to carry the AppImage")
      }
    root = ShFixture(@"appimage");
    tool = [root stringByAppendingPathComponent: @"wtpai-tool.AppImage"];
    bare = [root stringByAppendingPathComponent: @"wtpai-bare.AppImage"];
    [image writeToFile: tool atomically: NO];
    [image writeToFile: bare atomically: NO];
    chmod([tool fileSystemRepresentation], 0755);
    chmod([bare fileSystemRepresentation], 0644);

    [client.app openFolder: root newBrowser: YES];
    [client waitUntilIdle: 10.0];
    w = ShViewerFor(client, root, 5.0);
    n = [w objectForKey: WTPWindowNumber];
    viewType = [w objectForKey: WTPWindowViewType];
    [client.app setViewType: WTPViewTypeIcon ofWindow: n];
    [client.app selectItems: [NSArray array] inWindow: n];
    [client waitUntilIdle: 10.0];

    share = MagentaShareWhenRead(client, n, @"wtpai-tool.AppImage", @"icon-tool");
    /* The old application reads the icon with an outside tool that a
     * system may lack, so for it these are hopes. */
    WTP_PASS_FIXED(share > 0.25, "S-LOOK-411",
                   "the icon view shows the AppImage's own icon (%.2f of the icon is its colour)",
                   share);
    share = MagentaShareWhenRead(client, n, @"wtpai-bare.AppImage", @"icon-bare");
    WTP_PASS_FIXED(share > 0.25, "S-LOOK-411",
                   "without the executable bit it shows its icon too (%.2f)", share);

    [client.app setViewType: WTPViewTypeList ofWindow: n];
    [client waitUntilIdle: 10.0];
    [client.app setViewOption: @"listColumns" toValue: [NSArray arrayWithObject: @"kind"] ofWindow: n];
    [client waitUntilIdle: 10.0];
    share = MagentaShareWhenRead(client, n, @"wtpai-tool.AppImage", @"list-tool");
    WTP_PASS_FIXED(share > 0.25, "S-LOOK-411",
                   "the list view shows the AppImage's own icon (%.2f; icon at %s)", share,
                   [[[ShItemNamed(client, n, @"wtpai-tool.AppImage") objectForKey: WTPItemIconFrame]
                      description] UTF8String]);
    kind = [[ShItemNamed(client, n, @"wtpai-tool.AppImage") objectForKey: WTPItemCells]
             objectForKey: @"kind"];
    WTP_PASS_FIXED([kind isEqual: @"AppImage Application"], "S-LOOK-411",
                   "its kind is AppImage Application (%s)", [[kind description] UTF8String]);
    kind = [[ShItemNamed(client, n, @"wtpai-bare.AppImage") objectForKey: WTPItemCells]
             objectForKey: @"kind"];
    WTP_PASS_FIXED([kind isEqual: @"AppImage Application"], "S-LOOK-411",
                   "and without the executable bit as well (%s)", [[kind description] UTF8String]);

    [client.app setViewType: WTPViewTypeColumn ofWindow: n];
    [client waitUntilIdle: 10.0];
    share = MagentaShareWhenRead(client, n, @"wtpai-tool.AppImage", @"column-tool");
    WTP_PASS_FIXED(share > 0.25, "S-LOOK-411",
                   "the column view shows the AppImage's own icon (%.2f; icon at %s)", share,
                   [[[ShItemNamed(client, n, @"wtpai-tool.AppImage") objectForKey: WTPItemIconFrame]
                      description] UTF8String]);
    [client.app setViewType: WTPViewTypeFlow ofWindow: n];
    [client waitUntilIdle: 10.0];
    [client.app selectItems: [NSArray arrayWithObject: @"wtpai-tool.AppImage"] inWindow: n];
    [client waitUntilIdle: 10.0];
    [NSThread sleepForTimeInterval: 1.0];
    share = MagentaShareWhenRead(client, n, @"wtpai-tool.AppImage", @"flow-tool");
    WTP_PASS_FIXED(share > 0.25, "S-LOOK-411",
                   "Item Flow shows the AppImage's own icon (%.2f; icon at %s)", share,
                   [[[ShItemNamed(client, n, @"wtpai-tool.AppImage") objectForKey: WTPItemIconFrame]
                      description] UTF8String]);

    /* On the desktop as well. */
    {
      NSString *desk = [ShHome() stringByAppendingPathComponent: @"Desktop/wtpai-desk.AppImage"];
      NSArray *desks = ShWindowsOfKind(client, WTPKindDesktop);
      NSNumber *dn = [desks count] > 0 ? [[desks objectAtIndex: 0] objectForKey: WTPWindowNumber] : nil;
      NSDate *until = [NSDate dateWithTimeIntervalSinceNow: 10.0];

      [fm createDirectoryAtPath: [desk stringByDeletingLastPathComponent]
          withIntermediateDirectories: YES attributes: nil error: NULL];
      [image writeToFile: desk atomically: NO];
      chmod([desk fileSystemRepresentation], 0755);
      [client.app closeWindow: n];
      [client waitUntilIdle: 10.0];
      while (dn != nil && ShItemNamed(client, dn, @"wtpai-desk.AppImage") == nil
             && [until timeIntervalSinceNow] > 0)
        {
          [NSThread sleepForTimeInterval: 0.3];
        }
      share = dn != nil ? MagentaShareWhenRead(client, dn, @"wtpai-desk.AppImage", @"desk") : -1;
      WTP_PASS_FIXED(share > 0.25, "S-LOOK-411",
                     "the desktop shows the AppImage's own icon (%.2f)", share);
      [fm removeItemAtPath: desk error: NULL];
      [client.app openFolder: root newBrowser: YES];
      [client waitUntilIdle: 10.0];
      n = [ShViewerFor(client, root, 5.0) objectForKey: WTPWindowNumber];
    }

    /* Opening: with the bit the program runs, as any program does. */
    [client.app setViewType: WTPViewTypeIcon ofWindow: n];
    [client waitUntilIdle: 10.0];
    DoubleClick(client, n, @"wtpai-tool.AppImage");
    PASS(WaitWindow(@"--classname wtpai-tool", YES, 15.0),
         "a double click on an AppImage with the executable bit runs it")
    ShSh(@"pkill -u $(id -u) -f 'wtpai-tool[.]AppImage'", NULL);
    WaitWindow(@"--classname wtpai-tool", NO, 10.0);

    /* Without the bit: an answer, not a hang, and no folder of it. */
    [client waitUntilIdle: 10.0];
    ShSetReplyTimeout(client, 8.0);
    NS_DURING
      DoubleClick(client, n, @"wtpai-bare.AppImage");
    NS_HANDLER
      /* a reply held up by a question the application asks: checked below */
    NS_ENDHANDLER
    [NSThread sleepForTimeInterval: 2.0];
    ShSetReplyTimeout(client, 60.0);
    PASS(ShViewerFor(client, bare, 1.0) == nil,
         "a double click on an AppImage without the executable bit opens no folder of it")
    /* Either application may ask about the file; a question left open
     * would hold the application for every later test, so it is answered
     * with Cancel. */
    question = ModalWindow(client, NO, 3.0);
    if (question != nil)
      {
        NS_DURING
          [client.app pressButton: @"Cancel" inWindow: question];
        NS_HANDLER
        NS_ENDHANDLER
      }
    PASS(ModalWindow(client, YES, 10.0) == nil, "a question about it is answered and closes (%s)",
         question != nil ? "asked" : "none");
    PASS([client waitUntilIdle: 20.0] && [fm fileExistsAtPath: bare],
         "the application still answers after it and the file is still there")
    ShSh(@"pkill -u $(id -u) -f 'wtpai-bare[.]AppImage'", NULL);

    /* The view the folder window had at first, so a view this test chose
     * is not what the next window starts with. */
    if (viewType != nil)
      {
        [client.app setViewType: viewType ofWindow: n];
        [client waitUntilIdle: 10.0];
      }
    ShCloseViewersUnder(client, root);
    PASS(ClosePanelsNotIn(client, panels), "the panels the test opened are closed again")
    [fm removeItemAtPath: root error: NULL];
  END_SET("S-LOOK-411 an AppImage shows its own icon")

  [pool release];
  return 0;
}
