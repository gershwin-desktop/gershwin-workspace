/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The change events stream, written from its documented behaviour: the
 * callback, latency and coalescing, flags for lost events and for the
 * watched folder itself, and the lifecycle calls. */

#import "GWEventStream.h"
#import "Testing.h"
#import <Foundation/Foundation.h>
#include <fcntl.h>
#include <unistd.h>

/* What a callback was told, one entry per call. */
@interface Recorder : NSObject
@property (nonatomic, readonly) NSMutableArray *calls; /* arrays of dictionaries */
@property (nonatomic) NSUInteger retains;
@property (nonatomic) NSUInteger releases;
@property (nonatomic) BOOL cStrings;
@end

@implementation Recorder
- (instancetype)init
{
  self = [super init];
  if (self != nil) {
    _calls = [[NSMutableArray alloc] init];
  }
  return self;
}
- (NSArray *)events
{
  NSMutableArray *all = [NSMutableArray array];
  for (NSArray *call in _calls) {
    [all addObjectsFromArray:call];
  }
  return all;
}
- (UInt32)flagsFor:(NSString *)path
{
  UInt32 flags = 0;
  for (NSDictionary *event in [self events]) {
    if ([[event objectForKey:@"path"] isEqual:path]) {
      flags |= [[event objectForKey:@"flags"] unsignedIntValue];
    }
  }
  return flags;
}
- (BOOL)sawPath:(NSString *)path
{
  for (NSDictionary *event in [self events]) {
    if ([[event objectForKey:@"path"] isEqual:path]) {
      return YES;
    }
  }
  return NO;
}
@end

static void Callback(ConstFSEventStreamRef stream, void *info, size_t count, void *paths,
                     const FSEventStreamEventFlags flags[], const FSEventStreamEventId ids[])
{
  Recorder *recorder = (__bridge Recorder *)info;
  NSMutableArray *call = [NSMutableArray array];
  for (size_t i = 0; i < count; i++) {
    NSString *path = recorder.cStrings ? [NSString stringWithUTF8String:((const char **)paths)[i]]
                                       : [(__bridge NSArray *)paths objectAtIndex:i];
    [call addObject:@{
      @"path" : path,
      @"flags" : @(flags[i]),
      @"id" : @(ids[i]),
      @"time" : @([NSDate timeIntervalSinceReferenceDate])
    }];
  }
  [recorder.calls addObject:call];
}

static const void *Retain(const void *info)
{
  Recorder *recorder = (__bridge Recorder *)info;
  recorder.retains++;
  return info;
}

static void Release(const void *info)
{
  Recorder *recorder = (__bridge Recorder *)info;
  recorder.releases++;
}

static FSEventStreamRef MakeStream(Recorder *recorder, NSArray *paths, NSTimeInterval latency,
                                   FSEventStreamCreateFlags flags)
{
  FSEventStreamContext context = { 0, (__bridge void *)recorder, Retain, Release, NULL };
  return FSEventStreamCreate(kCFAllocatorDefault, Callback, &context, paths,
                             kFSEventStreamEventIdSinceNow, latency, flags);
}

static BOOL StartStream(FSEventStreamRef stream)
{
  FSEventStreamScheduleWithRunLoop(stream, CFRunLoopGetCurrent(), kCFRunLoopDefaultMode);
  return FSEventStreamStart(stream);
}

static void EndStream(FSEventStreamRef stream)
{
  FSEventStreamStop(stream);
  FSEventStreamInvalidate(stream);
  FSEventStreamRelease(stream);
}

static void Spin(NSTimeInterval seconds)
{
  [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

/* Spins until the recorder has a call or the time is up. */
static void SpinForCall(Recorder *recorder, NSTimeInterval limit)
{
  NSDate *end = [NSDate dateWithTimeIntervalSinceNow:limit];
  while ([recorder.calls count] == 0 && [end timeIntervalSinceNow] > 0) {
    [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                             beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
  }
}

static NSString *MakeFolder(void)
{
  NSString *path = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"gwevents-%@",
                                                                [[NSProcessInfo processInfo]
                                                                    globallyUniqueString]]];
  [[NSFileManager defaultManager] createDirectoryAtPath:path
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  return [path stringByResolvingSymlinksInPath];
}

static void Touch(NSString *folder, NSString *name)
{
  [@"x" writeToFile:[folder stringByAppendingPathComponent:name]
         atomically:NO
           encoding:NSUTF8StringEncoding
              error:NULL];
}

int main(void)
{
  @autoreleasepool {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *folder = MakeFolder();

    START_SET("lifecycle")
    Recorder *recorder = [[Recorder alloc] init];
    FSEventStreamContext context = { 0, (__bridge void *)recorder, Retain, Release, NULL };
    PASS(FSEventStreamCreate(kCFAllocatorDefault, Callback, &context, @[],
                             kFSEventStreamEventIdSinceNow, 0.1, 0) == NULL,
         "no paths, no stream")
    PASS(FSEventStreamCreate(kCFAllocatorDefault, NULL, &context, @[ folder ],
                             kFSEventStreamEventIdSinceNow, 0.1, 0) == NULL,
         "no callback, no stream")
    FSEventStreamRef stream =
        MakeStream(recorder, @[ folder ], 0.1, kFSEventStreamCreateFlagUseCFTypes);
    PASS(stream != NULL, "a stream is made")
    PASS(recorder.retains == 1, "the context's retain callback runs once")
    PASS(!FSEventStreamStart(stream), "a stream that is not scheduled does not start")
    FSEventStreamScheduleWithRunLoop(stream, CFRunLoopGetCurrent(), kCFRunLoopDefaultMode);
    PASS(FSEventStreamStart(stream), "a scheduled stream starts")
    PASS(([(__bridge NSArray *)FSEventStreamCopyPathsBeingWatched(stream) isEqual:@[ folder ]]),
         "the watched paths are reported")
    FSEventStreamStop(stream);
    FSEventStreamInvalidate(stream);
    PASS(recorder.releases == 0, "the context lives while the stream does")
    FSEventStreamRetain(stream);
    FSEventStreamRelease(stream);
    PASS(recorder.releases == 0, "a balanced retain does not free the stream")
    FSEventStreamRelease(stream);
    PASS(recorder.releases == 1, "the last release frees the context")
    FSEventStreamRef missing =
        MakeStream(recorder, @[ [folder stringByAppendingPathComponent:@"no"] ], 0.1, 0);
    PASS(!StartStream(missing), "a path that does not exist cannot be watched")
    EndStream(missing);
    END_SET("lifecycle")

    START_SET("events and latency")
    Recorder *r = [[Recorder alloc] init];
    FSEventStreamRef s = MakeStream(r, @[ folder ], 0.4, kFSEventStreamCreateFlagUseCFTypes);
    PASS(StartStream(s), "stream starts")
    NSTimeInterval began = [NSDate timeIntervalSinceReferenceDate];
    for (int i = 0; i < 20; i++) {
      Touch(folder, [NSString stringWithFormat:@"f%d", i]);
    }
    Spin(0.15);
    PASS([r.calls count] == 0, "nothing is delivered before the latency has passed")
    SpinForCall(r, 3);
    PASS([r.calls count] == 1, "a burst of changes is one callback")
    NSDictionary *first = [[r events] firstObject];
    PASS([[r events] count] == 1 && [[first objectForKey:@"path"] isEqual:folder],
         "the burst names the folder once")
    PASS([[first objectForKey:@"flags"] unsignedIntValue] == kFSEventStreamEventFlagNone,
         "an ordinary change has no flags")
    PASS([[first objectForKey:@"time"] doubleValue] - began >= 0.35,
         "delivery waited for the latency")
    FSEventStreamEventId before = [[first objectForKey:@"id"] unsignedLongLongValue];
    PASS(FSEventStreamGetLatestEventId(s) == before, "the latest event id is the delivered one")
    PASS(FSEventsGetCurrentEventId() >= before, "the current id is at least that")
    [fm removeItemAtPath:[folder stringByAppendingPathComponent:@"f0"] error:NULL];
    SpinForCall(r, 0.0);
    [r.calls removeAllObjects];
    Touch(folder, @"later");
    SpinForCall(r, 3);
    PASS([[[[r events] firstObject] objectForKey:@"id"] unsignedLongLongValue] > before,
         "event ids increase")
    FSEventStreamStop(s);
    [r.calls removeAllObjects];
    Touch(folder, @"after-stop");
    Spin(0.7);
    PASS([r.calls count] == 0, "a stopped stream delivers nothing")
    EndStream(s);
    END_SET("events and latency")

    START_SET("no defer, flush and C strings")
    Recorder *q = [[Recorder alloc] init];
    q.cStrings = YES;
    FSEventStreamRef n = MakeStream(q, @[ folder ], 1.0, kFSEventStreamCreateFlagNoDefer);
    StartStream(n);
    Spin(1.1);
    NSTimeInterval t0 = [NSDate timeIntervalSinceReferenceDate];
    Touch(folder, @"quick");
    SpinForCall(q, 3);
    NSDictionary *quick = [[q events] firstObject];
    PASS([[quick objectForKey:@"time"] doubleValue] - t0 < 0.5,
         "no-defer reports the first change after a quiet period at once")
    PASS([[quick objectForKey:@"path"] isEqual:folder],
         "paths arrive as C strings without the flag")
    [q.calls removeAllObjects];
    Touch(folder, @"second");
    Touch(folder, @"third");
    Spin(0.2);
    PASS([q.calls count] <= 1, "the rest of a burst waits for the latency")
    FSEventStreamFlushSync(n);
    PASS([q.calls count] == 1, "a flush delivers what is pending at once")
    EndStream(n);
    END_SET("no defer, flush and C strings")

    START_SET("recursion")
    NSString *sub = [folder stringByAppendingPathComponent:@"sub"];
    [fm createDirectoryAtPath:sub withIntermediateDirectories:NO attributes:nil error:NULL];
    Recorder *deep = [[Recorder alloc] init];
    FSEventStreamRef d = MakeStream(deep, @[ folder ], 0.1, kFSEventStreamCreateFlagUseCFTypes);
    StartStream(d);
    Touch(sub, @"a");
    SpinForCall(deep, 3);
    PASS([deep sawPath:sub], "a change below the folder names the folder it happened in")
    [deep.calls removeAllObjects];
    NSString *fresh = [sub stringByAppendingPathComponent:@"fresh"];
    [fm createDirectoryAtPath:fresh withIntermediateDirectories:NO attributes:nil error:NULL];
    Spin(0.4);
    [deep.calls removeAllObjects];
    Touch(fresh, @"b");
    SpinForCall(deep, 3);
    PASS([deep sawPath:fresh], "a directory made after the start is watched too")
    EndStream(d);

    Recorder *flat = [[Recorder alloc] init];
    FSEventStreamRef f = MakeStream(flat, @[ folder ], 0.1, kFSEventStreamCreateFlagUseCFTypes);
    GWEventStreamSetRecursive(f, 0);
    StartStream(f);
    Touch(sub, @"c");
    Spin(0.5);
    PASS([flat.calls count] == 0, "a flat stream does not see below the folder")
    Touch(folder, @"d");
    SpinForCall(flat, 3);
    PASS([flat sawPath:folder], "but sees the folder")
    EndStream(f);
    END_SET("recursion")

    START_SET("the watched folder itself")
    NSString *gone = [folder stringByAppendingPathComponent:@"gone"];
    [fm createDirectoryAtPath:gone withIntermediateDirectories:NO attributes:nil error:NULL];
    Recorder *g = [[Recorder alloc] init];
    FSEventStreamRef gs = MakeStream(
        g, @[ gone ], 0.1, kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagWatchRoot);
    StartStream(gs);
    [fm removeItemAtPath:gone error:NULL];
    SpinForCall(g, 3);
    PASS(([g flagsFor:gone] & kFSEventStreamEventFlagRootChanged) != 0,
         "removing a watched root reports RootChanged")
    EndStream(gs);

    NSString *moved = [folder stringByAppendingPathComponent:@"moved"];
    [fm createDirectoryAtPath:moved withIntermediateDirectories:NO attributes:nil error:NULL];
    Recorder *m = [[Recorder alloc] init];
    FSEventStreamRef ms = MakeStream(
        m, @[ moved ], 0.1, kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagWatchRoot);
    StartStream(ms);
    [fm moveItemAtPath:moved toPath:[folder stringByAppendingPathComponent:@"moved2"] error:NULL];
    SpinForCall(m, 3);
    PASS(([m flagsFor:moved] & kFSEventStreamEventFlagRootChanged) != 0,
         "renaming a watched root reports RootChanged")
    EndStream(ms);

    /* A folder another process still holds open is reported when it is
     * removed, not when the last holder lets go. */
    NSString *held = [folder stringByAppendingPathComponent:@"held"];
    [fm createDirectoryAtPath:held withIntermediateDirectories:NO attributes:nil error:NULL];
    int holder = open([held fileSystemRepresentation], O_RDONLY);
    Recorder *h = [[Recorder alloc] init];
    FSEventStreamRef hs = MakeStream(
        h, @[ held ], 0.1, kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagWatchRoot);
    StartStream(hs);
    [fm removeItemAtPath:held error:NULL];
    SpinForCall(h, 3);
    PASS(([h flagsFor:held] & kFSEventStreamEventFlagRootChanged) != 0,
         "removing a watched root that is held open reports RootChanged")
    EndStream(hs);
    if (holder >= 0) {
      close(holder);
    }

    NSString *quiet = [folder stringByAppendingPathComponent:@"quiet"];
    [fm createDirectoryAtPath:quiet withIntermediateDirectories:NO attributes:nil error:NULL];
    Recorder *u = [[Recorder alloc] init];
    FSEventStreamRef us = MakeStream(u, @[ quiet ], 0.1, kFSEventStreamCreateFlagUseCFTypes);
    StartStream(us);
    [fm removeItemAtPath:quiet error:NULL];
    Spin(0.5);
    PASS([u flagsFor:quiet] == 0, "without the WatchRoot flag the root is not reported")
    EndStream(us);
    END_SET("the watched folder itself")

#if defined(__linux__)
    START_SET("lost events")
    NSString *limitText =
        [NSString stringWithContentsOfFile:@"/proc/sys/fs/inotify/max_queued_events"
                                  encoding:NSUTF8StringEncoding
                                     error:NULL];
    int limit = [limitText intValue];
    if (limit <= 0 || limit > 200000) {
      SKIP("the event queue limit is unknown or too large to overflow quickly")
    }
    NSString *flood = [folder stringByAppendingPathComponent:@"flood"];
    [fm createDirectoryAtPath:flood withIntermediateDirectories:NO attributes:nil error:NULL];
    Recorder *o = [[Recorder alloc] init];
    FSEventStreamRef os = MakeStream(o, @[ flood ], 0.1, kFSEventStreamCreateFlagUseCFTypes);
    GWEventStreamSetRecursive(os, 0);
    StartStream(os);
    /* The loop does not run while the files are made, so the queue fills. */
    for (int i = 0; i < limit + 500; i++) {
      int fd = open([[flood stringByAppendingPathComponent:[NSString stringWithFormat:@"%d", i]]
                        fileSystemRepresentation],
                    O_CREAT | O_WRONLY, 0644);
      close(fd);
    }
    SpinForCall(o, 5);
    PASS(([o flagsFor:flood] & kFSEventStreamEventFlagMustScanSubDirs) != 0,
         "a queue overflow reports MustScanSubDirs for the watched path")
    PASS(([o flagsFor:flood] & kFSEventStreamEventFlagKernelDropped) != 0,
         "and says the system dropped the events")
    EndStream(os);
    END_SET("lost events")
#endif

    [fm removeItemAtPath:folder error:NULL];
  }
  return 0;
}
