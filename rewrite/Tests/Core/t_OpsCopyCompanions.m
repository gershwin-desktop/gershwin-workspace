/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* A copy carries an item's "._" sidecar, its classic helper files and its
 * comment (S-OPS-302, S-OPS-320, Q-A-0283), and asks the file system for
 * them only where a folder has any: a folder of plain files is listed
 * once, not asked half a dozen questions per item (S-OPS-321). */

#import "GWItemInfo.h"
#import "OpsTestSupport.h"
#import "Testing.h"

static NSString *Text(NSString *path)
{
  return [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:NULL];
}

static GWOperation *Copy(GWOperationQueue *queue, NSString *from, NSString *to, NSArray *names)
{
  GWOperation *op = [queue addRequest:[GWOperationRequest requestWithKind:GWOperationKindCopy
                                                                   source:from
                                                              destination:to
                                                                    names:names]
                             delegate:[[ScriptedDelegate new] autorelease]
                                error:NULL];
  SpinUntilDone(@[ op ], 30);
  return op;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *root = MakeTempFolder();
  GWOperationQueue *queue = MakeQueue(root);

  START_SET("S-OPS-321 plain items cost no question about companions")
  NSString *plain = P(root, @"plain");
  NSString *into = P(root, @"into");
  MakeFolder(root, @"plain");
  MakeFolder(root, @"into");
  NSMutableArray *names = [NSMutableArray array];
  for (int i = 0; i < 300; i++) {
    NSString *name = [NSString stringWithFormat:@"p%03d.txt", i];
    WriteText(P(plain, name), @"plain");
    [names addObject:name];
  }
  MakeFolder(plain, @"tree");
  for (int i = 0; i < 50; i++) {
    WriteText(P(P(plain, @"tree"), [NSString stringWithFormat:@"t%02d.txt", i]), @"deep");
  }
  [names addObject:@"tree"];
  NSUInteger before = [GWOperation companionProbeCount];
  GWOperation *op = Copy(queue, plain, into, names);
  NSUInteger probes = [GWOperation companionProbeCount] - before;
  PASS(op.error == nil && [Text(P(into, @"p299.txt")) isEqual:@"plain"] &&
           [Text(P(into, @"tree/t49.txt")) isEqual:@"deep"],
       "three hundred files and a folder of fifty are copied")
  PASS(probes < 10, "without a question per item about sidecars, helpers and comments (%lu)",
       (unsigned long)probes)
  PASS([[op completedItems] count] == 301, "and each top item is recorded (%lu)",
       (unsigned long)[[op completedItems] count])
  END_SET("S-OPS-321 plain items cost no question about companions")

  START_SET("S-OPS-321 companions travel from a folder that has them")
  NSString *rich = P(root, @"rich");
  NSString *out = P(root, @"out");
  MakeFolder(root, @"rich");
  MakeFolder(root, @"out");
  NSMutableArray *names = [NSMutableArray array];
  for (int i = 0; i < 40; i++) {
    NSString *name = [NSString stringWithFormat:@"r%02d.txt", i];
    WriteText(P(rich, name), @"rich");
    [names addObject:name];
  }
  WriteText(P(rich, @"._r07.txt"), @"sidecar of seven");
  MakeFolder(rich, @".rsrc");
  MakeFolder(rich, @".finf");
  WriteText(P(rich, @".rsrc/r11.txt"), @"fork of eleven");
  WriteText(P(rich, @".finf/r11.txt"), @"info of eleven");
  BOOL commented = [GWItemInfo setComment:@"remember me" ofPath:P(rich, @"r23.txt") error:NULL];
  GWOperation *op = Copy(queue, rich, out, names);
  PASS(op.error == nil && [Text(P(out, @"r39.txt")) isEqual:@"rich"], "the files are copied")
  PASS([Text(P(out, @"._r07.txt")) isEqual:@"sidecar of seven"], "a sidecar goes with its item")
  PASS(![[NSFileManager defaultManager] fileExistsAtPath:P(out, @"._r08.txt")],
       "and none is made for an item that has none")
  PASS([Text(P(out, @".rsrc/r11.txt")) isEqual:@"fork of eleven"] &&
           [Text(P(out, @".finf/r11.txt")) isEqual:@"info of eleven"],
       "classic helper files go with their item")
  if (commented) {
    PASS([[GWItemInfo commentForPath:P(out, @"r23.txt")] isEqual:@"remember me"],
         "a comment goes with its item")
  }
  /* A stale helper under the name of a new item is not left to be taken
   * for the new item's. */
  NSString *again = P(root, @"again");
  MakeFolder(root, @"again");
  MakeFolder(again, @".rsrc");
  WriteText(P(again, @".rsrc/p000.txt"), @"stale");
  op = Copy(queue, P(root, @"plain"), again, @[ @"p000.txt", @"p001.txt" ]);
  PASS(op.error == nil && [Text(P(again, @"p000.txt")) isEqual:@"plain"] &&
           ![[NSFileManager defaultManager] fileExistsAtPath:P(again, @".rsrc/p000.txt")],
       "a helper left in the destination under an item's name is removed")
  END_SET("S-OPS-321 companions travel from a folder that has them")

  RemoveFolder(root);
  [pool drain];
  return 0;
}
