/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* S-EXT-107: a counted tree is watched for changes made outside Workspace,
 * and the watch is made off the main thread.  A recursive watch visits
 * every folder of the tree, which takes seconds in a large one; made on
 * the main thread, it held up every click meanwhile, and a click on the
 * Dock seemed to need a second one. */

#import "GWGitExtension.h"
#import "Testing.h"
#import <GWCoreServices/GWCoreServices.h>
#include <dlfcn.h>

/* Every stream start of the process comes here first, so the test sees
 * the thread the extension starts its watch on. */
static int startsOnMain;
static int startsElsewhere;

Boolean FSEventStreamStart(FSEventStreamRef stream)
{
  static Boolean (*real)(FSEventStreamRef);
  if (real == NULL) {
    real = (Boolean(*)(FSEventStreamRef))dlsym(RTLD_NEXT, "FSEventStreamStart");
  }
  if ([NSThread isMainThread]) {
    __atomic_add_fetch(&startsOnMain, 1, __ATOMIC_SEQ_CST);
  }
  else {
    __atomic_add_fetch(&startsElsewhere, 1, __ATOMIC_SEQ_CST);
  }
  return real != NULL && real(stream);
}

@interface Host : NSObject <GWExtensionHost> {
@public
  int changes;
  int changesOffMain;
}
@end

@implementation Host
- (void)extensionOpenFolder:(NSString *)path
{
}
- (void)extensionCopyPaths:(NSArray *)paths toFolder:(NSString *)folder
{
}
- (void)extensionShowError:(NSString *)message title:(NSString *)title
{
}
- (BOOL)extensionOpenURL:(NSURL *)url
{
  return NO;
}
- (void)extensionOpenTerminalAtFolder:(NSString *)path
{
}
- (void)extensionBadgesDidChange
{
  changes++;
  if (![NSThread isMainThread]) {
    changesOffMain++;
  }
}
@end

/* What a finished count of a tree tells the extension. */
@interface GWGitExtension (Counted)
- (void)tree:(NSString *)root countedEntries:(NSInteger)count;
@end

static void Spin(NSTimeInterval seconds)
{
  [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *repo = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"t_GitWatch-%d", getpid()]];
  NSString *deep = [repo stringByAppendingPathComponent:@"a/b/c"];
  [fm createDirectoryAtPath:[repo stringByAppendingPathComponent:@".git"]
      withIntermediateDirectories:YES
                       attributes:nil
                            error:NULL];
  [fm createDirectoryAtPath:deep withIntermediateDirectories:YES attributes:nil error:NULL];
  Host *host = [[Host alloc] init];
  GWGitExtension *git = [[GWGitExtension alloc] init];
  [git extensionDidLoadWithHost:host];

  START_SET("S-EXT-107 a tree is watched off the main thread")
  [git tree:repo countedEntries:3];
  PASS(host->changes == 1, "a first count draws the badges");
  PASS(startsOnMain == 0, "the count does not start the tree's watch on the main thread");
  /* The watch is in place once a change deep in the tree is reported. */
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:15];
  int n = 0;
  while (host->changes == 1 && [limit timeIntervalSinceNow] > 0) {
    NSString *file = [deep stringByAppendingPathComponent:[NSString stringWithFormat:@"f%d", n++]];
    [@"x" writeToFile:file atomically:NO encoding:NSUTF8StringEncoding error:NULL];
    Spin(0.5);
  }
  PASS(startsElsewhere == 1, "the watch is started on a thread of its own");
  PASS(host->changes > 1, "a change made deep in the tree is seen");
  PASS(host->changesOffMain == 0, "and reported on the main thread");
  END_SET("S-EXT-107 a tree is watched off the main thread")

  [fm removeItemAtPath:repo error:NULL];
  [pool release];
  return 0;
}
