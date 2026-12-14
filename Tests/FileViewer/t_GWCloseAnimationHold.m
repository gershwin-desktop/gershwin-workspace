/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */
/*
 * A browser window is freed as it closes, which destroyed its X window
 * before the WindowManager could play the close animation on it: only
 * spatial windows, which live on, shrank into their icon.  Held instead,
 * the window was then kept until the user next touched Workspace, together
 * with its views.  And a viewer let go of its toolbar's delegate as it
 * closed, which emptied the held toolbar, and a window opened during the
 * animation copied its items from it: an empty toolbar.
 */
#include "GWCloseAnimationHold.m"
#import "Testing.h"
#import <AppKit/AppKit.h>

static BOOL freed = NO;

@interface ClosingWindow : NSWindow
@end

@implementation ClosingWindow
- (void)dealloc
{
  freed = YES;
  [super dealloc];
}
@end

static BOOL delegateFreed = NO;

@interface ItemsDelegate : NSObject
@end

@implementation ItemsDelegate
- (NSToolbarItem *)toolbar:(NSToolbar *)toolbar
        itemForItemIdentifier:(NSString *)identifier
    willBeInsertedIntoToolbar:(BOOL)flag
{
  NSToolbarItem *item = [[[NSToolbarItem alloc] initWithItemIdentifier:identifier] autorelease];

  [item setLabel:identifier];
  return item;
}

- (NSArray *)toolbarAllowedItemIdentifiers:(NSToolbar *)toolbar
{
  return [NSArray arrayWithObjects:@"Back", @"Search", nil];
}

- (NSArray *)toolbarDefaultItemIdentifiers:(NSToolbar *)toolbar
{
  return [self toolbarAllowedItemIdentifiers:toolbar];
}

- (void)dealloc
{
  delegateFreed = YES;
  [super dealloc];
}
@end

static void runFor(NSTimeInterval seconds)
{
  [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSToolbar *toolbar;
  ClosingWindow *window;
  NSRect frame;
  NSEvent *wake;
  ItemsDelegate *closingDelegate;
  ItemsDelegate *openingDelegate;
  NSToolbar *opening;
  NSWindow *closing;

  [NSApplication sharedApplication];
  toolbar = [[[NSToolbar alloc] initWithIdentifier:@"t_GWCloseAnimationHold"] autorelease];
  window = [[ClosingWindow alloc] initWithContentRect:NSMakeRect(100, 100, 300, 200)
                                            styleMask:NSTitledWindowMask | NSClosableWindowMask
                                              backing:NSBackingStoreBuffered
                                                defer:NO];
  [window setReleasedWhenClosed:NO];
  [window setToolbar:toolbar];
  frame = [window frame];

  [window orderFront:nil];
  /* As the viewer does when its window is about to close. */
  GWHoldWindowThroughCloseAnimation(window);
  [window close];
  [window release];
  runFor(0.1);
  PASS(freed == NO, "a closed window lives on while its close animation plays");
  PASS([window toolbar] == toolbar && NSEqualRects([window frame], frame),
       "it keeps its toolbar and size until it is off the screen");

  runFor(GWCloseAnimationHoldTime + 0.2);
  PASS(freed, "it is let go once the animation is over");

  wake = [NSApp nextEventMatchingMask:NSApplicationDefinedMask
                            untilDate:[NSDate date]
                               inMode:NSDefaultRunLoopMode
                              dequeue:YES];
  PASS(wake != nil, "and the event loop is woken, so a window that an event of the wait still"
                    " holds is freed then and not at the next user input");

  /* The first toolbar has to leave NSToolbar's list, which an autoreleased
   * reference would stop. */
  [pool release];
  pool = [NSAutoreleasePool new];

  /* A viewer closes and another opens while the animation plays. */
  closingDelegate = [ItemsDelegate new];
  toolbar = [[NSToolbar alloc] initWithIdentifier:@"t_GWCloseAnimationHold"];
  [toolbar setDelegate:closingDelegate];
  closing = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 300, 200)
                                        styleMask:NSTitledWindowMask | NSClosableWindowMask
                                          backing:NSBackingStoreBuffered
                                            defer:NO];
  [closing setReleasedWhenClosed:NO];
  [closing setToolbar:toolbar];
  [closing orderFront:nil];
  GWHoldWindowThroughCloseAnimation(closing);
  [closing close];
  [closing release];
  [toolbar release];
  [closingDelegate release];
  runFor(0.1);
  PASS(delegateFreed == NO, "a closing window's toolbar keeps its delegate while it is held");

  openingDelegate = [ItemsDelegate new];
  opening = [[NSToolbar alloc] initWithIdentifier:@"t_GWCloseAnimationHold"];
  [opening setDelegate:openingDelegate];
  PASS([[opening items] count] == 2, "a window opened meanwhile gets the full toolbar");

  runFor(GWCloseAnimationHoldTime + 0.2);
  PASS(delegateFreed, "the delegate is let go with the window");
  PASS([[opening items] count] == 2, "and the open window's toolbar stays full");

  [opening release];
  [openingDelegate release];
  [pool release];
  return 0;
}
