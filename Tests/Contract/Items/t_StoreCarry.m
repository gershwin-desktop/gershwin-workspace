/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_StoreCarry.m - what the application does with a store somebody else
 * wrote or that it cannot write: it carries foreign records forward byte for
 * byte (Q-A-0031), never drops an oversized record on save (Q-A-0023), and
 * keeps its settings when the folder cannot be written (Q-A-0026). */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "WTPClient.h"
#import "ItemsSupport.h"
#import "DSParse.h"
#include "DSParse.inc"

static NSData *rec(NSString *name, NSString *code, NSString *type, NSData *value)
{
  return [DSFile rawRecordNamed: name code: code type: type value: value];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  WTPClient *client;

  START_SET("Items: store carry forward")
    NSString *root, *path;
    NSNumber *win;
    NSMutableString *big = [NSMutableString string];
    NSData *foreignBlob = [DSFile blobValue: [NSData dataWithBytes: "\x01\x02\x03\x04\x05\x06\x07" length: 7]];
    NSData *r1, *r2, *r3, *r4;
    DSFile *after;
    NSUInteger i;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }

    root = ItemsTempRoot(@"carry");
    path = [root stringByAppendingPathComponent: @".DS_Store"];
    ItemsWrite([root stringByAppendingPathComponent: @"a.txt"], @"a");
    ItemsWrite([root stringByAppendingPathComponent: @"b.txt"], @"b");
    for (i = 0; i < 3000; i++)
      {
        [big appendString: @"x"];
      }
    /* Records of codes the application does not own, on an existing item and on one it does
     * not know; the last one is far larger than a 4096 byte page. */
    r1 = rec(@"a.txt", @"cmmt", @"ustr", [DSFile ustrValue: @"a comment"]);
    r2 = rec(@"a.txt", @"zzzq", @"blob", foreignBlob);
    r3 = rec(@"b.txt", @"cmmt", @"ustr", [DSFile ustrValue: big]);
    r4 = rec(@"b.txt", @"zzzr", @"long", [NSData dataWithBytes: "\0\0\0\x2a" length: 4]);
    [[DSFile storeWithRawRecords: [NSArray arrayWithObjects: r1, r2, r3, r4, nil]] writeToFile: path atomically: NO];
    PASS([[DSFile fileAtPath: path] problem] == nil && [[[DSFile fileAtPath: path] records] count] == 4,
         "the crafted store parses with four records")

    win = ItemsOpen(client, root);
    ItemsCleanUp(client);
    ITEMS_WAIT([[[DSFile fileAtPath: path] recordsNamed: @"a.txt"] count] > 2, 5.0);
    ItemsClose(client, win);
    usleep(300000);
    after = [DSFile fileAtPath: path];
    PASS(after != nil && [after problem] == nil, "the store is still a valid store after the application saved (%s)",
         WTPStr([after problem]))
    PASS([after recordNamed: @"a.txt" code: @"Iloc"] != nil && [after recordNamed: @"b.txt" code: @"Iloc"] != nil,
         "the application added its own position records")
    PASS([[[after recordNamed: @"a.txt" code: @"cmmt"] raw] isEqual: r1],
         "Q-A-0031 a foreign comment record is carried forward byte for byte")
    PASS([[[after recordNamed: @"a.txt" code: @"zzzq"] raw] isEqual: r2],
         "Q-A-0031 a record of an unknown code is carried forward byte for byte")
    PASS([[[after recordNamed: @"b.txt" code: @"zzzr"] raw] isEqual: r4],
         "Q-A-0031 a foreign long record is carried forward byte for byte")
    PASS([[[after recordNamed: @"b.txt" code: @"cmmt"] raw] isEqual: r3],
         "Q-A-0023 an oversized record survives a save intact (%lu bytes)", (unsigned long)[r3 length])
    PASS([after recordsSorted] && [[after records] count] == [after recordCountWord],
         "Q-A-0023 the store with the oversized record is still sorted and complete")
    [fm removeItemAtPath: root error: NULL];

    /* Q-A-0026: a folder that cannot be written keeps the settings in memory. */
    if (geteuid() == 0)
      {
        SKIP("Q-A-0026 needs a user that file permissions bind (running as root)")
      }
    root = ItemsTempRoot(@"readonly");
    ItemsMakeFiles(root, 3);
    [fm setAttributes: [NSDictionary dictionaryWithObject: [NSNumber numberWithInt: 0555] forKey: NSFilePosixPermissions]
         ofItemAtPath: root error: NULL];
    win = ItemsOpen(client, root);
    PASS(win != nil, "a read-only folder opens")
    [client.app setViewType: WTPViewTypeList ofWindow: win];
    [client waitUntilIdle: 20.0];
    ItemsClose(client, win);
    PASS(![fm fileExistsAtPath: [root stringByAppendingPathComponent: @".DS_Store"]],
         "Q-A-0026 nothing could be written into the read-only folder")
    win = ItemsOpen(client, root);
    PASS([[[client windowNumbered: win] objectForKey: WTPWindowViewType] isEqual: WTPViewTypeList],
         "Q-A-0026 the list view chosen before the failed save is still the folder's view (%s)",
         WTPStr([[client windowNumbered: win] objectForKey: WTPWindowViewType]))
    ItemsClose(client, win);
    [fm setAttributes: [NSDictionary dictionaryWithObject: [NSNumber numberWithInt: 0755] forKey: NSFilePosixPermissions]
         ofItemAtPath: root error: NULL];
    [fm removeItemAtPath: root error: NULL];
  END_SET("Items: store carry forward")

  [pool release];
  return 0;
}
