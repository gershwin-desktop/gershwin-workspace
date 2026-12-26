/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The helper files ".finf/name" and ".rsrc/name" travel with their item in
 * every operation. */

#import "GWClassicFile.h"
#import "OpsTestSupport.h"
#import "Testing.h"

/* A file with a Finder information and fork helper. */
static void MakeClassic(NSString *folder, NSString *name, NSString *text)
{
  WriteText(P(folder, name), text);
  for (NSString *kind in GWClassicHelperNames()) {
    NSString *helper = GWClassicHelperPath(P(folder, name), kind);
    mkdir([[helper stringByDeletingLastPathComponent] fileSystemRepresentation], 0755);
    WriteText(helper, [NSString stringWithFormat:@"%@ %@", kind, text]);
  }
}

static BOOL HasHelpers(NSString *folder, NSString *name, NSString *text)
{
  for (NSString *kind in GWClassicHelperNames()) {
    NSString *want = [NSString stringWithFormat:@"%@ %@", kind, text];
    if (![ReadText(GWClassicHelperPath(P(folder, name), kind)) isEqualToString:want]) {
      return NO;
    }
  }
  return YES;
}

static BOOL NoHelpers(NSString *folder, NSString *name)
{
  return !Exists(GWClassicHelperPath(P(folder, name), @".finf")) &&
         !Exists(GWClassicHelperPath(P(folder, name), @".rsrc"));
}

static void Operations(NSString *root, NSString *other)
{
  NSString *src = P(root, @"src");
  NSString *dst = P(other, @"dst");
  MakeFolder(root, @"src");
  MakeFolder(other, @"dst");
  GWOperationQueue *queue = MakeQueue(root);
  ScriptedDelegate *d = [[ScriptedDelegate new] autorelease];

  MakeClassic(src, @"a", @"A");
  GWOperation *op = Run(queue, GWOperationKindCopy, src, dst, @[ @"a" ], d);
  PASS(op.state == GWOperationStateDone && HasHelpers(dst, @"a", @"A"),
       "a copy brings the helpers");
  PASS(HasHelpers(src, @"a", @"A"), "and leaves the source its own");

  Run(queue, GWOperationKindDuplicate, src, nil, @[ @"a" ], d);
  NSArray *names = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:src error:NULL];
  NSString *copy = nil;
  for (NSString *name in names) {
    if (![name hasPrefix:@"."] && ![name isEqualToString:@"a"]) {
      copy = name;
    }
  }
  PASS(copy != nil && HasHelpers(src, copy, @"A"), "a duplicate has helpers of its own");

  GWOperationRequest *rename = [GWOperationRequest requestWithKind:GWOperationKindRename
                                                            source:src
                                                       destination:src
                                                             names:@[ copy ]];
  rename.targetNames = @[ @"renamed" ];
  RunRequest(queue, rename, d, NULL);
  PASS(HasHelpers(src, @"renamed", @"A") && NoHelpers(src, copy),
       "a rename takes the helpers along");

  MakeClassic(src, @"m", @"M");
  /* A helper left behind by some other program is not the newcomer's. */
  mkdir([P(dst, @".finf") fileSystemRepresentation], 0755);
  WriteText(P(dst, @".finf/plain"), @"stale");
  WriteText(P(src, @"plain"), @"p");
  op = Run(queue, GWOperationKindMove, src, dst, @[ @"m", @"plain" ], d);
  PASS(op.state == GWOperationStateDone && HasHelpers(dst, @"m", @"M") && NoHelpers(src, @"m"),
       "a move takes the helpers along");
  PASS(NoHelpers(dst, @"plain"), "a stale helper does not attach to a moved file");

  op = Run(queue, GWOperationKindTrash, dst, nil, @[ @"m" ], d);
  NSString *trash = P(root, @"Trash");
  PASS(HasHelpers(trash, @"m", @"M") && NoHelpers(dst, @"m"), "the Trash gets the helpers");
  PASS(![queue.trash.visibleNames containsObject:@".finf"] &&
           ![queue.trash.visibleNames containsObject:@".rsrc"],
       "and does not show them as items");
  Run(queue, GWOperationKindPutBack, trash, nil, @[ @"m" ], d);
  PASS(HasHelpers(dst, @"m", @"M") && NoHelpers(trash, @"m"), "put back restores them");

  Run(queue, GWOperationKindDelete, dst, nil, @[ @"m" ], d);
  PASS(!Exists(P(dst, @"m")) && NoHelpers(dst, @"m"), "deleting removes them");

  /* A folder merged into one that has the same names inside. */
  MakeFolder(src, @"tree");
  MakeClassic(P(src, @"tree"), @"one", @"1");
  MakeFolder(dst, @"tree");
  MakeClassic(P(dst, @"tree"), @"two", @"2");
  d = [[ScriptedDelegate new] autorelease];
  [d.conflictAnswers addObject:Answer(GWConflictChoiceMerge, NO)];
  op = Run(queue, GWOperationKindMove, src, dst, @[ @"tree" ], d);
  PASS(op.state == GWOperationStateDone && [d.conflicts count] == 1,
       "merging asks nothing about the helper folders");
  PASS(HasHelpers(P(dst, @"tree"), @"one", @"1") && HasHelpers(P(dst, @"tree"), @"two", @"2"),
       "both sets of helpers are there");
  PASS(!Exists(P(src, @"tree")), "the emptied folder is gone");

  MakeClassic(src, @"r", @"new");
  MakeClassic(dst, @"r", @"old");
  [d.conflictAnswers addObject:Answer(GWConflictChoiceReplace, NO)];
  op = Run(queue, GWOperationKindMove, src, dst, @[ @"r" ], d);
  PASS(op.state == GWOperationStateDone && HasHelpers(dst, @"r", @"new") && NoHelpers(src, @"r"),
       "a replaced file gets the new helpers");

  RemoveFolder(P(root, @"src"));
  RemoveFolder(P(other, @"dst"));
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *root = MakeTempFolder();

  START_SET("same file system")
  Operations(root, root);
  END_SET("same file system")

  START_SET("across file systems")
  struct stat a;
  struct stat b;
  NSString *other = @"/dev/shm/gwclassic-test";
  [[NSFileManager defaultManager] createDirectoryAtPath:other
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  if (stat([other fileSystemRepresentation], &a) != 0 ||
      stat([root fileSystemRepresentation], &b) != 0 || a.st_dev == b.st_dev) {
    SKIP("no second file system to move to");
  }
  RemoveFolder(P(root, @"Trash"));
  Operations(root, other);
  RemoveFolder(other);
  END_SET("across file systems")

  RemoveFolder(root);
  [pool release];
  return 0;
}
