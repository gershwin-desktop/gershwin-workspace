/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* What a stream needs from the operating system's notification service.
 * Private to the framework. */

#import "FSEvents.h"

typedef void (^GWEventEmit)(NSString *path, FSEventStreamEventFlags flags);

@protocol GWEventBackend <NSObject>
/* A descriptor the run loop can wait on for readability, or -1 when the
 * backend has none and must be asked on a timer. */
- (int)descriptor;
/* Reads everything pending without blocking and reports it. */
- (void)drain:(GWEventEmit)emit;
- (void)close;
@optional
/* Asks for the path of the entry an event is about, with an item flag,
 * instead of the path of its folder (kFSEventStreamCreateFlagFileEvents).
 * A backend whose service does not name entries leaves this out. */
- (void)setNamesEntries:(BOOL)namesEntries;
@end

/* One backend object for the paths, or nil when a root cannot be watched.
 * watchRoot asks for events about a root itself (deleted, moved). */
id<GWEventBackend> GWMakeEventBackend(NSArray *paths, BOOL recursive, BOOL watchRoot);

/* The three implementations; each file compiles to nothing where its
 * system call does not exist. */
id<GWEventBackend> GWMakeInotifyBackend(NSArray *paths, BOOL recursive, BOOL watchRoot);
id<GWEventBackend> GWMakeKqueueBackend(NSArray *paths, BOOL recursive, BOOL watchRoot);
id<GWEventBackend> GWMakeStubBackend(NSArray *paths, BOOL recursive, BOOL watchRoot);
