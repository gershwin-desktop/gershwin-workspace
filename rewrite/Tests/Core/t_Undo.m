/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Undo and Redo of file operations (S-OPS-501 to S-OPS-507). */

#import "OpsTestSupport.h"
#import "Testing.h"

static NSArray *Undo(GWOperationQueue *queue, NSError **error)
{
  NSArray *ops = [queue undoWithDelegate:nil error:error];
  if (ops != nil) {
    SpinUntilDone(ops, 10);
  }
  return ops;
}

static NSArray *Redo(GWOperationQueue *queue, NSError **error)
{
  NSArray *ops = [queue redoWithDelegate:nil error:error];
  if (ops != nil) {
    SpinUntilDone(ops, 10);
  }
  return ops;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *root = MakeTempFolder();
  NSString *a = P(root, @"a");
  NSString *b = P(root, @"b");
  MakeFolder(root, @"a");
  MakeFolder(root, @"b");
  GWOperationQueue *queue = MakeQueue(root);
  GWUndoStack *stack = queue.undoStack;
  NSError *error = nil;
  GWOperation *op;
  NSArray *ops;

  START_SET("what is recorded")
  WriteText(P(a, @"m"), @"m");
  op = Run(queue, GWOperationKindMove, a, b, @[ @"m" ], nil);
  PASS(stack.undoCount == 1 && stack.undoRecord.kind == GWOperationKindMove, "a move is recorded")
  PASS(stack.undoRecord.itemCount == 1 && [stack.undoRecord.firstName isEqual:@"m"],
       "the record names its item for the menu title")
  WriteText(P(a, @"d"), @"d");
  op = Run(queue, GWOperationKindDelete, a, nil, @[ @"d" ], nil);
  PASS(stack.undoCount == 1, "delete immediately is not undoable")
  WriteText(P(a, @"l"), @"l");
  op = Run(queue, GWOperationKindLink, a, b, @[ @"l" ], nil);
  PASS(stack.undoCount == 2 && stack.undoRecord.kind == GWOperationKindLink,
       "making a link is undoable")
  op = Run(queue, GWOperationKindTrash, b, nil, @[ @"m" ], nil);
  op = Run(queue, GWOperationKindPutBack, queue.trash.path, nil, @[ @"m" ], nil);
  PASS(stack.undoRecord.titleKind == GWOperationKindMove, "a put back reads as a move")
  [stack removeAllRecords];
  END_SET("what is recorded")

  START_SET("history")
  GWUndoStack *small = [[[GWUndoStack alloc] init] autorelease];
  PASS(small.limit == 20, "the history holds twenty operations")
  WriteText(P(a, @"h"), @"h");
  for (int i = 0; i < 22; i++) {
    op = Run(queue, GWOperationKindDuplicate, a, a, @[ @"h" ], nil);
  }
  PASS(stack.undoCount == 20, "the oldest goes beyond twenty")
  Undo(queue, &error);
  PASS(stack.redoCount == 1 && stack.undoCount == 19, "undo moves the record to the redo list")
  PASS(Exists(P(queue.trash.path, @"h copy 22")) && !Exists(P(a, @"h copy 22")),
       "undoing a duplicate moves the copy to the Trash, never deletes it")
  op = Run(queue, GWOperationKindDuplicate, a, a, @[ @"h" ], nil);
  PASS(stack.redoCount == 0, "a new action empties the redo list")
  [stack removeAllRecords];
  END_SET("history")

  START_SET("undo")
  WriteText(P(a, @"u"), @"u");
  op = Run(queue, GWOperationKindMove, a, b, @[ @"u" ], nil);
  NSUInteger before = stack.undoCount;
  ops = Undo(queue, &error);
  PASS([ops count] == 1 && Exists(P(a, @"u")) && !Exists(P(b, @"u")), "undo moves it back")
  PASS(stack.undoCount == before - 1, "undoing never records itself")
  ops = Redo(queue, &error);
  PASS(Exists(P(b, @"u")) && !Exists(P(a, @"u")), "redo moves it again")
  PASS(stack.undoCount == before, "and can be undone again")

  op =
      RunRequest(queue, [GWOperationRequest renameRequestFrom:P(b, @"u") to:P(b, @"v")], nil, NULL);
  Undo(queue, &error);
  PASS(Exists(P(b, @"u")) && !Exists(P(b, @"v")), "a rename is renamed back")

  op = Run(queue, GWOperationKindTrash, b, nil, @[ @"u" ], nil);
  Undo(queue, &error);
  PASS(Exists(P(b, @"u")) && ![queue.trash.visibleNames containsObject:@"u"],
       "a trashed item is put back")

  WriteText(P(b, @"c"), @"c");
  op = Run(queue, GWOperationKindCopy, b, a, @[ @"c" ], nil);
  Undo(queue, &error);
  PASS(!Exists(P(a, @"c")) && Exists(P(b, @"c")) && Exists(P(queue.trash.path, @"c")),
       "a copy is undone by moving it to the Trash")

  op = RunRequest(queue,
                  [GWOperationRequest requestToCreate:GWOperationKindNewFolder
                                             inFolder:a
                                                 name:@"untitled folder"],
                  nil, NULL);
  PASS([stack.undoRecord kind] == GWOperationKindNewFolder, "a new folder is recorded")
  Undo(queue, &error);
  PASS(!Exists(P(a, @"untitled folder")), "and is undone through the Trash")

  WriteText(P(a, @"k"), @"new");
  WriteText(P(b, @"k"), @"old");
  ScriptedDelegate *keep = [[ScriptedDelegate new] autorelease];
  [keep.conflictAnswers addObject:Answer(GWConflictChoiceKeepBoth, NO)];
  op = Run(queue, GWOperationKindMove, a, b, @[ @"k" ], keep);
  Undo(queue, &error);
  PASS([ReadText(P(a, @"k")) isEqual:@"new"] && [ReadText(P(b, @"k")) isEqual:@"old"] &&
           !Exists(P(b, @"k copy")),
       "an item renamed by Keep Both goes back under its own name")
  END_SET("undo")

  START_SET("checks")
  WriteText(P(a, @"z"), @"z");
  op = Run(queue, GWOperationKindMove, a, b, @[ @"z" ], nil);
  unsigned long long moved = InodeOf(P(b, @"z"));
  [[NSFileManager defaultManager] removeItemAtPath:P(b, @"z") error:NULL];
  error = nil;
  PASS(Undo(queue, &error) == nil && [error code] == GWOperationErrorItemGone,
       "an item that is gone stops the undo")
  PASS(stack.undoRecord != nil && [stack.undoRecord.firstName isEqual:@"z"], "the record stays")
  /* The file system may hand the freed inode to the next file; keep
   * making files until one has another. */
  for (int i = 0; i < 8; i++) {
    WriteText(P(b, [NSString stringWithFormat:@"pad%d", i]), @"other");
    if (InodeOf(P(b, [NSString stringWithFormat:@"pad%d", i])) != moved) {
      rename([P(b, [NSString stringWithFormat:@"pad%d", i]) fileSystemRepresentation],
             [P(b, @"z") fileSystemRepresentation]);
      break;
    }
  }
  error = nil;
  PASS(Undo(queue, &error) == nil && [error code] == GWOperationErrorItemReplaced,
       "an item replaced by another of the same name stops the undo")
  [[NSFileManager defaultManager] removeItemAtPath:P(b, @"z") error:NULL];
  [stack removeAllRecords];

  WriteText(P(a, @"t"), @"t");
  op = Run(queue, GWOperationKindMove, a, b, @[ @"t" ], nil);
  WriteText(P(a, @"t"), @"squatter");
  error = nil;
  PASS(Undo(queue, &error) == nil && [error code] == GWOperationErrorNameTaken,
       "a taken name stops the undo")
  [[NSFileManager defaultManager] removeItemAtPath:P(a, @"t") error:NULL];

  ScriptedDelegate *hold = [[ScriptedDelegate new] autorelease];
  hold.holdConfirmation = YES;
  GWOperation *blocker = [queue addRequest:[GWOperationRequest requestWithKind:GWOperationKindDelete
                                                                        source:b
                                                                   destination:nil
                                                                         names:@[ @"t" ]]
                                  delegate:hold
                                     error:&error];
  SpinUntilDone(@[], 0.2);
  error = nil;
  PASS(Undo(queue, &error) == nil && [error code] == GWOperationErrorInUse,
       "undo is refused while another operation works on the items")
  hold.heldReply(NO);
  SpinUntilDone(@[ blocker ], 5);
  [stack removeAllRecords];
  END_SET("checks")

  START_SET("merged move")
  NSString *s = P(root, @"ms");
  NSString *t = P(root, @"mt");
  [[NSFileManager defaultManager] createDirectoryAtPath:P(s, @"top/sub")
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  [[NSFileManager defaultManager] createDirectoryAtPath:P(t, @"top/sub")
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  chmod([P(s, @"top") fileSystemRepresentation], 0750);
  WriteText(P(s, @"top/one"), @"1");
  WriteText(P(s, @"top/sub/two"), @"2");
  WriteText(P(t, @"top/mine"), @"stay");
  ScriptedDelegate *merge = [[ScriptedDelegate new] autorelease];
  [merge.conflictAnswers addObject:Answer(GWConflictChoiceMerge, NO)];
  op = Run(queue, GWOperationKindMove, s, t, @[ @"top" ], merge);
  PASS(!Exists(P(s, @"top")), "the merged source folders are gone")
  ops = Undo(queue, &error);
  PASS([ops count] == 2, "one undo operation per pair of folders")
  PASS([ReadText(P(s, @"top/one")) isEqual:@"1"] && [ReadText(P(s, @"top/sub/two")) isEqual:@"2"],
       "the items go back into folders made again")
  PASS([[[NSFileManager defaultManager] attributesOfItemAtPath:P(s, @"top")
                                                         error:NULL] filePosixPermissions] == 0750,
       "with their permissions")
  PASS([ReadText(P(t, @"top/mine")) isEqual:@"stay"] && !Exists(P(t, @"top/one")),
       "the destination keeps only its own items")
  END_SET("merged move")

  (void)op;
  RemoveFolder(root);
  [pool release];
  return 0;
}
