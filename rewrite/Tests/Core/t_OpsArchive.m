/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Compress and Extract as operations (S-OPS-701 to S-OPS-706): a round
 * trip keeps names with spaces and accents, outputs are numbered and never
 * replace anything, members that would leave the folder are refused, a
 * failure or a Stop leaves nothing behind, and progress is reported. */

#import "GWArchiving.h"
#import "OpsTestSupport.h"
#import "Testing.h"

/* What folder holds, hidden names too, sorted. */
static NSArray *Listing(NSString *folder)
{
  return [[[NSFileManager defaultManager] contentsOfDirectoryAtPath:folder error:NULL]
      sortedArrayUsingSelector:@selector(compare:)];
}

/* The scratch outputs in the temporary folder (S-OPS-701 writes there when
 * it is on the same file system). */
static NSArray *Scratch(void)
{
  return [Listing(NSTemporaryDirectory())
      filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"SELF BEGINSWITH '.gw-'"]];
}

static GWOperation *Archive(GWOperationQueue *queue, GWOperationKind kind, NSString *folder,
                            NSArray *names, ScriptedDelegate *delegate)
{
  GWOperation *op = [queue addRequest:[GWOperationRequest requestWithKind:kind
                                                                   source:folder
                                                              destination:folder
                                                                    names:names]
                             delegate:delegate
                                error:NULL];
  if (op != nil) {
    SpinUntilDone(@[ op ], 120);
  }
  return op;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *root = MakeTempFolder();
  GWOperationQueue *queue = MakeQueue(root);
  ScriptedDelegate *delegate = [[ScriptedDelegate new] autorelease];
  BOOL haveTool = GWArchiveToolPath(@"bsdtar", nil) != nil;

  START_SET("S-OPS-701 compress then extract")
  if (!haveTool) {
    SKIP("bsdtar is not installed")
  }
  NSString *work = P(root, @"work");
  MakeFolder(root, @"work");
  NSString *odd = @"sp ace \u00fc";
  MakeFolder(work, odd);
  WriteText(P(P(work, odd), @"a.txt"), @"hello");
  WriteText(P(work, @"-dash.txt"), @"dash");
  GWOperation *op = Archive(queue, GWOperationKindCompress, work, @[ odd, @"-dash.txt" ], delegate);
  PASS(op != nil && op.state == GWOperationStateDone && op.error == nil,
       "Compress of two items ends without error (%s)",
       [[op.error localizedDescription] UTF8String]);
  PASS_EQUAL(Listing(work), (@[ @"-dash.txt", @"Archive.zip", odd ]),
             "Archive.zip appears and nothing hidden is left");
  PASS_EQUAL([[op.completedItems firstObject] toPath], P(work, @"Archive.zip"),
             "the operation names the archive it made");
  PASS([[delegate.progressValues lastObject] doubleValue] <= 1.0, "progress stays in range");
  op = Archive(queue, GWOperationKindCompress, work, @[ odd, @"-dash.txt" ], delegate);
  PASS(Exists(P(work, @"Archive 2.zip")), "a second Compress numbers its archive");

  NSString *out = P(root, @"out");
  MakeFolder(root, @"out");
  [[NSFileManager defaultManager] moveItemAtPath:P(work, @"Archive.zip")
                                          toPath:P(out, @"Archive.zip")
                                           error:NULL];
  op = Archive(queue, GWOperationKindExtract, out, @[ @"Archive.zip" ], delegate);
  PASS(op.state == GWOperationStateDone && op.error == nil, "Extract ends without error (%s)",
       [[op.error localizedDescription] UTF8String]);
  PASS_EQUAL(Listing(out), (@[ @"Archive", @"Archive.zip" ]),
             "several items go into a folder named after the archive, nothing hidden is left");
  PASS_EQUAL(ReadText(P(P(P(out, @"Archive"), odd), @"a.txt")), @"hello",
             "the round trip keeps names with spaces and accents");
  PASS_EQUAL(ReadText(P(P(out, @"Archive"), @"-dash.txt")), @"dash",
             "and a name that starts with a dash");
  NSDictionary *status = [op status];
  PASS([[status objectForKey:GWOperationTotalObjectsKey] unsignedLongLongValue] >= 3 &&
           [[status objectForKey:GWOperationProgressKey] doubleValue] == 1.0,
       "the listing gave the totals and the bar ends full");
  op = Archive(queue, GWOperationKindExtract, out, @[ @"Archive.zip" ], delegate);
  PASS(Exists(P(out, @"Archive 2")), "a second Extract numbers its folder");

  /* A lone top folder is the result itself. */
  op = Archive(queue, GWOperationKindCompress, work, @[ odd ], delegate);
  NSString *lone = [odd stringByAppendingString:@".zip"];
  PASS(Exists(P(work, lone)), "one item gives name.zip");
  [[NSFileManager defaultManager] moveItemAtPath:P(work, lone)
                                          toPath:P(out, @"renamed.zip")
                                           error:NULL];
  op = Archive(queue, GWOperationKindExtract, out, @[ @"renamed.zip" ], delegate);
  PASS_EQUAL(Listing(P(out, odd)), @[ @"a.txt" ],
             "a lone top folder becomes the result under its own name");
  PASS(!Exists(P(out, @"renamed")), "not under the archive's");
  END_SET("S-OPS-701 compress then extract")

  START_SET("S-OPS-702 one compressed file")
  NSString *gz = P(root, @"gz");
  MakeFolder(root, @"gz");
  WriteText(P(gz, @"notes.txt"), @"compressed");
  if (RunShell([NSString stringWithFormat:@"cd '%@' && gzip notes.txt", gz]) != 0) {
    SKIP("gzip is not installed")
  }
  GWOperation *op = Archive(queue, GWOperationKindExtract, gz, @[ @"notes.txt.gz" ], delegate);
  PASS(op.state == GWOperationStateDone, "a .gz file is extracted (%s)",
       [[op.error localizedDescription] UTF8String]);
  PASS_EQUAL(ReadText(P(gz, @"notes.txt")), @"compressed", "into the file it holds");
  op = Archive(queue, GWOperationKindExtract, gz, @[ @"notes.txt.gz" ], delegate);
  PASS_EQUAL(ReadText(P(gz, @"notes 2.txt")), @"compressed",
             "numbered before the extension when taken");
  PASS_EQUAL(Listing(gz), (@[ @"notes 2.txt", @"notes.txt", @"notes.txt.gz" ]),
             "nothing hidden is left");
  END_SET("S-OPS-702 one compressed file")

  START_SET("S-OPS-704 members that would leave the folder")
  if (!haveTool) {
    SKIP("bsdtar is not installed")
  }
  NSString *evil = P(root, @"evil");
  MakeFolder(root, @"evil");
  WriteText(P(evil, @"f.txt"), @"e");
  RunShell([NSString stringWithFormat:@"cd '%@' && bsdtar -cf up.tar -s ',^,../,' f.txt && "
                                      @"bsdtar -cPf abs.tar '%@/f.txt' && rm f.txt",
                                      evil, evil]);
  NSArray *before = Listing(evil);
  GWOperation *op = Archive(queue, GWOperationKindExtract, evil, @[ @"up.tar" ], delegate);
  PASS(op.state == GWOperationStateFailed && op.error.code == GWOperationErrorArchiveUnsafeMember,
       "a member with .. is refused (%s)", [[op.error localizedRecoverySuggestion] UTF8String]);
  op = Archive(queue, GWOperationKindExtract, evil, @[ @"abs.tar" ], delegate);
  PASS(op.state == GWOperationStateFailed && op.error.code == GWOperationErrorArchiveUnsafeMember,
       "an absolute member is refused");
  PASS_EQUAL(Listing(evil), before, "and nothing is written");
  PASS(!Exists(P(root, @"f.txt")), "above the folder neither");
  END_SET("S-OPS-704 members that would leave the folder")

  START_SET("S-OPS-705 a damaged archive")
  if (!haveTool) {
    SKIP("bsdtar is not installed")
  }
  NSString *bad = P(root, @"bad");
  MakeFolder(root, @"bad");
  WriteText(P(bad, @"bad.zip"), @"this is no archive at all");
  GWOperation *op = Archive(queue, GWOperationKindExtract, bad, @[ @"bad.zip" ], delegate);
  PASS(op.state == GWOperationStateFailed && op.error.code == GWOperationErrorArchiveFailed,
       "fails with one error");
  PASS([[op.error localizedDescription] rangeOfString:@"bad.zip"].location != NSNotFound &&
           [[op.error localizedRecoverySuggestion] length] > 0,
       "that names the archive and says why (%s)",
       [[op.error localizedRecoverySuggestion] UTF8String]);
  PASS_EQUAL(Listing(bad), @[ @"bad.zip" ], "and leaves nothing behind");
  /* An item that cannot be read fails the whole archive. */
  MakeFolder(bad, @"locked");
  WriteText(P(P(bad, @"locked"), @"secret.txt"), @"s");
  chmod([P(P(bad, @"locked"), @"secret.txt") fileSystemRepresentation], 0);
  if (access([P(P(bad, @"locked"), @"secret.txt") fileSystemRepresentation], R_OK) == 0) {
    SKIP("running as root, every file can be read")
  }
  op = Archive(queue, GWOperationKindCompress, bad, @[ @"locked" ], delegate);
  PASS(op.state == GWOperationStateFailed, "a file that cannot be read fails the compression");
  PASS_EQUAL(Listing(bad), (@[ @"bad.zip", @"locked" ]), "and no partial archive is left");
  chmod([P(P(bad, @"locked"), @"secret.txt") fileSystemRepresentation], 0644);
  END_SET("S-OPS-705 a damaged archive")

  START_SET("S-OPS-209 Stop removes what was written")
  if (!haveTool) {
    SKIP("bsdtar is not installed")
  }
  NSString *big = P(root, @"big");
  MakeFolder(root, @"big");
  MakeFolder(big, @"data");
  RunShell([NSString
      stringWithFormat:@"cd '%@/data' && for i in 1 2 3 4 5 6 7 8; do "
                       @"dd if=/dev/urandom of=part$i bs=1048576 count=12 2>/dev/null; done",
                       big]);
  NSArray *scratch = Scratch();
  ScriptedDelegate *stopper = [[ScriptedDelegate new] autorelease];
  stopper.stopAtFirstProgress = YES;
  GWOperation *op = Archive(queue, GWOperationKindCompress, big, @[ @"data" ], stopper);
  PASS(op.state == GWOperationStateDone && op.isStopped &&
           op.error.code == GWOperationErrorUserCancelled,
       "a stopped compression ends as stopped, not failed");
  PASS_EQUAL(Listing(big), @[ @"data" ], "and leaves no archive, hidden or not");
  /* An archive big enough to stop in the middle of. */
  op = Archive(queue, GWOperationKindCompress, big, @[ @"data" ], delegate);
  PASS(Exists(P(big, @"data.zip")), "the full compression makes data.zip");
  [[NSFileManager defaultManager] removeItemAtPath:P(big, @"data") error:NULL];
  op = Archive(queue, GWOperationKindExtract, big, @[ @"data.zip" ], stopper);
  PASS(op.isStopped && op.state == GWOperationStateDone, "a stopped extraction ends as stopped");
  PASS_EQUAL(Listing(big), @[ @"data.zip" ], "and leaves nothing it wrote");
  PASS_EQUAL(Scratch(), scratch, "not in the temporary folder either");
  END_SET("S-OPS-209 Stop removes what was written")

  START_SET("S-OPS-007 the queue's checks")
  GWOperation *op = [queue addRequest:[GWOperationRequest requestWithKind:GWOperationKindExtract
                                                                   source:root
                                                              destination:P(root, @"nowhere")
                                                                    names:@[ @"work" ]]
                             delegate:delegate
                                error:NULL];
  PASS(op == nil, "a destination that is no folder is refused");
  PASS(queue.undoStack.undoRecord == nil, "Compress and Extract leave nothing to undo");
  END_SET("S-OPS-007 the queue's checks")

  RemoveFolder(root);
  [pool release];
  return 0;
}
