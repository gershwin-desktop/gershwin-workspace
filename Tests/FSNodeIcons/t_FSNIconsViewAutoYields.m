/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_FSNIconsViewAutoYields - a cell the view handed out by itself gives
 * way to an icon whose position was saved.  On the desktop a disk mounted
 * before Workspace started got the first free cell before the desktop's
 * files were read; the file saved in that cell then came up on top of it,
 * the two names drawn over each other. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "FSNIconsView.h"
#import "FSNIcon.h"
#import "FSNIconPlacement.h"
#import "FSNode.h"

/* A view that keeps saved positions, like the desktop and spatial ones. */
@interface PositionedIconsView : FSNIconsView
@end

@implementation PositionedIconsView
- (BOOL)honorsSavedPositions
{
  return YES;
}

- (BOOL)isFlipped
{
  return YES;
}
@end

static NSString *dir;

static FSNIcon *
iconNamed(FSNIconsView *view, NSString *name)
{
  return [view repOfSubnodePath: [dir stringByAppendingPathComponent: name]];
}

static NSPoint
centerOf(FSNIcon *icon)
{
  NSRect f = [icon frame];

  return NSMakePoint(NSMidX(f), NSMidY(f));
}

int
main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  PositionedIconsView *view;
  NSScrollView *scroll;
  FSNIcon *volume;
  FSNIcon *saved;
  NSPoint volumeCenter;
  NSPoint savedCenter;
  NSDictionary *recorded;

  [NSApplication sharedApplication];
  dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"t_FSNIconsViewAutoYields_%d", (int)getpid()]];
  [fm removeFileAtPath: dir handler: nil];
  [fm createDirectoryAtPath: dir attributes: nil];
  [[NSData data] writeToFile: [dir stringByAppendingPathComponent: @"disc"] atomically: NO];
  [[NSData data] writeToFile: [dir stringByAppendingPathComponent: @"note"] atomically: NO];

  view = [[PositionedIconsView alloc] init];
  scroll = [[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 600, 400)];
  [scroll setDocumentView: view];
  [view showContentsOfNode: [FSNode nodeWithPath: dir]];
  [view tile];

  volume = iconNamed(view, @"disc");
  saved = iconNamed(view, @"note");
  recorded = [view customIconPositions];
  PASS(volume != nil && saved != nil && [recorded objectForKey: @"disc"] != nil,
       "the view records the cell it gave the first icon");

  /* The other icon's saved position, read later, is that same cell. */
  [[saved placementData] setIlocPosition:
    [[recorded objectForKey: @"disc"] pointValue]];
  [[saved placementData] setPlacementMode: FSNIconPlacementModeManual];
  [view setCustomIconPositions: [NSDictionary dictionaryWithObject:
    [recorded objectForKey: @"disc"] forKey: @"disc"]];
  volumeCenter = centerOf(volume);
  [view tile];

  savedCenter = centerOf(saved);
  PASS(NSEqualPoints(savedCenter, volumeCenter),
       "the saved position is kept");
  PASS(NSEqualPoints(centerOf(volume), savedCenter) == NO,
       "the icon the view placed by itself moves to another cell");
  PASS(NSIntersectsRect([volume frame], [saved frame]) == NO,
       "the two icons do not overlap");

  [view tile];
  PASS(NSEqualPoints(centerOf(saved), savedCenter),
       "laying out again keeps the saved icon where it was");

  [scroll release];
  [view release];
  [fm removeFileAtPath: dir handler: nil];
  [arp release];
  return 0;
}
