/* SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 *
 * The distributed-objects protocols of the background tools, declared once
 * for the daemons that serve them and for every client that talks to them.
 * The message signatures have to match on both sides of a connection.
 */

#ifndef DBK_DAEMON_PROTOCOLS_H
#define DBK_DAEMON_PROTOCOLS_H

#import <Foundation/Foundation.h>

/* What fswatcher tells its clients. */
@protocol FSWClientProtocol <NSObject>

- (oneway void)watchedPathDidChange:(NSData *)dirinfo;

- (oneway void)globalWatchedPathDidChange:(NSDictionary *)dirinfo;

@end

/* What fswatcher serves. */
@protocol FSWatcherProtocol

- (oneway void)registerClient:(id <FSWClientProtocol>)client
              isGlobalWatcher:(BOOL)global;

- (oneway void)unregisterClient:(id <FSWClientProtocol>)client;

- (oneway void)client:(id <FSWClientProtocol>)client
    addWatcherForPath:(NSString *)path;

- (oneway void)client:(id <FSWClientProtocol>)client
    removeWatcherForPath:(NSString *)path;

@end

/* What ddbd, the annotations database, serves. */
@protocol DDBdProtocol

- (oneway void)removePath:(NSString *)path;

- (NSArray *)userMetadataForPath:(NSString *)apath;

- (NSString *)annotationsForPath:(NSString *)path;

- (oneway void)setAnnotations:(NSString *)annotations
                      forPath:(NSString *)path;

- (NSTimeInterval)timestampOfPath:(NSString *)path;

- (oneway void)fileSystemDidChange:(NSData *)info;

- (oneway void)synchronize;

@end

/* What gmds, the metadata query daemon, tells its clients. */
@protocol GMDSClientProtocol

- (BOOL)queryResults:(NSData *)results;

- (oneway void)endOfQueryWithNumber:(NSNumber *)qnum;

@end

/* What gmds serves. */
@protocol GMDSProtocol

- (oneway void)registerClient:(id)remote;

- (oneway void)unregisterClient:(id)remote;

- (oneway void)performQuery:(NSDictionary *)queryInfo;

@end

/* mdextractor serves nothing its clients call; they only watch its
 * connection to know whether it runs. */
@protocol MDExtractorProtocol
@end

#endif
