/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

/* The set of items a Cut left waiting for a paste: icons ask it whether to be
 * drawn dimmed, so it must answer per path, be replaced by the next Cut and
 * emptied by a clear, and tell the views whenever it changes. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "FSNCutMarker.h"

@interface CutObserver : NSObject
{
@public
  int changes;
}
- (void)changed:(NSNotification *)note;
@end

@implementation CutObserver
- (void)changed:(NSNotification *)note
{
  changes++;
}
@end

int
main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  CutObserver *observer = [CutObserver new];

  [[NSNotificationCenter defaultCenter] addObserver: observer
                                           selector: @selector (changed:)
                                               name: FSNCutMarkerDidChangeNotification
                                             object: nil];

  PASS([FSNCutMarker isPathCut: @"/a/b"] == NO, "nothing is cut at first");

  [FSNCutMarker markPathsCut: [NSArray arrayWithObjects: @"/a/b", @"/a/c", nil]];
  PASS([FSNCutMarker isPathCut: @"/a/b"] && [FSNCutMarker isPathCut: @"/a/c"],
       "every cut path is marked");
  PASS([FSNCutMarker isPathCut: @"/a/d"] == NO, "other paths are not marked");
  PASS(observer->changes == 1, "marking tells the views");

  [FSNCutMarker markPathsCut: [NSArray arrayWithObject: @"/x"]];
  PASS([FSNCutMarker isPathCut: @"/x"] && [FSNCutMarker isPathCut: @"/a/b"] == NO,
       "the next Cut replaces the previous one");

  [FSNCutMarker clear];
  PASS([FSNCutMarker isPathCut: @"/x"] == NO, "clearing unmarks everything");
  PASS(observer->changes == 3, "clearing tells the views");

  [FSNCutMarker clear];
  PASS(observer->changes == 3, "clearing nothing tells nobody");

  [arp release];
  return 0;
}
