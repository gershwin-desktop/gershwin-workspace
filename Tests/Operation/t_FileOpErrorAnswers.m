/* t_FileOpErrorAnswers.m - what the executor of a file operation does with
 * the user's answer to an error with an item: Skip goes on without that
 * item, Skip All goes on and asks no more, Stop ends the whole operation;
 * and a move keeps the source of an item that lost something to a skip.
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */
#import "FileOpInfo.h"
#import "Testing.h"
#import <AppKit/AppKit.h>
#import <Foundation/Foundation.h>

/* Stands in for the FileOpInfo across the connection: answers every
 * question with what the test set, and counts the questions. */
@interface AnsweringOperation : NSObject <FileOpInfoProtocol> {
@public
  FileOpErrorAnswer answer;
  int asked;
}
@end

@implementation AnsweringOperation
- (void)registerExecutor:(id)anObject
{
}
- (FileOpErrorAnswer)askToSkipItem:(NSString *)name afterError:(NSString *)error
{
  asked++;
  return answer;
}
- (NSInteger)answerForConflictWithItem:(NSString *)name kind:(FileOpConflictKind)kind
{
  return FileOpConflictStop;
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
}
- (void)cleanUpExecutor
{
}
- (void)endOperation
{
}
@end

/* An executor talking to the stand-in instead of a connection. */
@interface TestExecutor : FileOpExecutor
- (id)initWithOperation:(id)op control:(FileOpControl *)ctl;
@end

@implementation TestExecutor
- (id)initWithOperation:(id)op control:(FileOpControl *)ctl
{
  self = [super init];
  if (self != nil) {
    fileOp = op;
    control = [ctl retain];
  }
  return self;
}
@end

static NSDictionary *errorWithFile(NSString *name)
{
  NSString *path = [@"/src" stringByAppendingPathComponent:name];

  return @{ @"NSFilePath" : path, @"Path" : path, @"Error" : @"Permission denied" };
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  AnsweringOperation *op = [[AnsweringOperation new] autorelease];
  FileOpControl *control = [[FileOpControl new] autorelease];
  TestExecutor *exec = [[[TestExecutor alloc] initWithOperation:op control:control] autorelease];

  op->answer = FileOpErrorAnswerSkip;
  PASS([exec fileManager:nil shouldProceedAfterError:errorWithFile(@"a")],
       "Skip goes on without the item");
  PASS([control isStopped] == NO, "Skip leaves the operation running");
  PASS([exec fileManager:nil shouldProceedAfterError:errorWithFile(@"b")] && op->asked == 2,
       "after Skip the next error is asked about again");

  [exec beginItem];
  PASS([exec metadataCopier:nil mayRemoveSourceOfPath:@"/src"],
       "a moved item without skipped errors may lose its source");
  [exec fileManager:nil shouldProceedAfterError:errorWithFile(@"c")];
  PASS([exec metadataCopier:nil mayRemoveSourceOfPath:@"/src"] == NO,
       "a moved item with a skipped error keeps its source");

  op->answer = FileOpErrorAnswerSkipAll;
  op->asked = 0;
  PASS([exec fileManager:nil shouldProceedAfterError:errorWithFile(@"d")],
       "Skip All goes on without the item");
  PASS([exec fileManager:nil shouldProceedAfterError:errorWithFile(@"e")] && op->asked == 1,
       "after Skip All later errors are skipped without asking");
  PASS([control isStopped] == NO, "Skip All leaves the operation running");

  op->answer = FileOpErrorAnswerStop;
  op->asked = 0;
  exec = [[[TestExecutor alloc] initWithOperation:op control:control] autorelease];
  PASS([exec fileManager:nil shouldProceedAfterError:errorWithFile(@"f")] == NO,
       "Stop does not let the file manager go on");
  PASS([control isStopped], "Stop stops the whole operation");
  PASS([exec fileManager:nil shouldProceedAfterError:errorWithFile(@"g")] == NO && op->asked == 1,
       "after Stop no further error is asked about");

  [arp release];
  return 0;
}
