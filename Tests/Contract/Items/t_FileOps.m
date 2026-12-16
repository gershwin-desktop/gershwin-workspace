/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_FileOps.m - file operations as a user starts them: copy by drag,
 * merge, rename in place, Move to Trash and its origin store.  Q-A-0098,
 * Q-A-0118, Q-A-0126. */

#import <Foundation/Foundation.h>
#import <sys/stat.h>
#import "Testing.h"
#import "WTPClient.h"
#import "WTPExpect.h"
#import "ItemsSupport.h"
#import "DSParse.h"
#include "DSParse.inc"

static NSFileManager *fm;

static void mkdir_(NSString *p)
{
  [fm createDirectoryAtPath: p withIntermediateDirectories: YES attributes: nil error: NULL];
}

static NSUInteger modeOf(NSString *p)
{
  struct stat st;

  return stat([p fileSystemRepresentation], &st) == 0 ? (NSUInteger)(st.st_mode & 07777) : 0;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  fm = [NSFileManager defaultManager];
  START_SET("Items: file operations")
    NSString *root, *src, *dst, *p;
    NSNumber *win;
    NSDictionary *answer;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }

    /* Q-A-0098: a copy gets the source's owner and permissions in the end. */
    root = ItemsTempRoot(@"copy");
    src = [root stringByAppendingPathComponent: @"src"];
    dst = [root stringByAppendingPathComponent: @"dst"];
    mkdir_(src);
    mkdir_(dst);
    ItemsWrite([src stringByAppendingPathComponent: @"private.txt"], @"p");
    ItemsWrite([src stringByAppendingPathComponent: @"program.sh"], @"p");
    chmod([[src stringByAppendingPathComponent: @"private.txt"] fileSystemRepresentation], 0600);
    chmod([[src stringByAppendingPathComponent: @"program.sh"] fileSystemRepresentation], 0755);
    win = ItemsOpen(client, src);
    answer = [client.app dragItems: [NSArray arrayWithObjects: @"private.txt", @"program.sh", nil]
                          inWindow: win
                            toPath: dst
                         modifiers: @"alt"];
    PASS([WTPClient succeeded: answer], "the copy drag is accepted (%s)", WTPStr([answer objectForKey: WTPKeyError]))
    ITEMS_WAIT([fm fileExistsAtPath: [dst stringByAppendingPathComponent: @"program.sh"]] &&
                   [fm fileExistsAtPath: [dst stringByAppendingPathComponent: @"private.txt"]], 10.0);
    PASS([client waitUntilIdle: 20.0], "the application is idle again once the copy has finished")
    PASS(modeOf([dst stringByAppendingPathComponent: @"private.txt"]) == 0600,
         "Q-A-0098 a private source file stays private in its copy (%o)", (unsigned)modeOf([dst stringByAppendingPathComponent: @"private.txt"]))
    PASS(modeOf([dst stringByAppendingPathComponent: @"program.sh"]) == 0755,
         "Q-A-0098 a copy gets the source's permissions in the end (%o)", (unsigned)modeOf([dst stringByAppendingPathComponent: @"program.sh"]))
    PASS([[[fm attributesOfItemAtPath: [dst stringByAppendingPathComponent: @"program.sh"] error: NULL]
              objectForKey: NSFileOwnerAccountID] unsignedIntValue] == (unsigned)getuid(),
         "Q-A-0098 the copy belongs to the user who copied it")
    PASS([fm fileExistsAtPath: [src stringByAppendingPathComponent: @"program.sh"]], "a copy leaves the source in place")
    ItemsClose(client, win);
    [fm removeItemAtPath: root error: NULL];

    /* Q-A-0118: renaming in place is a rename, not a copy: the file keeps its identity. */
    root = ItemsTempRoot(@"rename");
    ItemsMakeFiles(root, 3);
    p = [root stringByAppendingPathComponent: @"f001.txt"];
    {
      NSNumber *inode = [[fm attributesOfItemAtPath: p error: NULL] objectForKey: NSFileSystemFileNumber];
      NSDictionary *item;

      win = ItemsOpen(client, root);
      [client.app selectItems: [NSArray arrayWithObject: @"f001.txt"] inWindow: win];
      [client waitUntilIdle: 20.0];
      [client.app typeKeys: @"{return}" inWindow: win];
      ITEMS_WAIT([[ItemsItem(client, @"f001.txt", win) objectForKey: WTPItemEditing] boolValue], 3.0);
      item = ItemsItem(client, @"f001.txt", win);
      [client.app typeKeys: @"renamed{return}" inWindow: win];
      [client waitUntilIdle: 20.0];
      PASS(ITEMS_WAIT([fm fileExistsAtPath: [root stringByAppendingPathComponent: @"renamed.txt"]], 5.0),
           "the item is renamed through the name editor (%s)", WTPStr(ItemsNames(client, win)))
      PASS(![fm fileExistsAtPath: p], "the old name is gone")
      PASS([[[fm attributesOfItemAtPath: [root stringByAppendingPathComponent: @"renamed.txt"] error: NULL]
                objectForKey: NSFileSystemFileNumber] isEqual: inode],
           "Q-A-0118 the renamed file is the same file (same inode), not a copy")
      (void)item;
    }
    ItemsClose(client, win);
    [fm removeItemAtPath: root error: NULL];

    /* Q-A-0126: the Trash's origin store is created when missing and left alone when unreadable. */
    {
      NSString *trash = [NSHomeDirectory() stringByAppendingPathComponent: @".Trash"];
      NSString *store = [trash stringByAppendingPathComponent: @".DS_Store"];
      NSData *backup = [NSData dataWithContentsOfFile: store];
      NSData *garbage = [@"not a store file, keep out" dataUsingEncoding: NSUTF8StringEncoding];
      DSFile *ds;
      DSRecord *name, *from;

      mkdir_(trash);
      root = ItemsTempRoot(@"trash");
      ItemsWrite([root stringByAppendingPathComponent: @"t1.txt"], @"1");
      ItemsWrite([root stringByAppendingPathComponent: @"t2.txt"], @"2");
      [fm removeItemAtPath: store error: NULL];
      win = ItemsOpen(client, root);
      [client.app selectItems: [NSArray arrayWithObject: @"t1.txt"] inWindow: win];
      [client waitUntilIdle: 20.0];
      answer = [client.app performMenuItem: @"File > Move to Trash"];
      PASS([WTPClient succeeded: answer], "File > Move to Trash is performed (%s)", WTPStr([answer objectForKey: WTPKeyError]))
      [client waitUntilIdle: 30.0];
      ITEMS_WAIT([fm fileExistsAtPath: [trash stringByAppendingPathComponent: @"t1.txt"]] &&
                     [fm fileExistsAtPath: store], 10.0);
      PASS([fm fileExistsAtPath: [trash stringByAppendingPathComponent: @"t1.txt"]], "the item is in the Trash")
      ds = [DSFile fileAtPath: store];
      PASS(ds != nil && [ds problem] == nil, "Q-A-0126 a missing Trash store is created (%s)", WTPStr([ds problem]))
      name = [ds recordNamed: @"t1.txt" code: @"ptbN"];
      from = [ds recordNamed: @"t1.txt" code: @"ptbL"];
      PASS(name != nil && from != nil, "Q-A-0126 the store records the item's old name and old folder")
      if (from != nil)
        {
          NSString *expect = [[root substringFromIndex: 1] stringByAppendingString: @"/"];
          NSData *want = [DSFile ustrValue: expect];

          PASS([[from value] isEqual: want], "Q-A-0126 the old folder is kept from the root with a trailing slash (%s)", WTPStr(expect))
        }

      [garbage writeToFile: store atomically: NO];
      [client.app selectItems: [NSArray arrayWithObject: @"t2.txt"] inWindow: win];
      [client waitUntilIdle: 20.0];
      [client.app performMenuItem: @"File > Move to Trash"];
      [client waitUntilIdle: 30.0];
      ITEMS_WAIT([fm fileExistsAtPath: [trash stringByAppendingPathComponent: @"t2.txt"]], 10.0);
      PASS([fm fileExistsAtPath: [trash stringByAppendingPathComponent: @"t2.txt"]],
           "an item is trashed even when the Trash store is unreadable")
      PASS([[NSData dataWithContentsOfFile: store] isEqual: garbage],
           "Q-A-0126 an unreadable Trash store is left alone, not overwritten")

      ItemsClose(client, win);
      [fm removeItemAtPath: [trash stringByAppendingPathComponent: @"t1.txt"] error: NULL];
      [fm removeItemAtPath: [trash stringByAppendingPathComponent: @"t2.txt"] error: NULL];
      if (backup != nil)
        {
          [backup writeToFile: store atomically: NO];
        }
      else
        {
          [fm removeItemAtPath: store error: NULL];
        }
      [fm removeItemAtPath: root error: NULL];
    }
  END_SET("Items: file operations")

  [pool release];
  return 0;
}
