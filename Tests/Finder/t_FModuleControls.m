/* SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 *
 * t_FModuleControls - the search modules fill their popups and read and
 * show their criteria through one header.
 */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import "Testing.h"
#import "FModuleControls.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSPopUpButton *popUp;
  NSTextField *field;
  NSDictionary *criteria;

  [NSApplication sharedApplication];
  popUp = [[NSPopUpButton alloc] initWithFrame: NSMakeRect(0, 0, 100, 20) pullsDown: NO];
  field = [[NSTextField alloc] initWithFrame: NSMakeRect(0, 0, 100, 20)];

  [popUp addItemWithTitle: @"stale"];
  FModuleSetPopUpTitles(popUp, [NSArray arrayWithObjects: @"is", @"is not", nil]);
  PASS([popUp numberOfItems] == 2 && [[popUp itemTitleAtIndex: 1] isEqual: @"is not"],
       "the popup holds the titles in their order, and only them");
  PASS([popUp indexOfSelectedItem] == 0, "with the first chosen");

  [field setStringValue: @""];
  PASS(FModuleTextCriteria(popUp, field) == nil, "an empty text leaves the module out");

  [field setStringValue: @"tester"];
  [popUp selectItemAtIndex: 1];
  criteria = FModuleTextCriteria(popUp, field);
  PASS([[criteria objectForKey: @"what"] isEqual: @"tester"]
       && [[criteria objectForKey: @"how"] integerValue] == 1,
       "the criteria are the text and the popup's choice");
  PASS([FModuleTextCriteria(nil, field) objectForKey: @"how"] == nil,
       "a module without a popup has no choice in its criteria");

  [field setStringValue: @""];
  [popUp selectItemAtIndex: 0];
  FModuleShowTextCriteria(criteria, popUp, field);
  PASS([[field stringValue] isEqual: @"tester"] && [popUp indexOfSelectedItem] == 1,
       "criteria are shown in the controls again");

  [popUp release];
  [field release];
  [pool release];
  return 0;
}
