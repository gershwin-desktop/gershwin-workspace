/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_GWToolbarPalette - the Customize Toolbar palette ends with the toolbar
 * it customizes (S-VIEW-309).  The toolkit's palette keeps an unretained
 * pointer to its toolbar and messages it when it closes; a palette that
 * outlived its folder window did so on a freed toolbar when Workspace
 * closed its windows on quitting, and Workspace died of a segmentation
 * fault after the Viewers contract suite. */

#import "GWToolbarPalette.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

static NSString *const ItemIdentifier = @"t_GWToolbarPalette.item";

static BOOL toolbarFreed;
static BOOL messagedAfterFree;

/* Notes when it is freed, and when the palette reaches it after that: the
 * object is gone then, but its class pointer is not overwritten yet, so
 * the call still lands here instead of crashing at random. */
@interface TToolbar : NSToolbar
@end

@implementation TToolbar
- (void)dealloc
{
  toolbarFreed = YES;
  [super dealloc];
}
- (void)_setCustomizationPaletteIsRunning:(BOOL)isRunning
{
  if (toolbarFreed) {
    messagedAfterFree = YES;
    return;
  }
  [super _setCustomizationPaletteIsRunning:isRunning];
}
@end

@interface NSToolbar (GWToolbarPalettePrivate)
- (void)_setCustomizationPaletteIsRunning:(BOOL)isRunning;
@end

@interface TDelegate : NSObject
@end

@implementation TDelegate
- (NSArray *)toolbarAllowedItemIdentifiers:(NSToolbar *)toolbar
{
  return [NSArray arrayWithObjects:ItemIdentifier, NSToolbarFlexibleSpaceItemIdentifier, nil];
}
- (NSArray *)toolbarDefaultItemIdentifiers:(NSToolbar *)toolbar
{
  return [NSArray arrayWithObject:ItemIdentifier];
}
- (NSToolbarItem *)toolbar:(NSToolbar *)toolbar
        itemForItemIdentifier:(NSString *)identifier
    willBeInsertedIntoToolbar:(BOOL)flag
{
  NSToolbarItem *item = [[[NSToolbarItem alloc] initWithItemIdentifier:identifier] autorelease];

  [item setLabel:@"Item"];
  return item;
}
@end

/* The palettes on screen: the toolkit titles them Customize Toolbar. */
static NSUInteger visiblePalettes(void)
{
  NSEnumerator *e = [[NSApp windows] objectEnumerator];
  NSWindow *window;
  NSUInteger count = 0;

  while ((window = [e nextObject]) != nil) {
    if ([window isVisible] && [window isKindOfClass:[NSPanel class]] &&
        [[window title] isEqualToString:@"Customize Toolbar"]) {
      count++;
    }
  }
  return count;
}

static void spin(void)
{
  [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.2]];
}

/* A toolbar on a window of its own, with its palette up. */
static NSToolbar *customizedToolbar(Class class, NSString *identifier, TDelegate *delegate,
                                    NSWindow **window)
{
  NSToolbar *toolbar = [[class alloc] initWithIdentifier:identifier];

  *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 400, 200)
                                        styleMask:NSTitledWindowMask
                                          backing:NSBackingStoreBuffered
                                            defer:NO];
  [*window setReleasedWhenClosed:NO];
  [toolbar setAllowsUserCustomization:YES];
  [toolbar setDelegate:delegate];
  [*window setToolbar:toolbar];
  [*window orderFront:nil];
  spin();
  [toolbar runCustomizationPalette:nil];
  spin();
  return toolbar;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  TDelegate *delegate;
  NSToolbar *first, *second;
  NSWindow *firstWindow, *secondWindow, *thirdWindow;
  NSAutoreleasePool *inner;

  if (getenv("DISPLAY") == NULL) {
    printf("no DISPLAY, skipping\n");
    [arp release];
    return 0;
  }
  [NSApplication sharedApplication];
  delegate = [TDelegate new];

  first = customizedToolbar([NSToolbar class], @"t_GWToolbarPalette.first", delegate, &firstWindow);
  second =
      customizedToolbar([NSToolbar class], @"t_GWToolbarPalette.second", delegate, &secondWindow);
  PASS([first customizationPaletteIsRunning] && [second customizationPaletteIsRunning] &&
           visiblePalettes() == 2,
       "each toolbar has its palette up");

  GWCloseCustomizationPaletteOfToolbar(first);
  spin();
  PASS([first customizationPaletteIsRunning] == NO, "the first toolbar's palette is closed");
  PASS([second customizationPaletteIsRunning] && visiblePalettes() == 1,
       "the other toolbar keeps its palette");

  GWCloseCustomizationPaletteOfToolbar(first);
  PASS(visiblePalettes() == 1, "a toolbar without a palette closes nothing");

  GWCloseCustomizationPaletteOfToolbar(second);
  spin();
  PASS([second customizationPaletteIsRunning] == NO && visiblePalettes() == 0,
       "the second one's palette is closed as well");

  [firstWindow setToolbar:nil];
  [first release];
  [secondWindow setToolbar:nil];
  [second release];

  /* What a folder window does as it closes: its palette goes first, then
   * the toolbar; closing every window, as quitting does, then finds no
   * palette that would message the freed toolbar. */
  inner = [NSAutoreleasePool new];
  first = customizedToolbar([TToolbar class], @"t_GWToolbarPalette.third", delegate, &thirdWindow);
  PASS(visiblePalettes() == 1, "a third toolbar has its palette up");
  GWCloseCustomizationPaletteOfToolbar(first);
  [thirdWindow setToolbar:nil];
  [thirdWindow close];
  spin();
  /* What the run loop's pools would have let go by now. */
  [inner release];
  [first release];
  spin();
  PASS(toolbarFreed, "the toolbar is freed with its window");
  [[NSApp windows] makeObjectsPerformSelector:@selector(close)];
  spin();
  PASS(messagedAfterFree == NO, "no palette messages the freed toolbar when every window closes");
  PASS(visiblePalettes() == 0, "and none is left");

  [firstWindow release];
  [secondWindow release];
  [thirdWindow release];
  [delegate release];
  [arp release];
  return 0;
}
