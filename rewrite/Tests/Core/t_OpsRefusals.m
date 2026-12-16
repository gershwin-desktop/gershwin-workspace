/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* What the queue refuses before anything starts, the locks between running
 * operations and the confirmation (S-OPS-004 to S-OPS-011, S-OPS-407). */

#import "OpsTestSupport.h"
#import "Testing.h"
#include <unistd.h>

@interface DidRecorder : NSObject
@property (nonatomic, retain) NSMutableArray *did;
@end
@implementation DidRecorder
@synthesize did;
- (id)init
{
  self = [super init];
  if (self != nil) {
    did = [NSMutableArray new];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(note:)
                                                 name:GWFileSystemDidChangeNotification
                                               object:nil];
  }
  return self;
}
- (void)note:(NSNotification *)n
{
  [did addObject:[n userInfo]];
}
@end

static NSInteger CodeOf(GWOperationQueue *queue, GWOperationRequest *request)
{
  NSError *error = nil;
  GWOperation *op = [queue addRequest:request delegate:nil error:&error];
  if (op != nil) {
    SpinUntilDone(@[ op ], 10);
    return 0;
  }
  return [error code];
}

static GWOperationRequest *Req(GWOperationKind kind, NSString *s, NSString *d, NSArray *names)
{
  return [GWOperationRequest requestWithKind:kind source:s destination:d names:names];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *root = MakeTempFolder();
  NSString *src = P(root, @"src");
  NSString *dst = P(root, @"dst");
  MakeFolder(root, @"src");
  MakeFolder(root, @"dst");
  GWOperationQueue *queue = MakeQueue(root);

  START_SET("refusals")
  DidRecorder *rec = [[DidRecorder new] autorelease];
  PASS(CodeOf(queue, Req(GWOperationKindCopy, src, dst, @[ @"ghost" ])) ==
           GWOperationErrorMissingItem,
       "a missing item refuses the request")
  NSDictionary *gone = [rec.did lastObject];
  PASS([[gone objectForKey:@"operation"] isEqual:@"destroy"] &&
           [[gone objectForKey:@"files"] containsObject:@"ghost"],
       "and the views are told it is gone as if deleted")
  PASS(CodeOf(queue, Req(GWOperationKindCopy, P(root, @"nofolder"), dst, @[ @"x" ])) ==
           GWOperationErrorMissingItem,
       "a missing source folder refuses the request")
  symlink("nowhere", [P(src, @"broken") fileSystemRepresentation]);
  PASS(CodeOf(queue, Req(GWOperationKindCopy, src, dst, @[ @"broken" ])) == 0,
       "a broken link counts as existing")

  MakeFolder(src, @"Documents");
  queue.protectedPaths = @[ P(src, @"Documents") ];
  PASS(CodeOf(queue, Req(GWOperationKindMove, src, dst, @[ @"Documents" ])) ==
           GWOperationErrorProtectedFolder,
       "moving a protected folder is refused")
  PASS(CodeOf(queue, Req(GWOperationKindTrash, src, nil, @[ @"Documents" ])) ==
           GWOperationErrorProtectedFolder,
       "trashing a protected folder is refused")
  PASS(CodeOf(queue, [GWOperationRequest renameRequestFrom:P(src, @"Documents")
                                                        to:P(src, @"Docs")]) ==
           GWOperationErrorProtectedFolder,
       "renaming a protected folder is refused")
  PASS(CodeOf(queue, Req(GWOperationKindCopy, src, dst, @[ @"Documents" ])) == 0,
       "copying a protected folder is allowed")
  queue.protectedPaths = @[];

  WriteText(P(src, @"f"), @"f");
  PASS(CodeOf(queue, Req(GWOperationKindMove, src, src, @[ @"f" ])) ==
           GWOperationErrorAlreadyInFolder,
       "a move into the folder the items are in is refused")
  symlink([src fileSystemRepresentation], [P(root, @"via") fileSystemRepresentation]);
  PASS(CodeOf(queue, Req(GWOperationKindCopy, src, P(root, @"via"), @[ @"f" ])) ==
           GWOperationErrorAlreadyInFolder,
       "the comparison resolves links in the folders")
  MakeFolder(src, @"box");
  MakeFolder(P(src, @"box"), @"inner");
  PASS(CodeOf(queue, Req(GWOperationKindMove, src, P(src, @"box/inner"), @[ @"box" ])) ==
           GWOperationErrorIntoItself,
       "a folder cannot be put into itself")
  GWOperationRequest *option = Req(GWOperationKindCopy, src, src, @[ @"f" ]);
  option.duplicatesInPlace = YES;
  PASS(CodeOf(queue, option) == 0 && Exists(P(src, @"f copy")),
       "an Option-drag into the same folder makes a duplicate")

  NSString *mount = nil;
  for (NSString *candidate in @[ @"/proc", @"/dev", @"/sys" ]) {
    unsigned long long a = 0;
    struct stat st1, st2;
    if (lstat([candidate fileSystemRepresentation], &st1) == 0 && lstat("/", &st2) == 0 &&
        st1.st_dev != st2.st_dev) {
      mount = candidate;
      a = 1;
    }
    (void)a;
  }
  if (mount != nil) {
    PASS(CodeOf(queue, Req(GWOperationKindTrash, @"/", nil, @[ [mount lastPathComponent] ])) ==
             GWOperationErrorIsVolume,
         "a mounted volume is not trashed")
  }
  PASS(CodeOf(queue, Req(GWOperationKindTrash, @"/", nil, @[ @"" ])) != 0,
       "the root file system is refused")
  END_SET("refusals")

  START_SET("locks")
  MakeFolder(root, @"big");
  for (int i = 0; i < 30; i++) {
    WriteFile(P(root, @"big"), [NSString stringWithFormat:@"b%02d", i], 512 << 10);
  }
  ScriptedDelegate *hold = [[ScriptedDelegate new] autorelease];
  GWOperationRequest *slow = Req(GWOperationKindDelete, root, nil, @[ @"big" ]);
  hold.holdConfirmation = YES;
  NSError *error = nil;
  GWOperation *running = [queue addRequest:slow delegate:hold error:&error];
  SpinUntilDone(@[], 0.2);
  PASS(running != nil && running.state == GWOperationStatePending && hold.confirmCount == 1,
       "a delete waits for its confirmation without blocking the caller")
  PASS(CodeOf(queue, Req(GWOperationKindCopy, P(root, @"big"), dst, @[ @"b00" ])) ==
           GWOperationErrorInUse,
       "what a pending delete will remove may not be touched")
  PASS(CodeOf(queue, Req(GWOperationKindCopy, src, dst, @[ @"f" ])) == 0,
       "unrelated paths are not locked")
  hold.heldReply(NO);
  SpinUntilDone(@[ running ], 5);
  PASS(OpEnded(running) && Exists(P(root, @"big/b00")), "a cancelled confirmation does nothing")
  PASS(running.completedItems.count == 0 && hold.finishCount == 1,
       "and the operation is reported finished")

  MakeFolder(root, @"dst2");
  MakeFolder(P(root, @"dst2"), @"big");
  GWOperationRequest *copyBig = Req(GWOperationKindCopy, root, P(root, @"dst2"), @[ @"big" ]);
  ScriptedDelegate *asker = [[ScriptedDelegate new] autorelease];
  asker.holdConflict = YES;
  running = [queue addRequest:copyBig delegate:asker error:&error];
  SpinUntilDone(@[], 0.3);
  PASS(running != nil && running.state == GWOperationStateWaiting,
       "an operation with a question up is waiting, not running")
  error = nil;
  PASS([queue addRequest:Req(GWOperationKindMove, root, dst, @[ @"big" ])
                delegate:nil
                   error:&error] == nil &&
           [error code] == GWOperationErrorInUse,
       "a running copy's source may not be moved away")
  PASS([[error domain] isEqual:GWOperationErrorDomain], "the refusal is an operations error")
  GWOperation *reader = [queue addRequest:Req(GWOperationKindCopy, root, dst, @[ @"big" ])
                                 delegate:nil
                                    error:&error];
  PASS(reader != nil, "but may still be read as the source of another copy")
  PASS([queue addRequest:Req(GWOperationKindCopy, src, P(root, @"dst2/big"), @[ @"f" ])
                delegate:nil
                   error:&error] == nil,
       "the destination of a running operation and what is inside it are locked")
  PASS(reader == nil || reader.state == GWOperationStatePending,
       "operations on the same volumes run one after the other")
  asker.heldConflictReply(GWConflictChoiceSkip, NO);
  SpinUntilDone(reader == nil ? @[ running ] : @[ running, reader ], 30);
  PASS([queue addRequest:Req(GWOperationKindMove, root, dst, @[ @"big" ])
                delegate:nil
                   error:&error] != nil,
       "the locks go with the operation")
  SpinUntilDone([queue operations], 30);
  END_SET("locks")

  START_SET("confirmation")
  WriteText(P(src, @"del"), @"x");
  ScriptedDelegate *d = [[ScriptedDelegate new] autorelease];
  GWOperation *op = Run(queue, GWOperationKindDelete, src, nil, @[ @"del" ], d);
  PASS(d.confirmCount == 1 && !Exists(P(src, @"del")), "delete asks, then deletes")
  WriteText(P(src, @"del"), @"x");
  d = [[ScriptedDelegate new] autorelease];
  GWOperationRequest *pre = Req(GWOperationKindDelete, src, nil, @[ @"del" ]);
  pre.confirmed = YES;
  op = RunRequest(queue, pre, d, NULL);
  PASS(d.confirmCount == 0 && !Exists(P(src, @"del")),
       "a caller that already asked is not asked again")
  WriteText(P(src, @"mv"), @"x");
  d = [[ScriptedDelegate new] autorelease];
  op = Run(queue, GWOperationKindMove, src, dst, @[ @"mv" ], d);
  PASS(d.confirmCount == 0, "a move does not ask")
  (void)op;
  END_SET("confirmation")

  RemoveFolder(root);
  [pool release];
  return 0;
}
