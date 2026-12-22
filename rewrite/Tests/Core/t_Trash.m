/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The Trash (S-OPS-312, S-OPS-401 to S-OPS-406): moving in without a
 * question, origins in the store, Put Back, delete and Empty Trash. */

#import "GWDSStore.h"
#import "OpsTestSupport.h"
#import "Testing.h"
#include <sys/wait.h>
#include <unistd.h>

static NSString *StoreString(NSString *trash, NSString *name, NSString *code)
{
  GWDSStore *store = [GWDSStore storeAtPath:P(trash, @".DS_Store")];
  GWDSRecord *record = [store recordForName:name code:code];
  if (record == nil || ![[record type] isEqual:@"ustr"]) {
    return nil;
  }
  NSData *value = [record value];
  if ([value length] < 4) {
    return nil;
  }
  const unsigned char *b = [value bytes];
  NSUInteger count =
      ((NSUInteger)b[0] << 24) | ((NSUInteger)b[1] << 16) | ((NSUInteger)b[2] << 8) | b[3];
  if (4 + count * 2 > [value length]) {
    return nil;
  }
  return [[[NSString alloc] initWithBytes:b + 4
                                   length:count * 2
                                 encoding:NSUTF16BigEndianStringEncoding] autorelease];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *root = MakeTempFolder();
  NSString *home = P(root, @"home");
  NSString *docs = P(home, @"docs");
  [[NSFileManager defaultManager] createDirectoryAtPath:docs
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  GWOperationQueue *queue = MakeQueue(root);
  GWTrash *trash = queue.trash;
  NSString *trashPath = trash.path;
  GWOperation *op;
  ScriptedDelegate *d;

  START_SET("the Trash folder")
  PASS_EQUAL([[[GWTrash defaultTrash] path] lastPathComponent], @".Trash",
             "the user's Trash is .Trash in the home folder")
  PASS_EQUAL([[[GWTrash defaultTrash] path] stringByDeletingLastPathComponent], NSHomeDirectory(),
             "inside the home folder")
  PASS([trash isEmpty], "a Trash that does not exist is empty")
  END_SET("the Trash folder")

  START_SET("S-CORE-079 nothing inside the Trash is renamed")
  PASS([trash renameRefusalForPath:P(trashPath, @"a.txt")] != nil,
       "an item in the Trash has a reason why it cannot be renamed")
  PASS([[trash renameRefusalForPath:P(trashPath, @"a.txt")] rangeOfString:@"Trash"].length > 0,
       "and the reason names the Trash")
  PASS([trash renameRefusalForPath:P(docs, @"a.txt")] == nil, "an item elsewhere has none")
  /* A client of the queue other than the window (the bus, a C caller) is
   * refused as well, before anything is renamed. */
  [[NSFileManager defaultManager] createDirectoryAtPath:trashPath
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  WriteText(P(trashPath, @"kept.txt"), @"kept");
  GWOperationRequest *renameInTrash = [GWOperationRequest requestWithKind:GWOperationKindRename
                                                                   source:trashPath
                                                              destination:trashPath
                                                                    names:@[ @"kept.txt" ]];
  renameInTrash.targetNames = @[ @"other.txt" ];
  NSError *refusal = nil;
  PASS([queue addRequest:renameInTrash delegate:nil error:&refusal] == nil &&
           [refusal code] == GWOperationErrorInTrash,
       "the queue refuses a rename inside the Trash")
  PASS_EQUAL([refusal localizedDescription], [trash renameRefusalForPath:P(trashPath, @"kept.txt")],
             "with the reason the user is told")
  PASS(Exists(P(trashPath, @"kept.txt")) && !Exists(P(trashPath, @"other.txt")),
       "and the item keeps its name")
  [[NSFileManager defaultManager] removeItemAtPath:P(trashPath, @"kept.txt") error:NULL];
  END_SET("S-CORE-079 nothing inside the Trash is renamed")

  START_SET("move to Trash")
  WriteText(P(docs, @"note.txt"), @"one");
  WriteText(P(docs, @"._note.txt"), @"side");
  d = [[ScriptedDelegate new] autorelease];
  op = Run(queue, GWOperationKindTrash, docs, nil, @[ @"note.txt" ], d);
  PASS(op.state == GWOperationStateDone && d.confirmCount == 0, "Move to Trash does not ask")
  PASS([ReadText(P(trashPath, @"note.txt")) isEqual:@"one"] && !Exists(P(docs, @"note.txt")),
       "the item is in the Trash")
  PASS(Exists(P(trashPath, @"._note.txt")), "with its sidecar")
  PASS_EQUAL(StoreString(trashPath, @"note.txt", @"ptbN"), @"note.txt",
             "ptbN holds the original name")
  NSString *folderForm = [[docs substringFromIndex:1] stringByAppendingString:@"/"];
  PASS_EQUAL(StoreString(trashPath, @"note.txt", @"ptbL"), folderForm,
             "ptbL holds the original folder without the leading slash, ending in a slash")
  PASS_EQUAL([trash originalPathForName:@"note.txt"], P(docs, @"note.txt"), "the origin reads back")
  PASS_EQUAL([trash visibleNames], @[ @"note.txt" ], "the store and sidecars are not visible items")

  WriteText(P(docs, @"note.txt"), @"two");
  d = [[ScriptedDelegate new] autorelease];
  op = Run(queue, GWOperationKindTrash, docs, nil, @[ @"note.txt" ], d);
  PASS([d.conflicts count] == 0 && [ReadText(P(trashPath, @"note copy.txt")) isEqual:@"two"],
       "a name already in the Trash keeps both, without a question")
  PASS_EQUAL([trash originalPathForName:@"note copy.txt"], P(docs, @"note.txt"),
             "the renamed item remembers its original name")
  END_SET("move to Trash")

  START_SET("Put Back")
  PASS([trash canPutBackNames:@[ @"note.txt" ]], "Put Back is possible when the origin is free")
  NSArray *mixed = @[ @"note.txt", @"unknown" ];
  PASS(![trash canPutBackNames:mixed],
       "an item without an origin disables it for the whole selection")
  WriteText(P(docs, @"note.txt"), @"blocker");
  PASS(![trash canPutBackNames:@[ @"note.txt" ]], "something at the original path disables it")
  [[NSFileManager defaultManager] removeItemAtPath:P(docs, @"note.txt") error:NULL];
  symlink("nowhere", [P(docs, @"note.txt") fileSystemRepresentation]);
  PASS(![trash canPutBackNames:@[ @"note.txt" ]], "a broken link there counts")
  [[NSFileManager defaultManager] removeItemAtPath:P(docs, @"note.txt") error:NULL];

  op = Run(queue, GWOperationKindPutBack, trashPath, nil, @[ @"note copy.txt" ], nil);
  PASS(op.state == GWOperationStateDone && [ReadText(P(docs, @"note.txt")) isEqual:@"two"],
       "Put Back moves the item home and renames it back")
  PASS([trash originalPathForName:@"note copy.txt"] == nil, "its record goes")
  PASS([trash originalPathForName:@"note.txt"] != nil, "other records stay")
  PASS(Run(queue, GWOperationKindPutBack, trashPath, nil, @[ @"note.txt" ], nil)
               .skippedPaths.count == 1,
       "Put Back onto a taken name does nothing to the item")

  MakeFolder(home, @"gone");
  WriteText(P(P(home, @"gone"), @"lost"), @"l");
  op = Run(queue, GWOperationKindTrash, P(home, @"gone"), nil, @[ @"lost" ], nil);
  RemoveFolder(P(home, @"gone"));
  PASS(![trash canPutBackNames:@[ @"lost" ]], "a missing original folder disables Put Back")

  [@"not a store" writeToFile:P(trashPath, @".DS_Store")
                   atomically:NO
                     encoding:NSUTF8StringEncoding
                        error:NULL];
  WriteText(P(docs, @"late.txt"), @"late");
  op = Run(queue, GWOperationKindTrash, docs, nil, @[ @"late.txt" ], nil);
  PASS(Exists(P(trashPath, @"late.txt")), "an unreadable store does not stop the Trash")
  PASS_EQUAL(ReadText(P(trashPath, @".DS_Store")), @"not a store", "and is left untouched")
  [[NSFileManager defaultManager] removeItemAtPath:P(trashPath, @".DS_Store") error:NULL];

  WriteText(P(docs, @"x"), @"x");
  op = Run(queue, GWOperationKindTrash, docs, nil, @[ @"x" ], nil);
  [[NSFileManager defaultManager] removeItemAtPath:P(trashPath, @"x") error:NULL];
  WriteText(P(docs, @"y"), @"y");
  op = Run(queue, GWOperationKindTrash, docs, nil, @[ @"y" ], nil);
  PASS([trash originalPathForName:@"x"] == nil && [trash originalPathForName:@"y"] != nil,
       "writing origins drops records of items no longer in the Trash")
  END_SET("Put Back")

  START_SET("delete and Empty Trash")
  MakeFolder(docs, @"tree");
  WriteText(P(docs, @"tree/leaf"), @"l");
  WriteText(P(docs, @"._tree"), @"s");
  d = [[ScriptedDelegate new] autorelease];
  op = Run(queue, GWOperationKindDelete, docs, nil, @[ @"tree" ], d);
  PASS(!Exists(P(docs, @"tree")) && !Exists(P(docs, @"._tree")),
       "delete removes the item, its contents and its sidecar")
  PASS(![[trash visibleNames] containsObject:@"tree"], "delete never moves to the Trash")
  PASS(d.confirmCount == 1, "delete asks first")

  d = [[ScriptedDelegate new] autorelease];
  op = Run(queue, GWOperationKindDelete, trashPath, nil, @[ @"y" ], d);
  PASS(!Exists(P(trashPath, @"y")), "delete applies inside the Trash")

  PASS(![trash isEmpty], "the Trash holds items")
  d = [[ScriptedDelegate new] autorelease];
  op = RunRequest(queue,
                  [GWOperationRequest requestWithKind:GWOperationKindEmptyTrash
                                               source:trashPath
                                          destination:trashPath
                                                names:@[]],
                  d, NULL);
  PASS(d.confirmCount == 1, "Empty Trash asks first")
  PASS([trash isEmpty] && [[trash visibleNames] count] == 0, "then erases every item")
  PASS([trash originalPathForName:@"note.txt"] == nil, "and the origins with them")
  END_SET("delete and Empty Trash")

  START_SET("one action on items of several folders")
  NSString *left = P(home, @"left");
  NSString *right = P(home, @"right");
  [[NSFileManager defaultManager] createDirectoryAtPath:left
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  [[NSFileManager defaultManager] createDirectoryAtPath:right
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  WriteText(P(left, @"l.txt"), @"l");
  WriteText(P(right, @"r.txt"), @"r");
  d = [[ScriptedDelegate new] autorelease];
  NSError *error = nil;
  NSArray *ops = [queue addRequests:@[
    [GWOperationRequest requestWithKind:GWOperationKindTrash
                                 source:left
                            destination:nil
                                  names:@[ @"l.txt" ]],
    [GWOperationRequest requestWithKind:GWOperationKindTrash
                                 source:right
                            destination:nil
                                  names:@[ @"r.txt" ]]
  ]
                           delegate:d
                              error:&error];
  PASS([ops count] == 2, "the requests of one action share the Trash without locking each other");
  SpinUntilDone(ops, 15);
  PASS(Exists(P(trashPath, @"l.txt")) && Exists(P(trashPath, @"r.txt")),
       "the items of both folders are in the Trash")
  PASS_EQUAL([trash originalPathForName:@"r.txt"], P(right, @"r.txt"), "each with its origin")
  PASS_EQUAL([trash originalPathForName:@"l.txt"], P(left, @"l.txt"), "for every folder")
  error = nil;
  ops = [queue addRequests:@[ [GWOperationRequest requestWithKind:GWOperationKindTrash
                                                           source:left
                                                      destination:nil
                                                            names:@[ @"gone.txt" ]] ]
                  delegate:d
                     error:&error];
  PASS(ops == nil && [error code] == GWOperationErrorMissingItem,
       "a refused request refuses the whole action")
  END_SET("one action on items of several folders")

  START_SET("Q-A-0142 programs trashing at the same time keep every origin")
  /* Each program records origins of its own names in the same Trash at
   * the same time; a read-modify-write of the store without a lock lets
   * one program's write drop what another just wrote. */
  NSString *shared = P(root, @"sharedTrash");
  [[NSFileManager defaultManager] createDirectoryAtPath:shared
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  const int programs = 6, rounds = 15;
  pid_t children[6];
  for (int p = 0; p < programs; p++) {
    children[p] = fork();
    if (children[p] == 0) {
      NSAutoreleasePool *inner = [NSAutoreleasePool new];
      GWTrash *mine = [[GWTrash alloc] initWithPath:shared];
      for (int r = 0; r < rounds; r++) {
        NSString *name = [NSString stringWithFormat:@"p%d-%d.txt", p, r];
        [[NSData data] writeToFile:P(shared, name) atomically:NO];
        [mine recordOrigins:@{ name : P(docs, name) }];
      }
      [inner release];
      _exit(0);
    }
  }
  for (int p = 0; p < programs; p++) {
    int status = 0;
    if (children[p] > 0) {
      waitpid(children[p], &status, 0);
    }
  }
  GWTrash *sharedTrash = [[GWTrash alloc] initWithPath:shared];
  int kept = 0;
  for (int p = 0; p < programs; p++) {
    for (int r = 0; r < rounds; r++) {
      NSString *name = [NSString stringWithFormat:@"p%d-%d.txt", p, r];
      if ([[sharedTrash originalPathForName:name] isEqual:P(docs, name)]) {
        kept++;
      }
    }
  }
  PASS(kept == programs * rounds, "every origin is kept (%d of %d)", kept, programs * rounds)
  END_SET("Q-A-0142 programs trashing at the same time keep every origin")

  RemoveFolder(root);
  [pool release];
  return 0;
}
