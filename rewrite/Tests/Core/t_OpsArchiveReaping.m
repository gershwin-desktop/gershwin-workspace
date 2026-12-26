/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* A tool an archive operation runs may be collected by another thread's
 * run loop after the operation's thread has ended (S-OPS-708).  GNUstep
 * then hands the termination notice to the thread that launched the
 * task: it checks that the thread still runs and then queues the notice
 * on it, and when the thread ends between the two the collecting thread
 * gets an exception.  The test makes that interleaving happen every time:
 * the operation's thread is held before it looks at its tool until
 * another thread has collected the tool, and the collecting thread is held
 * before it hands the notice over until the operation's thread has moved
 * on.  Holds are condition waits with a deadline, never sleeps. */

#import <objc/runtime.h>
#import <sched.h>

#import "GWArchiving.h"
#import "OpsTestSupport.h"
#import "Testing.h"

static const NSTimeInterval HoldLimit = 20;

static NSCondition *Hold;
/* Tasks a thread other than their operation's has collected. */
static NSMutableSet *Collected;
/* Tasks whose operation thread has been held already. */
static NSMutableSet *Held;
/* The thread of the run's operation, once it ends. */
static NSThread *EndedThread;
static NSUInteger CollectedElsewhere;
static NSUInteger Interleavings;
static NSUInteger Timeouts;

static BOOL (*OriginalIsRunning)(id, SEL);
static void (*OriginalPerform)(id, SEL, SEL, NSThread *, id, BOOL);
static void (*OriginalTerminated)(id, SEL, int, NSTaskTerminationReason);

static BOOL IsOperationThread(void)
{
  return [[[NSThread currentThread] name] isEqualToString:@"GWOperation"];
}

static void NoteCollected(id task)
{
  [Hold lock];
  [Collected addObject:[NSValue valueWithPointer:task]];
  [Hold broadcast];
  [Hold unlock];
}

/* The operation's thread looks at its tool once the tool has ended; it
 * waits here until another thread has collected the tool. */
static BOOL HeldIsRunning(id task, SEL cmd)
{
  NSValue *key = [NSValue valueWithPointer:task];
  if (IsOperationThread()) {
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:HoldLimit];
    [Hold lock];
    if (![Held containsObject:key]) {
      [Held addObject:key];
      while (![Collected containsObject:key]) {
        if (![Hold waitUntilDate:limit]) {
          Timeouts++;
          break;
        }
      }
      if ([Collected containsObject:key]) {
        CollectedElsewhere++;
      }
    }
    [Hold unlock];
  }
  return OriginalIsRunning(task, cmd);
}

/* The collecting thread hands the notice to the thread that launched the
 * task; it waits here until the operation's thread has ended (the
 * extraction runs a single tool). */
static void HeldPerform(id task, SEL cmd, SEL selector, NSThread *thread, id argument, BOOL wait)
{
  if (strcmp(sel_getName(selector), "_notifyOfTermination") == 0) {
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:HoldLimit];
    [Hold lock];
    [Collected addObject:[NSValue valueWithPointer:task]];
    [Hold broadcast];
    while (EndedThread == nil) {
      if (![Hold waitUntilDate:limit]) {
        Timeouts++;
        break;
      }
    }
    NSThread *operation = EndedThread;
    if (operation != nil) {
      Interleavings++;
    }
    [Hold unlock];
    /* The exit notice comes just before the thread counts as finished. */
    while (operation != nil && ![operation isFinished] && [limit timeIntervalSinceNow] > 0) {
      sched_yield();
    }
  }
  OriginalPerform(task, cmd, selector, thread, argument, wait);
}

/* Hands a collection over to the main thread. */
@interface MainCollector : NSObject {
@public
  id _task;
  int _status;
  NSTaskTerminationReason _reason;
}
@end

@implementation MainCollector

- (void)collect
{
  OriginalTerminated(_task, @selector(_terminatedChild:reason:), _status, _reason);
}

- (void)dealloc
{
  [_task release];
  [super dealloc];
}

@end

/* Whichever thread collects a tool, the main thread takes the collection
 * over, so that the hand-over to the launching thread is always made from
 * a thread other than it, the case that went wrong. */
static void TerminatedOnMain(id task, SEL cmd, int status, NSTaskTerminationReason reason)
{
  if (![NSThread isMainThread]) {
    MainCollector *collector = [[MainCollector new] autorelease];
    collector->_task = [task retain];
    collector->_status = status;
    collector->_reason = reason;
    [collector performSelectorOnMainThread:@selector(collect) withObject:nil waitUntilDone:NO];
    return;
  }
  OriginalTerminated(task, cmd, status, reason);
}

@interface ReapingWatcher : NSObject
@end

@implementation ReapingWatcher

- (void)taskEnded:(NSNotification *)note
{
  NoteCollected([note object]);
}

- (void)threadEnds:(NSNotification *)note
{
  [Hold lock];
  if (IsOperationThread()) {
    /* Kept: the thread object goes once the thread is gone. */
    [EndedThread release];
    EndedThread = [[NSThread currentThread] retain];
    [Hold broadcast];
  }
  [Hold unlock];
}

@end

static void Hook(Class cls, SEL selector, IMP replacement, IMP *original)
{
  Method method = class_getInstanceMethod(cls, selector);
  *original = method_getImplementation(method);
  if (!class_addMethod(cls, selector, replacement, method_getTypeEncoding(method))) {
    method_setImplementation(class_getInstanceMethod(cls, selector), replacement);
  }
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *root = MakeTempFolder();
  GWOperationQueue *queue = MakeQueue(root);
  ScriptedDelegate *delegate = [[ScriptedDelegate new] autorelease];

  START_SET("S-OPS-708 a tool collected after its operation's thread ended")
  NSString *gz = P(root, @"gz");
  MakeFolder(root, @"gz");
  WriteText(P(gz, @"notes.txt"), @"compressed");
  if (RunShell([NSString stringWithFormat:@"cd '%@' && gzip notes.txt", gz]) != 0) {
    SKIP("gzip is not installed")
  }
  Class taskClass = object_getClass([[NSTask new] autorelease]);
  if (![taskClass instancesRespondToSelector:@selector(_terminatedChild:reason:)]) {
    SKIP("this Foundation hands task ends over in another way")
  }
  Hold = [NSCondition new];
  Collected = [NSMutableSet new];
  Held = [NSMutableSet new];
  ReapingWatcher *watcher = [[ReapingWatcher new] autorelease];
  [[NSNotificationCenter defaultCenter] addObserver:watcher
                                           selector:@selector(taskEnded:)
                                               name:NSTaskDidTerminateNotification
                                             object:nil];
  [[NSNotificationCenter defaultCenter] addObserver:watcher
                                           selector:@selector(threadEnds:)
                                               name:NSThreadWillExitNotification
                                             object:nil];
  Hook(taskClass, @selector(isRunning), (IMP)HeldIsRunning, (IMP *)&OriginalIsRunning);
  Hook(taskClass, @selector(performSelector:onThread:withObject:waitUntilDone:), (IMP)HeldPerform,
       (IMP *)&OriginalPerform);
  Hook(taskClass, @selector(_terminatedChild:reason:), (IMP)TerminatedOnMain,
       (IMP *)&OriginalTerminated);

  const NSUInteger runs = 10;
  NSUInteger extracted = 0;
  NSString *failure = nil;
  for (NSUInteger i = 0; i < runs && failure == nil; i++) {
    NSAutoreleasePool *inner = [NSAutoreleasePool new];
    /* Tasks are told apart by address, which a later task can reuse. */
    [Hold lock];
    [Collected removeAllObjects];
    [Held removeAllObjects];
    [EndedThread release];
    EndedThread = nil;
    [Hold unlock];
    @try {
      GWOperation *op = [queue addRequest:[GWOperationRequest requestWithKind:GWOperationKindExtract
                                                                       source:gz
                                                                  destination:gz
                                                                        names:@[ @"notes.txt.gz" ]]
                                 delegate:delegate
                                    error:NULL];
      SpinUntilDone(@[ op ], 120);
      if (op.state == GWOperationStateDone) {
        extracted++;
      }
    }
    @catch (NSException *exception) {
      failure = [[NSString alloc] initWithFormat:@"%@: %@", [exception name], [exception reason]];
    }
    [inner release];
  }
  PASS(failure == nil, "collecting a tool after its operation's thread ended raises nothing (%s)",
       [failure UTF8String]);
  PASS(extracted == runs || failure != nil, "every extraction ends done (%lu of %lu)",
       (unsigned long)extracted, (unsigned long)runs);
  PASS(CollectedElsewhere == runs,
       "every tool was collected by another thread while its operation's thread waited "
       "(%lu of %lu)",
       (unsigned long)CollectedElsewhere, (unsigned long)runs);
  PASS(Interleavings == runs || failure != nil,
       "every hand-over came after the operation's thread ended (%lu of %lu)",
       (unsigned long)Interleavings, (unsigned long)runs);
  PASS(Timeouts == 0, "no hold ran into its deadline (%lu)", (unsigned long)Timeouts);
  [[NSNotificationCenter defaultCenter] removeObserver:watcher];
  END_SET("S-OPS-708 a tool collected after its operation's thread ended")

  [pool release];
  return 0;
}
