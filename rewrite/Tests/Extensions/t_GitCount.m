/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* S-EXT-111: the count of a tree runs git off the main thread.  The
 * badges are asked for while icons are drawn, and the viewer of the
 * startup disk shows a tree on a Gershwin system; git is started, its
 * output read and counted on a thread of the extension's, and only the
 * number comes back to the main thread.  A count that a change of the
 * tree overtook while git ran is not taken as current: the tree is
 * counted again at once. */

#import "GWGitExtension.h"
#import "GWGitRules.h"
#import "Testing.h"
#include <fcntl.h>
#import <objc/runtime.h>
#include <sys/stat.h>
#include <unistd.h>

/* Every launch of a task and every piece of status counted comes here
 * first, so the test sees the thread each happens on. */
static int launchesOnMain;
static int launchesElsewhere;
static int piecesOnMain;
static int piecesElsewhere;
static IMP realLaunch;
static IMP realAppend;

static void CountedLaunch(id task, SEL selector)
{
  if ([NSThread isMainThread]) {
    __atomic_add_fetch(&launchesOnMain, 1, __ATOMIC_SEQ_CST);
  }
  else {
    __atomic_add_fetch(&launchesElsewhere, 1, __ATOMIC_SEQ_CST);
  }
  ((void (*)(id, SEL))realLaunch)(task, selector);
}

static void CountedAppend(id counter, SEL selector, NSData *chunk)
{
  if ([NSThread isMainThread]) {
    __atomic_add_fetch(&piecesOnMain, 1, __ATOMIC_SEQ_CST);
  }
  else {
    __atomic_add_fetch(&piecesElsewhere, 1, __ATOMIC_SEQ_CST);
  }
  ((void (*)(id, SEL, NSData *))realAppend)(counter, selector, chunk);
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

/* What the event stream tells the extension of a change in a tree. */
@interface GWGitExtension (Changed)
- (void)changeInTree:(NSString *)root folders:(NSArray *)folders;
@end

static void Spin(NSTimeInterval seconds)
{
  [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

/* Asks for the badge, as drawing the icon does, until done says so
 * within seconds. */
static BOOL AskUntil(GWGitExtension *git, NSString *repo, NSTimeInterval seconds,
                     BOOL (^done)(NSInteger count))
{
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:seconds];
  while ([limit timeIntervalSinceNow] > 0) {
    if (done([git extensionBadgeCountForPath:repo])) {
      return YES;
    }
    Spin(0.05);
  }
  return NO;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *base = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"t_GitCount-%d", getpid()]];
  NSString *repo = [base stringByAppendingPathComponent:@"repo"];
  NSString *gate = [base stringByAppendingPathComponent:@"gate"];
  NSString *started = [base stringByAppendingPathComponent:@"started"];
  NSString *fakeGit = [base stringByAppendingPathComponent:@"git"];
  [fm createDirectoryAtPath:[repo stringByAppendingPathComponent:@".git"]
      withIntermediateDirectories:YES
                       attributes:nil
                            error:NULL];
  mkfifo([gate fileSystemRepresentation], 0600);
  /* A git whose first status waits until the test lets it go, and which
   * lists three changed entries. */
  NSString *script = [NSString stringWithFormat:@"#!/bin/sh\n"
                                                @"if mkdir '%@/first' 2>/dev/null; then\n"
                                                @"  : > '%@'\n"
                                                @"  read x < '%@'\n"
                                                @"fi\n"
                                                @"printf '?? a\\000?? b\\000?? c\\000'\n",
                                                base, started, gate];
  [script writeToFile:fakeGit atomically:NO encoding:NSUTF8StringEncoding error:NULL];
  [fm setAttributes:@{NSFilePosixPermissions : @0755} ofItemAtPath:fakeGit error:NULL];

  Method launch = class_getInstanceMethod([NSTask class], @selector(launch));
  realLaunch = method_setImplementation(launch, (IMP)CountedLaunch);
  Method append = class_getInstanceMethod([GWGitStatusCounter class], @selector(appendData:));
  realAppend = method_setImplementation(append, (IMP)CountedAppend);

  Host *host = [[Host alloc] init];
  GWGitExtension *git = [[GWGitExtension alloc] init];
  [git setValue:fakeGit forKey:@"git"];
  [git extensionDidLoadWithHost:host];

  START_SET("S-EXT-111 a tree is counted off the main thread")
  PASS(AskUntil(git, repo, 15,
                ^BOOL(NSInteger count) {
                  return [fm fileExistsAtPath:started];
                }),
       "drawing the tree's icon starts a count");
  /* The count is under way; meanwhile a file of the tree changes. */
  [git changeInTree:repo folders:@[ [repo stringByAppendingPathComponent:@"a"] ]];
  int gateFile = open([gate fileSystemRepresentation], O_WRONLY);
  write(gateFile, "go\n", 3);
  close(gateFile);
  /* Well before the count would grow old (10 seconds). */
  PASS(AskUntil(git, repo, 5,
                ^BOOL(NSInteger count) {
                  return count == 3 && launchesOnMain + launchesElsewhere >= 2;
                }),
       "the badge shows the three changed entries, counted again after the change");
  /* Nothing is counted while nothing changes. */
  Spin(0.5);
  [git extensionBadgeCountForPath:repo];
  Spin(0.5);
  PASS(launchesOnMain == 0, "git is not started on the main thread");
  PASS(launchesOnMain + launchesElsewhere == 2,
       "a count overtaken by a change is counted again, once (%d runs)",
       launchesOnMain + launchesElsewhere);
  PASS(piecesElsewhere > 0 && piecesOnMain == 0,
       "git's output is counted off the main thread (%d on it, %d off it)", piecesOnMain,
       piecesElsewhere);
  PASS(host->changes > 0 && host->changesOffMain == 0, "the badges change on the main thread");
  END_SET("S-EXT-111 a tree is counted off the main thread")

  [fm removeItemAtPath:base error:NULL];
  [pool release];
  return 0;
}
