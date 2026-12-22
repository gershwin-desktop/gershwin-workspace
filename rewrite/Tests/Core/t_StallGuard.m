/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* GWStallGuard and the folder model on a share that stops answering
 * (PLAN 4.3, "FUSE that hangs").  The share is a temporary folder the
 * resolver calls stallable, and a hang is a gate that holds every file
 * system read made off the main thread, where the guard makes them. */

#import "CoreTestSupport.h"
#import "GWFolderListing.h"
#import "GWFolderViewState.h"
#import "GWStallGuard.h"
#import "Testing.h"
#import <Foundation/Foundation.h>
#import <objc/runtime.h>

static NSCondition *gate;
static BOOL gateClosed;
static NSArray *(*originalItemsInFolder)(id, SEL, NSString *);

static void WaitAtGate(void)
{
  [gate lock];
  while (gateClosed && ![NSThread isMainThread]) {
    [gate wait];
  }
  [gate unlock];
}

static NSArray *GatedItemsInFolder(id self, SEL _cmd, NSString *path)
{
  WaitAtGate();
  return originalItemsInFolder(self, _cmd, path);
}

static void SetGateClosed(BOOL closed)
{
  [gate lock];
  gateClosed = closed;
  [gate broadcast];
  [gate unlock];
}

@interface StallRecorder : NSObject <GWFolderModelObserver>
@property (nonatomic) NSUInteger recoveries;
@property (nonatomic) NSUInteger batches;
@end

@implementation StallRecorder
- (void)volumeRecovered:(NSNotification *)note
{
  self.recoveries++;
}
- (void)folderModel:(GWFolderModel *)model didChange:(GWFolderChange *)change
{
  self.batches++;
}
@end

static BOOL SpinUntil(NSTimeInterval seconds, BOOL (^condition)(void))
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:seconds];
  while (!condition() && [deadline timeIntervalSinceNow] > 0) {
    SpinRunLoop(0.02);
  }
  return condition();
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  gate = [NSCondition new];
  Method method = class_getClassMethod([GWFolderListing class], @selector(itemsInFolder:));
  originalItemsInFolder = (NSArray * (*)(id, SEL, NSString *))
      method_setImplementation(method, (IMP)GatedItemsInFolder);

  NSString *share = MakeTempFolder();
  NSString *local = MakeTempFolder();
  WriteFile(share, @"remote.txt", 1);
  MakeFolder(share, @"Sub");
  [GWStallGuard setVolumeResolver:^NSString *(NSString *path) {
    return [path hasPrefix:share] ? share : nil;
  }];
  [GWStallGuard setPatience:0.2];
  StallRecorder *recorder = [[StallRecorder new] autorelease];
  [[NSNotificationCenter defaultCenter] addObserver:recorder
                                           selector:@selector(volumeRecovered:)
                                               name:GWStallGuardVolumeDidRecoverNotification
                                             object:nil];

  START_SET("GWStallGuard: calls")
  __block BOOL ranOnMain = NO;
  id result = nil;
  PASS([GWStallGuard
           performWork:^id {
             ranOnMain = [NSThread isMainThread];
             return @"local";
           }
               forPath:local
                result:&result
                  late:nil] &&
           [result isEqual:@"local"] && ranOnMain,
       "a path that cannot stall runs at once on the calling thread")
  PASS(![GWStallGuard mayStallAtPath:local] && [GWStallGuard mayStallAtPath:share],
       "the resolver decides which paths can stall")

  result = nil;
  PASS([GWStallGuard
           performWork:^id {
             return @"quick";
           }
               forPath:share
                result:&result
                  late:nil] &&
           [result isEqual:@"quick"],
       "a share that answers in time gives its answer")
  PASS(![GWStallGuard isStalledAtPath:share], "and does not count as stalled")

  SetGateClosed(YES);
  __block id lateResult = nil;
  NSDate *started = [NSDate date];
  BOOL answered = [GWStallGuard
      performWork:^id {
        WaitAtGate();
        return @"late";
      }
      forPath:[share stringByAppendingPathComponent:@"Sub"]
      result:&result
      late:^(id value) {
        lateResult = [value retain];
      }];
  NSTimeInterval waited = -[started timeIntervalSinceNow];
  PASS(!answered && waited < 1.0,
       "a call on a share that hangs gives up after the patience (%.2f s)", waited)
  PASS([GWStallGuard isStalledAtPath:share], "then the share counts as stalled")

  __block BOOL ranAgain = NO;
  started = [NSDate date];
  answered = [GWStallGuard
      performWork:^id {
        ranAgain = YES;
        return nil;
      }
          forPath:share
           result:NULL
             late:nil];
  PASS(!answered && !ranAgain && -[started timeIntervalSinceNow] < 0.1,
       "a later call on the stalled share gives up at once and does not run")
  BOOL known = YES;
  PASS(!GWGuardedFileExists([share stringByAppendingPathComponent:@"remote.txt"], NULL, &known) &&
           !known,
       "a guarded existence check on the stalled share is unknown, not missing")
  BOOL folder = NO;
  PASS(GWGuardedFileExists(local, &folder, &known) && known && folder,
       "a local folder is checked as ever while the share hangs")

  SetGateClosed(NO);
  PASS(SpinUntil(5.0,
                 ^BOOL {
                   return recorder.recoveries > 0;
                 }),
       "the share's recovery is posted once the call comes back")
  PASS([lateResult isEqual:@"late"], "the late call's result is handed over on the main thread")
  PASS(![GWStallGuard isStalledAtPath:share], "and the share no longer counts as stalled")
  [lateResult release];
  END_SET("GWStallGuard: calls")

  START_SET("GWStallGuard: the folder model and view state")
  FakeChangeSource *source = [[FakeChangeSource new] autorelease];
  [GWFolderModel setChangeSource:source];
  NSString *sub = [share stringByAppendingPathComponent:@"Sub"];
  WriteFile(sub, @"inner.txt", 1);
  SetGateClosed(YES);
  recorder.recoveries = 0;
  NSDate *started = [NSDate date];
  GWFolderModel *model = [GWFolderModel modelForPath:sub];
  [model addObserver:recorder];
  NSTimeInterval waited = -[started timeIntervalSinceNow];
  PASS(waited < 1.0 && [model.items count] == 0,
       "a folder model on a share that hangs comes back at once, empty (%.2f s)", waited)
  PASS(source.watchCount == 0, "its watch waits for the share")

  started = [NSDate date];
  GWFolderViewState *state = [[[GWFolderViewState alloc] initWithFolder:sub spatial:NO
                                                               defaults:nil] autorelease];
  PASS(-[started timeIntervalSinceNow] < 0.5 && state.folderUnread && [state.path isEqual:sub],
       "the view state of a folder on the stalled share is not read")

  SetGateClosed(NO);
  PASS(SpinUntil(5.0,
                 ^BOOL {
                   return [NamesOf(model.items) containsObject:@"inner.txt"];
                 }),
       "the model lists the folder once the share answers (%s)",
       [[NamesOf(model.items) description] UTF8String])
  PASS(source.watchCount == 1, "and starts watching it")
  [state saveWithBarSnapshot:@{}];
  PASS(![[NSFileManager defaultManager]
           fileExistsAtPath:[sub stringByAppendingPathComponent:@".DS_Store"]],
       "saving an unread state does not write the folder's store")
  [model removeObserver:recorder];
  END_SET("GWStallGuard: the folder model and view state")

  [[NSNotificationCenter defaultCenter] removeObserver:recorder];
  RemoveFolder(share);
  RemoveFolder(local);
  [pool release];
  return 0;
}
