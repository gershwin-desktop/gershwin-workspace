/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The decoration queue (S-CORE-027): an item's label, alias flag and other
 * Finder information are read after the first paint, a small batch per run
 * loop turn, and not while a view draws.  Items in view are requested urgent
 * and go before the bulk of the folder.  A view is queued for an item at
 * most once, a reload drops the view's waiting requests, and a closing view
 * cancels only its own.  Main thread only. */

#import <Foundation/Foundation.h>

@class GWItem;

@protocol GWDecorationClient <NSObject>
/* Some items of this client were decorated; redraw. */
- (void)decorationDidLoad;
@end

@interface GWDecorationQueue : NSObject
+ (instancetype)sharedQueue;
/* Queues item for client.  An item already queued bulk becomes urgent. */
- (void)requestItem:(GWItem *)item forClient:(id<GWDecorationClient>)client urgent:(BOOL)urgent;
/* Drops every request of client still waiting (reload, close). */
- (void)cancelClient:(id<GWDecorationClient>)client;
- (NSUInteger)pendingCountForClient:(id<GWDecorationClient>)client;
/* Decorates up to limit waiting items, urgent first, and tells each client
 * once; returns the number decorated.  The run loop calls it with a batch
 * size that keeps the interface responsive. */
- (NSUInteger)drainUpTo:(NSUInteger)limit;
@end
