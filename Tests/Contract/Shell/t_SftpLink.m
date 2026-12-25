/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_SftpLink.m - an sftp:// link handed to the application (as another
 * program's NSWorkspace sends it to the name Workspace) opens the Connect to
 * Server dialog with the address filled in (read back by copying the field);
 * a link with a password does not. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "WTPExpect.h"
#import "ShellHelpers.h"

/* What NSWorkspace sends to the application that declares a scheme. */
@protocol WtpLinkRequests
- (BOOL)application:(id)sender openURL:(NSURL *)url;
@end

/* The window of the dialog, waited for: one a modal session runs for (the
 * old dialog and an alert both are one), else the Connect to Server window,
 * which the classic convention keeps modeless; nil when none comes. */
static NSNumber *ModalWindow(WTPClient *client, NSTimeInterval timeout)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: timeout];

  do
    {
      NSArray *all = ShWindows(client);
      NSNumber *titled = nil;
      NSUInteger i;

      for (i = 0; i < [all count]; i++)
        {
          NSDictionary *w = [all objectAtIndex: i];

          if ([[w objectForKey: WTPWindowModal] boolValue])
            {
              return [w objectForKey: WTPWindowNumber];
            }
          if ([[w objectForKey: WTPWindowVisible] boolValue]
              && [[w objectForKey: WTPWindowTitle] isEqual: @"Connect to Server"])
            {
              titled = [w objectForKey: WTPWindowNumber];
            }
        }
      if (titled != nil)
        {
          return titled;
        }
      [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.3]];
    }
  while ([deadline timeIntervalSinceNow] > 0);
  return nil;
}

/* Whether the dialog has gone within timeout. */
static BOOL ModalEnded(WTPClient *client, NSTimeInterval timeout)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: timeout];

  while ([deadline timeIntervalSinceNow] > 0)
    {
      if (ModalWindow(client, 0.1) == nil)
        {
          return YES;
        }
      [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.2]];
    }
  return NO;
}

/* Closes the dialog without connecting: its Cancel button, or the close
 * button of a window that has none. */
static BOOL Dismiss(WTPClient *client, NSNumber *window)
{
  return [WTPClient succeeded: [client.app pressButton: @"Cancel" inWindow: window]]
         || [WTPClient succeeded: [client.app closeWindow: window]];
}

/* What the focused field of the modal window holds, read as a user would:
 * select all, copy. */
static NSString *FieldText(WTPClient *client, NSNumber *window)
{
  NSPasteboard *board = [NSPasteboard generalPasteboard];
  NSInteger before;

  before = [board changeCount];
  [client.app typeKeys: @"{cmd+a}{cmd+c}" inWindow: window];
  [client waitUntilIdle: 20.0];
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: 5.0];
  while ([board changeCount] == before && [deadline timeIntervalSinceNow] > 0)
    {
      [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.2]];
    }
  return [board stringForType: NSStringPboardType];
}

/* The call can wait for the dialog (the old application answers when it is
 * closed), so it is made on a thread of its own with its own connection. */
@interface LinkSender : NSObject
+ (void)send:(NSString *)link;
@end

/* Calls still waiting for an answer.  The next link is handed over only once
 * the last call has returned: the old application stopped answering
 * altogether with several such calls open at once. */
static volatile int Pending = 0;

@implementation LinkSender
+ (void)send:(NSString *)link
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  id remote = [NSConnection rootProxyForConnectionWithRegisteredName: @"Workspace" host: @""];

  [remote setProtocolForProxy: @protocol(WtpLinkRequests)];
  NS_DURING
    {
      [(id<WtpLinkRequests>)remote application: nil openURL: [NSURL URLWithString: link]];
    }
  NS_HANDLER
    {
    }
  NS_ENDHANDLER
  Pending--;
  [pool release];
}
@end

static void Send(NSString *link)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: 10.0];

  while (Pending > 0 && [deadline timeIntervalSinceNow] > 0)
    {
      [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.1]];
    }
  Pending++;
  [NSThread detachNewThreadSelector: @selector(send:) toTarget: [LinkSender class]
                         withObject: link];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("S-NET-206 sftp links open the Connect to Server dialog")
    NSNumber *window;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];

    {
      /* The link handed over and the address the dialog must hold. */
      NSString *cases[][2] = {
        { @"sftp://ada@pi.local:2222", @"sftp://ada@pi.local:2222" },
        { @"sftp://me%40corp@h.local/srv", @"sftp://me@corp@h.local/srv" },
        { @"sftp://u@[fe80::1]:2200", @"sftp://u@[fe80::1]:2200" },
        { @"SFTP://box.local:22/dir/", @"sftp://box.local:22/dir/" },
        { @"sftp://box.local/", @"sftp://box.local" }
      };
      NSUInteger i;

      /* The old application stops answering altogether after a few links
       * handed over this way; it gets the first two, then the refused one. */
      NSUInteger count = WTPTargetIsOldApp() ? 2 : sizeof(cases) / sizeof(cases[0]);

      for (i = 0; i < count; i++)
        {
          NSString *text = nil;

          Send(cases[i][0]);
          window = ModalWindow(client, 8.0);
          if (window != nil)
            {
              text = FieldText(client, window);
            }
          /* The alert has an OK button and neither Cancel nor a field. */
          PASS(window != nil && [text length] > 0 && Dismiss(client, window),
               "S-NET-206 %s opens the Connect to Server dialog", [cases[i][0] UTF8String])
          PASS_EQUAL(text, cases[i][1], "S-NET-206 with the address filled in")
          PASS(ModalEnded(client, 5.0), "S-NET-206 closing it without Connect mounts nothing")
        }
    }

    {
      BOOL refused = NO, closed = NO;

      /* The old application sometimes stops answering the test protocol
       * while this alert is up, so no call may wait for long, and the
       * alert is closed with a key if the protocol could not close it:
       * left open, it would block the files that run after this one. */
      Send(@"sftp://ada:secret@pi.local");
      ShSetReplyTimeout(client, 8.0);
      NS_DURING
        window = ModalWindow(client, 8.0);
        refused = window != nil
                  && ![WTPClient succeeded: [client.app pressButton: @"Cancel"
                                                           inWindow: window]]
                  && [WTPClient succeeded: [client.app pressButton: @"OK" inWindow: window]];
        [client waitUntilIdle: 20.0];
        closed = ModalEnded(client, 5.0);
      NS_HANDLER
      NS_ENDHANDLER
      if (!closed)
        {
          ShX(@"key Return");
          [NSThread sleepForTimeInterval: 1.0];
        }
      ShSetReplyTimeout(client, 60.0);
      WTP_PASS_FIXED(refused, "S-NET-206",
                     "a link carrying a password is refused with an alert, not the dialog");
      WTP_PASS_FIXED(closed, "S-NET-206", "and OK closes that");
    }
  END_SET("S-NET-206 sftp links open the Connect to Server dialog")

  [pool release];
  return 0;
}
