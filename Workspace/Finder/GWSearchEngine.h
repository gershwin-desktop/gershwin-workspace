/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* Runs one search in the search tool, a process of its own that walks the
 * disk with the search modules, so a long search never stalls a window.
 * The paths it finds reach the delegate in batches on the main thread. */

#import <Foundation/Foundation.h>

@class GWSearchEngine;
@class GWSavedSearchRunner;

@protocol GWSearchEngineDelegate
- (void)searchEngine:(GWSearchEngine *)engine didFindPaths:(NSArray *)paths;
- (void)searchEngineDidFinish:(GWSearchEngine *)engine;
@end

@protocol GWSearchToolProtocol
- (oneway void)searchWithInfo:(NSData *)srcinfo;
- (void)stop;
- (oneway void)terminate;
@end

@interface GWSearchEngine : NSObject {
  id<GWSearchEngineDelegate> delegate; /* not retained, it owns the engine */
  NSConnection *conn;
  NSConnection *toolConn;
  id<GWSearchToolProtocol> searchtool;
  NSTask *task;
  NSDictionary *searchInfo;
  NSMutableArray *pending;
  NSTimer *flushTimer;
  NSTimer *launchTimer;
  /* A search the metadata index answers instead of the tool. */
  GWSavedSearchRunner *indexRunner;
  NSUInteger indexReported;
  BOOL searching;
}

- (id)initWithDelegate:(id<GWSearchEngineDelegate>)aDelegate;

/* Starts a search below paths, not entering excluded, with criteria keyed
 * by module class; a search still running is stopped first. */
- (void)searchPaths:(NSArray *)paths
          excluding:(NSArray *)excluded
           criteria:(NSDictionary *)criteria;

/* Stops the search; the delegate hears of no more paths. */
- (void)stop;

- (BOOL)isSearching;

@end
