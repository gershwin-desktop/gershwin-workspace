/* t_FileOpReplaceKeepsOriginal.m - Replace puts the new item in place of
 * the old one, and the old one stays where it was when the new one cannot
 * be copied or moved there (it used to be deleted first, whatever came of
 * the copy).
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */
#import "FileOpInfo.h"
#import "Testing.h"
#import <AppKit/AppKit.h>
#import <Foundation/Foundation.h>

/* Stands in for the FileOpInfo across the connection: skips every item
 * that fails and replaces every item in the way. */
@interface SkippingOperation : NSObject <FileOpInfoProtocol>
@end

@implementation SkippingOperation
- (void)registerExecutor:(id)anObject
{
}
- (NSInteger)answerForConflictWithItem:(NSString *)name kind:(FileOpConflictKind)kind
{
  return FileOpConflictReplace;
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

static NSFileManager *fm;

static void writeFile(NSString *path, NSString *text)
{
  [text writeToFile:path atomically:NO encoding:NSUTF8StringEncoding error:NULL];
}

static NSString *readFile(NSString *path)
{
  return [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:NULL];
}

/* Runs operation on the item name from src to dst, replacing what is
 * there. */
static void replaceItem(NSString *operation, NSString *src, NSString *dst, NSString *name)
{
  NSDictionary *info = @{
    @"operation" : operation,
    @"source" : src,
    @"destination" : dst,
    @"files" : @[ @{ @"name" : name, @"date" : [NSDate date] } ]
  };
  SkippingOperation *op = [[SkippingOperation new] autorelease];
  FileOpControl *control = [[FileOpControl new] autorelease];
  FileOpExecutor *exec = [[[FileOpExecutor alloc] initWithFileOp:op control:control] autorelease];

  [exec setOperation:[NSArchiver archivedDataWithRootObject:info]];
  [exec performOperation];
}

/* The folder holds name alone: nothing set aside is left behind. */
static BOOL holdsOnly(NSString *dir, NSString *name)
{
  NSArray *contents = [fm contentsOfDirectoryAtPath:dir error:NULL];

  return [contents count] == 1 && [[contents objectAtIndex:0] isEqual:name];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSString *root = [NSTemporaryDirectory()
    stringByAppendingPathComponent:[NSString stringWithFormat:@"replace-%d", getpid()]];
  NSString *src = [root stringByAppendingPathComponent:@"src"];
  NSString *dst = [root stringByAppendingPathComponent:@"dst"];
  NSString *op;

  fm = [NSFileManager defaultManager];
  [fm createDirectoryAtPath:src withIntermediateDirectories:YES attributes:nil error:NULL];
  [fm createDirectoryAtPath:dst withIntermediateDirectories:YES attributes:nil error:NULL];

  for (op in @[ NSWorkspaceCopyOperation, NSWorkspaceMoveOperation ]) {
    /* The item to copy is gone by the time the operation runs. */
    writeFile([dst stringByAppendingPathComponent:@"a"], @"old");
    replaceItem(op, src, dst, @"a");
    PASS_EQUAL(readFile([dst stringByAppendingPathComponent:@"a"]), @"old",
               "%s: the replaced item stays when the new one cannot be put there",
               [op UTF8String]);
    PASS(holdsOnly(dst, @"a"), "%s: nothing is left set aside after a failure",
         [op UTF8String]);

    writeFile([src stringByAppendingPathComponent:@"a"], @"new");
    replaceItem(op, src, dst, @"a");
    PASS_EQUAL(readFile([dst stringByAppendingPathComponent:@"a"]), @"new",
               "%s: the new item takes the place of the old one", [op UTF8String]);
    PASS(holdsOnly(dst, @"a"), "%s: the replaced item is gone after a success",
         [op UTF8String]);
    [fm removeItemAtPath:[src stringByAppendingPathComponent:@"a"] error:NULL];
    [fm removeItemAtPath:[dst stringByAppendingPathComponent:@"a"] error:NULL];
  }

  /* A folder is replaced as a whole, not merged. */
  [fm createDirectoryAtPath:[dst stringByAppendingPathComponent:@"d"]
    withIntermediateDirectories:YES
                     attributes:nil
                          error:NULL];
  writeFile([dst stringByAppendingPathComponent:@"d/old"], @"old");
  [fm createDirectoryAtPath:[src stringByAppendingPathComponent:@"d"]
    withIntermediateDirectories:YES
                     attributes:nil
                          error:NULL];
  writeFile([src stringByAppendingPathComponent:@"d/new"], @"new");
  replaceItem(NSWorkspaceCopyOperation, src, dst, @"d");
  PASS(holdsOnly([dst stringByAppendingPathComponent:@"d"], @"new"),
       "a replaced folder holds the new contents alone");
  PASS(holdsOnly(dst, @"d"), "the replaced folder is gone after a success");

  [fm removeItemAtPath:root error:NULL];
  [arp release];
  return 0;
}
