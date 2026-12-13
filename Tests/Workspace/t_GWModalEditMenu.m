/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_GWModalEditMenu - while a dialog such as Go to Folder runs, the menu
 * bar is off except for editing the text typed in it: Cut, Copy, Paste,
 * Select All, Undo and Redo, so their keys work in the dialog's field. */

#import "GWModalEditMenu.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

static NSMenuItem *item(SEL action)
{
  return [[[NSMenuItem alloc] initWithTitle:@"" action:action keyEquivalent:@""] autorelease];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSTextView *text;
  NSView *plain;
  BOOL enabled;

  [NSApplication sharedApplication];
  text = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 200, 20)];
  [text setString:@"/home/tester"];
  [text setAllowsUndo:YES];
  plain = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 20, 20)];

  enabled = GWModalEditItemIsEnabled(item(@selector(selectAllInViewer:)), text);
  PASS(enabled, "Select All selects the typed text");
  [text setSelectedRange:NSMakeRange(0, 5)];
  enabled = GWModalEditItemIsEnabled(item(@selector(copy:)), text);
  PASS(enabled, "Copy copies selected text");
  enabled = GWModalEditItemIsEnabled(item(@selector(cut:)), text);
  PASS(enabled, "Cut cuts selected text");
  [[NSPasteboard generalPasteboard] declareTypes:[NSArray arrayWithObject:NSStringPboardType]
                                           owner:nil];
  [[NSPasteboard generalPasteboard] setString:@"/tmp" forType:NSStringPboardType];
  enabled = GWModalEditItemIsEnabled(item(@selector(paste:)), text);
  PASS(enabled, "Paste puts text from the pasteboard in");
  enabled = GWModalEditItemIsEnabled(item(@selector(undo:)), text);
  PASS(enabled == NO, "Undo is off while there is no typing to undo");

  enabled = GWModalEditItemIsEnabled(item(@selector(copy:)), plain);
  PASS(enabled == NO, "with no text in front nothing is copied");
  enabled = GWModalEditItemIsEnabled(item(@selector(newFolder:)), text);
  PASS(enabled == NO, "commands other than editing stay off");
  enabled = GWModalEditItemIsEnabled(item(@selector(copy:)), nil);
  PASS(enabled == NO, "with nothing in front nothing is on");

  [text release];
  [plain release];
  [arp release];
  return 0;
}
