/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The operations engine without questions: naming rules, the request
 * mapping, and copy, move, duplicate, link, rename, new folder and new file
 * with what must travel with an item (S-OPS-001, 002, 008, 103, 109, 301 to
 * 304, 308, 311, 313, 601, 602, 802 to 804, 905). */

#import "GWFileCopier.h"
#import "OpsTestSupport.h"
#import "Testing.h"
#include <sys/time.h>
#include <unistd.h>

@interface NoticeRecorder : NSObject
@property (nonatomic, retain) NSMutableArray *will;
@property (nonatomic, retain) NSMutableArray *did;
@end

@implementation NoticeRecorder
@synthesize will, did;
- (id)init
{
  self = [super init];
  if (self != nil) {
    will = [NSMutableArray new];
    did = [NSMutableArray new];
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserver:self
           selector:@selector(willChange:)
               name:GWFileSystemWillChangeNotification
             object:nil];
    [nc addObserver:self
           selector:@selector(didChange:)
               name:GWFileSystemDidChangeNotification
             object:nil];
  }
  return self;
}
- (void)willChange:(NSNotification *)n
{
  [will addObject:[n userInfo]];
}
- (void)didChange:(NSNotification *)n
{
  [did addObject:[n userInfo]];
}
@end

/* Defaults that never touch the user's database. */
@interface FakeDefaults : NSUserDefaults
@property (nonatomic, retain) NSMutableDictionary *values;
@end

@implementation FakeDefaults
@synthesize values;
- (id)init
{
  self = [super init];
  if (self != nil) {
    values = [NSMutableDictionary new];
  }
  return self;
}
- (id)objectForKey:(NSString *)key
{
  return [values objectForKey:key];
}
- (BOOL)boolForKey:(NSString *)key
{
  return [[values objectForKey:key] boolValue];
}
@end

static BOOL SetUserAttribute(NSString *path)
{
#if defined(__linux__)
  return setxattr([path fileSystemRepresentation], "user.test.tag", "red", 3, 0) == 0;
#else
  return NO;
#endif
}

static BOOL HasUserAttribute(NSString *path)
{
#if defined(__linux__)
  char buf[8];
  ssize_t n = getxattr([path fileSystemRepresentation], "user.test.tag", buf, sizeof(buf));
  return n == 3 && memcmp(buf, "red", 3) == 0;
#else
  return NO;
#endif
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *root = MakeTempFolder();
  NSString *src = P(root, @"src");
  NSString *dst = P(root, @"dst");
  MakeFolder(root, @"src");
  MakeFolder(root, @"dst");
  GWOperationQueue *queue = MakeQueue(root);
  GWOperation *op;
  ScriptedDelegate *d;
  NSError *err = nil;
  unsigned long long inode;
  BOOL isDir = NO;

  START_SET("naming rules")
  BOOL (^none)(NSString *) = ^BOOL(NSString *c) {
    return NO;
  };
  PASS_EQUAL(GWCopyName(@"report.txt", none), @"report copy.txt",
             "the copy name goes before the extension")
  NSSet *taken = [NSSet setWithObjects:@"report copy.txt", @"report copy 2.txt", nil];
  PASS_EQUAL(GWCopyName(@"report.txt",
                        ^BOOL(NSString *c) {
                          return [taken containsObject:c];
                        }),
             @"report copy 3.txt", "then copy 2, copy 3: the first free one")
  PASS_EQUAL(GWCopyName(@"Folder", none), @"Folder copy", "a name without extension")
  PASS_EQUAL(GWCopyName(@".profile", none), @".profile copy", "a dot file has no extension")
  PASS_EQUAL(GWErrorSentence(@"permission denied!!"), @"Permission denied.",
             "a reason becomes a sentence")
  PASS_EQUAL(GWErrorSentence(@"Disk full."), @"Disk full.", "a sentence stays one")
  END_SET("naming rules")

  START_SET("requests")
  GWOperationRequest *r = [GWOperationRequest requestWithWorkspaceOperation:@"recycle"
                                                                     source:src
                                                                destination:@""
                                                                      files:@[ @"a" ]];
  PASS(r != nil && r.kind == GWOperationKindTrash, "recycle maps to move to Trash")
  r = [GWOperationRequest requestWithWorkspaceOperation:@"destroy"
                                                 source:src
                                            destination:@""
                                                  files:@[ @"a" ]];
  PASS(r.kind == GWOperationKindDelete, "destroy maps to delete")
  PASS([GWOperationRequest requestWithWorkspaceOperation:@"compress"
                                                  source:src
                                             destination:dst
                                                   files:@[ @"a" ]] == nil,
       "an operation the engine does not serve is no request")
  PASS_EQUAL(GWOperationNameForKind(GWOperationKindMove), @"move", "move is the NSWorkspace name")
  PASS_EQUAL(GWOperationNameForKind(GWOperationKindTrash), @"recycle", "Trash is recycle")
  PASS_EQUAL(GWOperationNameForKind(GWOperationKindEmptyTrash), @"destroy", "Empty Trash destroys")

  FakeDefaults *defaults = [[FakeDefaults new] autorelease];
  PASS([GWOperationQueue kindNeedsConfirmation:GWOperationKindDelete defaults:defaults] &&
           [GWOperationQueue kindNeedsConfirmation:GWOperationKindEmptyTrash defaults:defaults],
       "delete and Empty Trash ask by default")
  PASS(![GWOperationQueue kindNeedsConfirmation:GWOperationKindMove defaults:defaults] &&
           ![GWOperationQueue kindNeedsConfirmation:GWOperationKindCopy defaults:defaults] &&
           ![GWOperationQueue kindNeedsConfirmation:GWOperationKindTrash defaults:defaults],
       "copy, move and Trash do not ask by default")
  PASS(![GWOperationQueue kindNeedsConfirmation:GWOperationKindRename defaults:defaults] &&
           ![GWOperationQueue kindNeedsConfirmation:GWOperationKindNewFolder defaults:defaults],
       "rename and new folder never ask")
  [defaults.values setObject:@YES forKey:@"destroyConfirm"];
  PASS(![GWOperationQueue kindNeedsConfirmation:GWOperationKindDelete defaults:defaults] &&
           ![GWOperationQueue kindNeedsConfirmation:GWOperationKindEmptyTrash defaults:defaults],
       "destroyConfirm skips the question")
  /* A ticked box of the Confirmation group is stored as false and asks,
   * for every operation it names (S-PREF-108). */
  NSArray *ticked = @[
    @[ @"moveConfirm", @(GWOperationKindMove) ], @[ @"moveConfirm", @(GWOperationKindPutBack) ],
    @[ @"copyConfirm", @(GWOperationKindCopy) ], @[ @"linkConfirm", @(GWOperationKindLink) ],
    @[ @"linkConfirm", @(GWOperationKindAlias) ], @[ @"recycleConfirm", @(GWOperationKindTrash) ],
    @[ @"duplicateConfirm", @(GWOperationKindDuplicate) ]
  ];
  for (NSArray *row in ticked) {
    GWOperationKind kind = (GWOperationKind)[[row lastObject] integerValue];
    [defaults.values setObject:@NO forKey:[row firstObject]];
    PASS([GWOperationQueue kindNeedsConfirmation:kind defaults:defaults], "%s ticked asks for %s",
         [[row firstObject] UTF8String], [GWOperationNameForKind(kind) UTF8String])
    [defaults.values setObject:@YES forKey:[row firstObject]];
    PASS(![GWOperationQueue kindNeedsConfirmation:kind defaults:defaults], "%s unticked does not",
         [[row firstObject] UTF8String])
    [defaults.values removeObjectForKey:[row firstObject]];
  }
  END_SET("requests")

  START_SET("copy")
  NoticeRecorder *notices = [[NoticeRecorder new] autorelease];
  WriteText(P(src, @"a.txt"), @"alpha");
  chmod([P(src, @"a.txt") fileSystemRepresentation], 0750);
  struct timeval times[2] = { { 1000000000, 0 }, { 1000000000, 0 } };
  utimes([P(src, @"a.txt") fileSystemRepresentation], times);
  MakeFolder(src, @"tree");
  WriteText(P(src, @"tree/inner.txt"), @"inner");
  symlink("inner.txt", [P(src, @"tree/link") fileSystemRepresentation]);
  WriteText(P(src, @"._a.txt"), @"sidecar");
  BOOL xattrs = SetUserAttribute(P(src, @"a.txt"));

  d = [[ScriptedDelegate new] autorelease];
  op = Run(queue, GWOperationKindCopy, src, dst, @[ @"a.txt", @"tree" ], d);
  PASS(op != nil && op.state == GWOperationStateDone, "a copy runs to its end")
  PASS_EQUAL(ReadText(P(dst, @"a.txt")), @"alpha", "the data arrives")
  PASS_EQUAL(ReadText(P(dst, @"tree/inner.txt")), @"inner", "folders are copied with contents")
  PASS_EQUAL([fm pathContentOfSymbolicLinkAtPath:P(dst, @"tree/link")], @"inner.txt",
             "a link is copied as the link")
  NSDictionary *attrs = [fm attributesOfItemAtPath:P(dst, @"a.txt") error:NULL];
  PASS([attrs filePosixPermissions] == 0750, "permissions survive the copy")
  PASS(fabs([[attrs fileModificationDate] timeIntervalSince1970] - 1000000000) < 1,
       "the modification date survives the copy")
  PASS_EQUAL(ReadText(P(dst, @"._a.txt")), @"sidecar", "the sidecar travels with the item")
  if (xattrs) {
    PASS(HasUserAttribute(P(dst, @"a.txt")), "user extended attributes travel")
  }
  PASS(Exists(P(src, @"a.txt")), "a copy leaves the source")
  PASS(d.startCount == 1 && d.finishCount == 1, "the delegate hears of start and end once")
  PASS([op.completedItems count] == 2, "the completed list names each item")
  NSDictionary *status = [op status];
  PASS([[status objectForKey:GWOperationTotalObjectsKey] unsignedLongLongValue] >= 4,
       "every folder entry is counted")
  PASS([[status objectForKey:GWOperationTotalBytesKey] unsignedLongLongValue] == 10,
       "a copy counts the bytes of regular files")
  PASS([[status objectForKey:GWOperationBytesRemainingKey] unsignedLongLongValue] == 0 &&
           [[status objectForKey:GWOperationProgressKey] doubleValue] == 1.0,
       "at the end nothing remains")
  PASS(op.stage == GWOperationStageComplete, "the stage is complete")
  PASS([notices.will count] == 1 && [notices.did count] == 1, "one notice before, one after")
  NSDictionary *info = [notices.did lastObject];
  PASS([[info objectForKey:@"operation"] isEqual:@"copy"] &&
           [[info objectForKey:@"source"] isEqual:src] &&
           [[info objectForKey:@"destination"] isEqual:dst] &&
           [[info objectForKey:@"files"] containsObject:@"a.txt"] &&
           [[info objectForKey:@"origfiles"] containsObject:@"tree"],
       "the notice carries operation, source, destination, files and origfiles")
  END_SET("copy")

  START_SET("copier")
  mkfifo([P(root, @"fifo") fileSystemRepresentation], 0600);
  PASS(!GWCopyFileData(P(root, @"fifo"), P(root, @"fifo2"), nil, nil, NULL, &err) &&
           !Exists(P(root, @"fifo2")),
       "a FIFO is refused rather than opened")
  WriteText(P(root, @"exists"), @"x");
  PASS(!GWCopyFileData(P(src, @"a.txt"), P(root, @"exists"), nil, nil, NULL, &err) &&
           [ReadText(P(root, @"exists")) isEqual:@"x"],
       "the destination is created exclusively, never overwritten")
  symlink([P(root, @"elsewhere") fileSystemRepresentation],
          [P(root, @"trap") fileSystemRepresentation]);
  PASS(!GWCopyFileData(P(src, @"a.txt"), P(root, @"trap"), nil, nil, NULL, &err) &&
           !Exists(P(root, @"elsewhere")),
       "a link put at the destination is not followed")
  WriteFile(root, @"big", 4 << 20);
  PASS(!GWCopyFileData(
           P(root, @"big"), P(root, @"big2"),
           ^BOOL {
             return YES;
           },
           nil, NULL, &err) &&
           !Exists(P(root, @"big2")),
       "a stopped copy removes the partly written file")
  PASS([[err domain] isEqual:NSPOSIXErrorDomain] &&
           [[err userInfo] objectForKey:NSFilePathErrorKey],
       "errors carry the POSIX shape and the path")
  END_SET("copier")

  START_SET("move")
  WriteText(P(src, @"m.txt"), @"move me");
  WriteText(P(src, @"._m.txt"), @"side");
  inode = InodeOf(P(src, @"m.txt"));
  op = Run(queue, GWOperationKindMove, src, dst, @[ @"m.txt" ], nil);
  PASS(op.state == GWOperationStateDone && !Exists(P(src, @"m.txt")) &&
           InodeOf(P(dst, @"m.txt")) == inode,
       "a move within a volume is a rename")
  PASS(!Exists(P(src, @"._m.txt")) && Exists(P(dst, @"._m.txt")), "the sidecar moves with it")
  PASS([[[op status] objectForKey:GWOperationTotalBytesKey] unsignedLongLongValue] == 0,
       "a move within a volume is measured in items alone")

  queue.treatsMovesAsCrossVolume = YES;
  MakeFolder(src, @"far");
  WriteText(P(src, @"far/f.txt"), @"far");
  op = Run(queue, GWOperationKindMove, src, dst, @[ @"far" ], nil);
  PASS(op.state == GWOperationStateDone && !Exists(P(src, @"far")) &&
           [ReadText(P(dst, @"far/f.txt")) isEqual:@"far"],
       "a move across volumes copies, then removes the source")
  PASS([[[op status] objectForKey:GWOperationTotalBytesKey] unsignedLongLongValue] == 3,
       "a move across volumes counts bytes")
  queue.treatsMovesAsCrossVolume = NO;

  WriteText(P(src, @"nx.txt"), @"x");
  GWOperationRequest *noCross = [GWOperationRequest requestWithKind:GWOperationKindMove
                                                             source:src
                                                        destination:dst
                                                              names:@[ @"nx.txt" ]];
  noCross.options = GWOperationOptionDoNotMoveAcrossVolumes;
  queue.treatsMovesAsCrossVolume = YES;
  op = RunRequest(queue, noCross, nil, NULL);
  PASS(Exists(P(src, @"nx.txt")) && !Exists(P(dst, @"nx.txt")) && [[op skippedPaths] count] == 1,
       "do-not-move-across-volumes leaves the item where it is")
  queue.treatsMovesAsCrossVolume = NO;
  END_SET("move")

  START_SET("duplicate, link, rename, create")
  op = Run(queue, GWOperationKindDuplicate, dst, dst, @[ @"a.txt" ], nil);
  PASS([ReadText(P(dst, @"a copy.txt")) isEqual:@"alpha"], "duplicate puts a copy beside it")
  op = Run(queue, GWOperationKindDuplicate, dst, dst, @[ @"a.txt" ], nil);
  PASS(Exists(P(dst, @"a copy 2.txt")), "a second duplicate takes copy 2")

  MakeFolder(root, @"links");
  op = Run(queue, GWOperationKindLink, dst, P(root, @"links"), @[ @"a.txt" ], nil);
  PASS_EQUAL([fm pathContentOfSymbolicLinkAtPath:P(root, @"links/a.txt")], P(dst, @"a.txt"),
             "a link points to the source's absolute path")

  WriteText(P(dst, @"old.txt"), @"r");
  WriteText(P(dst, @"._old.txt"), @"rs");
  chmod([P(dst, @"old.txt") fileSystemRepresentation], 0604);
  inode = InodeOf(P(dst, @"old.txt"));
  op = RunRequest(queue,
                  [GWOperationRequest renameRequestFrom:P(dst, @"old.txt") to:P(dst, @"new.txt")],
                  nil, NULL);
  PASS(op.state == GWOperationStateDone && InodeOf(P(dst, @"new.txt")) == inode &&
           !Exists(P(dst, @"old.txt")),
       "rename is an atomic rename")
  PASS(Exists(P(dst, @"._new.txt")) && !Exists(P(dst, @"._old.txt")), "the sidecar is renamed")
  PASS([[fm attributesOfItemAtPath:P(dst, @"new.txt") error:NULL] filePosixPermissions] == 0604,
       "rename keeps permissions")

  d = [[ScriptedDelegate new] autorelease];
  op = RunRequest(queue,
                  [GWOperationRequest requestToCreate:GWOperationKindNewFolder
                                             inFolder:dst
                                                 name:@"untitled folder"],
                  d, NULL);
  PASS([fm fileExistsAtPath:P(dst, @"untitled folder") isDirectory:&isDir] && isDir,
       "new folder makes the folder")
  PASS(d.confirmCount == 0, "new folder takes no confirmation")
  op = RunRequest(queue,
                  [GWOperationRequest requestToCreate:GWOperationKindNewFile
                                             inFolder:dst
                                                 name:@"untitled"],
                  nil, NULL);
  PASS([fm fileExistsAtPath:P(dst, @"untitled") isDirectory:&isDir] && !isDir,
       "new file makes an empty file")
  op = RunRequest(queue,
                  [GWOperationRequest requestToCreate:GWOperationKindNewFolder
                                             inFolder:dst
                                                 name:@"untitled"],
                  nil, NULL);
  PASS([op.skippedPaths count] == 1, "a taken name is an item error, nothing is replaced")
  END_SET("duplicate, link, rename, create")

  START_SET("stop and progress")
  MakeFolder(root, @"many");
  for (int i = 0; i < 40; i++) {
    WriteFile(P(root, @"many"), [NSString stringWithFormat:@"f%02d", i], 256 << 10);
  }
  MakeFolder(root, @"out");
  d = [[ScriptedDelegate new] autorelease];
  d.stopAtFirstProgress = YES;
  op = Run(queue, GWOperationKindCopy, root, P(root, @"out"), @[ @"many" ], d);
  PASS(op.isStopped && OpEnded(op), "Stop ends the operation")
  PASS(d.finishCount == 1, "the end is reported once after Stop")
  NSArray *copied = [fm contentsOfDirectoryAtPath:P(root, @"out/many") error:NULL];
  PASS([copied count] < 40, "the rest is not copied")
  BOOL whole = YES;
  for (NSString *name in copied) {
    if ([[[fm attributesOfItemAtPath:P(P(root, @"out/many"), name) error:NULL]
            objectForKey:NSFileSize] unsignedLongLongValue] != (256 << 10)) {
      whole = NO;
    }
  }
  PASS(whole, "no half-written file is left behind")

  d = [[ScriptedDelegate new] autorelease];
  RemoveFolder(P(root, @"out/many"));
  op = Run(queue, GWOperationKindCopy, root, P(root, @"out"), @[ @"many" ], d);
  BOOL monotonic = YES;
  double last = 0;
  for (NSNumber *v in d.progressValues) {
    if ([v doubleValue] < last || [v doubleValue] > 1.0) {
      monotonic = NO;
    }
    last = [v doubleValue];
  }
  PASS(monotonic, "progress never moves backwards nor past the end")
  PASS(d.progressCount <= 1 + 10 * 15, "progress reports are throttled")
  PASS([[fm contentsOfDirectoryAtPath:P(root, @"out/many") error:NULL] count] == 40,
       "an operation that is not stopped copies everything")
  END_SET("stop and progress")

  START_SET("threads")
  GWOperationRequest *req = [GWOperationRequest requestWithKind:GWOperationKindCopy
                                                         source:dst
                                                    destination:P(root, @"out")
                                                          names:@[ @"a.txt" ]];
  NSDate *before = [NSDate date];
  op = [queue addRequest:req delegate:nil error:NULL];
  PASS(op != nil && !OpEnded(op), "adding a request does not wait for the operation")
  PASS([[queue operations] containsObject:op], "the queue lists it while it runs")
  SpinUntilDone(@[ op ], 10);
  PASS(OpEnded(op) && [[NSDate date] timeIntervalSinceDate:before] < 2.0,
       "a small copy is reported done within two seconds")
  PASS(![[queue operations] containsObject:op], "and is no longer listed")
  END_SET("threads")

  RemoveFolder(root);
  [pool release];
  return 0;
}
