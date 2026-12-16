/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Name clashes and item errors (S-OPS-101, 103 to 111, 906, 907): what is
 * asked, what each answer does, and the headless policy. */

#import "OpsTestSupport.h"
#import "Testing.h"
#include <string.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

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
  NSString *root = MakeTempFolder();
  GWOperationQueue *queue = MakeQueue(root);
  NSString *src, *dst;
  ScriptedDelegate *d;
  GWOperation *op;

  START_SET("the question")
  src = Fresh(root, @"s1");
  dst = Fresh(root, @"d1");
  WriteText(P(src, @"f"), @"new");
  WriteText(P(dst, @"f"), @"old");
  MakeFolder(src, @"dir");
  MakeFolder(dst, @"dir");
  MakeFolder(src, @"mix");
  WriteText(P(dst, @"mix"), @"file");
  d = [[ScriptedDelegate new] autorelease];
  [d.conflictAnswers addObjectsFromArray:@[
    Answer(GWConflictChoiceSkip, NO), Answer(GWConflictChoiceSkip, NO),
    Answer(GWConflictChoiceSkip, NO)
  ]];
  op = Run(queue, GWOperationKindCopy, src, dst, @[ @"f", @"dir", @"mix" ], d);
  PASS([d.conflicts count] == 3, "each clash is asked")
  GWOperationConflict *files = [d.conflicts objectAtIndex:0];
  GWOperationConflict *folders = [d.conflicts objectAtIndex:1];
  GWOperationConflict *mixed = [d.conflicts objectAtIndex:2];
  PASS(files.type == GWConflictTypeFiles && folders.type == GWConflictTypeFolders &&
           mixed.type == GWConflictTypeMixed,
       "the question knows the kind of clash")
  NSArray *all = @[ @0, @1, @2, @3, @4 ];
  PASS([folders.choices isEqual:all] && folders.defaultChoice == GWConflictChoiceMerge,
       "two folders: Merge, Keep Both, Skip, Replace, Stop with Merge the default")
  PASS(![files.choices containsObject:@(GWConflictChoiceMerge)] &&
           files.defaultChoice == GWConflictChoiceKeepBoth,
       "otherwise no Merge and Keep Both is the default")
  PASS([files.choices indexOfObject:@(GWConflictChoiceReplace)] > 1,
       "Replace is never the default nor next to it")
  PASS(files.isCopy, "the question knows it is a copy")
  PASS([ReadText(P(dst, @"f")) isEqual:@"old"], "Skip leaves the existing item")

  MakeFolder(root, @"lk");
  WriteText(P(root, @"lk/dir"), @"x");
  RemoveFolder(P(root, @"lk/dir"));
  MakeFolder(P(root, @"lk"), @"dir");
  d = [[ScriptedDelegate new] autorelease];
  [d.conflictAnswers addObject:Answer(GWConflictChoiceSkip, NO)];
  op = Run(queue, GWOperationKindLink, src, P(root, @"lk"), @[ @"dir" ], d);
  PASS([d.conflicts count] == 1 &&
           ![[[d.conflicts objectAtIndex:0] choices] containsObject:@(GWConflictChoiceMerge)],
       "a link is never merged")
  END_SET("the question")

  START_SET("answers")
  src = Fresh(root, @"s2");
  dst = Fresh(root, @"d2");
  WriteText(P(src, @"r.txt"), @"new");
  WriteText(P(dst, @"r.txt"), @"old");
  d = [[ScriptedDelegate new] autorelease];
  [d.conflictAnswers addObject:Answer(GWConflictChoiceKeepBoth, NO)];
  op = Run(queue, GWOperationKindCopy, src, dst, @[ @"r.txt" ], d);
  PASS([ReadText(P(dst, @"r.txt")) isEqual:@"old"] &&
           [ReadText(P(dst, @"r copy.txt")) isEqual:@"new"],
       "Keep Both gives the incoming item the copy name")

  WriteText(P(dst, @"._r.txt"), @"oldside");
  d = [[ScriptedDelegate new] autorelease];
  [d.conflictAnswers addObject:Answer(GWConflictChoiceReplace, NO)];
  op = Run(queue, GWOperationKindCopy, src, dst, @[ @"r.txt" ], d);
  PASS([ReadText(P(dst, @"r.txt")) isEqual:@"new"], "Replace puts the new item in place")
  PASS(!Exists(P(dst, @"._r.txt")), "the old item's sidecar goes with it")
  NSArray *left = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:dst error:NULL];
  PASS([left count] == 2, "nothing set aside is left behind")

  MakeFolder(dst, @"blocked");
  WriteText(P(dst, @"blocked/keep"), @"keep");
  MakeSocket(P(src, @"blocked"));
  d = [[ScriptedDelegate new] autorelease];
  [d.conflictAnswers addObject:Answer(GWConflictChoiceReplace, NO)];
  op = Run(queue, GWOperationKindCopy, src, dst, @[ @"blocked" ], d);
  PASS([ReadText(P(dst, @"blocked/keep")) isEqual:@"keep"] && [d.errors count] == 1,
       "a failed Replace puts the original back and reports an item error")
  left = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:dst error:NULL];
  PASS([left count] == 3, "and leaves nothing set aside")

  src = Fresh(root, @"s3");
  dst = Fresh(root, @"d3");
  WriteText(P(src, @"a"), @"a");
  WriteText(P(src, @"b"), @"b");
  WriteText(P(dst, @"a"), @"x");
  WriteText(P(dst, @"b"), @"x");
  d = [[ScriptedDelegate new] autorelease];
  [d.conflictAnswers addObject:Answer(GWConflictChoiceStop, NO)];
  op = Run(queue, GWOperationKindCopy, src, dst, @[ @"a", @"b" ], d);
  PASS(op.isStopped && [d.conflicts count] == 1 && [ReadText(P(dst, @"b")) isEqual:@"x"],
       "Stop in a question ends the whole operation")
  d = [[ScriptedDelegate new] autorelease];
  [d.conflictAnswers addObject:Answer((GWConflictChoice)42, NO)];
  op = Run(queue, GWOperationKindCopy, src, dst, @[ @"a" ], d);
  PASS(op.isStopped, "an answer not among the choices is taken as Stop")
  op = Run(queue, GWOperationKindCopy, src, dst, @[ @"a", @"b" ], nil);
  PASS(op.isStopped && [ReadText(P(dst, @"a")) isEqual:@"x"],
       "with no delegate a conflict stops the operation")
  END_SET("answers")

  START_SET("apply to all")
  src = Fresh(root, @"s4");
  dst = Fresh(root, @"d4");
  for (NSString *n in @[ @"1", @"2", @"3" ]) {
    WriteText(P(src, n), @"new");
    WriteText(P(dst, n), @"old");
  }
  MakeFolder(src, @"4");
  MakeFolder(dst, @"4");
  WriteText(P(dst, @"4/precious"), @"keep");
  d = [[ScriptedDelegate new] autorelease];
  [d.conflictAnswers addObject:Answer(GWConflictChoiceReplace, YES)];
  [d.conflictAnswers addObject:Answer(GWConflictChoiceSkip, NO)];
  op = Run(queue, GWOperationKindCopy, src, dst, @[ @"1", @"2", @"3", @"4" ], d);
  PASS([ReadText(P(dst, @"3")) isEqual:@"new"], "Apply to All holds for later file clashes")
  PASS([d.conflicts count] == 2 &&
           ((GWOperationConflict *)[d.conflicts lastObject]).type == GWConflictTypeFolders,
       "a folder clash is still asked after Replace All for files")
  PASS([ReadText(P(dst, @"4/precious")) isEqual:@"keep"], "so no folder is silently replaced")

  src = Fresh(root, @"s5");
  dst = Fresh(root, @"d5");
  WriteText(P(src, @"f"), @"new");
  WriteText(P(dst, @"f"), @"old");
  MakeFolder(src, @"g");
  MakeFolder(dst, @"g");
  WriteText(P(dst, @"g/keep"), @"keep");
  GWOperationRequest *req = [GWOperationRequest requestWithKind:GWOperationKindCopy
                                                         source:src
                                                    destination:dst
                                                          names:@[ @"f", @"g" ]];
  req.options = GWOperationOptionOverwrite;
  d = [[ScriptedDelegate new] autorelease];
  [d.conflictAnswers addObject:Answer(GWConflictChoiceMerge, NO)];
  op = RunRequest(queue, req, d, NULL);
  PASS([ReadText(P(dst, @"f")) isEqual:@"new"] && [d.conflicts count] == 1 &&
           [ReadText(P(dst, @"g/keep")) isEqual:@"keep"],
       "the overwrite option replaces files only and still asks for folders")
  END_SET("apply to all")

  START_SET("merge")
  src = Fresh(root, @"s6");
  dst = Fresh(root, @"d6");
  [[NSFileManager defaultManager] createDirectoryAtPath:P(src, @"top/sub/deep")
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  [[NSFileManager defaultManager] createDirectoryAtPath:P(dst, @"top/sub/deep")
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  WriteText(P(src, @"top/sub/deep/new"), @"n");
  WriteText(P(src, @"top/sub/clash"), @"incoming");
  WriteText(P(dst, @"top/sub/clash"), @"existing");
  WriteText(P(dst, @"top/only-here"), @"stay");
  d = [[ScriptedDelegate new] autorelease];
  [d.conflictAnswers addObject:Answer(GWConflictChoiceMerge, NO)];
  [d.conflictAnswers addObject:Answer(GWConflictChoiceReplace, NO)];
  op = Run(queue, GWOperationKindMove, src, dst, @[ @"top" ], d);
  PASS([d.conflicts count] == 2 &&
           ((GWOperationConflict *)[d.conflicts lastObject]).type == GWConflictTypeFiles,
       "folders inside a merge merge without asking; only the file clash is asked")
  PASS([ReadText(P(dst, @"top/sub/deep/new")) isEqual:@"n"] &&
           [ReadText(P(dst, @"top/sub/clash")) isEqual:@"incoming"],
       "the merged items arrive")
  PASS([ReadText(P(dst, @"top/only-here")) isEqual:@"stay"], "items only the destination has stay")
  PASS(!Exists(P(src, @"top")), "a move that merged removes the emptied source folders")
  PASS([op.removedSourceFolders count] == 3 &&
           [[op.removedSourceFolders objectAtIndex:0] isEqual:P(src, @"top")],
       "the removed folders are listed parents first")
  END_SET("merge")

  START_SET("errors")
  src = Fresh(root, @"s7");
  dst = Fresh(root, @"d7");
  op = Run(queue, GWOperationKindCopy, src, src, @[ @"x" ], nil);
  PASS(op == nil, "a request naming a missing item is refused")

  for (NSString *n in @[ @"a", @"b", @"c" ]) {
    MakeSocket(P(src, n));
  }
  d = [[ScriptedDelegate new] autorelease];
  [d.errorAnswers addObject:@(GWErrorChoiceSkip)];
  [d.errorAnswers addObject:@(GWErrorChoiceSkipAll)];
  op = Run(queue, GWOperationKindCopy, src, dst, @[ @"a", @"b", @"c" ], d);
  PASS([d.errors count] == 2, "Skip asks again next time; Skip All does not")
  PASS([op.skippedPaths count] == 3 && op.state == GWOperationStateDone,
       "skipped items are listed and the operation completes")
  NSError *e = [d.errors objectAtIndex:0];
  PASS([[e userInfo] objectForKey:GWOperationErrorPathKey] != nil, "the error names its path")
  NSString *sentence = [[e userInfo] objectForKey:NSLocalizedFailureReasonErrorKey];
  PASS([sentence hasSuffix:@"."] &&
           [[sentence substringToIndex:1] isEqual:[[sentence substringToIndex:1] uppercaseString]],
       "the reason is given as a sentence")
  d = [[ScriptedDelegate new] autorelease];
  [d.errorAnswers addObject:@(GWErrorChoiceStop)];
  op = Run(queue, GWOperationKindCopy, src, dst, @[ @"a", @"b" ], d);
  PASS(op.isStopped && [d.errors count] == 1, "Stop ends the operation at the first error")
  op = Run(queue, GWOperationKindCopy, src, dst, @[ @"a", @"b" ], nil);
  PASS([op.skippedPaths count] == 2 && !op.isStopped, "with no delegate errors are skipped")

  if (getuid() != 0) {
    WriteText(P(src, @"p"), @"p");
    WriteText(P(src, @"q"), @"q");
    chmod([P(src, @"p") fileSystemRepresentation], 0000);
    chmod([P(src, @"q") fileSystemRepresentation], 0000);
    GWOperationRequest *perm = [GWOperationRequest requestWithKind:GWOperationKindCopy
                                                            source:src
                                                       destination:dst
                                                             names:@[ @"p", @"q" ]];
    perm.options = GWOperationOptionSkipPermissionErrors;
    d = [[ScriptedDelegate new] autorelease];
    op = RunRequest(queue, perm, d, NULL);
    PASS([d.errors count] == 0 && [op.skippedPaths count] == 2,
         "skip-permission-errors skips them without asking")
  }

  src = Fresh(root, @"s8");
  dst = Fresh(root, @"d8");
  MakeFolder(src, @"partial");
  WriteText(P(src, @"partial/ok"), @"ok");
  MakeSocket(P(src, @"partial/sock"));
  queue.treatsMovesAsCrossVolume = YES;
  op = Run(queue, GWOperationKindMove, src, dst, @[ @"partial" ], nil);
  queue.treatsMovesAsCrossVolume = NO;
  PASS(Exists(P(src, @"partial/sock")) && Exists(P(src, @"partial/ok")) &&
           Exists(P(dst, @"partial/ok")),
       "an item that lost a file is not removed from its source by a move across volumes")

  WriteText(P(src, @"whole"), @"w");
  queue.treatsMovesAsCrossVolume = YES;
  op = Run(queue, GWOperationKindMove, src, dst, @[ @"whole" ], nil);
  queue.treatsMovesAsCrossVolume = NO;
  PASS(!Exists(P(src, @"whole")) && Exists(P(dst, @"whole")), "a complete one is removed")

  src = Fresh(root, @"s9");
  WriteText(P(src, @"same"), @"same");
  symlink([src fileSystemRepresentation], [P(root, @"alias9") fileSystemRepresentation]);
  d = [[ScriptedDelegate new] autorelease];
  op = Run(queue, GWOperationKindCopy, src, P(root, @"alias9"), @[ @"same" ], d);
  PASS(op == nil || ([d.conflicts count] == 0 && [ReadText(P(src, @"same")) isEqual:@"same"]),
       "a source that is its own destination is never merged or replaced")
  END_SET("errors")

  RemoveFolder(root);
  [pool release];
  return 0;
}
