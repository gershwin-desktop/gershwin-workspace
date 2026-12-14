/* t_FileOpExecutors.m - what each file operation leaves on disk: links,
 * duplicates, removals with their sidecars, the trash with its own names
 * for taken ones, renames, new folders and files, and a broken symlink
 * moved as a link.
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */
#import "FileOpInfo.h"
#import "Testing.h"
#import <AppKit/AppKit.h>
#import <Foundation/Foundation.h>

/* Stands in for the FileOpInfo across the connection: skips every item
 * that fails. */
@interface SkippingOperation : NSObject <FileOpInfoProtocol>
@end

@implementation SkippingOperation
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

/* Runs operation on the named items from src to dst. */
static void run(NSString *operation, NSString *src, NSString *dst, NSArray *names)
{
  NSMutableArray *files = [NSMutableArray array];
  NSString *name;
  SkippingOperation *op = [[SkippingOperation new] autorelease];
  FileOpControl *control = [[FileOpControl new] autorelease];
  FileOpExecutor *exec = [[[FileOpExecutor alloc] initWithFileOp:op control:control] autorelease];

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
}

static NSArray *contents(NSString *dir)
{
  return [[fm contentsOfDirectoryAtPath:dir error:NULL] sortedArrayUsingSelector:@selector(compare:)];
}

static BOOL exists(NSString *path)
{
  return [fm fileAttributesAtPath:path traverseLink:NO] != nil;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSString *root = [NSTemporaryDirectory()
    stringByAppendingPathComponent:[NSString stringWithFormat:@"executors-%d", getpid()]];
  NSString *src = [root stringByAppendingPathComponent:@"src"];
  NSString *dst = [root stringByAppendingPathComponent:@"dst"];
  NSString *trash = [root stringByAppendingPathComponent:@"trash"];
  NSArray *both = @[ @"a", @"b" ];

  fm = [NSFileManager defaultManager];
  [fm createDirectoryAtPath:src withIntermediateDirectories:YES attributes:nil error:NULL];
  [fm createDirectoryAtPath:dst withIntermediateDirectories:YES attributes:nil error:NULL];
  [fm createDirectoryAtPath:trash withIntermediateDirectories:YES attributes:nil error:NULL];
  writeFile([src stringByAppendingPathComponent:@"a"], @"A");
  writeFile([src stringByAppendingPathComponent:@"b"], @"B");

  run(NSWorkspaceLinkOperation, src, dst, both);
  PASS_EQUAL([fm pathContentOfSymbolicLinkAtPath:[dst stringByAppendingPathComponent:@"b"]],
             [src stringByAppendingPathComponent:@"b"], "a link points at its item");
  PASS_EQUAL(contents(dst), both, "every item is linked");
  [fm removeItemAtPath:dst error:NULL];
  [fm createDirectoryAtPath:dst withIntermediateDirectories:YES attributes:nil error:NULL];

  run(NSWorkspaceDuplicateOperation, @"", src, @[ @"a" ]);
  PASS([contents(src) count] == 3, "a duplicate is made beside its item");
  PASS_EQUAL(readFile([src stringByAppendingPathComponent:@"a"]), @"A",
             "and the item stays as it was");

  writeFile([src stringByAppendingPathComponent:@"._b"], @"sidecar");
  run(NSWorkspaceDestroyOperation, src, @"", @[ @"b" ]);
  PASS(exists([src stringByAppendingPathComponent:@"b"]) == NO, "a destroyed item is gone");
  PASS(exists([src stringByAppendingPathComponent:@"._b"]) == NO, "and its sidecar with it");

  writeFile([trash stringByAppendingPathComponent:@"a"], @"earlier");
  run(NSWorkspaceRecycleOperation, src, trash, @[ @"a" ]);
  PASS(exists([src stringByAppendingPathComponent:@"a"]) == NO, "a recycled item leaves");
  PASS([contents(trash) count] == 2, "and goes to the trash beside one of the same name");
  PASS_EQUAL(readFile([trash stringByAppendingPathComponent:@"a"]), @"earlier",
             "which stays as it was");

  writeFile([src stringByAppendingPathComponent:@"old"], @"R");
  run(@"WorkspaceRenameOperation", [src stringByAppendingPathComponent:@"old"],
      [src stringByAppendingPathComponent:@"new"], @[ @"new" ]);
  PASS(exists([src stringByAppendingPathComponent:@"old"]) == NO
         && [readFile([src stringByAppendingPathComponent:@"new"]) isEqual:@"R"],
       "a renamed item has its new name alone");

  run(@"WorkspaceCreateDirOperation", @"", dst, @[ @"folder" ]);
  run(@"WorkspaceCreateFileOperation", @"", dst, @[ @"file" ]);
  PASS_EQUAL(contents(dst), (@[ @"file", @"folder" ]), "new folders and files are made");

  [fm createSymbolicLinkAtPath:[src stringByAppendingPathComponent:@"broken"]
                   pathContent:@"/nonexistent/target"];
  run(NSWorkspaceMoveOperation, src, dst, @[ @"broken" ]);
  PASS_EQUAL([fm pathContentOfSymbolicLinkAtPath:[dst stringByAppendingPathComponent:@"broken"]],
             @"/nonexistent/target", "a broken symlink moves as the link it is");
  PASS(exists([src stringByAppendingPathComponent:@"broken"]) == NO, "and leaves its folder");

  [fm removeItemAtPath:root error:NULL];
  [arp release];
  return 0;
}
