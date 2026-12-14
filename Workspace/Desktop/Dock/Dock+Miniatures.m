/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* Dock+Miniatures.m - the live miniatures of minimized windows at the end of the Dock. */

#include "config.h"
#import <AppKit/AppKit.h>
#import "DockPrivate.h"
#import "GWDesktopWindow.h"
#import "DockMiniatures.h"
#import "DockMiniatureTile.h"
#import <GNUstepGUI/GSDisplayServer.h>

@implementation Dock (Miniatures)

/* At most this many windows are shown live at once (GWDockLiveMiniatureLimit);
 * each one keeps its full-size picture in the window manager. */
#define DEFAULT_MINIATURE_LIMIT 8

- (void)startMiniatures
{
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  id enabled = [defaults objectForKey: @"GWDockLiveMiniatures"];

  miniatureTiles = [NSMutableArray new];
  refusedMiniatures = [NSMutableArray new];
  if (enabled != nil && ![enabled boolValue])
    return;

  miniatureWatcher = [[DockMiniatureWatcher alloc] initWithDelegate: self];
  [self miniatureWatcherListChanged: miniatureWatcher];
}

- (NSUInteger)miniatureLimit
{
  id limit = [[NSUserDefaults standardUserDefaults]
               objectForKey: @"GWDockLiveMiniatureLimit"];

  return (limit != nil) ? (NSUInteger)MAX(0, [limit intValue])
                        : DEFAULT_MINIATURE_LIMIT;
}

- (void)miniatureWatcherListChanged:(DockMiniatureWatcher *)watcher
{
  NSArray *listed = [watcher listedWindows];
  NSMutableArray *shown = [NSMutableArray array];
  NSArray *toShow;
  NSMutableArray *tiles = [NSMutableArray array];
  NSUInteger i;
  BOOL changed = NO;

  for (i = 0; i < [miniatureTiles count]; i++)
    [shown addObject: [NSNumber numberWithUnsignedLong:
                         [[miniatureTiles objectAtIndex: i] clientWindow]]];

  toShow = DockMiniaturesToShow(listed, shown, refusedMiniatures,
                                [self miniatureLimit]);

  for (i = 0; i < [toShow count]; i++)
    {
      NSNumber *w = [toShow objectAtIndex: i];
      NSUInteger at = [shown indexOfObject: w];
      DockMiniatureTile *tile;

      if (at != NSNotFound)
        {
          tile = [miniatureTiles objectAtIndex: at];
        }
      else
        {
          tile = AUTORELEASE ([[DockMiniatureTile alloc]
                                initWithWindow: [w unsignedLongValue]
                                         title: [watcher titleOfWindow:
                                                           [w unsignedLongValue]]]);
          [self addSubview: tile];
          [self growIn: tile];
          changed = YES;
        }
      [tiles addObject: tile];
    }

  for (i = 0; i < [miniatureTiles count]; i++)
    {
      DockMiniatureTile *tile = [miniatureTiles objectAtIndex: i];

      if ([tiles indexOfObjectIdenticalTo: tile] == NSNotFound)
        {
          [watcher forgetWindow: [tile clientWindow]];
          [tile removeFromSuperview];
          changed = YES;
        }
    }

  [miniatureTiles setArray: tiles];

  /* Left out now means left out for as long as the window stays listed. */
  [refusedMiniatures removeAllObjects];
  for (i = 0; i < [listed count]; i++)
    {
      id w = [listed objectAtIndex: i];

      if (![toShow containsObject: w])
        [refusedMiniatures addObject: w];
    }

  if (changed)
    [self tile];
}

- (void)layoutMiniaturesFrom:(CGFloat *)pos
                   magnified:(DockMagnification)shown
{
  NSUInteger i;
  CGFloat start, size;

  for (i = 0; i < [miniatureTiles count]; i++)
    {
      NSView *tile = [miniatureTiles objectAtIndex: i];
      CGFloat cell = baseCell * [self presenceOf: tile];

      DockMagnificationSpan(shown, magnifyPos, *pos, cell, &start, &size);
      [tile setFrame: [self rectForSpanStart: start length: size thickness: size]];
      *pos += cell;
    }
}

- (NSRect)x11RectForRect:(NSRect)rect inView:(NSView *)icon
{
  if (!icon || ![icon window]) {
    return NSZeroRect;
  }

  NSRect rectInWindow = [icon convertRect: rect toView: nil];
  NSRect rectOnScreen = [[icon window] convertRectToScreen: rectInWindow];
  /* Screen coordinates span the whole X screen, so they flip against its
   * height, not the height of the monitor the Dock is on: the two differ
   * when monitors of different heights sit side by side. */
  CGFloat screenHeight = NSHeight([GWDesktopWindow desktopFullFrame])
                         * [GWDesktopWindow desktopScaleFactor];

  NSRect x11Rect = rectOnScreen;
  x11Rect.origin.y = screenHeight - (rectOnScreen.origin.y + rectOnScreen.size.height);

  return x11Rect;
}

- (void)placeMiniatures
{
  NSWindow *win = [self window];
  unsigned long dockWindow;
  NSUInteger i;

  if (miniatureWatcher == nil || win == nil || [miniatureTiles count] == 0)
    return;

  /* The window the window manager paints the miniatures right above. */
  dockWindow = (unsigned long)(uintptr_t)
    [GSServerForWindow(win) windowDevice: [win windowNumber]];
  if (dockWindow == 0)
    return;

  for (i = 0; i < [miniatureTiles count]; i++)
    {
      DockMiniatureTile *tile = [miniatureTiles objectAtIndex: i];

      [miniatureWatcher placeTile: [self x11RectForRect: [tile contentRect]
                                                 inView: tile]
                        forWindow: [tile clientWindow]
                       dockWindow: dockWindow];
    }
}

@end
