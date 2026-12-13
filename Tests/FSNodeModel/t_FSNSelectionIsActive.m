/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 *
 * t_FSNSelectionIsActive.m - selection is lit in the
 * selection color while it has the keys of the key window, in grey
 * otherwise, so that the text drawn on it can follow.
 */
#import "FSNFunctions.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSWindow *win;
  NSTableView *table;
  NSTableView *other;

  [NSApplication sharedApplication];
  win = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 300, 200)
                                    styleMask:NSTitledWindowMask
                                      backing:NSBackingStoreBuffered
                                        defer:NO];
  table = [[[NSTableView alloc] initWithFrame:NSMakeRect(0, 0, 150, 200)] autorelease];
  other = [[[NSTableView alloc] initWithFrame:NSMakeRect(150, 0, 150, 200)] autorelease];
  [[win contentView] addSubview:table];
  [[win contentView] addSubview:other];
  [win makeKeyAndOrderFront:nil];
  [win makeFirstResponder:table];

  if ([win isKeyWindow]) {
    PASS(FSNSelectionIsActive(table), "the table with the keys lights its selection");
  }
  PASS(FSNSelectionIsActive(other) == NO, "another table in the window shows it in grey");
  {
    NSText *editor = [win fieldEditor:YES forObject:table];

    [editor setDelegate:table];
    [win makeFirstResponder:editor];
    if ([win firstResponder] == editor && [win isKeyWindow]) {
      PASS(FSNSelectionIsActive(table), "renaming a row keeps its selection lit");
    }
    PASS(FSNSelectionIsActive(other) == NO, "but not that of another table");
  }
  PASS(FSNSelectionIsActive(nil) == NO, "a table in no window has no lit selection");

  [win release];
  [arp release];
  return 0;
}
