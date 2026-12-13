/* fswatcher.h
 *  
 * Copyright (C) 2004-2013 Free Software Foundation, Inc.
 *
 * Author: Enrico Sersale <enrico@imago.ro>
 * Date: February 2004
 *
 * This file is part of the GNUstep Workspace application
 *
 * This program is free software; you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation; either version 2 of the License, or
 * (at your option) any later version.
 * 
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 * 
 * You should have received a copy of the GNU General Public License
 * along with this program; if not, write to the Free Software
 * Foundation, Inc., 31 Milk Street #960789 Boston, MA 02196 USA.
 */


/* What the fswatcher backends (inotify, kqueue, polling) share: the
 * protocols spoken with clients, the client bookkeeping, the global paths
 * of the indexer and the Watcher interface the shared code relies on.
 * Each backend adds its own state in class extensions of FSWatcher and
 * Watcher and implements both classes; FSWatcher (Clients) is shared.
 */

#ifndef FSWATCHER_H
#define FSWATCHER_H

#import <Foundation/Foundation.h>
#include "DBKPathsTree.h"

@protocol	FSWClientProtocol <NSObject>

- (oneway void)watchedPathDidChange:(NSData *)dirinfo;

- (oneway void)globalWatchedPathDidChange:(NSDictionary *)dirinfo;

@end


@protocol	FSWatcherProtocol

- (oneway void)registerClient:(id <FSWClientProtocol>)client
              isGlobalWatcher:(BOOL)global;

- (oneway void)unregisterClient:(id <FSWClientProtocol>)client;

- (oneway void)client:(id <FSWClientProtocol>)client
                          addWatcherForPath:(NSString *)path;

- (oneway void)client:(id <FSWClientProtocol>)client
                          removeWatcherForPath:(NSString *)path;

@end

/* The events reported to the clients. */
extern NSString * const GWWatchedPathDeleted;
extern NSString * const GWFileDeletedInWatchedDirectory;
extern NSString * const GWFileCreatedInWatchedDirectory;
extern NSString * const GWWatchedFileModified;
extern NSString * const GWWatchedPathRenamed;


@interface FSWClientInfo: NSObject
{
  NSConnection *conn;
  id <FSWClientProtocol> client;
  NSCountedSet *wpaths;
  BOOL global;
}

- (void)setConnection:(NSConnection *)connection;

- (NSConnection *)connection;

- (void)setClient:(id <FSWClientProtocol>)clnt;

- (id <FSWClientProtocol>)client;

- (void)addWatchedPath:(NSString *)path;

- (void)removeWatchedPath:(NSString *)path;

- (BOOL)isWatchingPath:(NSString *)path;

- (NSSet *)watchedPaths;

- (void)setGlobal:(BOOL)value;

- (BOOL)isGlobal;

@end


/* A watched path, shared by the clients that watch it. */
@interface Watcher: NSObject

- (void)addListener;

- (void)removeListener;

- (NSString *)watchedPath;

@end


@interface FSWatcher: NSObject
{
  NSConnection *conn;
  NSMutableArray *clientsInfo;
  NSMapTable *watchers;

  pcomp *includePathsTree;
  pcomp *excludePathsTree;
  NSMutableSet *excludedSuffixes;

  NSFileManager *fm;
  NSNotificationCenter *nc;
  NSNotificationCenter *dnc;
}

/* What each backend implements. */

- (Watcher *)watcherForPath:(NSString *)path;

/* Starts watching a path no client watches yet and adds the new watcher
 * to watchers: the watcher, or nil when the path cannot be watched. */
- (Watcher *)startWatchingPath:(NSString *)path;

- (void)removeWatcher:(Watcher *)watcher;

@end


/* The client side, shared by the backends (fswatcher.m). */
@interface FSWatcher (Clients) <FSWatcherProtocol>

/* Called by -init: registers the service and reads the global paths. NO
 * when another fswatcher already serves. */
- (BOOL)startServingClients;

/* Called by -dealloc, also after -startServingClients failed. */
- (void)stopServingClients;

- (BOOL)connection:(NSConnection *)ancestor
            shouldMakeNewConnection:(NSConnection *)newConn;

- (void)connectionBecameInvalid:(NSNotification *)notification;

- (void)setDefaultGlobalPaths;

- (void)globalPathsChanged:(NSNotification *)notification;

- (FSWClientInfo *)clientInfoWithConnection:(NSConnection *)connection;

- (BOOL)isGlobalValidPath:(NSString *)path;

/* Sends an event to the clients that watch its path. */
- (void)notifyClients:(NSDictionary *)info;

/* Sends an event to the clients that watch the global paths. */
- (void)notifyGlobalWatchingClients:(NSDictionary *)info;

/* Directory watchers get one notification naming all files; global
 * watchers (the metadata indexer) want one per full path. */
- (void)deliverFiles:(NSArray *)files
         inDirectory:(NSString *)path
               event:(NSString *)event
         globalEvent:(NSString *)globalEvent;

@end

#endif // FSWATCHER_H
