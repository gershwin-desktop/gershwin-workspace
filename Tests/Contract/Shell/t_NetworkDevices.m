/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_NetworkDevices.m - the servers of the network are devices, never
 * documents (S-NET-111): Go > Network lists them with computer, file server
 * and printer pictures; the sidebar lists them under SHARED, with an
 * "All..." row once there are many (S-NET-114); a server opens in the same
 * window as the folder of its shares, under the "Connected as: Guest" bar
 * with its Connect As... button (S-NET-112, S-NET-113).  The servers are
 * handed to the application through the test protocol, as discovery would
 * hand them over; the old application has no such call, and every check is
 * a dashed hope there. */

#import "Testing.h"
#import "WTPExpect.h"
#import "ShellHelpers.h"

/* The viewer window titled title, polling up to timeout. */
static NSDictionary *ViewerTitled(WTPClient *client, NSString *title, NSTimeInterval timeout)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: timeout];

  do
    {
      NSArray *v = ShWindowsOfKind(client, WTPKindViewer);
      NSUInteger i;

      for (i = 0; i < [v count]; i++)
        {
          if ([[[v objectAtIndex: i] objectForKey: WTPWindowTitle] isEqual: title])
            {
              return [v objectAtIndex: i];
            }
        }
      [NSThread sleepForTimeInterval: 0.2];
    }
  while ([deadline timeIntervalSinceNow] > 0);
  return nil;
}

/* The picture an item of window wears, polling until it is listed. */
static NSString *IconKind(WTPClient *client, NSNumber *window, NSString *name)
{
  int tries;

  for (tries = 0; tries < 25; tries++)
    {
      NSDictionary *item = ShItemNamed(client, window, name);

      if (item != nil)
        {
          return [item objectForKey: WTPItemIconKind];
        }
      [NSThread sleepForTimeInterval: 0.2];
    }
  return nil;
}

/* The sidebar rows of window in section. */
static NSArray *SectionRows(WTPClient *client, NSNumber *window, NSString *section)
{
  NSMutableArray *rows = [NSMutableArray array];
  NSArray *all = nil;
  NSUInteger i;

  NS_DURING
    all = WTPPlain([client.app sidebarRowsInWindow: window]);
  NS_HANDLER
  NS_ENDHANDLER
  for (i = 0; i < [all count]; i++)
    {
      if ([[[all objectAtIndex: i] objectForKey: WTPSidebarSection] isEqual: section])
        {
          [rows addObject: [all objectAtIndex: i]];
        }
    }
  return rows;
}

static NSDictionary *Host(NSString *name, NSString *address, NSArray *protocols)
{
  return [NSDictionary dictionaryWithObjectsAndKeys: name, @"name", address, @"address",
                                                     protocols, @"protocols", nil];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("S-NET-111 the servers of the network are devices")
    BOOL added = NO;
    NSDictionary *network;
    NSNumber *number;
    NSArray *shared;
    NSUInteger i;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];
    /* Addresses of the documentation range: nothing answers there, so no
     * share of theirs is ever listed but the home folder of SFTP. */
    NS_DURING
      added = [WTPClient succeeded: [client.app addNetworkHosts:
        [NSArray arrayWithObjects:
          Host(@"Storage NAS", @"192.0.2.50", [NSArray arrayWithObjects: @"smb", @"sftp", nil]),
          Host(@"Office PC", @"192.0.2.51", [NSArray arrayWithObject: @"smb"]),
          Host(@"Laser Printer", @"192.0.2.52", [NSArray arrayWithObject: @"printing"]),
          nil]]];
    NS_HANDLER
    NS_ENDHANDLER
    WTP_PASS_FIXED(added, "S-NET-111", "servers are handed over as discovery would");

    [client.app performMenuItem: @"Go > Network"];
    [client waitUntilIdle: 10.0];
    network = ViewerTitled(client, @"Network", 5.0);
    PASS(network != nil, "S-NET-110 Go > Network opens the Network window");
    number = [network objectForKey: WTPWindowNumber];

    WTP_PASS_FIXED([IconKind(client, number, @"Storage NAS") isEqual: @"fileServer"], "S-NET-111",
                   "a NAS wears a file server, not a document (%s)",
                   WTPStr(IconKind(client, number, @"Storage NAS")));
    WTP_PASS_FIXED([IconKind(client, number, @"Office PC") isEqual: @"computer"], "S-NET-111",
                   "a computer wears a computer (%s)",
                   WTPStr(IconKind(client, number, @"Office PC")));
    WTP_PASS_FIXED([IconKind(client, number, @"Laser Printer") isEqual: @"printer"], "S-NET-111",
                   "a printer wears a printer (%s)",
                   WTPStr(IconKind(client, number, @"Laser Printer")));

    /* S-NET-114: the sidebar's SHARED section. */
    shared = SectionRows(client, number, @"SHARED");
    WTP_PASS_FIXED(([[shared valueForKey: WTPSidebarTitle] isEqual:
                      [NSArray arrayWithObjects: @"Laser Printer", @"Office PC", @"Storage NAS",
                                                 nil]]),
                   "S-NET-114", "the sidebar lists the servers under SHARED (%s)",
                   WTPStr([shared valueForKey: WTPSidebarTitle]));
    WTP_PASS_FIXED([shared count] > 0
                   && ![[[shared objectAtIndex: 0] objectForKey: WTPSidebarEject] boolValue],
                   "S-NET-114", "a server with nothing mounted has no eject button");

    /* Many servers: the rest are behind All..., which leads to Network. */
    {
      NSMutableArray *more = [NSMutableArray array];

      for (i = 0; i < 8; i++)
        {
          [more addObject: Host([NSString stringWithFormat: @"Station %lu", (unsigned long)i],
                                [NSString stringWithFormat: @"192.0.2.%lu",
                                                            (unsigned long)(60 + i)],
                                [NSArray arrayWithObject: @"smb"])];
        }
      NS_DURING
        [client.app addNetworkHosts: more];
      NS_HANDLER
      NS_ENDHANDLER
      [client waitUntilIdle: 10.0];
      shared = SectionRows(client, number, @"SHARED");
      WTP_PASS_FIXED([shared count] > 0
                     && [[[shared lastObject] objectForKey: WTPSidebarTitle] isEqual: @"All..."]
                     && [[[shared lastObject] objectForKey: WTPSidebarPath]
                          isEqual: [network objectForKey: WTPWindowPath]],
                     "S-NET-114", "with many servers the last row is All..., the Network window "
                     "(%lu rows)", (unsigned long)[shared count]);
    }

    /* S-NET-112, S-NET-113: a server opens in the same window. */
    {
      NSDictionary *nas = ShItemNamed(client, number, @"Storage NAS");
      NSRect frame = nas != nil ? NSRectFromString([nas objectForKey: WTPItemIconFrame])
                                : NSZeroRect;
      NSDictionary *server;
      NSArray *controls = nil;
      BOOL bar = NO, button = NO;

      if (nas != nil)
        {
          [client.app mouse: [NSDictionary dictionaryWithObjectsAndKeys:
                                @"click", WTPMouseKind,
                                NSStringFromPoint(NSMakePoint(NSMidX(frame), NSMidY(frame))),
                                WTPMousePoint, [NSNumber numberWithInt: 2], WTPMouseClicks,
                                nil]
                   inWindow: number];
        }
      [client waitUntilIdle: 10.0];
      server = ViewerTitled(client, @"Storage NAS", 5.0);
      WTP_PASS_FIXED(server != nil && [[server objectForKey: WTPWindowNumber] isEqual: number],
                     "S-NET-112", "a server opens in the same window");
      WTP_PASS_FIXED([IconKind(client, number, @"Home") isEqual: @"sharePoint"], "S-NET-112",
                     "its shares wear share points (SFTP's home folder: %s)",
                     WTPStr(IconKind(client, number, @"Home")));
      NS_DURING
        controls = WTPPlain([client.app controlsInWindow: number]);
      NS_HANDLER
      NS_ENDHANDLER
      for (i = 0; i < [controls count]; i++)
        {
          NSDictionary *c = [controls objectAtIndex: i];

          bar = bar || [[c objectForKey: WTPControlTitle] isEqual: @"Connected as: Guest"];
          button = button || ([[c objectForKey: WTPControlKind] isEqual: @"button"]
                              && [[c objectForKey: WTPControlTitle] isEqual: @"Connect As..."]);
        }
      WTP_PASS_FIXED(bar && button, "S-NET-113",
                     "the window says whom it is connected as, with Connect As...");
      [client.app closeWindow: number];
    }
  END_SET("S-NET-111 the servers of the network are devices")

  [pool release];
  return 0;
}
