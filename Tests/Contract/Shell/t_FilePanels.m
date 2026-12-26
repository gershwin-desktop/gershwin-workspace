/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_FilePanels.m - S-PLAT-710 to S-PLAT-717: programs of other toolkits
 * ask the workspace application for its open and save panels over
 * Distributed Objects, as the toolkit modules do.  Two programs get a
 * panel each at the same time; the filter and the program's choices are
 * in the panel; a cancel from the program closes its panel while the other
 * stays; Save answers the path.  The old application has no such service:
 * against it the test dashes. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "WTPExpect.h"
#import "ShellHelpers.h"

@protocol GWFilePanelServer
- (bycopy NSDictionary *) runFilePanel: (bycopy NSDictionary *)request;
- (oneway void) cancelFilePanel: (bycopy NSString *)requestID;
@end

#define SERVER @"io.github.gershwin-desktop.FilePanelServer"

/* A program waiting for its panel, on a thread of its own as the toolkit
 * modules wait. */
@interface Asker : NSObject
{
@public
  NSDictionary *request;
  NSDictionary *reply;
  BOOL done;
}
@end

@implementation Asker
- (void) ask
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSConnection *c = [NSConnection connectionWithRegisteredName: SERVER host: nil];
  id proxy = [c rootProxy];

  NS_DURING
    {
      [proxy setProtocolForProxy: @protocol(GWFilePanelServer)];
      reply = [[proxy runFilePanel: request] copy];
    }
  NS_HANDLER
    {
      reply = nil;
    }
  NS_ENDHANDLER
  done = YES;
  [pool release];
}
@end

static Asker *Ask(NSDictionary *request)
{
  Asker *asker = [[Asker new] autorelease];

  asker->request = [request retain];
  [NSThread detachNewThreadSelector: @selector(ask) toTarget: asker withObject: nil];
  return asker;
}

static BOOL WaitDone(Asker *asker, NSTimeInterval seconds)
{
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow: seconds];

  while (!asker->done && [limit timeIntervalSinceNow] > 0)
    {
      [NSThread sleepForTimeInterval: 0.05];
    }
  return asker->done;
}

/* The number of the visible window with this title, or nil. */
static NSNumber *WindowTitled(WTPClient *client, NSString *title, NSTimeInterval seconds)
{
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow: seconds];

  do
    {
      NSEnumerator *e = [[client.app windows] objectEnumerator];
      NSDictionary *w;

      while ((w = [e nextObject]) != nil)
        {
          if ([[w objectForKey: WTPWindowTitle] isEqual: title]
              && [[w objectForKey: WTPWindowVisible] boolValue])
            {
              return [w objectForKey: WTPWindowNumber];
            }
        }
      [NSThread sleepForTimeInterval: 0.1];
    }
  while ([limit timeIntervalSinceNow] > 0);
  return nil;
}

static BOOL HasControl(WTPClient *client, NSNumber *window, NSString *title)
{
  NSEnumerator *e = [[client.app controlsInWindow: window] objectEnumerator];
  NSDictionary *control;

  while ((control = [e nextObject]) != nil)
    {
      if ([[control objectForKey: WTPControlTitle] isEqual: title])
        {
          return YES;
        }
    }
  return NO;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("Shell: file panels for other programs")
    NSString *folder = [NSTemporaryDirectory() stringByAppendingPathComponent:
      [NSString stringWithFormat: @"filepanels-%d", getpid()]];
    NSConnection *c;
    id server = nil;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 10.0];
    [[NSFileManager defaultManager] createDirectoryAtPath: folder
                              withIntermediateDirectories: YES
                                               attributes: nil
                                                    error: NULL];
    [@"x" writeToFile: [folder stringByAppendingPathComponent: @"a.txt"]
           atomically: NO encoding: NSUTF8StringEncoding error: NULL];
    c = [NSConnection connectionWithRegisteredName: SERVER host: nil];
    [c setRequestTimeout: 5.0];
    [c setReplyTimeout: 5.0];
    NS_DURING
      server = [c rootProxy];
    NS_HANDLER
      server = nil;
    NS_ENDHANDLER
    WTP_PASS_FIXED(server != nil, "S-PLAT-710",
                   "the application serves %s", [SERVER UTF8String]);
    if (server != nil)
      {
        Asker *open, *save;
        NSNumber *openWindow, *saveWindow;

        [server setProtocolForProxy: @protocol(GWFilePanelServer)];
        open = Ask([NSDictionary dictionaryWithObjectsAndKeys:
          @"contract-open", @"RequestID", @"Open", @"Mode",
          @"Contract Open", @"Title", folder, @"Folder",
          [NSArray arrayWithObject: [NSDictionary dictionaryWithObjectsAndKeys:
            @"Text", @"Name", [NSArray arrayWithObject: @"*.txt"], @"Patterns", nil]],
          @"Filters",
          [NSArray arrayWithObject: [NSDictionary dictionaryWithObjectsAndKeys:
            @"ro", @"ID", @"Open read-only", @"Label", @"true", @"Default", nil]],
          @"Choices", nil]);
        openWindow = WindowTitled(client, @"Contract Open", 10.0);
        PASS(openWindow != nil, "S-PLAT-710 an open request shows a panel");
        save = Ask([NSDictionary dictionaryWithObjectsAndKeys:
          @"contract-save", @"RequestID", @"Save", @"Mode",
          @"Contract Save", @"Title", folder, @"Folder", @"new.txt", @"Name", nil]);
        saveWindow = WindowTitled(client, @"Contract Save", 10.0);
        PASS(saveWindow != nil && WindowTitled(client, @"Contract Open", 1.0) != nil,
             "S-PLAT-713 a second program's panel opens beside the first");
        PASS(openWindow != nil && HasControl(client, openWindow, @"Open read-only"),
             "S-PLAT-717 the program's choice is in its panel");

        [server cancelFilePanel: @"contract-open"];
        PASS(WaitDone(open, 5.0) && [[open->reply objectForKey: @"Result"] isEqual: @"Cancel"],
             "S-PLAT-714 the program's cancel closes its panel and answers Cancel");
        PASS(!save->done && WindowTitled(client, @"Contract Save", 1.0) != nil,
             "S-PLAT-713 the other panel stays and its program still waits");

        if (saveWindow != nil)
          {
            [client.app pressButton: @"Save" inWindow: saveWindow];
          }
        PASS(WaitDone(save, 5.0)
             && [[save->reply objectForKey: @"Result"] isEqual: @"OK"]
             && [[save->reply objectForKey: @"Paths"] isEqual:
                  [NSArray arrayWithObject: [folder stringByAppendingPathComponent: @"new.txt"]]],
             "S-PLAT-712 Save answers the path of the name in the folder: %s",
             [[save->reply description] UTF8String]);
        if (!save->done)
          {
            [server cancelFilePanel: @"contract-save"];
            WaitDone(save, 5.0);
          }
      }
    [[NSFileManager defaultManager] removeItemAtPath: folder error: NULL];
  END_SET("Shell: file panels for other programs")

  [pool release];
  return 0;
}
