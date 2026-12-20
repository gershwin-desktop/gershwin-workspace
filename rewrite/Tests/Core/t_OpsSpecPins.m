/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Rules of the operations engine that the other operations tests do not
 * name one by one: the shape of a request (S-OPS-002), links inside the
 * items (S-OPS-006), the same item reached twice (S-OPS-107), what is
 * measured in bytes (S-OPS-206), one Stop for one operation (S-OPS-209), a
 * source that was swapped for a link (S-OPS-304), the change notices after
 * a Stop (S-OPS-601), the one end of an operation (S-OPS-802) and Redo
 * that keeps the rest of its list (S-OPS-507). */

#import "GWFileCopier.h"
#import "OpsTestSupport.h"
#import "Testing.h"
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

@interface PinNotices : NSObject
@property (nonatomic, retain) NSMutableArray *did;
@end

@implementation PinNotices
@synthesize did;
- (id)init
{
  self = [super init];
  if (self != nil) {
    did = [NSMutableArray new];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(didChange:)
                                                 name:GWFileSystemDidChangeNotification
                                               object:nil];
  }
  return self;
}
- (void)didChange:(NSNotification *)n
{
  [did addObject:[n userInfo]];
}
- (void)dealloc
{
  [[NSNotificationCenter defaultCenter] removeObserver:self];
  [did release];
  [super dealloc];
}
@end

/* A socket cannot be copied by anyone, root included: a dependable item
 * error. */
static void MakeSocket(NSString *path)
{
  int fd = socket(AF_UNIX, SOCK_STREAM, 0);
  struct sockaddr_un address;
  memset(&address, 0, sizeof(address));
  address.sun_family = AF_UNIX;
  strncpy(address.sun_path, [path fileSystemRepresentation], sizeof(address.sun_path) - 1);
  bind(fd, (struct sockaddr *)&address, sizeof(address));
  close(fd);
}

static NSString *Fresh(NSString *root, NSString *name)
{
  NSString *path = P(root, name);
  RemoveFolder(path);
  [[NSFileManager defaultManager] createDirectoryAtPath:path
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  return path;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *root = MakeTempFolder();
  GWOperationQueue *queue = MakeQueue(root);
  NSString *src, *dst;
  ScriptedDelegate *d;
  GWOperation *op;
  NSError *err = nil;

  START_SET("S-OPS-002 the shape of a request")
  GWOperationRequest *rename = [GWOperationRequest renameRequestFrom:@"/x/a/old.txt"
                                                                  to:@"/x/b/new.txt"];
  PASS(rename.kind == GWOperationKindRename && [rename.source isEqual:@"/x/a"] &&
           [rename.destination isEqual:@"/x/b"] && [rename.names isEqual:@[ @"old.txt" ]],
       "a rename names the old and the new place")
  PASS([rename.targetNames isEqual:@[ @"new.txt" ]], "and the new name")
  GWOperationRequest *recycle = [GWOperationRequest requestWithWorkspaceOperation:@"recycle"
                                                                           source:@"/x/a"
                                                                      destination:@"/ignored"
                                                                            files:@[ @"f" ]];
  PASS(recycle.destination == nil, "Move to Trash needs no destination of its own")
  GWOperationRequest *destroy = [GWOperationRequest requestWithWorkspaceOperation:@"destroy"
                                                                           source:@"/x/a"
                                                                      destination:@"/ignored"
                                                                            files:@[ @"f" ]];
  PASS(destroy.destination == nil && [destroy.source isEqual:@"/x/a"],
       "Delete works inside its source folder only")
  GWOperationRequest *dup = [GWOperationRequest requestWithWorkspaceOperation:@"duplicate"
                                                                       source:@"/x/a"
                                                                  destination:@"/ignored"
                                                                        files:@[ @"f" ]];
  PASS([dup.destination isEqual:@"/x/a"], "Duplicate puts its copy into the source folder")
  src = Fresh(root, @"s1");
  WriteText(P(src, @"t.txt"), @"t");
  op = Run(queue, GWOperationKindTrash, src, nil, @[ @"t.txt" ], nil);
  PASS([[[op.completedItems firstObject] toPath] hasPrefix:queue.trash.path],
       "a Trash request without a destination goes to the Trash")
  END_SET("S-OPS-002 the shape of a request")

  START_SET("S-OPS-006 links in the items are not resolved")
  src = Fresh(root, @"s2");
  dst = Fresh(root, @"d2");
  symlink([dst fileSystemRepresentation], [P(src, @"lnk") fileSystemRepresentation]);
  op = Run(queue, GWOperationKindCopy, src, dst, @[ @"lnk" ], nil);
  PASS(op != nil && op.state == GWOperationStateDone,
       "a link that leads into the destination is not a folder put into itself")
  PASS_EQUAL([fm pathContentOfSymbolicLinkAtPath:P(dst, @"lnk")], dst, "it is copied as the link")
  END_SET("S-OPS-006 links in the items are not resolved")

  START_SET("S-OPS-107 the same item reached twice")
  src = Fresh(root, @"s3");
  dst = Fresh(root, @"d3");
  MakeFolder(src, @"top");
  MakeFolder(dst, @"top");
  WriteText(P(src, @"top/x"), @"x");
  link([P(src, @"top/x") fileSystemRepresentation], [P(dst, @"top/x") fileSystemRepresentation]);
  d = [[ScriptedDelegate new] autorelease];
  [d.conflictAnswers addObject:Answer(GWConflictChoiceMerge, NO)];
  op = Run(queue, GWOperationKindCopy, src, dst, @[ @"top" ], d);
  PASS([d.conflicts count] == 1, "only the folders were asked about, never the same item")
  PASS([d.errors count] == 1 &&
           [[d.errors firstObject] code] == GWOperationErrorSameItem &&
           [[[d.errors firstObject] domain] isEqual:GWOperationErrorDomain],
       "it is an error of that item")
  PASS([ReadText(P(dst, @"top/x")) isEqual:@"x"] && [op.skippedPaths count] == 1,
       "which is skipped and leaves the item as it was")
  END_SET("S-OPS-107 the same item reached twice")

  START_SET("S-OPS-206 what is measured in bytes")
  src = Fresh(root, @"s4");
  dst = Fresh(root, @"d4");
  MakeFolder(src, @"tree");
  WriteText(P(src, @"tree/a"), @"12345");
  WriteText(P(src, @"tree/b"), @"123");
  op = Run(queue, GWOperationKindCopy, src, dst, @[ @"tree" ], nil);
  NSDictionary *status = [op status];
  PASS([[status objectForKey:GWOperationTotalBytesKey] unsignedLongLongValue] == 8 &&
           [[status objectForKey:GWOperationTotalObjectsKey] unsignedLongLongValue] == 3,
       "a copy counts the bytes of regular files and every folder entry")
  op = Run(queue, GWOperationKindDuplicate, src, src, @[ @"tree" ], nil);
  PASS([[[op status] objectForKey:GWOperationTotalBytesKey] unsignedLongLongValue] == 8,
       "a duplicate counts bytes too")
  op = Run(queue, GWOperationKindLink, src, dst, @[ @"tree" ], nil);
  PASS([[[op status] objectForKey:GWOperationTotalBytesKey] unsignedLongLongValue] == 0 &&
           [[[op status] objectForKey:GWOperationTotalObjectsKey] unsignedLongLongValue] >= 1,
       "a link is measured in items alone")
  op = Run(queue, GWOperationKindTrash, src, nil, @[ @"tree" ], nil);
  PASS([[[op status] objectForKey:GWOperationTotalBytesKey] unsignedLongLongValue] == 0 &&
           [[[op status] objectForKey:GWOperationTotalObjectsKey] unsignedLongLongValue] == 3,
       "a Trash move is measured in items alone")
  WriteText(P(dst, @"gone"), @"gone");
  d = [[ScriptedDelegate new] autorelease];
  op = Run(queue, GWOperationKindDelete, dst, nil, @[ @"gone" ], d);
  PASS([[[op status] objectForKey:GWOperationTotalBytesKey] unsignedLongLongValue] == 0,
       "a delete is measured in items alone")
  GWOperationRequest *noTotals = [GWOperationRequest requestWithKind:GWOperationKindCopy
                                                              source:src
                                                         destination:dst
                                                               names:@[ @"tree copy" ]];
  noTotals.options = GWOperationOptionSkipPreflight;
  op = RunRequest(queue, noTotals, nil, NULL);
  PASS(op != nil && [[[op status] objectForKey:GWOperationTotalObjectsKey] unsignedLongLongValue] == 0,
       "S-OPS-906 skip-preflight counts nothing beforehand")
  END_SET("S-OPS-206 what is measured in bytes")

  START_SET("S-OPS-209 one Stop ends one operation")
  src = Fresh(root, @"s5");
  MakeFolder(src, @"many");
  for (int i = 0; i < 30; i++) {
    WriteFile(P(src, @"many"), [NSString stringWithFormat:@"f%02d", i], 256 << 10);
  }
  WriteText(P(src, @"small"), @"s");
  NSString *outA = Fresh(root, @"outA");
  NSString *outB = Fresh(root, @"outB");
  ScriptedDelegate *stopper = [[ScriptedDelegate new] autorelease];
  stopper.stopAtFirstProgress = YES;
  ScriptedDelegate *other = [[ScriptedDelegate new] autorelease];
  GWOperation *a = [queue addRequest:[GWOperationRequest requestWithKind:GWOperationKindCopy
                                                                  source:src
                                                             destination:outA
                                                                   names:@[ @"many" ]]
                            delegate:stopper
                               error:&err];
  GWOperation *b = [queue addRequest:[GWOperationRequest requestWithKind:GWOperationKindCopy
                                                                  source:src
                                                             destination:outB
                                                                   names:@[ @"small" ]]
                            delegate:other
                               error:&err];
  SpinUntilDone(@[ a, b ], 15);
  PASS(a != nil && b != nil && a.isStopped && !b.isStopped, "only the stopped operation is stopped")
  PASS(OpEnded(b) && [ReadText(P(outB, @"small")) isEqual:@"s"],
       "the other one runs to its end")
  PASS(stopper.finishCount == 1 && other.finishCount == 1, "each is reported finished once")
  PASS(a.stage == GWOperationStageComplete && [a.error code] == GWOperationErrorUserCancelled &&
           [[a.error domain] isEqual:GWOperationErrorDomain] && b.error == nil,
       "S-OPS-903 a stopped operation ends complete with a user-cancelled error")
  END_SET("S-OPS-209 one Stop ends one operation")

  START_SET("S-OPS-304 a source swapped for a link")
  src = Fresh(root, @"s6");
  WriteText(P(src, @"real"), @"secret");
  symlink([P(src, @"real") fileSystemRepresentation], [P(src, @"swapped") fileSystemRepresentation]);
  BOOL copied = GWCopyFileData(P(src, @"swapped"), P(src, @"out"), nil, nil, NULL, &err);
  PASS(!copied && !Exists(P(src, @"out")), "a link put in the source's place is not followed")
  PASS([[err domain] isEqual:NSPOSIXErrorDomain], "and the refusal has the POSIX shape")
  END_SET("S-OPS-304 a source swapped for a link")

  START_SET("S-OPS-601 the notice after a Stop")
  src = Fresh(root, @"s7");
  dst = Fresh(root, @"d7");
  WriteText(P(src, @"a"), @"a");
  MakeSocket(P(src, @"b"));
  PinNotices *notices = [[PinNotices new] autorelease];
  d = [[ScriptedDelegate new] autorelease];
  [d.errorAnswers addObject:@(GWErrorChoiceStop)];
  op = Run(queue, GWOperationKindCopy, src, dst, @[ @"a", @"b" ], d);
  PASS(op.isStopped && Exists(P(dst, @"a")), "the first item was copied before the Stop")
  PASS([notices.did count] >= 1, "a stopped operation still says what it changed")
  PASS_EQUAL([[notices.did lastObject] objectForKey:@"operation"], @"copy",
             "with the operation's name")
  END_SET("S-OPS-601 the notice after a Stop")

  START_SET("S-OPS-802 the end is reported once")
  src = Fresh(root, @"s8");
  dst = Fresh(root, @"d8");
  WriteText(P(src, @"a"), @"a");
  WriteText(P(src, @"b"), @"b");
  WriteText(P(src, @"c"), @"c");
  RemoveFolder(P(src, @"b"));
  MakeSocket(P(src, @"b"));
  d = [[ScriptedDelegate new] autorelease];
  [queue.undoStack removeAllRecords];
  op = Run(queue, GWOperationKindCopy, src, dst, @[ @"a", @"b", @"c" ], d);
  PASS(OpEnded(op) && d.finishCount == 1, "an operation with an item error ends once")
  PASS(queue.undoStack.undoCount == 1, "and puts one record on the history")
  [queue.undoStack removeAllRecords];
  d = [[ScriptedDelegate new] autorelease];
  [d.errorAnswers addObject:@(GWErrorChoiceStop)];
  RemoveFolder(dst);
  MakeFolder(root, @"d8");
  op = Run(queue, GWOperationKindCopy, src, dst, @[ @"a", @"b", @"c" ], d);
  PASS(OpEnded(op) && d.finishCount == 1, "an operation ended early by Stop is reported once")
  END_SET("S-OPS-802 the end is reported once")

  START_SET("S-OPS-507 Redo keeps the rest of its list")
  src = Fresh(root, @"s9");
  dst = Fresh(root, @"d9");
  [queue.undoStack removeAllRecords];
  WriteText(P(src, @"one"), @"1");
  WriteText(P(src, @"two"), @"2");
  Run(queue, GWOperationKindMove, src, dst, @[ @"one" ], nil);
  Run(queue, GWOperationKindMove, src, dst, @[ @"two" ], nil);
  NSArray *ops = [queue undoWithDelegate:nil error:&err];
  SpinUntilDone(ops, 10);
  ops = [queue undoWithDelegate:nil error:&err];
  SpinUntilDone(ops, 10);
  PASS(queue.undoStack.redoCount == 2, "two undone actions wait for a redo")
  ops = [queue redoWithDelegate:nil error:&err];
  SpinUntilDone(ops, 10);
  PASS(queue.undoStack.redoCount == 1, "a redo keeps the rest of the list")
  PASS(Exists(P(dst, @"one")) && Exists(P(src, @"two")), "and did the action undone last first")
  END_SET("S-OPS-507 Redo keeps the rest of its list")

  RemoveFolder(root);
  [pool release];
  return 0;
}
