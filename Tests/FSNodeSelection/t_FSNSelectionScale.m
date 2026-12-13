/* t_FSNSelectionScale.m - the selection model stays quick in a folder of
 * many thousand items: Select All followed by clicks, a band and a new
 * listing must not compare every selected item with every other one.
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */
#import <Foundation/Foundation.h>
#import "Testing.h"
#include "../../FSNode/FSNNameCompare.m"
#include "../../FSNode/FSNSelectionModel.m"

/* A quadratic model needs seconds for each step at this size, a linear one
 * a few milliseconds even on a slow CI runner. */
static const NSTimeInterval Budget = 0.25;
static const NSUInteger Count = 40000;

int
main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSMutableArray *items = [NSMutableArray arrayWithCapacity: Count];
  FSNSelectionModel *model;
  NSDate *start;
  NSUInteger i;

  for (i = 0; i < Count; i++)
    {
      [items addObject: [NSString stringWithFormat: @"item %05lu", (unsigned long)i]];
    }

  model = [[FSNSelectionModel alloc] initWithStyle: FSNSelectionStyleList];
  [model setItems: items];

  start = [NSDate date];
  [model selectAllItems];
  for (i = 0; i < 10; i++)
    {
      [model mouseDownOnItem: [items objectAtIndex: i * 7] modifiers: FSNSelectionModifierCommand];
    }
  PASS([[model selectedItems] count] == Count - 10, "Command-clicks take items out of Select All");
  PASS([model isItemSelected: [items objectAtIndex: 7]] == NO
         && [model isItemSelected: [items objectAtIndex: 8]],
       "exactly the clicked items were taken out");
  PASS([[model selectedItems] objectAtIndex: 0] == [items objectAtIndex: 1],
       "the selection stays in item order");
  PASS(-[start timeIntervalSinceNow] < Budget, "Command-clicks after Select All are quick");

  start = [NSDate date];
  [model setSelectedItems: items];
  [model setItems: [[items reverseObjectEnumerator] allObjects]];
  PASS([[model selectedItems] count] == Count, "a new order keeps every selected item");
  PASS([[model selectedItems] objectAtIndex: 0] == [items lastObject],
       "the selection follows the new order");
  PASS(-[start timeIntervalSinceNow] < Budget, "handing over a large selection is quick");

  [model setItems: items];
  start = [NSDate date];
  [model beginBandWithModifiers: 0];
  [model updateBandWithItems: [items subarrayWithRange: NSMakeRange(0, Count / 2)]];
  [model updateBandWithItems: [items subarrayWithRange: NSMakeRange(0, Count / 4)]];
  [model endBand];
  PASS([[model selectedItems] count] == Count / 4, "a band over half the items, then a quarter");
  PASS(-[start timeIntervalSinceNow] < Budget, "a band over thousands of items is quick");

  start = [NSDate date];
  [model selectOnly: [items objectAtIndex: 0]];
  [model mouseDownOnItem: [items lastObject] modifiers: FSNSelectionModifierShift];
  [model mouseDownOnItem: [items objectAtIndex: Count / 2] modifiers: FSNSelectionModifierShift];
  PASS([[model selectedItems] count] == Count / 2 + 1, "Shift-click shrinks the range it made");
  PASS(-[start timeIntervalSinceNow] < Budget, "Shift ranges over thousands of items are quick");

  [model release];
  [arp release];
  return 0;
}
