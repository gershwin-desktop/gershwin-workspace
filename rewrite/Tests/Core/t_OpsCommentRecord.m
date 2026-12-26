/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* A comment travels into the destination folder's store as its record
 * (S-OPS-320): other readers show a comment only when the folder's store
 * holds it, so the attribute alone is not enough.  Copy, duplicate, move,
 * rename and the items inside a copied folder; a moved item leaves no
 * record under its old name. */

#import "GSFileMetadata.h"
#import "GWDSStore.h"
#import "GWItemInfo.h"
#import "OpsTestSupport.h"
#import "Testing.h"

/* The comment as the attribute keeps it, without any record. */
static void SetCommentAttribute(NSString *path, NSString *comment)
{
  GSFileMetadata *metadata = [[[GSFileMetadata alloc] init] autorelease];
  [metadata setFinderComment:comment];
  [metadata writeToFileAtPath:path error:NULL];
}

static NSString *Record(NSString *folder, NSString *name)
{
  GWDSStore *store = [GWDSStore storeAtPath:P(folder, @".DS_Store")];
  return [store stringForName:name code:@"cmmt"];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *root = MakeTempFolder();
  NSString *src = P(root, @"src");
  NSString *dst = P(root, @"dst");
  NSString *other = P(root, @"other");
  MakeFolder(root, @"src");
  MakeFolder(root, @"dst");
  MakeFolder(root, @"other");
  GWOperationQueue *queue = MakeQueue(root);
  ScriptedDelegate *d = [[ScriptedDelegate new] autorelease];

  WriteText(P(src, @"a.txt"), @"a");
  SetCommentAttribute(P(src, @"a.txt"), @"the comment of a");
  WriteText(P(src, @"plain.txt"), @"p");
  MakeFolder(src, @"f");
  /* A name that sorts before the store's own name. */
  WriteText(P(P(src, @"f"), @"#inner.txt"), @"i");
  SetCommentAttribute(P(P(src, @"f"), @"#inner.txt"), @"the comment inside");
  WriteText(P(P(src, @"f"), @"z.txt"), @"z");
  SetCommentAttribute(P(P(src, @"f"), @"z.txt"), @"the last comment");
  [[GWDSStore new] writeToPath:P(P(src, @"f"), @".DS_Store")];

  START_SET("copy")
  GWOperation *op = Run(queue, GWOperationKindCopy, src, dst, @[ @"a.txt", @"plain.txt", @"f" ], d);
  PASS(op.state == GWOperationStateDone, "the copy ends");
  PASS_EQUAL(Record(dst, @"a.txt"), @"the comment of a", "a copied file has its comment record");
  PASS(Record(dst, @"plain.txt") == nil, "a file without a comment has no record");
  PASS_EQUAL(Record(P(dst, @"f"), @"#inner.txt"), @"the comment inside",
             "an item inside a copied folder has its record");
  PASS_EQUAL(Record(P(dst, @"f"), @"z.txt"), @"the last comment",
             "every commented item inside has its record");
  PASS([d.errors count] == 0, "the folder's own store copies without a clash");
  END_SET("copy")

  START_SET("duplicate")
  GWOperation *op = Run(queue, GWOperationKindDuplicate, src, src, @[ @"a.txt" ], d);
  PASS(op.state == GWOperationStateDone, "the duplicate ends");
  PASS_EQUAL(Record(src, @"a copy.txt"), @"the comment of a", "a duplicate has its comment record");
  END_SET("duplicate")

  START_SET("move")
  [GWItemInfo setComment:@"the comment of a" ofPath:P(src, @"a.txt") error:NULL];
  PASS_EQUAL(Record(src, @"a.txt"), @"the comment of a", "the source has its record");
  GWOperation *op = Run(queue, GWOperationKindMove, src, other, @[ @"a.txt" ], d);
  PASS(op.state == GWOperationStateDone, "the move ends");
  PASS_EQUAL(Record(other, @"a.txt"), @"the comment of a", "a moved file has its comment record");
  PASS(Record(src, @"a.txt") == nil, "no record stays under the old place");
  END_SET("move")

  START_SET("rename")
  GWOperation *op = RunRequest(queue,
                               [GWOperationRequest renameRequestFrom:P(other, @"a.txt")
                                                                  to:P(other, @"b.txt")],
                               d, NULL);
  PASS(op.state == GWOperationStateDone, "the rename ends");
  PASS_EQUAL(Record(other, @"b.txt"), @"the comment of a", "the new name has the record");
  PASS(Record(other, @"a.txt") == nil, "the old name has none");
  END_SET("rename")

  [[NSFileManager defaultManager] removeItemAtPath:root error:NULL];
  [pool release];
  return 0;
}
