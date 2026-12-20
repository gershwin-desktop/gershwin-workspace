/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* S-OPS-804 (Q-A-0060, Q-A-0061): the engine runs each operation on a
 * thread of its own and never on libdispatch.  libdispatch is not reliable
 * here, so no source of the tree may use it. */

#import "OpsTestSupport.h"
#import "Testing.h"
#import <objc/runtime.h>

static volatile BOOL SawWorker = NO;
static volatile BOOL OnMainThread = YES;
static volatile BOOL OnNamedThread = NO;
static void (*OriginalFinish)(id, SEL);

/* Replaces the engine's last step, which runs on the worker after the last
 * item, to see which thread that is. */
static void RecordingFinish(id self, SEL cmd)
{
  OnMainThread = [NSThread isMainThread];
  OnNamedThread = [[[NSThread currentThread] name] isEqual:@"GWOperation"];
  SawWorker = YES;
  OriginalFinish(self, cmd);
}

/* The folder that holds Core, found from where the test runs. */
static NSString *TreeRoot(void)
{
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *folder = [fm currentDirectoryPath];
  for (int level = 0; level < 6; level++) {
    if ([fm fileExistsAtPath:[folder stringByAppendingPathComponent:@"Core/GWOperation.m"]]) {
      return folder;
    }
    folder = [folder stringByDeletingLastPathComponent];
  }
  return nil;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *root = MakeTempFolder();
  GWOperationQueue *queue = MakeQueue(root);
  GWOperation *op = nil;

  START_SET("S-OPS-804 Q-A-0060 an operation runs on a thread of its own")
  SEL selector = NSSelectorFromString(@"finishDestination");
  Method method = class_getInstanceMethod([GWOperation class], selector);
  PASS(method != NULL, "the engine's worker step exists")
  if (method != NULL) {
    OriginalFinish = (void (*)(id, SEL))method_getImplementation(method);
    method_setImplementation(method, (IMP)RecordingFinish);
    NSString *src = P(root, @"src");
    NSString *dst = P(root, @"dst");
    MakeFolder(root, @"src");
    MakeFolder(root, @"dst");
    WriteText(P(src, @"a.txt"), @"alpha");
    ScriptedDelegate *d = [[ScriptedDelegate new] autorelease];
    op = Run(queue, GWOperationKindCopy, src, dst, @[ @"a.txt" ], d);
    method_setImplementation(method, (IMP)OriginalFinish);
    PASS(op != nil && op.state == GWOperationStateDone, "the copy ran")
    PASS(SawWorker, "the worker step ran")
    PASS(!OnMainThread, "not on the main thread")
    PASS(OnNamedThread, "on a thread the engine started and named")
  }
  END_SET("S-OPS-804 Q-A-0060 an operation runs on a thread of its own")

  START_SET("S-OPS-804 Q-A-0060 the tree uses no libdispatch")
  NSString *tree = TreeRoot();
  PASS(tree != nil, "the source tree was found")
  NSUInteger scanned = 0;
  NSMutableArray *offenders = [NSMutableArray array];
  for (NSString *folder in
       @[ @"Core", @"CoreServices", @"Platform", @"Workspace", @"Extensions" ]) {
    NSString *path = [tree stringByAppendingPathComponent:folder];
    for (NSString *name in [fm contentsOfDirectoryAtPath:path error:NULL]) {
      NSString *ext = [name pathExtension];
      if (![@[ @"m", @"h", @"c" ] containsObject:ext]) {
        continue;
      }
      NSString *text = [NSString stringWithContentsOfFile:[path stringByAppendingPathComponent:name]
                                                 encoding:NSUTF8StringEncoding
                                                    error:NULL];
      scanned++;
      /* Comments may name the rule; a call or an include may not. */
      if ([text rangeOfString:@"dispatch_async"].location != NSNotFound ||
          [text rangeOfString:@"dispatch_sync"].location != NSNotFound ||
          [text rangeOfString:@"dispatch_queue"].location != NSNotFound ||
          [text rangeOfString:@"dispatch_once"].location != NSNotFound ||
          [text rangeOfString:@"dispatch_after"].location != NSNotFound ||
          [text rangeOfString:@"dispatch_get_"].location != NSNotFound ||
          [text rangeOfString:@"<dispatch/"].location != NSNotFound) {
        [offenders addObject:name];
      }
    }
  }
  PASS(scanned > 50, "many sources were read")
  PASS([offenders count] == 0, "none of them uses libdispatch")
  if ([offenders count] > 0) {
    NSLog(@"libdispatch used in %@", offenders);
  }
  END_SET("S-OPS-804 Q-A-0060 the tree uses no libdispatch")

  RemoveFolder(root);
  [fm removeItemAtPath:root error:NULL];
  [pool release];
  return 0;
}
