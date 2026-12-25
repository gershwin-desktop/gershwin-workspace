/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The servers Go > Connect to Server remembers (S-NET-201, S-NET-207): the
 * recent servers, the last ten connected, newest first, and the favorite
 * servers the user added, in the order added.  Both are kept as addresses
 * written the one way GWServerAddress writes them, so "nas" and
 * "smb://nas" are one server. */

#import <Foundation/Foundation.h>

/* S-NET-202: the address typed, read as Connect to Server reads it and
 * written out again (an address without a scheme is SMB), nil with the
 * reason in error when it cannot be used. */
NSString *GWNormalizedServerAddress(NSString *typed, NSString **error);

@interface GWServerStore : NSObject
/* The store of the user's defaults. */
+ (instancetype)sharedStore;
- (instancetype)initWithDefaults:(NSUserDefaults *)defaults;

- (NSArray *)recentServers;
/* A server connected to: first of the recent servers, once. */
- (void)rememberServer:(NSString *)address;
- (void)clearRecentServers;

- (NSArray *)favoriteServers;
/* NO when address cannot be used or is a favorite already. */
- (BOOL)addFavorite:(NSString *)address;
- (void)removeFavorites:(NSArray *)addresses;
@end
