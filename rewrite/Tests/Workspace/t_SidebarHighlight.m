/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* S-SRCH-005 (Q-C-0117): no saved search ever highlights a place, and a
 * sidebar told to highlight nothing, as while results show, shows no
 * highlight.  Only a place's own row takes the highlight. */

#import "../Platform/ApplicationTestSupport.h"
#import "GWSidebar.h"
#import "Testing.h"
#import <GWPlatform/GWNetwork.h>

static NSString *const SavedPath = @"/tmp/gw-sidebar-highlight-test.savedSearch";

/* What GWSidebar.m takes from the rest of the application. */
NSImage *GWIconForItem(GWItem *item, CGFloat size)
{
  return nil;
}

BOOL GWOpenSavedSearchItem(GWItem *item)
{
  return NO;
}

NSArray *GWSidebarBuiltInSearchTitles(void)
{
  return [NSArray arrayWithObjects:@"Today", nil];
}

GWSearchSpec *GWSidebarBuiltInSearch(NSString *title, NSDate *now)
{
  return nil;
}

NSArray *GWSidebarSavedSearchPaths(void)
{
  return [NSArray arrayWithObject:SavedPath];
}

void GWSidebarRemoveSavedSearch(NSString *path) {}

NSString *const GWSidebarSearchesDidChangeNotification = @"GWSidebarSearchesDidChange";

/* The view's pixels; bitmap rows count from the top like the view's. */
static NSBitmapImageRep *Capture(NSView *view)
{
  NSWindow *window = [[NSWindow alloc] initWithContentRect:[view frame]
                                                 styleMask:NSBorderlessWindowMask
                                                   backing:NSBackingStoreBuffered
                                                     defer:NO];
  [window setContentView:view];
  [window orderFront:nil];
  [view lockFocus];
  [view drawRect:[view bounds]];
  NSBitmapImageRep *rep =
      [[[NSBitmapImageRep alloc] initWithFocusedViewRect:[view bounds]] autorelease];
  [view unlockFocus];
  [window orderOut:nil];
  [window autorelease];
  return rep;
}

/* A pixel right of any title, so only the highlight can change it. */
static CGFloat GrayAt(NSBitmapImageRep *rep, NSInteger row)
{
  NSUInteger pixel[5] = { 0 };
  [rep getPixel:pixel atX:150 y:row * 20 + 10];
  return (pixel[0] + pixel[1] + pixel[2]) / (3 * 255.0);
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  START_SET("S-SRCH-005 Q-C-0117 saved searches and results highlight no place")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  /* Row numbers as the sidebar lays them out: a title row per section. */
  NSInteger homeRow = -1;
  NSInteger savedRow = -1;
  NSInteger index = 0;
  for (NSDictionary *section in GWSidebarSections()) {
    index++;
    for (NSDictionary *row in [section objectForKey:@"rows"]) {
      if ([[row objectForKey:@"path"] isEqual:NSHomeDirectory()]) {
        homeRow = index;
      }
      if ([[row objectForKey:@"path"] isEqual:SavedPath]) {
        savedRow = index;
      }
      index++;
    }
  }
  PASS(homeRow > 0 && savedRow > 0, "the sidebar lists the home folder and the saved search");
  GWSidebar *sidebar =
      [[[GWSidebar alloc] initWithFrame:NSMakeRect(0, 0, 166, 20 * (index + 1))] autorelease];
  CGFloat plainHome = GrayAt(Capture(sidebar), homeRow);
  CGFloat plainSaved = GrayAt(Capture(sidebar), savedRow);

  sidebar.highlightedPath = NSHomeDirectory();
  NSBitmapImageRep *rep = Capture(sidebar);
  PASS(fabs(GrayAt(rep, homeRow) - plainHome) > 0.02, "a place's own row takes the highlight");
  PASS(fabs(GrayAt(rep, savedRow) - plainSaved) < 0.005, "no other row is highlighted with it");

  sidebar.highlightedPath = SavedPath;
  rep = Capture(sidebar);
  PASS(fabs(GrayAt(rep, savedRow) - plainSaved) < 0.005,
       "a saved search never highlights, even when its own path is the shown one");
  PASS(fabs(GrayAt(rep, homeRow) - plainHome) < 0.005, "and no place is highlighted for it");

  sidebar.highlightedPath = nil;
  rep = Capture(sidebar);
  PASS(fabs(GrayAt(rep, homeRow) - plainHome) < 0.005 &&
           fabs(GrayAt(rep, savedRow) - plainSaved) < 0.005,
       "with no path to highlight, as while results show, nothing is highlighted");
  END_SET("S-SRCH-005 Q-C-0117 saved searches and results highlight no place")

  START_SET("S-NET-101 the Network window highlights the Network place")
  NSString *network = [GWNetworkFolder defaultPath];
  PASS(GWSidebarRowShows(@"/Network", network),
       "the Network row stands for the folder Go > Network shows, as the old /Network did");
  PASS(GWSidebarRowShows(@"/Network", @"/Network"), "and for /Network itself");
  PASS(!GWSidebarRowShows(@"/Network", @"/System") && !GWSidebarRowShows(@"/System", network),
       "no other row stands for either");
  PASS(GWSidebarRowShows(NSHomeDirectory(), NSHomeDirectory()) &&
           !GWSidebarRowShows(NSHomeDirectory(), nil),
       "any other row stands for its own path only");
  END_SET("S-NET-101 the Network window highlights the Network place")
  [pool release];
  return 0;
}
