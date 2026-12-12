/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_FSNIconWrapsLabel - in an icon view a name too wide for one line goes
 * on two under its icon, the icons of a row staying level; a preference
 * turns it off, and a two-line name can still be renamed. */

#import "FSNFunctions.h"
#import "FSNIcon.h"
#import "FSNIconsView.h"
#import "FSNRenameController.h"
#import "FSNode.h"
#import "FSNodeRep.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

static NSString *dir;

static FSNIcon *iconNamed(FSNIconsView *view, NSString *name)
{
  return [view repOfSubnode:[FSNode nodeWithPath:[dir stringByAppendingPathComponent:name]]];
}

static void setDefault(id value)
{
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];

  if (value == nil) {
    [defaults removeObjectForKey:FSNWrapsIconLabelsDefaultsKey];
  }
  else {
    [defaults setObject:value forKey:FSNWrapsIconLabelsDefaultsKey];
  }
  [[NSNotificationCenter defaultCenter] postNotificationName:NSUserDefaultsDidChangeNotification
                                                      object:defaults];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *longName = @"Minutes of the annual meeting.txt";
  FSNRenameController *renamer;
  FSNIcon *shortIcon, *longIcon;
  NSWindow *win;
  NSScrollView *scroll;
  FSNIconsView *view;
  CGFloat oneLineGrid;
  CGFloat pitch;
  NSRect shortLabel, longLabel;
  NSView *field;

  if (getenv("DISPLAY") == NULL) {
    printf("no DISPLAY, skipping\n");
    [arp release];
    return 0;
  }
  [NSApplication sharedApplication];
  dir = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"t_FSNWraps_%d", (int)getpid()]];
  [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
  [@"x" writeToFile:[dir stringByAppendingPathComponent:@"Budget"] atomically:NO];
  [@"x" writeToFile:[dir stringByAppendingPathComponent:longName] atomically:NO];

  setDefault(nil);
  win = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 600, 300)
                                    styleMask:NSTitledWindowMask
                                      backing:NSBackingStoreBuffered
                                        defer:NO];
  view = [[FSNIconsView alloc] init];
  [view setFrame:NSMakeRect(0, 0, 600, 300)];
  scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 600, 300)];
  [scroll setDocumentView:view];
  [[win contentView] addSubview:scroll];
  PASS([view wrapsLabels], "names go on two lines unless the preference says otherwise");

  [view setWrapsLabels:NO];
  oneLineGrid = [view gridCellSize].height;
  [view setWrapsLabels:YES];
  PASS([view gridCellSize].height > oneLineGrid, "the grid keeps room for a second line");

  [view showContentsOfNode:[FSNode nodeWithPath:dir]];
  shortIcon = iconNamed(view, @"Budget");
  longIcon = iconNamed(view, longName);
  PASS([[shortIcon labelLineRects] count] == 1 && [[longIcon labelLineRects] count] == 2,
       "a long name takes two lines, a short one one");
  shortLabel = [shortIcon labelRect];
  longLabel = [longIcon labelRect];
  pitch = FSNWrappedLinePitch([longIcon labelFont]);
  PASS(pitch < NSHeight(shortLabel) && NSHeight(longLabel) == NSHeight(shortLabel) + pitch,
       "the second line follows the first closer than a name's own height");
  PASS(oneLineGrid + pitch == [view gridCellSize].height || [view gridCellSize].height ==
           [view gridSpacing],
       "the grid keeps room for just that much more");
  PASS(NSMaxY(shortLabel) == NSMaxY(longLabel) &&
           NSMinY([shortIcon iconBounds]) == NSMinY([longIcon iconBounds]),
       "the icons and the tops of their names stay level");

  [view selectRepsOfPaths:[NSArray arrayWithObject:[[longIcon node] path]]];
  PASS([longIcon isSelected] && [[view subviews] count] == [[view reps] count],
       "a selected name on two lines has its plates drawn by its icon, no field over it");
  renamer = [FSNRenameController sharedController];
  PASS([renamer beginRenameOfRep:longIcon inHost:view], "a name on two lines can be renamed");
  field = [[view subviews] lastObject];
  PASS([field isKindOfClass:[NSTextField class]] &&
           [[(NSTextField *)field stringValue] isEqual:longName] &&
           NSMaxY([field frame]) >= NSMaxY([view convertRect:longLabel fromView:longIcon]),
       "the field holds the whole name over its first line");
  [renamer commitActiveEditing];

  setDefault([NSNumber numberWithBool:NO]);
  PASS([view wrapsLabels] == NO && [[longIcon labelLineRects] count] == 1,
       "turning the preference off puts the names back on one line");
  setDefault(nil);

  [scroll release];
  [view release];
  [win release];
  [fm removeItemAtPath:dir error:NULL];
  [arp release];
  return 0;
}
