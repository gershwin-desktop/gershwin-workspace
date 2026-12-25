/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWServerStore.h"

#import <GWPlatform/GWNetwork.h>

static NSString *const RecentServersKey = @"GWRecentServers";
static NSString *const FavoriteServersKey = @"GWFavoriteServers";
static const NSUInteger RecentServersKept = 10;

NSString *GWNormalizedServerAddress(NSString *typed, NSString **error)
{
  GWServerAddress *address = [GWServerAddress addressWithString:typed error:error];
  return [address URLString];
}

@implementation GWServerStore {
  NSUserDefaults *_defaults;
}

+ (instancetype)sharedStore
{
  static GWServerStore *shared;
  if (shared == nil) {
    shared = [[GWServerStore alloc] initWithDefaults:[NSUserDefaults standardUserDefaults]];
  }
  return shared;
}

- (instancetype)initWithDefaults:(NSUserDefaults *)defaults
{
  self = [super init];
  if (self != nil) {
    _defaults = defaults;
  }
  return self;
}

/* The strings kept under key; anything else written there is ignored. */
- (NSArray *)listForKey:(NSString *)key
{
  NSArray *stored = [_defaults arrayForKey:key];
  NSMutableArray *list = [NSMutableArray array];
  for (id entry in stored) {
    if ([entry isKindOfClass:[NSString class]] && ![list containsObject:entry]) {
      [list addObject:entry];
    }
  }
  return list;
}

- (NSArray *)recentServers
{
  return [self listForKey:RecentServersKey];
}

- (void)rememberServer:(NSString *)address
{
  NSString *normal = GWNormalizedServerAddress(address, NULL);
  NSMutableArray *recent = [[self recentServers] mutableCopy];

  if (normal == nil) {
    return;
  }
  [recent removeObject:normal];
  [recent insertObject:normal atIndex:0];
  while ([recent count] > RecentServersKept) {
    [recent removeLastObject];
  }
  [_defaults setObject:recent forKey:RecentServersKey];
}

- (void)clearRecentServers
{
  [_defaults removeObjectForKey:RecentServersKey];
}

- (NSArray *)favoriteServers
{
  return [self listForKey:FavoriteServersKey];
}

- (BOOL)addFavorite:(NSString *)address
{
  NSString *normal = GWNormalizedServerAddress(address, NULL);
  NSArray *favorites = [self favoriteServers];

  if (normal == nil || [favorites containsObject:normal]) {
    return NO;
  }
  [_defaults setObject:[favorites arrayByAddingObject:normal] forKey:FavoriteServersKey];
  return YES;
}

- (void)removeFavorites:(NSArray *)addresses
{
  NSMutableArray *favorites = [[self favoriteServers] mutableCopy];
  [favorites removeObjectsInArray:addresses];
  [_defaults setObject:favorites forKey:FavoriteServersKey];
}

@end
