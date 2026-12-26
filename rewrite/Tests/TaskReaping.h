/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Makes a tool's end reach the thread that launched it only after the
 * worker thread that ran the tool has ended, every time (S-OPS-708).
 * GNUstep hands a task's termination notice to the thread that launched
 * it, from whichever thread's run loop collects the task first: it checks
 * that the thread still runs and then performs on it, and raises when the
 * thread ended between the two.  The hooks hold the worker in its first
 * look at the tool until another thread has collected the tool, move every
 * collection to the main thread, and hold the main thread's hand-over
 * until the worker has ended.  Holds are condition waits with a deadline,
 * never sleeps.  For tests with manual reference counting; the main thread
 * must run its run loop while a worker runs. */

#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <sched.h>

static const NSTimeInterval HoldLimit = 20;

static NSCondition *Hold;
/* Tasks a thread other than their worker has collected. */
static NSMutableSet *Collected;
/* Tasks whose worker has been held already. */
static NSMutableSet *Held;
/* The run's worker, once it ends. */
static NSThread *EndedThread;
static NSUInteger CollectedElsewhere;
static NSUInteger Interleavings;
static NSUInteger Timeouts;

static BOOL (*OriginalIsRunning)(id, SEL);
static void (*OriginalPerform)(id, SEL, SEL, NSThread *, id, BOOL);
static void (*OriginalTerminated)(id, SEL, int, NSTaskTerminationReason);

/* The name of the worker threads that run the tools. */
static NSString *WorkerName;

static BOOL IsWorkerThread(void)
{
  return [[[NSThread currentThread] name] isEqualToString:WorkerName];
}

static void NoteCollected(id task)
{
  [Hold lock];
  [Collected addObject:[NSValue valueWithPointer:task]];
  [Hold broadcast];
  [Hold unlock];
}

/* The worker looks at its tool, at the latest once the tool has ended;
 * it waits here until another thread has collected the tool. */
static BOOL HeldIsRunning(id task, SEL cmd)
{
  NSValue *key = [NSValue valueWithPointer:task];
  if (IsWorkerThread()) {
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
 * task; it waits here until the worker has ended (each run's worker runs a
 * single tool). */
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
    NSThread *worker = EndedThread;
    if (worker != nil) {
      Interleavings++;
    }
    [Hold unlock];
    /* The exit notice comes just before the thread counts as finished. */
    while (worker != nil && ![worker isFinished] && [limit timeIntervalSinceNow] > 0) {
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
  if (IsWorkerThread()) {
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

/* Installs the hooks for workers named name; NO when this Foundation hands
 * task ends over in another way. */
static BOOL ReapingInstall(NSString *name)
{
  Class taskClass = object_getClass([[NSTask new] autorelease]);
  if (![taskClass instancesRespondToSelector:@selector(_terminatedChild:reason:)]) {
    return NO;
  }
  WorkerName = [name copy];
  Hold = [NSCondition new];
  Collected = [NSMutableSet new];
  Held = [NSMutableSet new];
  ReapingWatcher *watcher = [ReapingWatcher new];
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
  return YES;
}

/* Before each run: tasks are told apart by address, which a later task
 * can reuse. */
static void ReapingNextRun(void)
{
  [Hold lock];
  [Collected removeAllObjects];
  [Held removeAllObjects];
  [EndedThread release];
  EndedThread = nil;
  [Hold unlock];
}
