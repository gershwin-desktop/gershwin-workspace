/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_DSStoreColumns - a list view column's width and visibility can be
 * changed again once the store holds the column. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "DSStore.h"
#include "DSStoreReference.m"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *path = [NSTemporaryDirectory()
    stringByAppendingPathComponent: @"t_DSStoreColumns.DS_Store"];
  DSStore *store;

  [[NSFileManager defaultManager] removeItemAtPath: path error: NULL];
  store = [DSStore createStoreAtPath: path withEntries: nil];
  [store setViewStyleForDirectory: @"icnv"];

  [store setColumnWidthForDirectory: @"name" width: 120];
  PASS([store columnWidthForDirectory: @"name"] == 120, "a new column takes its width");
  PASS_RUNS([store setColumnWidthForDirectory: @"name" width: 200],
            "a column's width can be changed");
  PASS([store columnWidthForDirectory: @"name"] == 200, "the changed width is kept");
  PASS_RUNS([store setColumnVisibleForDirectory: @"name" visible: NO],
            "a column can be hidden after its width was set");
  PASS([store columnVisibleForDirectory: @"name"] == NO
         && [store columnWidthForDirectory: @"name"] == 200,
       "hiding a column keeps its width");
  [store setColumnVisibleForDirectory: @"date" visible: NO];
  PASS([store columnVisibleForDirectory: @"date"] == NO, "a new column can start hidden");
  PASS([[store visibleColumnsForDirectory] count] == 0, "hidden columns are not listed visible");

  [[NSFileManager defaultManager] removeItemAtPath: path error: NULL];
  [pool release];
  return 0;
}
