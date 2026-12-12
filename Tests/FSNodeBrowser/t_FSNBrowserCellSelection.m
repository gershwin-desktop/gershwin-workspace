/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 *
 * t_FSNBrowserCellSelection.m - the item chosen in the column that has
 * the keys is lit like a selected row in a list, in its white text; the
 * items chosen in the columns before it, the path to it, are grey.
 */
#import <AppKit/AppKit.h>
#import "FSNBrowserCell.h"
#import "FSNFunctions.h"
#import "Testing.h"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSWindow *win;
  NSMatrix *keys;
  NSMatrix *path;
  FSNBrowserCell *cell;

  [NSApplication sharedApplication];
  win = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 300, 200)
                                    styleMask:NSTitledWindowMask
                                      backing:NSBackingStoreBuffered
                                        defer:NO];
  keys = [[[NSMatrix alloc] initWithFrame:NSMakeRect(0, 0, 150, 200)] autorelease];
  path = [[[NSMatrix alloc] initWithFrame:NSMakeRect(150, 0, 150, 200)] autorelease];
  [[win contentView] addSubview:keys];
  [[win contentView] addSubview:path];
  [win makeKeyAndOrderFront:nil];
  [win makeFirstResponder:keys];
  cell = [[FSNBrowserCell alloc] init];

  if ([win isKeyWindow] == NO) {
    NSLog(@"no window manager makes the window key; the active colors are not checked");
  } else {
    PASS_EQUAL([cell highlightColorInView:keys], FSNSelectionPlateColor(YES),
               "the column with the keys lights its item like a list row");
  }
  PASS_EQUAL([cell highlightColorInView:path], FSNSelectionPlateColor(NO),
             "a column before it shows the path in grey");

  [cell release];
  [win release];
  [arp release];
  return 0;
}
