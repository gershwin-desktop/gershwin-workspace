/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The decoration queue (S-CORE-027): an item's label, alias flag, role and
 * other Finder information are read only when a view asks for them, for the
 * items in and around what it shows, on a worker thread and never while a
 * view draws.  The view hears of each item as it arrives.  A view is queued
 * for an item at most once, the newest request is served first, and a view
 * takes back what scrolled away or all it asked for.  The calls are made on
 * the main thread, and the answers come there. */

#import <Foundation/Foundation.h>

@class GWItem;

@protocol GWDecorationClient <NSObject>
/* Some items of this client were decorated: sent once after the calls
 * below for the items that arrived together.  For items asked for without
 * urgency it comes at most ten times a second and once when the last of
 * them is read, as a client may draw all it shows on every call. */
- (void)decorationDidLoad;
@optional
/* item is decorated now: its rectangle is all there is to draw again. */
- (void)decorationDidLoadForItem:(GWItem *)item;
@end

@interface GWDecorationQueue : NSObject
+ (instancetype)sharedQueue;
/* Queues the items client is about to show (what is in view and a margin
 * around it), in their order, before everything queued earlier.  Items
 * that are decorated, or waiting for this client already, cost a lookup:
 * a view calls this whenever what it shows changes. */
- (void)requestItems:(NSArray *)items forClient:(id<GWDecorationClient>)client;
/* Takes back the requests of client for items, which left its margin. */
- (void)cancelItems:(NSArray *)items forClient:(id<GWDecorationClient>)client;
/* Queues item for client: urgent before everything waiting, otherwise
 * behind it.  An item already queued behind becomes urgent. */
- (void)requestItem:(GWItem *)item forClient:(id<GWDecorationClient>)client urgent:(BOOL)urgent;
/* Drops every request of client (reload, close): it hears of none of them
 * any more, not even of an item being read right now. */
- (void)cancelClient:(id<GWDecorationClient>)client;
- (NSUInteger)pendingCountForClient:(id<GWDecorationClient>)client;
/* (Tests) Decorates up to limit waiting items in the order they would be
 * served, on the calling thread, and tells each client; returns the
 * number decorated. */
- (NSUInteger)drainUpTo:(NSUInteger)limit;
/* (Tests) Whether items are waiting or being read. */
@property (nonatomic, readonly, getter=isBusy) BOOL busy;
@end
