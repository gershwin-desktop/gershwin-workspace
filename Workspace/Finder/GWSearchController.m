/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import <AppKit/AppKit.h>

#import "FSNodeRep.h"
#import "GWSearchController.h"
#import "GWSearchResultSet.h"
#import "GWSearchResultsView.h"

/* Typing in the search field waits for a pause, as each change starts a
 * walk of the disk over again. */
static const NSTimeInterval kTypingDelay = 0.4;

@implementation GWSearchController

- (void)dealloc
{
  [self invalidate];
  RELEASE(query);
  RELEASE(engine);
  RELEASE(found);
  RELEASE(bar);
  RELEASE(smartFolderPath);
  RELEASE(smartFolderName);
  [super dealloc];
}

- (id)initWithQuery:(GWSearchQuery *)aQuery window:(id<GWSearchControllerWindow>)aWindow
{
  self = [super init];
  if (self) {
    window = aWindow;
    query = [aQuery copy];
    engine = [[GWSearchEngine alloc] initWithDelegate:self];
    found = [GWSearchResultSet new];
    bar = [[GWSearchBar alloc] initWithFrame:NSMakeRect(0, 0, 400, 40) delegate:self];
    [bar setFolderName:[[NSFileManager defaultManager] displayNameAtPath:[query folderPath]]];
    [bar setScope:[query scope]];
    [bar setMatch:[query match]];
    [bar setRows:[query rows]];
    [bar setResultCount:0];
#ifndef HAVE_MDKIT
    /* Smart folders are written through MDKit, which this build has not. */
    [bar setSaveEnabled:NO];
#endif
  }
  return self;
}

- (GWSearchQuery *)query
{
  return query;
}

- (GWSearchBar *)bar
{
  return bar;
}

- (void)setResultsView:(GWSearchResultsView *)view
{
  resultsView = view;
  [resultsView addResultPaths:[found paths]];
}

- (void)setText:(NSString *)text
{
  if ([text isEqual:[query text]]) {
    return;
  }
  [query setText:text];
  [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(restart) object:nil];
  [self performSelector:@selector(restart) withObject:nil afterDelay:kTypingDelay];
}

- (void)restart
{
  [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(restart) object:nil];
  [engine stop];
  [resultsView removeResultPaths:[found paths]];
  [found removeAllPaths];
  [self showResultCount];
  /* A search with nothing to look for would list every file. */
  if ([query hasCriteria]) {
    [engine searchPaths:[query searchPaths]
              excluding:[query excludedPaths]
               criteria:[query engineCriteriaAtDate:[NSDate date]]];
  }
  [bar setSearching:[engine isSearching]];
}

- (void)stop
{
  [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(restart) object:nil];
  [engine stop];
  [bar setSearching:NO];
}

- (BOOL)isSearching
{
  return [engine isSearching];
}

- (NSString *)smartFolderPath
{
  return smartFolderPath;
}

- (void)setSmartFolderPath:(NSString *)path
{
  ASSIGN(smartFolderPath, path);
  [window searchControllerDidChangeTitle:self];
}

- (NSString *)name
{
  return smartFolderName;
}

- (void)setName:(NSString *)name
{
  ASSIGN(smartFolderName, name);
  [window searchControllerDidChangeTitle:self];
}

- (NSString *)title
{
  NSString *where;

  if (smartFolderPath != nil) {
    return [[[NSFileManager defaultManager] displayNameAtPath:smartFolderPath]
        stringByDeletingPathExtension];
  }
  if (smartFolderName != nil) {
    return smartFolderName;
  }
  if ([query scope] == GWSearchScopeComputer) {
    where = NSLocalizedString(@"This Computer", @"");
  }
  else {
    where = [[NSFileManager defaultManager] displayNameAtPath:[query folderPath]];
  }
  return [NSString stringWithFormat:NSLocalizedString(@"Searching “%@”", @""), where];
}

/* The bar shows how many results there are, and the window is told so its
 * status line can show the same. */
- (void)showResultCount
{
  [bar setResultCount:[found count]];
  [window searchControllerDidChangeResults:self];
}

- (void)resultsDidChange
{
  NSMutableArray *gone = [NSMutableArray array];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *path;

  for (path in [found paths]) {
    if ([fm fileExistsAtPath:path] == NO) {
      [gone addObject:path];
    }
  }
  if ([gone count] > 0) {
    for (path in gone) {
      [found removePathsAtOrBelow:path];
    }
    [resultsView removeResultPaths:gone];
    [self showResultCount];
  }
}

- (void)invalidate
{
  [NSObject cancelPreviousPerformRequestsWithTarget:self];
  [engine stop];
  window = nil;
  resultsView = nil;
}

/* ------------------------------------------------------------ bar */

- (void)searchBarDidChangeScope:(GWSearchBar *)aBar
{
  [query setScope:[aBar scope]];
  [window searchControllerDidChangeTitle:self];
  [self restart];
}

- (void)searchBarDidChangeMatch:(GWSearchBar *)aBar
{
  [query setMatch:[aBar match]];
  [self restart];
}

- (void)searchBarDidChangeCriteria:(GWSearchBar *)aBar
{
  [query setRows:[aBar rows]];
  [self restart];
}

- (void)searchBarDidChangeHeight:(GWSearchBar *)aBar
{
  [window searchControllerNeedsLayout:self];
}

- (void)searchBarStop:(GWSearchBar *)aBar
{
  [self stop];
}

- (void)searchBarSave:(GWSearchBar *)aBar
{
  [window searchControllerSave:self];
}

/* ------------------------------------------------------------ engine */

- (void)searchEngine:(GWSearchEngine *)anEngine didFindPaths:(NSArray *)paths
{
  NSMutableArray *shown = [NSMutableArray arrayWithCapacity:[paths count]];
  NSString *path;
  NSArray *added;

  /* The list leaves internal metadata files out, so the count must too. */
  for (path in paths) {
    if ([FSNodeRep isInternalMetadataName:[path lastPathComponent]] == NO) {
      [shown addObject:path];
    }
  }
  added = [found addPaths:shown];

  if ([added count] > 0) {
    [resultsView addResultPaths:added];
    [self showResultCount];
  }
}

- (void)searchEngineDidFinish:(GWSearchEngine *)anEngine
{
  [bar setSearching:NO];
}

@end
