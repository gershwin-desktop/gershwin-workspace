/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* Which paths a running file operation keeps other operations off: what it
 * moves or trashes and everything in and around it, what it puts things
 * into and everything inside, and the folders around that from changes; a
 * copy keeps its sources only from changes, an erase all it erases. */

#import "FileOpInfo.h"
#import "Operation.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

static Operation *ops;

static BOOL locks(NSString *type, int action, NSString *path)
{
  FileOpInfo *op = [FileOpInfo operationOfType:type
                                           ref:1
                                        source:@"/src"
                                   destination:@"/dst"
                                         files:@[ @{ @"name" : @"f" } ]
                                  confirmation:NO
                                     usewindow:NO
                                    controller:nil];

  return [ops isLockedByOperation:op action:action onPath:path];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  ops = [Operation new];

  PASS(locks(NSWorkspaceMoveOperation, COPY, @"/src/f"), "a move keeps its source from a copy");
  PASS(locks(NSWorkspaceMoveOperation, COPY, @"/src/f/in"), "and what is inside it");
  PASS(locks(NSWorkspaceMoveOperation, COPY, @"/src"), "and the folder around it");
  PASS(locks(NSWorkspaceMoveOperation, COPY, @"/src/g") == NO, "but not its siblings");
  PASS(locks(NSWorkspaceMoveOperation, COPY, @"/src/ff/f") == NO,
       "even one whose name starts like it");
  PASS(locks(NSWorkspaceMoveOperation, COPY, @"/dst/f"), "it keeps its target");
  PASS(locks(NSWorkspaceMoveOperation, COPY, @"/dst/f/in"), "and what is inside it");
  PASS(locks(NSWorkspaceMoveOperation, COPY, @"/dst") == NO,
       "the folder around the target may be copied");
  PASS(locks(NSWorkspaceMoveOperation, MOVE, @"/dst"), "but not moved");
  PASS(locks(NSWorkspaceMoveOperation, CREATE, @"/dst/f/in/new"), "or create there");

  PASS(locks(NSWorkspaceCopyOperation, COPY, @"/src/f") == NO, "copies may share a source");
  PASS(locks(NSWorkspaceCopyOperation, MOVE, @"/src/f"), "but a copy's source may not move");
  PASS(locks(NSWorkspaceCopyOperation, RENAME, @"/src/f/in"), "or anything inside it change");
  PASS(locks(NSWorkspaceCopyOperation, COPY, @"/dst/f"), "a copy keeps its target");
  PASS(locks(NSWorkspaceCopyOperation, DESTROY, @"/dst"), "and the folder it copies into");

  PASS(locks(NSWorkspaceDestroyOperation, COPY, @"/dst/f/in"), "an erase keeps what it erases");
  PASS(locks(NSWorkspaceDestroyOperation, COPY, @"/src/f") == NO, "and nothing else");

  PASS(locks(@"WorkspaceCreateDirOperation", MOVE, @"/dst/f") == NO,
       "an operation that takes from nowhere keeps nothing");

  [arp release];
  return 0;
}
