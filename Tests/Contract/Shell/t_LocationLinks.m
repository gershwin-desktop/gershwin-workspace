/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_LocationLinks.m - S-SHELL-141: opening a location file opens the link
 * it holds.  An sftp link in a .webloc property list (XML and binary) and in
 * a .url file of other systems opens the Connect to Server dialog with the
 * address filled in, read back by copying the field, never the Choose
 * Application panel. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "WTPExpect.h"
#import "ShellHelpers.h"

/* The dialog's window, waited for: one a modal session runs for, else the
 * Connect to Server window; nil when none comes. */
static NSNumber *DialogWindow(WTPClient *client, NSTimeInterval timeout)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: timeout];

  do
    {
      NSArray *all = ShWindows(client);
      NSUInteger i;

      for (i = 0; i < [all count]; i++)
        {
          NSDictionary *w = [all objectAtIndex: i];

          if ([[w objectForKey: WTPWindowModal] boolValue]
              || ([[w objectForKey: WTPWindowVisible] boolValue]
                  && [[w objectForKey: WTPWindowTitle] isEqual: @"Connect to Server"]))
            {
              return [w objectForKey: WTPWindowNumber];
            }
        }
      [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.3]];
    }
  while ([deadline timeIntervalSinceNow] > 0);
  return nil;
}

/* What the focused field of the window holds, read as a user would. */
static NSString *FieldText(WTPClient *client, NSNumber *window)
{
  NSPasteboard *board = [NSPasteboard generalPasteboard];
  NSInteger before = [board changeCount];
  NSDate *deadline;

  [client.app typeKeys: @"{cmd+a}{cmd+c}" inWindow: window];
  [client waitUntilIdle: 20.0];
  deadline = [NSDate dateWithTimeIntervalSinceNow: 5.0];
  while ([board changeCount] == before && [deadline timeIntervalSinceNow] > 0)
    {
      [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.2]];
    }
  return [board changeCount] == before ? nil : [board stringForType: NSStringPboardType];
}

/* Opens the item as File > Open does and answers what the dialog holds,
 * nil when no dialog came; the dialog is closed without connecting. */
static NSString *OpenAndRead(WTPClient *client, NSNumber *viewer, NSString *name)
{
  NSNumber *volatile window = nil;
  NSString *volatile text = nil;

  [client.app selectItems: [NSArray arrayWithObject: name] inWindow: viewer];
  [client waitUntilIdle: 10.0];
  ShSetReplyTimeout(client, 8.0);
  NS_DURING
    [client.app performMenuItem: @"File > Open"];
  NS_HANDLER
    /* a modal dialog holds the reply back: the poll below finds it */
  NS_ENDHANDLER
  NS_DURING
    window = DialogWindow(client, 8.0);
    if (window != nil)
      {
        text = FieldText(client, window);
        if (![WTPClient succeeded: [client.app pressButton: @"Cancel" inWindow: window]])
          {
            [client.app closeWindow: window];
          }
      }
  NS_HANDLER
  NS_ENDHANDLER
  if (window != nil && DialogWindow(client, 1.0) != nil)
    {
      ShX(@"key Escape");
      [NSThread sleepForTimeInterval: 1.0];
    }
  ShSetReplyTimeout(client, 60.0);
  [client waitUntilIdle: 10.0];
  return text;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("S-SHELL-141 location files open their link")
    WTPClient *client;
    NSString *root;
    NSNumber *viewer;
    NSData *binary;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];
    root = ShFixture(@"location");
    ShWrite([root stringByAppendingPathComponent: @"srv.webloc"],
            @"<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
            @"<plist version=\"1.0\">\n<dict>\n\t<key>URL</key>\n"
            @"\t<string>sftp://bob@example.invalid:2222</string>\n</dict>\n</plist>\n");
    binary = [NSPropertyListSerialization
                dataFromPropertyList: [NSDictionary dictionaryWithObject: @"sftp://eve@example.invalid"
                                                                  forKey: @"URL"]
                              format: NSPropertyListBinaryFormat_v1_0
                    errorDescription: NULL];
    [binary writeToFile: [root stringByAppendingPathComponent: @"bin.webloc"] atomically: NO];
    ShWrite([root stringByAppendingPathComponent: @"srv2.url"],
            @"[InternetShortcut]\r\nURL=sftp://ada@example.invalid/srv\r\n");

    [client.app openFolder: root newBrowser: YES];
    [client waitUntilIdle: 10.0];
    viewer = [ShViewerFor(client, root, 5.0) objectForKey: WTPWindowNumber];
    PASS(viewer != nil, "the folder of location files is shown")

    PASS_EQUAL(OpenAndRead(client, viewer, @"srv.webloc"), @"sftp://bob@example.invalid:2222",
               "S-SHELL-141 a .webloc property list opens Connect to Server with its link")
    PASS_EQUAL(OpenAndRead(client, viewer, @"bin.webloc"), @"sftp://eve@example.invalid",
               "S-SHELL-141 so does a .webloc written as a binary property list")
    PASS_EQUAL(OpenAndRead(client, viewer, @"srv2.url"), @"sftp://ada@example.invalid/srv",
               "S-SHELL-141 and the URL line of a .url file")

    ShCloseViewersUnder(client, root);
    [[NSFileManager defaultManager] removeItemAtPath: root error: NULL];
  END_SET("S-SHELL-141 location files open their link")

  [pool release];
  return 0;
}
