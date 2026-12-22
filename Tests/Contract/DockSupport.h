/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* DockSupport.h - keeping a Desktop folder in the Dock with a real pointer
 * drag, and taking it out again, for contract tests that need a folder
 * tile.  Shared so every test puts its folder there the same way, and so
 * the tile is gone when the test ends and later tests find the Dock as it
 * was. */

#import "DragSupport.h"

/* The frame of the Dock tile named name, empty when there is none. */
static inline NSRect DKTileFrame(WTPClient *c, NSString *name)
{
  NSArray *tiles = [c.app dockTiles];
  NSUInteger i;

  for (i = 0; i < [tiles count]; i++) {
    NSDictionary *tile = [tiles objectAtIndex:i];

    if ([[NSString stringWithString:[tile objectForKey:WTPTileName]] isEqual:name]) {
      return NSRectFromString([NSString stringWithString:[tile objectForKey:WTPTileFrame]]);
    }
  }
  return NSZeroRect;
}

static inline BOOL DKHasTile(WTPClient *c, NSString *name)
{
  NSArray *tiles = [c.app dockTiles];
  NSUInteger i;

  for (i = 0; i < [tiles count]; i++) {
    if ([[NSString stringWithString:[[tiles objectAtIndex:i] objectForKey:WTPTileName]]
            isEqual:name]) {
      return YES;
    }
  }
  return NO;
}

/* Where a drop keeps a folder: the gap nearest the Trash between two tiles
 * that do not touch, which is the divider before the Dock's right section.
 * A tile is never aimed at: right of the divider stand the miniatures of
 * minimized windows, which take no drops, and the Trash, which would
 * recycle the folder.  Without such a gap, just before the Trash. */
static inline NSPoint DKKeepPoint(WTPClient *c)
{
  NSArray *tiles = [c.app dockTiles];
  NSRect trash = DKTileFrame(c, @"Trash");
  NSPoint point = NSMakePoint(NSMinX(trash) - 6, NSMidY(trash));
  NSMutableArray *lefts = [NSMutableArray array];
  NSMutableDictionary *rights = [NSMutableDictionary dictionary];
  NSUInteger i;

  /* The old application lists tiles kept later after the Trash, so the
   * gaps are looked for in the order the tiles stand in. */
  for (i = 0; i < [tiles count]; i++) {
    NSRect r = NSRectFromString(
        [NSString stringWithString:[[tiles objectAtIndex:i] objectForKey:WTPTileFrame]]);
    NSNumber *left = [NSNumber numberWithDouble:NSMinX(r)];

    [lefts addObject:left];
    [rights setObject:[NSNumber numberWithDouble:NSMaxX(r)] forKey:left];
  }
  [lefts sortUsingSelector:@selector(compare:)];
  for (i = 1; i < [lefts count]; i++) {
    double end = [[rights objectForKey:[lefts objectAtIndex:i - 1]] doubleValue];
    double start = [[lefts objectAtIndex:i] doubleValue];

    if (end < start - 4) {
      point = NSMakePoint((end + start) / 2, NSMidY(trash));
    }
  }
  return point;
}

/* Keeps the folder named name, shown on the Desktop window desktop, in the
 * Dock: a drag of its icon across to above the place and straight down, so
 * it comes onto the Dock where it is meant and on no tile first.  A drag
 * the application did not take is tried again while the folder is still on
 * the Desktop.  Whether the folder has a tile. */
static inline BOOL DKKeepInDock(WTPClient *c, NSNumber *desktop, NSString *name)
{
  NSRect icon = NSZeroRect;
  int attempt, i;

  for (i = 0; i < 50 && desktop != nil; i++) {
    icon = DGItemRect(c, desktop, name, WTPItemIconFrame);
    if (!NSIsEmptyRect(icon)) {
      break;
    }
    usleep(200000);
  }
  for (attempt = 0; attempt < 3 && !DKHasTile(c, name) && !NSIsEmptyRect(icon); attempt++) {
    NSPoint from = NSMakePoint(NSMidX(icon), NSMidY(icon));
    NSPoint aim = DKKeepPoint(c);
    NSPoint above = NSMakePoint(aim.x, DGScreenHeight() - 300);

    /* No request goes to the application while the button is down: the
     * old one answers none during a drag. */
    DGPressAndMove(from, above);
    usleep(300000);
    DGMoveTo(above, aim);
    usleep(600000);
    DGRelease();
    DGXdo(@"mousemove 400 300");
    [c waitUntilIdle:10.0];
    for (i = 0; i < 25 && !DKHasTile(c, name); i++) {
      usleep(200000);
    }
    icon = DGItemRect(c, desktop, name, WTPItemIconFrame);
  }
  return DKHasTile(c, name);
}

/* After the test removed the folder: whether its tile left the Dock
 * (S-DOCK-015) within timeout seconds. */
static inline BOOL DKWaitTileGone(WTPClient *c, NSString *name, NSTimeInterval timeout)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:timeout];

  while (DKHasTile(c, name) && [deadline timeIntervalSinceNow] > 0) {
    usleep(200000);
  }
  return !DKHasTile(c, name);
}
