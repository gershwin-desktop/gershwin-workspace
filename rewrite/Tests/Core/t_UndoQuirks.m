/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Rules of the undo history that the main undo test does not name: what is
 * never recorded (Q-A-0100) and what undo does not check (Q-A-0104). */

#import "OpsTestSupport.h"
#import "Testing.h"
#include <sys/stat.h>

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *root = MakeTempFolder();
  NSString *a = P(root, @"a");
  MakeFolder(root, @"a");
  GWOperationQueue *queue = MakeQueue(root);
  GWUndoStack *stack = queue.undoStack;
  NSError *error = nil;
  GWOperation *op;

  START_SET("Q-A-0100 Trash deletes are not undoable")
  WriteText(P(a, @"gone"), @"x");
  op = Run(queue, GWOperationKindTrash, a, nil, @[ @"gone" ], nil);
  [stack removeAllRecords];
  PASS(Exists(P(queue.trash.path, @"gone")), "an item is in the Trash");
  ScriptedDelegate *d = [[ScriptedDelegate new] autorelease];
  op = RunRequest(queue,
                  [GWOperationRequest requestWithKind:GWOperationKindEmptyTrash
                                               source:queue.trash.path
                                          destination:queue.trash.path
                                                names:@[]],
                  d, NULL);
  PASS(!Exists(P(queue.trash.path, @"gone")), "Empty Trash erased it");
  PASS(stack.undoCount == 0, "emptying the Trash leaves nothing to undo");
  WriteText(P(a, @"d2"), @"x");
  op = Run(queue, GWOperationKindTrash, a, nil, @[ @"d2" ], nil);
  [stack removeAllRecords];
  d = [[ScriptedDelegate new] autorelease];
  op = Run(queue, GWOperationKindDelete, queue.trash.path, nil, @[ @"d2" ], d);
  PASS(!Exists(P(queue.trash.path, @"d2")) && stack.undoCount == 0,
       "deleting an item inside the Trash is not recorded either");
  END_SET("Q-A-0100 Trash deletes are not undoable")

  START_SET("Q-A-0104 a merged folder is not checked as an item")
  NSString *s = P(root, @"ms");
  NSString *t = P(root, @"mt");
  NSFileManager *fm = [NSFileManager defaultManager];
  [fm createDirectoryAtPath:P(s, @"top") withIntermediateDirectories:YES attributes:nil error:NULL];
  [fm createDirectoryAtPath:P(t, @"top") withIntermediateDirectories:YES attributes:nil error:NULL];
  WriteText(P(s, @"top/one"), @"1");
  WriteText(P(t, @"top/mine"), @"stay");
  ScriptedDelegate *merge = [[ScriptedDelegate new] autorelease];
  [merge.conflictAnswers addObject:Answer(GWConflictChoiceMerge, NO)];
  op = Run(queue, GWOperationKindMove, s, t, @[ @"top" ], merge);
  PASS(Exists(P(t, @"top/one")), "the item moved into the merged folder");
  /* Another folder of the same name takes the merged folder's place, the
   * items keeping their identity (a rename keeps the inode). */
  [fm createDirectoryAtPath:P(t, @"top2") withIntermediateDirectories:NO attributes:nil error:NULL];
  rename([P(t, @"top/one") fileSystemRepresentation], [P(t, @"top2/one") fileSystemRepresentation]);
  rename([P(t, @"top/mine") fileSystemRepresentation],
         [P(t, @"top2/mine") fileSystemRepresentation]);
  rmdir([P(t, @"top") fileSystemRepresentation]);
  rename([P(t, @"top2") fileSystemRepresentation], [P(t, @"top") fileSystemRepresentation]);
  error = nil;
  NSArray *ops = [queue undoWithDelegate:nil error:&error];
  if (ops != nil) {
    SpinUntilDone(ops, 10);
  }
  PASS(ops != nil && error == nil, "undo is not stopped by the merged folder being another one");
  PASS([ReadText(P(s, @"top/one")) isEqual:@"1"] && !Exists(P(t, @"top/one")),
       "the item that moved goes back");
  PASS([ReadText(P(t, @"top/mine")) isEqual:@"stay"], "the destination's own item stays");
  END_SET("Q-A-0104 a merged folder is not checked as an item")

  (void)op;
  RemoveFolder(root);
  [pool release];
  return 0;
}
