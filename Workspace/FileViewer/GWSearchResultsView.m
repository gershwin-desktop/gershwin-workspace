/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "GWSearchResultsView.h"
#import "FSNode.h"
#import <AppKit/AppKit.h>

@implementation GWSearchResultsDataSource

- (void)dealloc
{
  RELEASE(results);
  [super dealloc];
}

- (id)initForListView:(FSNListView *)aview
{
  self = [super initForListView:aview];
  if (self) {
    results = [NSMutableArray new];
  }
  return self;
}

- (void)showResultsOfSearchInNode:(FSNode *)folder
{
  [results removeAllObjects];
  [self showContentsOfNode:folder];
}

- (void)addResultPaths:(NSArray *)paths
{
  NSMutableArray *nodes = [NSMutableArray arrayWithCapacity:[paths count]];
  NSString *path;

  for (path in paths) {
    FSNode *found = [FSNode nodeWithPath:path];

    if (found != nil) {
      [nodes addObject:found];
    }
  }
  [results addObjectsFromArray:nodes];
  [self addRowsForNodes:nodes];
}

- (void)removeResultPaths:(NSArray *)paths
{
  NSMutableArray *kept = [NSMutableArray arrayWithCapacity:[results count]];
  NSSet *gone = [NSSet setWithArray:paths];
  FSNode *found;

  for (found in results) {
    if ([gone containsObject:[found path]] == NO) {
      [kept addObject:found];
    }
  }
  [results setArray:kept];
  [self removeRowsForPaths:paths];
}

- (NSUInteger)resultCount
{
  return [results count];
}

/* The rows are the results, not the items of the folder searched in. */
- (NSArray *)subnodesToShowOfNode:(FSNode *)anode
{
  return results;
}

/* A result is shown where it is; its items are not search results. */
- (BOOL)isRepExpandable:(FSNListViewNodeRep *)rep
{
  return NO;
}

/* The columns are the list's own: the folder searched in keeps its
 * settings for when it is shown again. */
- (BOOL)keepsColumnsInfo
{
  return NO;
}

- (NSDictionary *)readNodeInfo
{
  return nil;
}

- (NSMutableDictionary *)updateNodeInfo:(BOOL)ondisk
{
  return nil;
}

/* Files found may since have been moved or deleted: those leave the list,
 * nothing else changes it. */
- (void)reloadContents
{
  NSMutableArray *gone = [NSMutableArray array];
  FSNode *found;

  for (found in results) {
    if ([found isValid] == NO) {
      [gone addObject:[found path]];
    }
  }
  if ([gone count] > 0) {
    [self removeResultPaths:gone];
  }
}

- (void)reloadFromNode:(FSNode *)anode
{
  [self reloadContents];
}

- (void)nodeContentsDidChange:(NSDictionary *)info
{
  [self reloadContents];
}

- (void)watchedPathChanged:(NSDictionary *)info
{
  [self reloadContents];
}

- (void)unloadFromNode:(FSNode *)anode
{
  [self reloadContents];
}

/* The list stands for no folder, so nothing can be dropped into it. */
- (NSDragOperation)listViewDraggingEntered:(id<NSDraggingInfo>)sender
{
  return NSDragOperationNone;
}

- (NSDragOperation)listViewDraggingUpdated:(id<NSDraggingInfo>)sender
{
  return NSDragOperationNone;
}

- (BOOL)listViewPerformDragOperation:(id<NSDraggingInfo>)sender
{
  return NO;
}

- (NSDragOperation)tableView:(NSTableView *)tableView
                validateDrop:(id<NSDraggingInfo>)info
                 proposedRow:(NSInteger)row
       proposedDropOperation:(NSTableViewDropOperation)operation
{
  return NSDragOperationNone;
}

@end

@implementation GWSearchResultsView

- (id)initWithFrame:(NSRect)rect forViewer:(id)vwr
{
  return [super initWithFrame:rect forViewer:vwr dataSourceClass:[GWSearchResultsDataSource class]];
}

- (void)showResultsOfSearchInNode:(FSNode *)folder
{
  [dsource showResultsOfSearchInNode:folder];
}

- (void)addResultPaths:(NSArray *)paths
{
  [dsource addResultPaths:paths];
}

- (void)removeResultPaths:(NSArray *)paths
{
  [dsource removeResultPaths:paths];
}

- (NSUInteger)resultCount
{
  return [dsource resultCount];
}

@end
