/* t_OperationRefusesIntoItself.m - a folder cannot be copied, moved or
 * linked into itself, nor an item onto itself: the operation is refused
 * before it starts instead of replacing the item with itself or copying
 * a folder into itself without end.
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */
#import "Operation.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

static BOOL refused(NSString *operation, NSString *src, NSString *dst, NSString *name)
{
  return [Operation refusalForOperation:operation
                                 source:src
                            destination:dst
                                  files:@[ name ]] != nil;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *root = [[NSTemporaryDirectory()
    stringByAppendingPathComponent:[NSString stringWithFormat:@"into-%d", getpid()]]
    stringByResolvingSymlinksInPath];
  NSString *folder = [root stringByAppendingPathComponent:@"f"];
  NSString *inner = [folder stringByAppendingPathComponent:@"in"];
  NSString *link = [root stringByAppendingPathComponent:@"link"];
  NSString *op;

  [fm createDirectoryAtPath:inner withIntermediateDirectories:YES attributes:nil error:NULL];
  [fm createDirectoryAtPath:[root stringByAppendingPathComponent:@"f2"]
    withIntermediateDirectories:YES
                     attributes:nil
                          error:NULL];
  [fm createSymbolicLinkAtPath:link withDestinationPath:inner error:NULL];

  for (op in @[ NSWorkspaceCopyOperation, NSWorkspaceMoveOperation, NSWorkspaceLinkOperation ]) {
    PASS(refused(op, root, folder, @"f"), "%s: a folder into itself is refused", [op UTF8String]);
    PASS(refused(op, root, inner, @"f"), "%s: a folder into a folder inside it is refused",
         [op UTF8String]);
    PASS(refused(op, root, link, @"f"),
         "%s: a folder into a link to a folder inside it is refused", [op UTF8String]);
    PASS(refused(op, root, root, @"f"), "%s: an item onto itself is refused", [op UTF8String]);
    PASS(!refused(op, root, [root stringByAppendingPathComponent:@"f2"], @"f"),
         "%s: a folder into a sibling whose name starts the same goes ahead", [op UTF8String]);
    PASS(!refused(op, folder, root, @"in"), "%s: an item out to its parent's parent goes ahead",
         [op UTF8String]);
  }
  PASS(!refused(NSWorkspaceDuplicateOperation, root, root, @"f"),
       "a duplicate in the same folder goes ahead");
  PASS(!refused(NSWorkspaceRecycleOperation, root, root, @"f"),
       "an operation that does not put items into the destination goes ahead");

  [fm removeItemAtPath:root error:NULL];
  [pool release];
  return 0;
}
