/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_Administrator.m - an operation on an item the user may not change asks
 * whether to go on as an administrator before anything moves, and Cancel
 * leaves everything where it was (S-OPS-012).  The same question comes for
 * a drop on such a folder and for New Folder, Paste and Make Alias in it,
 * which stay on offer.  Only the last set answers Authenticate, and only
 * where the account may become the administrator through the elevation
 * tool with the password prompt the application has (SUDO_ASKPASS, which
 * CI can point at a test prompt): then the drop of a desktop file on such
 * a folder moves it there, and both views show the result; and Locked in
 * an Info window, which Linux lets only the administrator set, locks the
 * item (S-INSP-205). */

#import "../Shell/ShellHelpers.h"
#import "ItemsSupport.h"
#import "Testing.h"
#import "WTPClient.h"
#import "WTPExpect.h"
#import <Foundation/Foundation.h>
#include <sys/stat.h>

static NSNumber *AModal(WTPClient *c, NSTimeInterval timeout)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: timeout];

  do
    {
      NSArray *all = [NSArray arrayWithArray: [c.app windows]];
      NSUInteger i;

      for (i = 0; i < [all count]; i++)
        {
          NSDictionary *d = [NSDictionary dictionaryWithDictionary: [all objectAtIndex: i]];

          if ([[d objectForKey: WTPWindowModal] boolValue])
            {
              return [d objectForKey: WTPWindowNumber];
            }
        }
      [NSThread sleepForTimeInterval: 0.2];
    }
  while ([deadline timeIntervalSinceNow] > 0);
  return nil;
}

/* Waits for the question and cancels it; NO when none came. */
static BOOL CancelQuestion(WTPClient *c)
{
  NSNumber *modal = AModal(c, 5.0);
  BOOL cancelled;

  if (modal == nil) {
    return NO;
  }
  cancelled = [WTPClient succeeded:[c.app pressButton:@"Cancel" inWindow:modal]];
  if (!cancelled) {
    [c.app pressButton:@"OK" inWindow:modal];
  }
  [c waitUntilIdle:20.0];
  [NSThread sleepForTimeInterval:1.0];
  return cancelled;
}

/* A command that may raise a question answers late. */
static void Guarded(WTPClient *c, void (^command)(void))
{
  [[(NSDistantObject *)c.app connectionForProxy] setReplyTimeout:4.0];
  NS_DURING
  command();
  NS_HANDLER
  NS_ENDHANDLER
  [[(NSDistantObject *)c.app connectionForProxy] setReplyTimeout:60.0];
}

static BOOL MenuEnabled(WTPClient *c, NSString *menu, NSString *title)
{
  NSArray *items = [NSArray arrayWithArray:[c.app menuItemsUnder:menu]];
  NSUInteger i;

  for (i = 0; i < [items count]; i++) {
    NSDictionary *d = [NSDictionary dictionaryWithDictionary:[items objectAtIndex:i]];

    if ([[d objectForKey:WTPMenuTitle] isEqual:title]) {
      return [[d objectForKey:WTPMenuEnabled] boolValue];
    }
  }
  return NO;
}

/* A drag with the real pointer, from one icon onto another (screen
 * coordinates of the protocol have y up). */
static void PointerDrag(NSString *from, NSString *to, int height)
{
  NSRect a = NSRectFromString(from);
  NSRect b = NSRectFromString(to);
  int x1 = NSMidX(a), y1 = height - NSMidY(a);
  int x2 = NSMidX(b), y2 = height - NSMidY(b);
  int i;

  ShX([NSString stringWithFormat:@"mousemove %d %d mousedown 1", x1, y1]);
  [NSThread sleepForTimeInterval:0.3];
  for (i = 1; i <= 10; i++) {
    ShX([NSString
        stringWithFormat:@"mousemove %d %d", x1 + (x2 - x1) * i / 10, y1 + (y2 - y1) * i / 10]);
    [NSThread sleepForTimeInterval:0.05];
  }
  [NSThread sleepForTimeInterval:0.3];
  ShX(@"mouseup 1");
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;
  NSFileManager *fm = [NSFileManager defaultManager];

  START_SET("Items: an item the user may not change")
    NSString *root, *locked, *item, *trash;
    NSNumber *w, *modal;
    BOOL cancelled = NO;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    if (geteuid() == 0)
      {
        SKIP("permissions do not bind root")
      }
    [client waitUntilIdle: 20.0];
    root = ItemsTempRoot(@"admin");
    locked = [root stringByAppendingPathComponent: @"locked"];
    item = [locked stringByAppendingPathComponent: @"kept.txt"];
    trash = [[NSHomeDirectory() stringByAppendingPathComponent: @".Trash"]
               stringByAppendingPathComponent: @"kept.txt"];
    [fm removeItemAtPath: trash error: NULL];
    [fm createDirectoryAtPath: locked withIntermediateDirectories: YES attributes: nil error: NULL];
    ItemsWrite(item, @"k");
    /* The folder cannot lose its item: Move to Trash needs more rights. */
    chmod([locked fileSystemRepresentation], 0555);
    w = ItemsOpen(client, locked);
    [client.app selectItems: [NSArray arrayWithObject: @"kept.txt"] inWindow: w];
    [client waitUntilIdle: 20.0];
    [[(NSDistantObject *)client.app connectionForProxy] setReplyTimeout: 4.0];
    NS_DURING
      [client.app performMenuItem: @"File > Move to Trash"];
    NS_HANDLER
    NS_ENDHANDLER
    [[(NSDistantObject *)client.app connectionForProxy] setReplyTimeout: 60.0];

    modal = AModal(client, 5.0);
    if (modal != nil)
      {
        cancelled = [WTPClient succeeded: [client.app pressButton: @"Cancel" inWindow: modal]];
        if (!cancelled)
          {
            [client.app pressButton: @"OK" inWindow: modal];
          }
      }
    WTP_PASS_FIXED(cancelled, "S-OPS-012",
                   "Move to Trash of an item the user may not change asks to authenticate, with Cancel");
    [client waitUntilIdle: 20.0];
    [NSThread sleepForTimeInterval: 1.0];
    PASS([fm fileExistsAtPath: item] && ![fm fileExistsAtPath: trash],
         "S-OPS-012 after Cancel the item stays where it was and nothing reaches the Trash")
    modal = AModal(client, 1.0);
    WTP_PASS_FIXED(modal == nil, "S-OPS-012", "Cancel ends the operation without an error message");
    if (modal != nil)
      {
        [client.app pressButton: @"OK" inWindow: modal];
      }

    ItemsClose(client, w);
    chmod([locked fileSystemRepresentation], 0755);
    [fm removeItemAtPath: root error: NULL];
  END_SET("Items: an item the user may not change")

  START_SET("Items: a drop on a folder the user may not change")
  NSString *desk = [ShHome() stringByAppendingPathComponent:@"Desktop"];
  NSString *locked = [desk stringByAppendingPathComponent:@"wtp-locked"];
  NSString *file = [desk stringByAppendingPathComponent:@"wtp-dropme.txt"];
  NSString *geometry;
  NSNumber *dn;
  NSArray *desks;
  int height;

  client = [WTPClient connectWithTimeout:3.0];
  if (client == nil || geteuid() == 0) {
    SKIP("no application, or permissions do not bind root")
  }
  geometry = [ShX(@"getdisplaygeometry")
      stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
  if ([geometry length] == 0) {
    SKIP("xdotool cannot reach the display of the application")
  }
  height = [[[geometry componentsSeparatedByString:@" "] lastObject] intValue];
  [fm createDirectoryAtPath:locked withIntermediateDirectories:YES attributes:nil error:NULL];
  ShWrite(file, @"d");
  chmod([locked fileSystemRepresentation], 0555);
  [NSThread sleepForTimeInterval:1.5];
  [client waitUntilIdle:20.0];
  desks = ShWindowsOfKind(client, WTPKindDesktop);
  dn = [desks count] > 0 ? [[desks objectAtIndex:0] objectForKey:WTPWindowNumber] : nil;
  PASS(dn != nil && ShItemNamed(client, dn, @"wtp-locked") != nil &&
           ShItemNamed(client, dn, @"wtp-dropme.txt") != nil,
       "the desktop shows the file and the locked folder")
  if (dn != nil) {
    PointerDrag([ShItemNamed(client, dn, @"wtp-dropme.txt") objectForKey:WTPItemIconFrame],
                [ShItemNamed(client, dn, @"wtp-locked") objectForKey:WTPItemIconFrame], height);
  }
  PASS(CancelQuestion(client),
       "S-OPS-012 a drop on a folder the user may not change asks to authenticate")
  PASS([fm fileExistsAtPath:file] &&
           ![fm fileExistsAtPath:[locked stringByAppendingPathComponent:@"wtp-dropme.txt"]],
       "S-OPS-012 and after Cancel the file stays on the desktop")
  chmod([locked fileSystemRepresentation], 0755);
  [fm removeItemAtPath:locked error:NULL];
  [fm removeItemAtPath:file error:NULL];
  END_SET("Items: a drop on a folder the user may not change")

  START_SET("Items: New Folder, Paste and Make Alias in a folder the user may not change")
  NSString *root, *locked, *other;
  NSNumber *w, *source;

  client = [WTPClient connectWithTimeout:3.0];
  if (client == nil || geteuid() == 0) {
    SKIP("no application, or permissions do not bind root")
  }
  root = ItemsTempRoot(@"admin-new");
  locked = [root stringByAppendingPathComponent:@"locked"];
  other = [root stringByAppendingPathComponent:@"other"];
  [fm createDirectoryAtPath:locked withIntermediateDirectories:YES attributes:nil error:NULL];
  ItemsWrite([locked stringByAppendingPathComponent:@"in.txt"], @"i");
  [fm createDirectoryAtPath:other withIntermediateDirectories:YES attributes:nil error:NULL];
  ItemsWrite([other stringByAppendingPathComponent:@"out.txt"], @"o");
  chmod([locked fileSystemRepresentation], 0555);

  source = ItemsOpen(client, other);
  [client.app selectItems:[NSArray arrayWithObject:@"out.txt"] inWindow:source];
  [client waitUntilIdle:20.0];
  PASS([[[client.app performMenuItem:@"Edit > Copy"] objectForKey:@"enabled"] boolValue],
       "the file to paste is copied")
  [client waitUntilIdle:20.0];

  w = ItemsOpen(client, locked);
  PASS(MenuEnabled(client, @"File", @"New Folder"),
       "S-OPS-012 New Folder stays on offer in a folder the user may not change")
  PASS(MenuEnabled(client, @"Edit", @"Paste"), "S-OPS-012 and so does Paste")
  Guarded(client, ^{
    [client.app performMenuItem:@"File > New Folder"];
  });
  PASS(CancelQuestion(client), "S-OPS-012 New Folder asks to authenticate")
  Guarded(client, ^{
    [client.app performMenuItem:@"Edit > Paste"];
  });
  PASS(CancelQuestion(client), "S-OPS-012 Paste asks to authenticate")
  [client.app selectItems:[NSArray arrayWithObject:@"in.txt"] inWindow:w];
  [client waitUntilIdle:20.0];
  PASS(MenuEnabled(client, @"File", @"Make Alias"), "S-OPS-012 Make Alias stays on offer too")
  PASS([[fm contentsOfDirectoryAtPath:locked error:NULL] count] == 1,
       "S-OPS-012 and nothing was made in the folder")

  ItemsClose(client, w);
  ItemsClose(client, source);
  chmod([locked fileSystemRepresentation], 0755);
  [fm removeItemAtPath:root error:NULL];
  END_SET("Items: New Folder, Paste and Make Alias in a folder the user may not change")

  START_SET("Items: a drop on a folder the user may not change, after Authenticate")
  NSString *desk = [ShHome() stringByAppendingPathComponent:@"Desktop"];
  NSString *locked = [desk stringByAppendingPathComponent:@"wtp-root-owned"];
  NSString *file = [desk stringByAppendingPathComponent:@"wtp-moveme.txt"];
  NSString *moved = [locked stringByAppendingPathComponent:@"wtp-moveme.txt"];
  NSString *geometry;
  NSNumber *dn, *modal, *w = nil;
  NSArray *desks;
  NSDate *deadline;
  BOOL authenticated = NO;
  int height, status = -1;

  client = [WTPClient connectWithTimeout:3.0];
  if (client == nil || geteuid() == 0) {
    SKIP("no application, or permissions do not bind root")
  }
  /* The same route as the application: the elevation tool and its
   * password prompt; a fresh check, not a cached one. */
  ShSh(@"sudo -k; timeout 20 sudo -A true", &status);
  if (status != 0) {
    SKIP("the account cannot become the administrator with the password prompt it has")
  }
  geometry = [ShX(@"getdisplaygeometry")
      stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
  if ([geometry length] == 0) {
    SKIP("xdotool cannot reach the display of the application")
  }
  height = [[[geometry componentsSeparatedByString:@" "] lastObject] intValue];
  [fm createDirectoryAtPath:locked withIntermediateDirectories:YES attributes:nil error:NULL];
  ShWrite(file, @"m");
  chmod([locked fileSystemRepresentation], 0555);
  [NSThread sleepForTimeInterval:1.5];
  [client waitUntilIdle:20.0];
  desks = ShWindowsOfKind(client, WTPKindDesktop);
  dn = [desks count] > 0 ? [[desks objectAtIndex:0] objectForKey:WTPWindowNumber] : nil;
  PASS(dn != nil && ShItemNamed(client, dn, @"wtp-root-owned") != nil &&
           ShItemNamed(client, dn, @"wtp-moveme.txt") != nil,
       "the desktop shows the file and the folder the user may not change")
  if (dn != nil) {
    PointerDrag([ShItemNamed(client, dn, @"wtp-moveme.txt") objectForKey:WTPItemIconFrame],
                [ShItemNamed(client, dn, @"wtp-root-owned") objectForKey:WTPItemIconFrame],
                height);
  }
  modal = AModal(client, 5.0);
  if (modal != nil) {
    authenticated = [WTPClient succeeded:[client.app pressButton:@"Authenticate" inWindow:modal]];
  }
  WTP_PASS_FIXED(authenticated, "S-OPS-012", "the drop asks to authenticate, with Authenticate");
  deadline = [NSDate dateWithTimeIntervalSinceNow:30.0];
  while (authenticated && [fm fileExistsAtPath:file] && [deadline timeIntervalSinceNow] > 0) {
    [NSThread sleepForTimeInterval:0.3];
  }
  [client waitUntilIdle:20.0];
  modal = AModal(client, 1.0);
  WTP_PASS_FIXED(modal == nil, "S-OPS-012", "after Authenticate no alert says the move failed");
  if (modal != nil) {
    [client.app pressButton:@"OK" inWindow:modal];
  }
  WTP_PASS_FIXED(![fm fileExistsAtPath:file] && [fm fileExistsAtPath:moved], "S-OPS-012",
                 "after Authenticate the file is moved into the folder");
  deadline = [NSDate dateWithTimeIntervalSinceNow:10.0];
  while (ShItemNamed(client, dn, @"wtp-moveme.txt") != nil && [deadline timeIntervalSinceNow] > 0) {
    [NSThread sleepForTimeInterval:0.3];
  }
  WTP_PASS_FIXED(ShItemNamed(client, dn, @"wtp-moveme.txt") == nil, "S-OPS-012",
                 "and the desktop no longer shows it");
  w = ItemsOpen(client, locked);
  WTP_PASS_FIXED([ItemsNames(client, w) containsObject:@"wtp-moveme.txt"], "S-OPS-012",
                 "and the folder's window shows it");
  ItemsClose(client, w);
  chmod([locked fileSystemRepresentation], 0755);
  [fm removeItemAtPath:locked error:NULL];
  [fm removeItemAtPath:file error:NULL];
  END_SET("Items: a drop on a folder the user may not change, after Authenticate")

  START_SET("Items: Locked in the Info window, through the password prompt")
  NSString *root, *file, *flags;
  NSNumber *w, *modal, *info = nil;
  NSArray *all;
  NSDate *deadline;
  NSUInteger i;
  int status = -1;
  BOOL pressed;

  client = [WTPClient connectWithTimeout:3.0];
  if (client == nil || geteuid() == 0) {
    SKIP("no application, or permissions do not bind root")
  }
#if !defined(__linux__)
  SKIP("only Linux needs the administrator for the immutable flag")
#endif
  ShSh(@"sudo -k; timeout 20 sudo -A true", &status);
  if (status != 0) {
    SKIP("the account cannot become the administrator with the password prompt it has")
  }
  root = ItemsTempRoot(@"admin-lock");
  file = [root stringByAppendingPathComponent:@"lockme.txt"];
  ItemsWrite(file, @"l");
  ShSh([NSString stringWithFormat:@"lsattr -d '%@' >/dev/null 2>&1", file], &status);
  if (status != 0) {
    [fm removeItemAtPath:root error:NULL];
    SKIP("the file system of the temporary folder has no immutable flag")
  }
  w = ItemsOpen(client, root);
  [client.app selectItems:[NSArray arrayWithObject:@"lockme.txt"] inWindow:w];
  [client waitUntilIdle:20.0];
  [client.app performMenuItem:@"File > Get Info"];
  [client waitUntilIdle:20.0];
  all = [NSArray arrayWithArray:[client.app windows]];
  for (i = 0; i < [all count] && info == nil; i++) {
    NSDictionary *d = [NSDictionary dictionaryWithDictionary:[all objectAtIndex:i]];

    if ([[d objectForKey:WTPWindowTitle] isEqual:@"lockme.txt Info"]) {
      info = [d objectForKey:WTPWindowNumber];
    }
  }
  PASS(info != nil, "the Info window of the file opens")
  pressed = NO;
  if (info != nil) {
    /* The old application can answer late here. */
    [[(NSDistantObject *)client.app connectionForProxy] setReplyTimeout:4.0];
    NS_DURING
    pressed = [WTPClient succeeded:[client.app pressButton:@"Locked" inWindow:info]];
    NS_HANDLER
    NS_ENDHANDLER
    [[(NSDistantObject *)client.app connectionForProxy] setReplyTimeout:60.0];
  }
  WTP_PASS_FIXED(pressed, "S-INSP-205", "its Locked box can be ticked");
  deadline = [NSDate dateWithTimeIntervalSinceNow:pressed ? 20.0 : 1.0];
  do {
    [NSThread sleepForTimeInterval:0.5];
    flags = ShSh([NSString stringWithFormat:@"lsattr -d '%@' | cut -d' ' -f1", file], NULL);
  } while ([flags rangeOfString:@"i"].location == NSNotFound && [deadline timeIntervalSinceNow] > 0);
  WTP_PASS_FIXED([flags rangeOfString:@"i"].location != NSNotFound, "S-INSP-205",
                 "after the password the file is locked (%s)", [flags UTF8String]);
  /* The old application may be left without an answer: its end is no
   * check of this test. */
  [[(NSDistantObject *)client.app connectionForProxy] setReplyTimeout:10.0];
  NS_DURING
  [client waitUntilIdle:20.0];
  modal = AModal(client, 1.0);
  WTP_PASS_FIXED(pressed && modal == nil, "S-INSP-205", "and no alert says it failed");
  if (modal != nil) {
    [client.app pressButton:@"OK" inWindow:modal];
  }
  if (info != nil) {
    ItemsClose(client, info);
  }
  ItemsClose(client, w);
  NS_HANDLER
  WTP_PASS_FIXED(NO, "S-INSP-205", "and the application still answers");
  NS_ENDHANDLER
  [[(NSDistantObject *)client.app connectionForProxy] setReplyTimeout:60.0];
  ShSh([NSString stringWithFormat:@"timeout 20 sudo -A chattr -i '%@'", file], NULL);
  [fm removeItemAtPath:root error:NULL];
  END_SET("Items: Locked in the Info window, through the password prompt")

  [pool release];
  return 0;
}
