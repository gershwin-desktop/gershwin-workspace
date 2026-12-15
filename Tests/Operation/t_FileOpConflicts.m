/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-or-later
 *
 * t_FileOpConflicts.m - an item of a copy or a move whose name is taken at
 * the destination is asked about one at a time: a folder can be merged
 * into the folder there, any item can be kept beside the one there under a
 * new name, skipped or put in its place, or the operation stopped.  Replace
 * used to be the only way on, and it deleted a whole folder there to put a
 * folder holding a single file in its place.
 */
#import "FileOpInfo.h"
#import "GWFileUndoRecord.h"
#import "GWFileUndoStack.h"
#import "GWMetadataCopier.h"
#import "Testing.h"
#import <AppKit/AppKit.h>
#import <Foundation/Foundation.h>

/* Stands in for the FileOpInfo across the connection: answers the
 * questions about names in the way from a script, and records them. */
@interface ScriptedOperation : NSObject <FileOpInfoProtocol> {
@public
  NSMutableArray *answers;
  NSMutableArray *questions;
  NSData *completed;
}
@end

@implementation ScriptedOperation
- (id)init
{
  self = [super init];
  answers = [NSMutableArray new];
  questions = [NSMutableArray new];
  return self;
}
- (void)dealloc
{
  [answers release];
  [questions release];
  [completed release];
  [super dealloc];
}
- (void)registerExecutor:(id)anObject
{
}
- (FileOpErrorAnswer)askToSkipItem:(NSString *)name afterError:(NSString *)error
{
  [questions addObject:[NSString stringWithFormat:@"error:%@", name]];
  return FileOpErrorAnswerSkip;
}
- (NSInteger)answerForConflictWithItem:(NSString *)name kind:(FileOpConflictKind)kind
{
  NSInteger answer = FileOpConflictStop;
  NSString *kinds[] = {@"items", @"folders", @"mixed"};

  [questions addObject:[NSString stringWithFormat:@"%@:%@", name, kinds[kind]]];
  if ([answers count] > 0) {
    answer = [[answers objectAtIndex:0] integerValue];
    [answers removeObjectAtIndex:0];
  }
  return answer;
}
- (NSInteger)showErrorAlertWithMessage:(NSString *)message
{
  return 0;
}
- (void)setProgressItems:(double)items bytes:(double)bytes
{
}
- (void)setProgressItemsDone:(double)items bytesDone:(double)bytes
{
}
- (void)setStatusText:(NSString *)text
{
}
- (void)hideProgress
{
}
- (void)sendDidChangeNotification
{
}
- (void)cacheProcessedFiles:(NSData *)data
{
}
- (void)cacheCompletedItems:(NSData *)data
{
  ASSIGN(completed, data);
}
- (void)cleanUpExecutor
{
}
- (void)endOperation
{
}
@end

static NSFileManager *fm;
static NSString *root;

static NSString *P(NSString *rel)
{
  return [root stringByAppendingPathComponent:rel];
}

static void writeFile(NSString *rel, NSString *text)
{
  [fm createDirectoryAtPath:[P(rel) stringByDeletingLastPathComponent]
      withIntermediateDirectories:YES
                       attributes:nil
                            error:NULL];
  [text writeToFile:P(rel) atomically:NO encoding:NSUTF8StringEncoding error:NULL];
}

static NSString *readFile(NSString *rel)
{
  return [NSString stringWithContentsOfFile:P(rel) encoding:NSUTF8StringEncoding error:NULL];
}

static BOOL exists(NSString *rel)
{
  return [fm fileAttributesAtPath:P(rel) traverseLink:NO] != nil;
}

static NSArray *contents(NSString *rel)
{
  return [[fm contentsOfDirectoryAtPath:P(rel)
                                  error:NULL] sortedArrayUsingSelector:@selector(compare:)];
}

static void reset(void)
{
  [fm removeItemAtPath:root error:NULL];
  [fm createDirectoryAtPath:P(@"src") withIntermediateDirectories:YES attributes:nil error:NULL];
  [fm createDirectoryAtPath:P(@"dst") withIntermediateDirectories:YES attributes:nil error:NULL];
}

/* Runs operation on the named items of src into dst, answering each
 * question about a name in the way with the next of answers. */
static ScriptedOperation *runBetween(NSString *operation, NSString *src, NSString *dst,
                                     NSArray *names, NSArray *answers, FileOpControl *control)
{
  NSMutableArray *files = [NSMutableArray array];
  NSString *name;
  ScriptedOperation *op = [[ScriptedOperation new] autorelease];
  FileOpExecutor *exec;

  if (control == nil) {
    control = [[FileOpControl new] autorelease];
  }
  exec = [[[FileOpExecutor alloc] initWithFileOp:op control:control] autorelease];
  [op->answers addObjectsFromArray:answers];
  for (name in names) {
    [files addObject:@{ @"name" : name, @"date" : [NSDate date] }];
  }
  [exec setOperation:[NSArchiver archivedDataWithRootObject:@{
          @"operation" : operation,
          @"source" : src,
          @"destination" : dst,
          @"files" : files
        }]];
  [exec performOperation];
  return op;
}

static ScriptedOperation *run(NSString *operation, NSArray *names, NSArray *answers,
                              FileOpControl *control)
{
  return runBetween(operation, P(@"src"), P(@"dst"), names, answers, control);
}

/* Plays Workspace for the undo history: runs each operation it is given
 * at once, answering Stop to anything in the way. */
@interface SyncPerformer : NSObject <GWFileUndoPerformer>
@end

@implementation SyncPerformer
- (void)performOperation:(NSDictionary *)opdict
{
  NSString *type = [opdict objectForKey:@"operation"];

  if ([type isEqual:@"WorkspaceRenameOperation"]) {
    [fm moveItemAtPath:[opdict objectForKey:@"source"]
                toPath:[opdict objectForKey:@"destination"]
                 error:NULL];
    return;
  }
  runBetween(type, [opdict objectForKey:@"source"], [opdict objectForKey:@"destination"],
             [opdict objectForKey:@"files"], @[], nil);
}
@end

static int modeOf(NSString *rel)
{
  return (int)[[fm fileAttributesAtPath:P(rel) traverseLink:NO] filePosixPermissions];
}

static NSNumber *A(NSInteger choice)
{
  return [NSNumber numberWithInteger:choice];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSString *op;
  ScriptedOperation *res;
  NSArray *want;
  NSString *copyName;
  FileOpControl *control;

  fm = [NSFileManager defaultManager];
  root = [[NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"conflicts-%d", getpid()]] retain];
  [NSUserDefaults setUserLanguages:[NSArray arrayWithObject:@"English"]];
  [FileOpInfo setStringsBundle:[NSBundle bundleWithPath:[[fm currentDirectoryPath]
                                                            stringByAppendingPathComponent:
                                                                @"../../Workspace/Resources"]]];

  for (op in @[ NSWorkspaceCopyOperation, NSWorkspaceMoveOperation ]) {
    const char *o = [op UTF8String];
    BOOL moving = [op isEqual:NSWorkspaceMoveOperation];

    /* Merge keeps what only the destination folder holds. */
    reset();
    writeFile(@"src/d/new", @"new");
    writeFile(@"dst/d/old", @"old");
    res = run(op, @[ @"d" ], @[ A(FileOpConflictMerge) ], nil);
    want = @[ @"d:folders" ];
    PASS_EQUAL(res->questions, want, "%s: a folder in the way is asked about as a folder", o);
    want = @[ @"new", @"old" ];
    PASS_EQUAL(contents(@"dst/d"), want, "%s: merge keeps the destination-only items", o);
    PASS_EQUAL(readFile(@"dst/d/new"), @"new", "%s: merge adds the source's items", o);
    PASS(moving == (exists(@"src/d") == NO), "%s: %s", o,
         moving ? "a merged move leaves no source folder" : "a merged copy keeps the source");

    /* Nested folders merge all the way down without asking. */
    reset();
    writeFile(@"src/d/sub/deep/n", @"n");
    writeFile(@"src/d/sub/n2", @"n2");
    writeFile(@"dst/d/sub/deep/o", @"o");
    writeFile(@"dst/d/sub/o2", @"o2");
    writeFile(@"dst/d/o3", @"o3");
    res = run(op, @[ @"d" ], @[ A(FileOpConflictMerge) ], nil);
    PASS([res->questions count] == 1, "%s: folders inside a merged folder merge without asking", o);
    want = @[ @"n", @"o" ];
    PASS_EQUAL(contents(@"dst/d/sub/deep"), want, "%s: the deepest folders are merged", o);
    want = @[ @"deep", @"n2", @"o2" ];
    PASS_EQUAL(contents(@"dst/d/sub"), want, "%s: the nested folders are merged", o);
    PASS_EQUAL(readFile(@"dst/d/o3"), @"o3", "%s: the top folder keeps its own items", o);

    /* A file in the way inside a merged folder is asked about. */
    reset();
    writeFile(@"src/d/f", @"new");
    writeFile(@"dst/d/f", @"old");
    res = run(op, @[ @"d" ], @[ A(FileOpConflictMerge), A(FileOpConflictSkip) ], nil);
    want = @[ @"d:folders", @"f:items" ];
    PASS_EQUAL(res->questions, want, "%s: a file in the way inside a merge is asked about", o);
    PASS_EQUAL(readFile(@"dst/d/f"), @"old", "%s: Skip inside a merge keeps the file there", o);
    PASS(moving == NO || [readFile(@"src/d/f") isEqual:@"new"],
         "%s: a skipped item of a move stays where it was", o);

    reset();
    writeFile(@"src/d/f", @"new");
    writeFile(@"dst/d/f", @"old");
    run(op, @[ @"d" ], @[ A(FileOpConflictMerge), A(FileOpConflictReplace) ], nil);
    PASS_EQUAL(readFile(@"dst/d/f"), @"new", "%s: Replace inside a merge puts the new file", o);
    want = @[ @"f" ];
    PASS_EQUAL(contents(@"dst/d"), want, "%s: nothing is left set aside inside a merge", o);

    reset();
    writeFile(@"src/d/f.txt", @"new");
    writeFile(@"dst/d/f.txt", @"old");
    copyName = [FileOpInfo nameForCopyOfName:@"f.txt" inDirectory:P(@"dst/d")];
    run(op, @[ @"d" ], @[ A(FileOpConflictMerge), A(FileOpConflictKeepBoth) ], nil);
    PASS_EQUAL(readFile(@"dst/d/f.txt"), @"old", "%s: Keep Both inside a merge keeps the old", o);
    PASS_EQUAL(readFile([@"dst/d" stringByAppendingPathComponent:copyName]), @"new",
               "%s: and puts the new one beside it as a copy", o);

    /* Keep Both at the top. */
    reset();
    writeFile(@"src/a.txt", @"new");
    writeFile(@"dst/a.txt", @"old");
    copyName = [FileOpInfo nameForCopyOfName:@"a.txt" inDirectory:P(@"dst")];
    PASS_EQUAL(copyName, @"a copy.txt", "the kept item is named like a duplicate");
    res = run(op, @[ @"a.txt" ], @[ A(FileOpConflictKeepBoth) ], nil);
    want = @[ @"a.txt:items" ];
    PASS_EQUAL(res->questions, want, "%s: a file in the way is asked about as an item", o);
    PASS_EQUAL(readFile(@"dst/a.txt"), @"old", "%s: Keep Both keeps the item there", o);
    PASS_EQUAL(readFile([@"dst" stringByAppendingPathComponent:copyName]), @"new",
               "%s: Keep Both puts the new item beside it", o);

    /* Skip leaves the destination as it was. */
    reset();
    writeFile(@"src/d/new", @"new");
    writeFile(@"dst/d/old", @"old");
    run(op, @[ @"d" ], @[ A(FileOpConflictSkip) ], nil);
    want = @[ @"old" ];
    PASS_EQUAL(contents(@"dst/d"), want, "%s: Skip leaves the folder there untouched", o);
    PASS_EQUAL(readFile(@"src/d/new"), @"new", "%s: Skip leaves the source untouched", o);

    /* Replace still replaces a folder as a whole. */
    reset();
    writeFile(@"src/d/new", @"new");
    writeFile(@"dst/d/old", @"old");
    run(op, @[ @"d" ], @[ A(FileOpConflictReplace) ], nil);
    want = @[ @"new" ];
    PASS_EQUAL(contents(@"dst/d"), want, "%s: Replace puts the new folder in place of the old", o);
    want = @[ @"d" ];
    PASS_EQUAL(contents(@"dst"), want, "%s: Replace leaves nothing set aside", o);

    /* A file and a folder of one name cannot be merged. */
    reset();
    writeFile(@"src/x/in", @"in");
    writeFile(@"dst/x", @"file");
    res = run(op, @[ @"x" ], @[ A(FileOpConflictMerge) ], nil);
    want = @[ @"x:mixed" ];
    PASS_EQUAL(res->questions, want, "%s: a folder over a file is asked about as mixed", o);
    PASS_EQUAL(readFile(@"dst/x"), @"file", "%s: a Merge answer to it changes nothing", o);

    reset();
    writeFile(@"src/d/f", @"new");
    writeFile(@"dst/d/f/in", @"in");
    res = run(op, @[ @"d" ], @[ A(FileOpConflictMerge), A(FileOpConflictSkip) ], nil);
    want = @[ @"d:folders", @"f:mixed" ];
    PASS_EQUAL(res->questions, want, "%s: a file over a folder inside a merge is mixed", o);

    /* An item there with its sidecar: Replace takes both away, and a
     * failed Replace puts both back. */
    reset();
    writeFile(@"src/a", @"new");
    writeFile(@"dst/a", @"old");
    writeFile(@"dst/._a", @"old sidecar");
    run(op, @[ @"a" ], @[ A(FileOpConflictReplace) ], nil);
    PASS_EQUAL(readFile(@"dst/a"), @"new", "%s: Replace puts the new item", o);
    PASS(exists(@"dst/._a") == NO, "%s: the replaced item's sidecar goes with it", o);
    want = @[ @"a" ];
    PASS_EQUAL(contents(@"dst"), want, "%s: nothing is left set aside with the sidecar", o);
    reset();
    writeFile(@"dst/a", @"old");
    writeFile(@"dst/._a", @"old sidecar");
    run(op, @[ @"a" ], @[ A(FileOpConflictReplace) ], nil);
    PASS(
        [readFile(@"dst/a") isEqual:@"old"] && [readFile(@"dst/._a") isEqual:@"old sidecar"],
        "%s: a failed Replace puts the item and its sidecar back", o);

    /* The same folder through a link to its parent is not merged with
     * itself. */
    reset();
    writeFile(@"src/d/f", @"f");
    [fm removeItemAtPath:P(@"dst") error:NULL];
    [fm createSymbolicLinkAtPath:P(@"dst") pathContent:P(@"src")];
    res = run(op, @[ @"d" ], @[ A(FileOpConflictMerge) ], nil);
    want = @[ @"error:d" ];
    PASS_EQUAL(res->questions, want, "%s: an item onto itself is refused as an error", o);
    PASS_EQUAL(readFile(@"src/d/f"), @"f", "%s: and stays as it is", o);
  }

  /* A merged move leaves no sidecar of a merged folder behind, so its
   * source folders go. */
  reset();
  writeFile(@"src/._d", @"sidecar d");
  writeFile(@"src/d/sub/n", @"n");
  writeFile(@"src/d/._sub", @"sidecar sub");
  writeFile(@"dst/d/sub/o", @"o");
  run(NSWorkspaceMoveOperation, @[ @"d" ], @[ A(FileOpConflictMerge) ], nil);
  PASS(exists(@"src/d") == NO && exists(@"src/._d") == NO,
       "a merged move removes the source folder and its sidecar");
  want = @[ @"n", @"o" ];
  PASS_EQUAL(contents(@"dst/d/sub"), want, "the folders are merged");

  /* Undo of a merged move puts back everything, folders included. */
  reset();
  writeFile(@"src/d/new", @"new");
  writeFile(@"src/d/sub/n", @"n");
  writeFile(@"src/d/only/x", @"x");
  writeFile(@"dst/d/old", @"old");
  writeFile(@"dst/d/sub/o", @"o");
  [fm changeFileAttributes:@{NSFilePosixPermissions : @0750} atPath:P(@"src/d/sub")];
  res = run(NSWorkspaceMoveOperation, @[ @"d" ], @[ A(FileOpConflictMerge) ], nil);
  PASS(exists(@"src/d") == NO, "the merged move took the source folder away");
  {
    GWFileUndoStack *stack = [[GWFileUndoStack new] autorelease];
    SyncPerformer *performer = [[SyncPerformer new] autorelease];
    NSError *err = nil;

    [stack setPerformer:performer];
    [stack setTrashPath:P(@"trash")];
    [stack fileOperation:NSWorkspaceMoveOperation
        didFinishWithItems:[NSUnarchiver unarchiveObjectWithData:res->completed]
                      role:nil];
    PASS([stack canUndo], "a merged move can be undone");
    PASS([stack undo:&err], "undo of a merged move goes ahead (%s)",
         [[err localizedDescription] UTF8String]);
    want = @[ @"new", @"only", @"sub" ];
    PASS_EQUAL(contents(@"src/d"), want, "undo brings the source folder back with its items");
    want = @[ @"n" ];
    PASS_EQUAL(contents(@"src/d/sub"), want, "and its merged inner folder");
    PASS(modeOf(@"src/d/sub") == 0750, "a folder comes back with its permissions");
    PASS_EQUAL(readFile(@"src/d/only/x"), @"x", "a folder moved whole comes back");
    want = @[ @"old", @"sub" ];
    PASS_EQUAL(contents(@"dst/d"), want, "the folder there keeps only its own items");
    want = @[ @"o" ];
    PASS_EQUAL(contents(@"dst/d/sub"), want, "down to the inner folder");
  }

  /* Stop ends the operation at the item asked about. */
  reset();
  writeFile(@"src/a", @"new a");
  writeFile(@"src/b", @"new b");
  writeFile(@"dst/a", @"old a");
  control = [[FileOpControl new] autorelease];
  run(NSWorkspaceCopyOperation, @[ @"a", @"b" ], @[ A(FileOpConflictStop) ], control);
  PASS([control isStopped], "Stop stops the operation");
  PASS_EQUAL(readFile(@"dst/a"), @"old a", "Stop leaves the item there");
  PASS(exists(@"dst/b") == NO, "Stop leaves the items after it undone");

  /* Apply to All answers the rest of the same kind without asking. */
  reset();
  writeFile(@"src/a", @"new a");
  writeFile(@"src/b", @"new b");
  writeFile(@"dst/a", @"old a");
  writeFile(@"dst/b", @"old b");
  res = run(NSWorkspaceCopyOperation, @[ @"a", @"b" ],
            @[ A(FileOpConflictKeepBoth | FileOpConflictApplyToAll) ], nil);
  PASS([res->questions count] == 1, "Apply to All asks only once");
  want = @[ @"a", @"a copy", @"b", @"b copy" ];
  PASS_EQUAL(contents(@"dst"), want, "Apply to All keeps both of every item");

  /* Merging all folders still asks about the files in the way. */
  reset();
  writeFile(@"src/d1/f", @"new");
  writeFile(@"src/d2/g", @"new");
  writeFile(@"dst/d1/f", @"old");
  writeFile(@"dst/d2/h", @"old");
  res = run(NSWorkspaceCopyOperation, @[ @"d1", @"d2" ],
            @[ A(FileOpConflictMerge | FileOpConflictApplyToAll), A(FileOpConflictSkip) ], nil);
  want = @[ @"d1:folders", @"f:items" ];
  PASS_EQUAL(res->questions, want, "Merge for all folders does not answer for files");
  want = @[ @"g", @"h" ];
  PASS_EQUAL(contents(@"dst/d2"), want, "the second folder is merged without asking");

  /* Undo of a merged copy takes back only what the merge added. */
  reset();
  writeFile(@"src/d/new", @"new");
  writeFile(@"src/d/sub/n", @"n");
  writeFile(@"dst/d/old", @"old");
  writeFile(@"dst/d/sub/o", @"o");
  res = run(NSWorkspaceCopyOperation, @[ @"d" ], @[ A(FileOpConflictMerge) ], nil);
  {
    NSArray *done = [NSUnarchiver unarchiveObjectWithData:res->completed];
    GWFileUndoRecord *rec = [GWFileUndoRecord recordWithOperation:NSWorkspaceCopyOperation
                                                            items:done];
    NSArray *ops = [rec undoOperationsWithTrashPath:P(@"trash") error:NULL];
    NSMutableSet *undone = [NSMutableSet set];
    NSDictionary *u;

    for (u in ops) {
      NSString *n;

      for (n in [u objectForKey:@"files"]) {
        [undone addObject:[[u objectForKey:@"source"] stringByAppendingPathComponent:n]];
      }
    }
    want = @[ P(@"dst/d/new"), P(@"dst/d/sub/n") ];
    PASS_EQUAL(undone, [NSSet setWithArray:want],
               "undo of a merge trashes the added items, never the folder or its old items");
  }

  /* Undo of a moved item kept under a new name gives it its name back. */
  reset();
  writeFile(@"src/a.txt", @"new");
  writeFile(@"dst/a.txt", @"old");
  res = run(NSWorkspaceMoveOperation, @[ @"a.txt" ], @[ A(FileOpConflictKeepBoth) ], nil);
  {
    NSArray *done = [NSUnarchiver unarchiveObjectWithData:res->completed];
    GWFileUndoRecord *rec = [GWFileUndoRecord recordWithOperation:NSWorkspaceMoveOperation
                                                            items:done];
    NSArray *ops = [rec undoOperationsWithTrashPath:P(@"trash") error:NULL];
    NSDictionary *u = [ops lastObject];

    PASS([ops count] == 1 && [[u objectForKey:@"source"] isEqual:P(@"dst/a copy.txt")] &&
             [[u objectForKey:@"destination"] isEqual:P(@"src/a.txt")],
         "undo moves a kept item back under its own name");
  }

  /* The question and its buttons. */
  {
    NSArray *folders = [FileOpInfo conflictChoicesForKind:FileOpConflictFolders];
    NSArray *items = [FileOpInfo conflictChoicesForKind:FileOpConflictItems];
    NSArray *mixed = [FileOpInfo conflictChoicesForKind:FileOpConflictFolderAndItem];

    PASS([[folders objectAtIndex:0] integerValue] == FileOpConflictMerge,
         "Merge is the default for a folder in the way");
    PASS([folders containsObject:A(FileOpConflictReplace)] &&
             [folders containsObject:A(FileOpConflictKeepBoth)] &&
             [folders containsObject:A(FileOpConflictSkip)] &&
             [folders containsObject:A(FileOpConflictStop)],
         "a folder can also be kept, skipped, replaced or the operation stopped");
    PASS([items containsObject:A(FileOpConflictMerge)] == NO &&
             [mixed containsObject:A(FileOpConflictMerge)] == NO,
         "only folders can merge");
    PASS([[FileOpInfo conflictExplanationForKind:FileOpConflictFolderAndItem]
             rangeOfString:@"Replace deletes"]
                 .location != NSNotFound,
         "replacing where a folder is involved warns what Replace deletes");
    PASS([[items objectAtIndex:0] integerValue] != FileOpConflictReplace,
         "Replace is never the default");
  }

  [fm removeItemAtPath:root error:NULL];
  [root release];
  [arp release];
  return 0;
}
