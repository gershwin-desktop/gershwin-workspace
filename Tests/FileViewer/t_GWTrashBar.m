/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* The bar over the Trash window: its title and an Empty button, which
 * empties the Trash only while there is something in it. */

#import "Testing.h"
#import <AppKit/AppKit.h>

#include "../../Workspace/FileViewer/GWTrashBar.m"
#include "../../Workspace/FileViewer/GWViewerChrome.m"

@interface Emptier : NSObject {
@public
  int calls;
}
- (void)emptyTrash:(id)sender;
@end

@implementation Emptier
- (void)emptyTrash:(id)sender
{
  calls++;
}
@end

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  Emptier *emptier = [[Emptier new] autorelease];
  GWTrashBar *bar;
  NSButton *button;

  if (getenv("DISPLAY") == NULL) {
    printf("no DISPLAY, skipping\n");
    [arp release];
    return 0;
  }
  [NSApplication sharedApplication];
  bar = [[[GWTrashBar alloc] initWithFrame:NSMakeRect(0, 0, 500, [GWTrashBar preferredHeight])
                                    target:emptier
                                    action:@selector(emptyTrash:)] autorelease];
  button = [bar emptyButton];

  PASS(button != nil && [button superview] == bar, "the bar has an Empty button");
  PASS(NSMaxX([button frame]) <= 500 && NSMinX([button frame]) > 250, "at the bar's right end");

  [bar setCanEmpty:NO];
  PASS([button isEnabled] == NO, "an empty Trash cannot be emptied");
  [bar setCanEmpty:YES];
  [button performClick:nil];
  PASS([button isEnabled] && emptier->calls == 1, "a full one is emptied by the button");

  [bar setFrameSize:NSMakeSize(300, [GWTrashBar preferredHeight])];
  PASS(NSMaxX([button frame]) <= 300 && NSMaxX([button frame]) > 250,
       "and the button stays at the right end as the window narrows");

  [arp release];
  return 0;
}
