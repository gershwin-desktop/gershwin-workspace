/* SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */
/* t_OperationRefusesBadDestination.m - a copy, move or link into a path
 * that is gone, or into a plain file, is refused before it starts.
 *
 * The executor failed on the first item and asked, for every item, whether
 * to skip it (or asked for an administrator's password), in a modal panel.
 * A drop that arrives over Distributed Objects, as the test protocol's
 * drag does, then never got an answer back and the application stayed
 * stuck in that panel.  A drag in a window never offers such a target, so
 * the refusal is silent: there is no panel to answer.
 */
#import "Operation.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

static NSString *reason(NSString *operation, NSString *dst)
{
  return [Operation destinationRefusalForOperation:operation destination:dst];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *root = [[NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"baddst-%d", getpid()]]
      stringByResolvingSymlinksInPath];
  NSString *folder = [root stringByAppendingPathComponent:@"folder"];
  NSString *plain = [root stringByAppendingPathComponent:@"plain.txt"];
  NSString *link = [root stringByAppendingPathComponent:@"link"];
  NSString *dangling = [root stringByAppendingPathComponent:@"dangling"];
  NSString *op;

  [fm createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:NULL];
  [fm createFileAtPath:plain contents:nil attributes:nil];
  [fm createSymbolicLinkAtPath:link withDestinationPath:folder error:NULL];
  [fm createSymbolicLinkAtPath:dangling
           withDestinationPath:[root stringByAppendingPathComponent:@"gone"]
                         error:NULL];

  for (op in @[ NSWorkspaceCopyOperation, NSWorkspaceMoveOperation, NSWorkspaceLinkOperation ]) {
    PASS(reason(op, [root stringByAppendingPathComponent:@"missing"]) != nil,
         "%s: a missing destination is refused", [op UTF8String]);
    PASS(reason(op, plain) != nil, "%s: a plain file as destination is refused", [op UTF8String]);
    PASS(reason(op, nil) != nil, "%s: no destination is refused", [op UTF8String]);
    PASS(reason(op, dangling) != nil, "%s: a link to nothing as destination is refused",
         [op UTF8String]);
    PASS(reason(op, folder) == nil, "%s: a folder as destination goes ahead", [op UTF8String]);
    PASS(reason(op, link) == nil, "%s: a link to a folder as destination goes ahead",
         [op UTF8String]);
  }
  /* The other operations name no folder to put items into. */
  PASS(reason(NSWorkspaceRecycleOperation, nil) == nil, "a recycle needs no destination here");
  PASS(reason(NSWorkspaceDestroyOperation, nil) == nil, "a destroy needs no destination");
  PASS(reason(NSWorkspaceDuplicateOperation, nil) == nil, "a duplicate needs no destination");

  [fm removeItemAtPath:root error:NULL];
  [pool release];
  return 0;
}
