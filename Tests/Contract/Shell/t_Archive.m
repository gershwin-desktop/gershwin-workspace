/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_Archive.m - Q-B-0071: a compressed archive appears only when it is
 * complete, and a failed compression leaves no partial archive behind. */

#import <Foundation/Foundation.h>
#import <sys/stat.h>
#import "Testing.h"
#import "WTPExpect.h"
#import "ShellHelpers.h"

/* Entries of dir that are not in known. */
static NSArray *NewEntries(NSString *dir, NSArray *known)
{
  NSMutableArray *out = [NSMutableArray array];
  NSArray *now = [[NSFileManager defaultManager] contentsOfDirectoryAtPath: dir error: NULL];
  NSUInteger i;

  for (i = 0; i < [now count]; i++)
    {
      NSString *n = [now objectAtIndex: i];

      if (![known containsObject: n] && ![n hasPrefix: @".DS_Store"])
        {
          [out addObject: n];
        }
    }
  return out;
}

/* The File menu item whose title starts with Compress (the title names the item). */
static NSString *CompressPath(WTPClient *c)
{
  NSArray *m = ShMenu(c, @"File");
  NSUInteger i;

  for (i = 0; i < [m count]; i++)
    {
      if ([[[m objectAtIndex: i] objectForKey: WTPMenuTitle] hasPrefix: @"Compress"])
        {
          return [[m objectAtIndex: i] objectForKey: WTPMenuPath];
        }
    }
  return @"File > Compress";
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("archive")
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *root;
    NSString *good, *bad;
    NSDictionary *w;
    NSNumber *n;
    NSArray *known, *added;
    NSDate *deadline;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];
    root = ShFixture(@"archive");
    good = [root stringByAppendingPathComponent: @"goodfolder"];
    bad = [root stringByAppendingPathComponent: @"badfolder"];
    ShWrite([good stringByAppendingPathComponent: @"a.txt"], @"hello archive");
    ShWrite([bad stringByAppendingPathComponent: @"a.txt"], @"fine");
    ShWrite([bad stringByAppendingPathComponent: @"secret.txt"], @"cannot be read");
    chmod([[bad stringByAppendingPathComponent: @"secret.txt"] fileSystemRepresentation], 0000);

    [client.app openFolder: root newBrowser: YES];
    [client waitUntilIdle: 10.0];
    w = ShViewerFor(client, root, 5.0);
    n = [w objectForKey: WTPWindowNumber];
    known = [fm contentsOfDirectoryAtPath: root error: NULL];

    [client.app selectItems: [NSArray arrayWithObject: @"goodfolder"] inWindow: n];
    [client waitUntilIdle: 10.0];
    PASS([WTPClient succeeded: [client.app performMenuItem: CompressPath(client)]],
         "Compress is accepted for a selected folder")
    deadline = [NSDate dateWithTimeIntervalSinceNow: 20.0];
    added = nil;
    while ([deadline timeIntervalSinceNow] > 0)
      {
        added = NewEntries(root, known);
        if ([added count] > 0)
          {
            break;
          }
        [NSThread sleepForTimeInterval: 0.1];
      }
    PASS([added count] == 1, "Q-B-0071 an archive appears next to the folder")
    [client waitUntilIdle: 30.0];
    if ([added count] == 1)
      {
        NSString *ar = [root stringByAppendingPathComponent: [added objectAtIndex: 0]];
        NSDictionary *at = [fm attributesOfItemAtPath: ar error: NULL];

        PASS([[at objectForKey: NSFileSize] unsignedLongLongValue] > 20,
             "Q-B-0071 the archive that appeared holds data")
        PASS([ShSh([NSString stringWithFormat: @"(unzip -l '%@' || python3 -m zipfile -l '%@' || tar -tf '%@') 2>/dev/null | grep -c a.txt",
                                 ar, ar, ar], NULL) integerValue] >= 1,
             "Q-B-0071 the archive is complete and lists the file")
        [fm removeItemAtPath: ar error: NULL];
      }

    /* A source that cannot be read: nothing partial may remain. */
    known = [fm contentsOfDirectoryAtPath: root error: NULL];
    [client.app selectItems: [NSArray arrayWithObject: @"badfolder"] inWindow: n];
    [client waitUntilIdle: 10.0];
    [client.app performMenuItem: CompressPath(client)];
    {
      /* The failure is reported in an alert; it is answered so the session
       * goes on. */
      NSDictionary *alert = nil;
      NSDate *until = [NSDate dateWithTimeIntervalSinceNow: 20.0];

      while (alert == nil && [until timeIntervalSinceNow] > 0)
        {
          NSEnumerator *e = [[client.app windows] objectEnumerator];
          NSDictionary *w;

          while ((w = [e nextObject]) != nil)
            {
              if ([[w objectForKey: WTPWindowModal] boolValue])
                {
                  alert = w;
                }
            }
          if (alert == nil)
            {
              [NSThread sleepForTimeInterval: 0.2];
            }
        }
      PASS(alert != nil, "Q-B-0071 the failed compression is reported (%s)",
           WTPStr([alert objectForKey: WTPWindowTitle]))
      if (alert != nil)
        {
          PASS([WTPClient succeeded: [client.app pressButton: @"OK"
                                                    inWindow: [alert objectForKey: WTPWindowNumber]]],
               "Q-B-0071 the report can be dismissed")
        }
    }
    /* Closed while the press may still be under way: the report can be
     * attached to this viewer, and the application must survive losing it
     * together with its parent. */
    ShCloseViewersUnder(client, root);
    PASS([client.app wtpVersion] > 0,
         "closing the viewer right after the report is answered leaves the application running")
    [client waitUntilIdle: 30.0];
    added = NewEntries(root, known);
    PASS([added count] == 0,
         "Q-B-0071 a compression that could not read one file leaves no archive behind (%s)",
         WTPStr(added))

    chmod([[bad stringByAppendingPathComponent: @"secret.txt"] fileSystemRepresentation], 0644);
    [fm removeItemAtPath: root error: NULL];
  END_SET("archive")

  [pool release];
  return 0;
}
