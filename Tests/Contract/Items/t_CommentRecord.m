/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_CommentRecord.m - a comment travels with a copy or a move into the
 * store of the folder the item lands in (S-OPS-320): other systems show a
 * comment only when that store holds its record, so the attribute alone is
 * not enough.  A moved item leaves no record under its old place. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "WTPClient.h"
#import "ItemsSupport.h"
#import "DSParse.h"
#include "DSParse.inc"
#if defined(__linux__)
#import <sys/xattr.h>
#endif

static NSFileManager *fm;

static NSString *in_(NSString *folder, NSString *name)
{
  return [folder stringByAppendingPathComponent: name];
}

/* The comment as the attribute keeps it (a binary property list), without
 * any record in a store. */
static BOOL setComment(NSString *path, NSString *comment)
{
#if defined(__linux__)
  NSData *data = [NSPropertyListSerialization dataWithPropertyList: comment
                                                             format: NSPropertyListBinaryFormat_v1_0
                                                            options: 0
                                                              error: NULL];

  return data != nil
    && setxattr([path fileSystemRepresentation], "user.com.apple.metadata:kMDItemFinderComment",
                [data bytes], [data length], 0) == 0;
#else
  return NO;
#endif
}

static BOOL hasRecord(NSString *folder, NSString *name, NSString *comment)
{
  DSRecord *record = [[DSFile fileAtPath: in_(folder, @".DS_Store")] recordNamed: name code: @"cmmt"];

  if (comment == nil)
    {
      return record == nil;
    }
  return [[record value] isEqual: [DSFile ustrValue: comment]];
}

static BOOL drag(WTPClient *client, NSString *src, NSString *dst, NSString *name, NSString *modifiers)
{
  NSNumber *win = ItemsOpen(client, src);
  NSDictionary *answer = [client.app dragItems: [NSArray arrayWithObject: name]
                                      inWindow: win
                                        toPath: dst
                                     modifiers: modifiers];
  BOOL ok = [WTPClient succeeded: answer];

  ITEMS_WAIT([fm fileExistsAtPath: in_(dst, name)], 20.0);
  [client waitUntilIdle: 20.0];
  ItemsClose(client, win);
  return ok;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  fm = [NSFileManager defaultManager];
  START_SET("Items: comment records")
    NSString *root, *src, *dst, *other;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    root = ItemsTempRoot(@"cmmt");
    src = in_(root, @"src");
    dst = in_(root, @"dst");
    other = in_(root, @"other");
    [fm createDirectoryAtPath: src withIntermediateDirectories: YES attributes: nil error: NULL];
    [fm createDirectoryAtPath: dst withIntermediateDirectories: YES attributes: nil error: NULL];
    [fm createDirectoryAtPath: other withIntermediateDirectories: YES attributes: nil error: NULL];
    ItemsWrite(in_(src, @"a.txt"), @"a");
    ItemsWrite(in_(src, @"m.txt"), @"m");
    if (!setComment(in_(src, @"a.txt"), @"the comment of a")
        || !setComment(in_(src, @"m.txt"), @"the comment of m"))
      {
        SKIP("this file system keeps no user attributes")
      }

    PASS(drag(client, src, dst, @"a.txt", @"alt"), "the copy drag is accepted")
    PASS(ITEMS_WAIT(hasRecord(dst, @"a.txt", @"the comment of a"), 10.0),
         "S-OPS-320 a copied file has its comment record in the destination's store")

    PASS(drag(client, src, other, @"m.txt", @""), "the move drag is accepted")
    PASS(ITEMS_WAIT(hasRecord(other, @"m.txt", @"the comment of m"), 10.0),
         "S-OPS-320 a moved file has its comment record in the destination's store")
    PASS(hasRecord(src, @"m.txt", nil), "S-OPS-320 no record stays under the moved item's old place")

    [fm removeItemAtPath: root error: NULL];
  END_SET("Items: comment records")

  [pool release];
  return 0;
}
