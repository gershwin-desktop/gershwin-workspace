/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_GWStatusBarText - the line under a folder's contents says how many
 * items it holds, or how many of them are selected, and how much room is
 * left on its disk. */

#import "Testing.h"
#import <Foundation/Foundation.h>

#include "../../Workspace/FileViewer/GWStatusBarText.m"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  PASS_EQUAL(GWStatusBarText(19, 0, @"12.3 GB"), @"19 items, 12.3 GB available",
             "a folder tells its items and the room left");
  PASS_EQUAL(GWStatusBarText(1, 0, @"12.3 GB"), @"1 item, 12.3 GB available",
             "one item is one item");
  PASS_EQUAL(GWStatusBarText(0, 0, @"5 MB"), @"0 items, 5 MB available",
             "an empty folder tells it holds none");
  PASS_EQUAL(GWStatusBarText(19, 3, @"12.3 GB"), @"3 of 19 selected, 12.3 GB available",
             "a selection tells how many of the items are chosen");
  PASS_EQUAL(GWStatusBarText(19, 3, nil), @"3 of 19 selected",
             "a disk that does not tell its room leaves it out");

  [arp release];
  return 0;
}
