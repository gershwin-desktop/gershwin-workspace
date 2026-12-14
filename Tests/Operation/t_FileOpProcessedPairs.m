/* t_FileOpProcessedPairs.m - The names an operation reports are paired
 * with the names they came from even when an item in between failed: the
 * metadata database and the views use the pairs to carry each original's
 * data and icon over to its copy.
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */
#import "FileOpInfo.h"
#import "Testing.h"
#import <AppKit/AppKit.h>
#import <Foundation/Foundation.h>

/* Stands in for the FileOpInfo across the connection: skips every item
 * that fails, and keeps what the executor says it did. */
@interface PairingOperation : NSObject <FileOpInfoProtocol>
{
@public
  id processed;
}
@end

@implementation PairingOperation
- (void)dealloc
{
  [processed release];
  [super dealloc];
}
- (void)registerExecutor:(id)anObject
{
}
- (NSInteger)answerForConflictWithItem:(NSString *)name kind:(FileOpConflictKind)kind
{
  return FileOpConflictStop;
}
- (FileOpErrorAnswer)askToSkipItem:(NSString *)name afterError:(NSString *)error
{
  return FileOpErrorAnswerSkip;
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
  ASSIGN(processed, [NSUnarchiver unarchiveObjectWithData:data]);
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

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *dir = [NSTemporaryDirectory()
    stringByAppendingPathComponent:[NSString stringWithFormat:@"pairs-%d", getpid()]];
  PairingOperation *op = [[PairingOperation new] autorelease];
  FileOpControl *control = [[FileOpControl new] autorelease];
  FileOpExecutor *exec = [[[FileOpExecutor alloc] initWithFileOp:op control:control] autorelease];
  NSDictionary *info = @{
    @"operation" : NSWorkspaceDuplicateOperation,
    @"source" : dir,
    @"destination" : dir,
    @"files" : @[
      @{ @"name" : @"a", @"date" : [NSDate date] },
      @{ @"name" : @"missing", @"date" : [NSDate date] },
      @{ @"name" : @"b", @"date" : [NSDate date] }
    ]
  };
  NSArray *files;
  NSArray *origfiles;

  [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
  [fm createFileAtPath:[dir stringByAppendingPathComponent:@"a"] contents:nil attributes:nil];
  [fm createFileAtPath:[dir stringByAppendingPathComponent:@"b"] contents:nil attributes:nil];

  [exec setOperation:[NSArchiver archivedDataWithRootObject:info]];
  [exec performOperation];

  PASS([op->processed isKindOfClass:[NSDictionary class]],
       "the executor reports what it made together with what it came from");
  files = [op->processed objectForKey:@"files"];
  origfiles = [op->processed objectForKey:@"origfiles"];
  PASS([files count] == 2 && [origfiles count] == 2,
       "the item that failed is in neither list (%lu made, %lu originals)",
       (unsigned long)[files count], (unsigned long)[origfiles count]);
  PASS([files count] == 2 && [[origfiles objectAtIndex:1] isEqual:@"b"]
         && [[files objectAtIndex:1] hasPrefix:@"b"],
       "the copy of b is paired with b, not with the item that failed");

  [fm removeItemAtPath:dir error:NULL];
  [arp release];
  return 0;
}
