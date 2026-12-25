/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_HelpMenu.m - Help > Workspace Help (S-DESK-048).  The application ships
 * no help book, so the item answers with a panel that says how to get help
 * on a part of a window; OK closes it.  The panel is modal and the old
 * application does not answer the protocol while it is up, so it is
 * watched from the X side, as t_Opening.m watches its alert. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "WTPExpect.h"
#import "ShellHelpers.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("Shell: Help > Workspace Help")
    NSUInteger before;
    NSSet *beforeIds;
    NSMutableSet *panel;
    BOOL answers = NO;
    BOOL gone = NO;
    int tries;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 10.0];
    beforeIds = ShXWindowIds();
    before = [beforeIds count];
    ShSetReplyTimeout(client, 8.0);
    NS_DURING
      [client.app performMenuItem: @"Help > Workspace Help"];
    NS_HANDLER
    NS_ENDHANDLER
    PASS(ShWaitXCountChange(before, 6.0) && ShXWindowCount() > before,
         "S-DESK-048 Help > Workspace Help shows a panel (%lu windows, %lu before)",
         (unsigned long)ShXWindowCount(), (unsigned long)before)
    /* Other windows of the application may close meanwhile (a window an
     * earlier test closed can still be unmapping), so watch the panel's own. */
    panel = [[ShXWindowIds() mutableCopy] autorelease];
    [panel minusSet: beforeIds];
    /* Return reaches the panel only once it has the keyboard: typed while
     * the window manager still gave the focus to it, the key went elsewhere
     * and the panel stayed (seen in CI).  Another window may map in the
     * same moment as the panel (seen once on the old application: two new
     * windows), and Return closes only the panel, so one of the new windows
     * going is enough. */
    gone = NO;
    for (tries = 0; [panel count] > 0 && !gone && tries < 100; tries++)
      {
        NSMutableSet *left = [[panel mutableCopy] autorelease];

        if (tries % 30 == 0)
          {
            NSCharacterSet *space = [NSCharacterSet whitespaceAndNewlineCharacterSet];
            BOOL focused = NO;
            int wait;

            for (wait = 0; wait < 50 && !focused; wait++)
              {
                focused = [panel containsObject:
                                   [ShX(@"getwindowfocus") stringByTrimmingCharactersInSet: space]];
                if (!focused)
                  {
                    [NSThread sleepForTimeInterval: 0.1];
                  }
              }
            /* A panel the window manager left without the keyboard (Debian
             * WorkspaceNext at dadddc9c: the panel stayed and the files
             * after this one failed beneath it) is given it, as a click on
             * it would. */
            if (!focused)
              {
                for (NSString *window in panel)
                  {
                    ShX([NSString stringWithFormat: @"windowfocus %@", window]);
                  }
                [NSThread sleepForTimeInterval: 0.3];
              }
            ShX(@"key Return");
          }
        [left intersectSet: ShXWindowIds()];
        gone = [left count] < [panel count];
        if (!gone)
          {
            [NSThread sleepForTimeInterval: 0.1];
          }
      }
    PASS(gone,
         "S-DESK-048 its OK button closes it (%lu windows)", (unsigned long)ShXWindowCount())
    ShSetReplyTimeout(client, 60.0);
    NS_DURING
      [client waitUntilIdle: 10.0];
      answers = [client.app wtpVersion] == WTPProtocolVersion;
    NS_HANDLER
    NS_ENDHANDLER
    PASS(answers, "the application answers again")
  END_SET("Shell: Help > Workspace Help")

  [pool release];
  return 0;
}
