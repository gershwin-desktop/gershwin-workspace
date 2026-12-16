/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_Services.m - Q-B-0012 (a FIFO in a folder does not hang the listing),
 * Q-B-0022 and Q-B-0026 (the freedesktop file-manager bus service answers
 * promptly with the fixed names), Q-B-0104 (trash requests from another
 * process are validated, grouped by parent and carried out). */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "WTPExpect.h"
#import "ShellHelpers.h"

/* The one-way call another application makes to ask for trashing. */
@protocol WtpTrashRequests
- (oneway void)trashExternalPaths:(NSArray *)paths alreadyConfirmed:(BOOL)confirmed;
@end

static NSArray *Dbus(NSString *method, NSArray *args, int *status, NSTimeInterval *elapsed)
{
  NSMutableArray *argv = [NSMutableArray arrayWithObjects: @"dbus-send", @"--session",
      @"--print-reply", @"--reply-timeout=8000", @"--dest=org.freedesktop.FileManager1",
      @"/org/freedesktop/FileManager1", method, nil];
  NSDate *start = [NSDate date];
  NSString *out;

  [argv addObjectsFromArray: args];
  out = ShRun(argv, status);
  *elapsed = -[start timeIntervalSinceNow];
  return [out componentsSeparatedByString: @"\n"];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("file manager services")
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *root;
    NSString *fifoDir;
    NSDictionary *w;
    int st = 0;
    NSTimeInterval el = 0;
    NSString *a, *b;
    NSString *trash = [ShHome() stringByAppendingPathComponent: @".Trash"];
    id remote;
    NSDate *deadline;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];
    root = ShFixture(@"services");

    /* Q-B-0012 */
    fifoDir = [root stringByAppendingPathComponent: @"pipes"];
    ShWrite([fifoDir stringByAppendingPathComponent: @"plain.txt"], @"x");
    ShSh([NSString stringWithFormat: @"mkfifo '%@/fifo1'", fifoDir], NULL);
    PASS([fm fileExistsAtPath: [fifoDir stringByAppendingPathComponent: @"fifo1"]],
         "the fixture folder holds a FIFO with no writer")
    ShSetReplyTimeout(client, 30.0);
    [client.app openFolder: fifoDir newBrowser: YES];
    PASS([client waitUntilIdle: 20.0], "Q-B-0012 listing a folder with a FIFO reaches idle")
    w = ShViewerFor(client, fifoDir, 5.0);
    PASS(w != nil, "Q-B-0012 the folder with the FIFO is shown")
    PASS(ShItemNamed(client, [w objectForKey: WTPWindowNumber], @"plain.txt") != nil,
         "Q-B-0012 the other items of that folder are listed")
    ShCloseViewersUnder(client, root);

    /* Q-B-0022 / Q-B-0026 */
    a = [root stringByAppendingPathComponent: @"svcA"];
    b = [root stringByAppendingPathComponent: @"svcB"];
    ShWrite([a stringByAppendingPathComponent: @"a.txt"], @"a");
    ShWrite([b stringByAppendingPathComponent: @"b.txt"], @"b");
    {
      NSArray *names = [ShSh(@"dbus-send --session --print-reply --dest=org.freedesktop.DBus"
                             @" /org/freedesktop/DBus org.freedesktop.DBus.ListNames", NULL)
          componentsSeparatedByString: @"\n"];
      NSString *joined = [names componentsJoinedByString: @" "];

      PASS([joined rangeOfString: @"org.freedesktop.FileManager1"].location != NSNotFound,
           "Q-B-0026 the application owns the freedesktop file-manager name on the session bus")
    }
    Dbus(@"org.freedesktop.FileManager1.ShowFolders",
         [NSArray arrayWithObjects:
             [NSString stringWithFormat: @"array:string:file://%@,file://%@", a, b], @"string:", nil],
         &st, &el);
    PASS(st == 0, "Q-B-0026 ShowFolders is accepted at the fixed path and interface")
    PASS(st == 0 && el < 4.0, "Q-B-0022 the reply arrives without waiting for more bus traffic")
    PASS(ShViewerFor(client, a, 6.0) != nil && ShViewerFor(client, b, 6.0) != nil,
         "Q-B-0026 ShowFolders opens one window for each URI")
    ShCloseViewersUnder(client, root);

    Dbus(@"org.freedesktop.FileManager1.ShowItems",
         [NSArray arrayWithObjects:
             [NSString stringWithFormat: @"array:string:file://%@/a.txt", a], @"string:", nil],
         &st, &el);
    PASS(st == 0 && el < 4.0, "Q-B-0022 ShowItems is answered promptly")
    w = ShViewerFor(client, a, 6.0);
    PASS(w != nil, "Q-B-0026 ShowItems opens the parent folder of the item")
    [client waitUntilIdle: 10.0];
    PASS([[ShItemNamed(client, [w objectForKey: WTPWindowNumber], @"a.txt")
              objectForKey: WTPItemSelected] boolValue],
         "Q-B-0026 ShowItems selects the item")
    ShCloseViewersUnder(client, root);

    /* Q-B-0104 */
    remote = [NSConnection rootProxyForConnectionWithRegisteredName: @"Workspace" host: @""];
    if (remote == nil)
      {
        SKIP("needs WTP: the trash request interface is not reachable under the name Workspace")
      }
    else
      {
        NSString *t1 = [a stringByAppendingPathComponent: @"a.txt"];
        NSString *t2 = [b stringByAppendingPathComponent: @"b.txt"];
        NSString *t3 = [a stringByAppendingPathComponent: @"a2.txt"];
        BOOL gone = NO;

        ShWrite(t3, @"a2");
        [remote setProtocolForProxy: @protocol(WtpTrashRequests)];
        [(id<WtpTrashRequests>)remote
            trashExternalPaths: [NSArray arrayWithObjects: t1, t2, t3, nil]
              alreadyConfirmed: YES];
        deadline = [NSDate dateWithTimeIntervalSinceNow: 20.0];
        while ([deadline timeIntervalSinceNow] > 0)
          {
            if (![fm fileExistsAtPath: t1] && ![fm fileExistsAtPath: t2] && ![fm fileExistsAtPath: t3])
              {
                gone = YES;
                break;
              }
            /* Spin the run loop: the one-way message leaves with it. */
            [[NSRunLoop currentRunLoop]
                runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.2]];
          }
        PASS(gone, "Q-B-0104 the valid paths of a request, from two parents, are trashed")
        [(id<WtpTrashRequests>)remote
            trashExternalPaths: [NSArray arrayWithObjects: [NSNumber numberWithInt: 42],
                                    @"relative/path", @"/nonexistent-wtp-path", nil]
              alreadyConfirmed: YES];
        PASS([client waitUntilIdle: 20.0],
             "Q-B-0104 invalid entries (not strings, relative, missing) do not stop the application")
        {
          NSArray *inTrash = [fm contentsOfDirectoryAtPath: trash error: NULL];

          PASS([inTrash containsObject: @"a.txt"] && [inTrash containsObject: @"b.txt"]
                   && [inTrash containsObject: @"a2.txt"],
               "Q-B-0104 the trashed items land in the user's Trash")
          ShSh([NSString stringWithFormat: @"rm -rf %@/a.txt %@/b.txt %@/a2.txt", trash, trash, trash],
               NULL);
        }
        ShCloseViewersUnder(client, root);
      }

    [fm removeItemAtPath: root error: NULL];
  END_SET("file manager services")

  [pool release];
  return 0;
}
