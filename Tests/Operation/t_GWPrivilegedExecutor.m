/* t_GWPrivilegedExecutor.m - a file operation run in another process (as
 * root, through sudo, in Workspace) reports to its operation just like an
 * executor thread: progress, the questions about errors, Stop and the end.
 * The test runs itself as that process instead of Workspace through sudo.
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */
#import "FileOpInfo.h"
#import "GWFileOperationHelper.h"
#import "GWPrivilegedChannel.h"
#import "GWPrivilegedExecutor.h"
#import "Testing.h"
#import <AppKit/AppKit.h>
#import <Foundation/Foundation.h>

#include <string.h>
#include <unistd.h>

/* Plays the operation: records what arrives, answers errors as told. */
@interface RecordingOwner : NSObject <GWPrivilegedExecutorOwner> {
@public
  FileOpControl *control;
  GWPrivilegedExecutor *executor;
  NSMutableArray *events;
  FileOpErrorAnswer answer;
  NSInteger conflictAnswer;
  BOOL stopBeforeStart;
  BOOL finished;
  BOOL endedUnexpectedly;
  BOOL authorized;
  double itemsTotal;
  NSData *completed;
}
@end

@implementation RecordingOwner

- (id)init
{
  self = [super init];
  control = [FileOpControl new];
  events = [NSMutableArray new];
  return self;
}

- (void)registerExecutor:(id)anObject
{
  [events addObject:@"registered"];
  /* Stop pressed while the start is on its way: the messages arrive in
   * order, so the other process sees it before it starts. */
  [control setStopped:stopBeforeStart];
  [anObject calculateNumFiles];
}

- (FileOpErrorAnswer)askToSkipItem:(NSString *)name afterError:(NSString *)error
{
  [events addObject:[NSString stringWithFormat:@"ask:%@", name]];
  return answer;
}

- (NSInteger)answerForConflictWithItem:(NSString *)name kind:(FileOpConflictKind)kind
{
  [events addObject:[NSString stringWithFormat:@"conflict:%@:%@", name,
                                               kind == FileOpConflictFolders ? @"folders"
                                                                             : @"items"]];
  return conflictAnswer;
}

- (NSInteger)showErrorAlertWithMessage:(NSString *)message
{
  [events addObject:@"alert"];
  return 0;
}

- (void)setProgressItems:(double)items bytes:(double)bytes
{
  itemsTotal = items;
  [events addObject:@"items"];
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
  [events addObject:@"didChange"];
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
  [events addObject:@"cleanUp"];
  [executor close];
  finished = YES;
}

- (void)endOperation
{
  [events addObject:@"end"];
}

- (void)privilegedExecutor:(GWPrivilegedExecutor *)ex
    didEndUnexpectedlyWhenAuthorized:(BOOL)wasAuthorized
                           errorText:(NSString *)errorText
{
  endedUnexpectedly = YES;
  authorized = wasAuthorized;
  finished = YES;
}

@end

static NSString *makeDirectory(NSString *name)
{
  NSString *dir = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"%@-%d", name, (int)getpid()]];

  [[NSFileManager defaultManager] removeFileAtPath:dir handler:nil];
  [[NSFileManager defaultManager] createDirectoryAtPath:dir attributes:nil];
  return dir;
}

static NSData *operationData(NSString *op, NSString *src, NSString *dst, NSArray *names)
{
  NSMutableArray *files = [NSMutableArray array];
  NSUInteger i;

  for (i = 0; i < [names count]; i++) {
    [files addObject:[NSDictionary dictionaryWithObject:[names objectAtIndex:i] forKey:@"name"]];
  }
  return [NSArchiver
      archivedDataWithRootObject:[NSDictionary dictionaryWithObjectsAndKeys:op, @"operation", src,
                                                                            @"source", dst,
                                                                            @"destination", files,
                                                                            @"files", nil]];
}

/* Runs one operation through the other process and waits for its end. */
static RecordingOwner *run(NSArray *command, NSData *opinfo, RecordingOwner *owner)
{
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:30];

  owner->executor = [[GWPrivilegedExecutor alloc] initWithOwner:owner control:owner->control];
  if ([owner->executor launchCommand:command environment:nil operation:opinfo] == NO) {
    return nil;
  }
  while (owner->finished == NO && [limit timeIntervalSinceNow] > 0) {
    [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                             beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
  }
  return owner;
}

int main(int argc, char **argv)
{
  NSAutoreleasePool *arp;
  NSFileManager *fm;
  NSArray *selfCommand;
  NSString *src;
  NSString *dst;
  RecordingOwner *owner;
  NSArray *done;

  if (argc >= 2 && strcmp(argv[1], GWFileOperationHelperFlag) == 0) {
    return GWFileOperationHelperMain(STDIN_FILENO, STDOUT_FILENO);
  }

  arp = [NSAutoreleasePool new];
  fm = [NSFileManager defaultManager];
  selfCommand =
      [NSArray arrayWithObjects:[[NSBundle mainBundle] executablePath],
                                [NSString stringWithUTF8String:GWFileOperationHelperFlag], nil];
  src = makeDirectory(@"privsrc");
  dst = makeDirectory(@"privdst");
  [@"one" writeToFile:[src stringByAppendingPathComponent:@"a"] atomically:NO];
  [@"two" writeToFile:[src stringByAppendingPathComponent:@"b"] atomically:NO];

  /* A copy goes through, reported like an executor thread reports it. */
  owner = run(
      selfCommand,
      operationData(NSWorkspaceCopyOperation, src, dst, [NSArray arrayWithObjects:@"a", @"b", nil]),
      [[RecordingOwner new] autorelease]);
  PASS(owner != nil && owner->finished && owner->endedUnexpectedly == NO,
       "the operation in the other process ends with its clean up");
  PASS([owner->events count] > 0 && [[owner->events objectAtIndex:0] isEqual:@"registered"],
       "it registers first, so the operation can ask about names in the way");
  PASS(owner->itemsTotal == 2, "it counts the items before it starts");
  PASS([[owner->events lastObject] isEqual:@"cleanUp"] &&
           [owner->events containsObject:@"didChange"] && [owner->events containsObject:@"end"],
       "it reports the change and the end");
  PASS([[NSString stringWithContentsOfFile:[dst stringByAppendingPathComponent:@"b"]]
           isEqual:@"two"],
       "the items are copied");
  done = owner->completed ? [NSUnarchiver unarchiveObjectWithData:owner->completed] : nil;
  PASS([done count] == 2, "what it did reaches the undo history");

  /* An item that fails is asked about over the channel. */
  owner = [[RecordingOwner new] autorelease];
  owner->answer = FileOpErrorAnswerSkip;
  owner = run(selfCommand,
              operationData(NSWorkspaceCopyOperation, src,
                            [dst stringByAppendingPathComponent:@"missing/deeper"],
                            [NSArray arrayWithObject:@"a"]),
              owner);
  PASS(owner != nil && [owner->events containsObject:@"ask:a"],
       "an error is asked about in the operation's process");
  PASS(owner->finished && owner->endedUnexpectedly == NO, "Skip lets it end normally");

  /* Stop pressed in Workspace reaches the other process. */
  [fm removeFileAtPath:[dst stringByAppendingPathComponent:@"a"] handler:nil];
  [fm removeFileAtPath:[dst stringByAppendingPathComponent:@"b"] handler:nil];
  owner = [[RecordingOwner new] autorelease];
  owner->stopBeforeStart = YES;
  owner = run(
      selfCommand,
      operationData(NSWorkspaceCopyOperation, src, dst, [NSArray arrayWithObjects:@"a", @"b", nil]),
      owner);
  PASS(owner != nil && owner->finished && owner->endedUnexpectedly == NO,
       "a stopped operation still ends with its clean up");
  PASS([fm fileExistsAtPath:[dst stringByAppendingPathComponent:@"a"]] == NO,
       "Stop keeps it from copying");

  /* A name in the way is asked about in Workspace, and the answer is what
   * the other process does: the folder merges, the file is kept beside. */
  [fm removeFileAtPath:dst handler:nil];
  [fm createDirectoryAtPath:dst attributes:nil];
  [fm createDirectoryAtPath:[dst stringByAppendingPathComponent:@"d"] attributes:nil];
  [@"old" writeToFile:[dst stringByAppendingPathComponent:@"d/old"] atomically:NO];
  [fm createDirectoryAtPath:[src stringByAppendingPathComponent:@"d"] attributes:nil];
  [@"new" writeToFile:[src stringByAppendingPathComponent:@"d/new"] atomically:NO];
  owner = [[RecordingOwner new] autorelease];
  owner->conflictAnswer = FileOpConflictMerge;
  owner = run(selfCommand,
              operationData(NSWorkspaceCopyOperation, src, dst, [NSArray arrayWithObject:@"d"]),
              owner);
  PASS(owner != nil && [owner->events containsObject:@"conflict:d:folders"],
       "a folder in the way is asked about in the operation's process");
  PASS([fm fileExistsAtPath:[dst stringByAppendingPathComponent:@"d/old"]] &&
           [fm fileExistsAtPath:[dst stringByAppendingPathComponent:@"d/new"]],
       "the answer Merge reaches the other process");
  [@"old a" writeToFile:[dst stringByAppendingPathComponent:@"a"] atomically:NO];
  owner = [[RecordingOwner new] autorelease];
  owner->conflictAnswer = FileOpConflictKeepBoth;
  owner = run(selfCommand,
              operationData(NSWorkspaceCopyOperation, src, dst, [NSArray arrayWithObject:@"a"]),
              owner);
  PASS(owner != nil && [owner->events containsObject:@"conflict:a:items"] &&
           [[NSString stringWithContentsOfFile:[dst stringByAppendingPathComponent:@"a"]]
               isEqual:@"old a"] &&
           [[NSString stringWithContentsOfFile:[dst stringByAppendingPathComponent:@"a copy"]]
               isEqual:@"one"],
       "the answer Keep Both reaches the other process");
  PASS(owner->finished && owner->endedUnexpectedly == NO, "it ends normally after the answer");

  /* sudo refused: the process ends before it ran.  /bin/sh, as false is
   * in /usr/bin on FreeBSD. */
  owner = run([NSArray arrayWithObjects:@"/bin/sh", @"-c", @"exit 1", nil],
              operationData(NSWorkspaceCopyOperation, src, dst, [NSArray arrayWithObject:@"a"]),
              [[RecordingOwner new] autorelease]);
  PASS(owner != nil && owner->endedUnexpectedly && owner->authorized == NO,
       "a process that never ran tells the operation it was not authorized");

  PASS([[GWPrivilegedExecutor commandForHelperExecutable:@"/x/Workspace"]
           isEqual:([NSArray arrayWithObjects:@"sudo", @"-A", @"/x/Workspace", @"--file-operation",
                                              nil])],
       "Workspace runs itself through sudo with the askpass program");

  [fm removeFileAtPath:src handler:nil];
  [fm removeFileAtPath:dst handler:nil];
  [arp release];
  return 0;
}
