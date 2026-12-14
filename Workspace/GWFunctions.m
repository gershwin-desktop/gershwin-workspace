/* GWFunctions.m
 *  
 * Copyright (C) 2003-2024 Free Software Foundation, Inc.
 *
 * Author: Enrico Sersale <enrico@imago.ro>
 * Date: August 2001
 *
 * This file is part of the GNUstep Workspace application
 *
 * This program is free software; you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation; either version 2 of the License, or
 * (at your option) any later version.
 * 
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 * 
 * You should have received a copy of the GNU General Public License
 * along with this program; if not, write to the Free Software
 * Foundation, Inc., 31 Milk Street #960789 Boston, MA 02196 USA.
 */

#include <math.h>
#include <limits.h>

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import "GWFunctions.h"
#import "GWWindowCascade.h"
#import "FileViewer/GWViewerGeometry.h"
#import "X11AppSupport.h"



#define ATTRIBUTES_AT_PATH(a, p, l) \
a = [[NSFileManager defaultManager] fileAttributesAtPath: (NSString *)p traverseLink: l]

#define SORT_INDEX(i, p) { \
BOOL isdir; \
[[NSFileManager defaultManager] fileExistsAtPath: (NSString *)p isDirectory: &isdir]; \
if (isdir) { \
i = 2; \
} else { \
if ([[NSFileManager defaultManager] isExecutableFileAtPath: (NSString *)p] == YES) { \
i = 1; \
} else { \
i = 0; \
} \
} }

#define byname 0
#define bykind 1
#define bydate 2
#define bysize 3
#define byowner 4


@protocol IconsProtocol

- (NSString *)myName;

@end 

BOOL subPathOfPath(NSString *p1, NSString *p2)
{
  int l1 = [p1 length];
  int l2 = [p2 length];  

  if ((l1 > l2) || ([p1 isEqual: p2])) {
    return NO;
  } else if ([[p2 substringToIndex: l1] isEqual: p1]) {
    if ([[p2 pathComponents] containsObject: [p1 lastPathComponent]]) {
      return YES;
    }
  }

  return NO;
}

NSRect rectForWindow(NSArray *otherwins, NSRect proposedRect, CGFloat scale)
{
  NSMutableArray *open = [NSMutableArray arrayWithCapacity: [otherwins count]];
  NSUInteger keyIndex = NSNotFound;
  NSRect proposed = proposedRect;
  NSRect placed;
  NSUInteger i;

  /* The rule works in points; the proposed size is in pixels. */
  proposed.size.width /= scale;
  proposed.size.height /= scale;

  for (i = 0; i < [otherwins count]; i++)
    {
      NSWindow *window = [otherwins objectAtIndex: i];

      if ([window isVisible] == NO)
        {
          continue;
        }
      if ([window isKeyWindow])
        {
          keyIndex = [open count];
        }
      [open addObject: [NSValue valueWithRect:
                                  [window contentRectForFrameRect: [window frame]]]];
    }

  placed = GWCascadedWindowRect(proposed, open, keyIndex,
                                [[NSScreen mainScreen] visibleFrame]);
  placed.size = proposedRect.size;
  return NSIntegralRect(placed);
}

NSRect frameRectForScreenContentRect(NSWindow *window, NSRect content)
{
  /* -frameRectForContentRect: takes the size in points and multiplies it by
   * GSScaleFactor; a size already in pixels would grow a second time. */
  CGFloat scale = [window userSpaceScaleFactor];

  content.size.width /= scale;
  content.size.height /= scale;
  return [window frameRectForContentRect: content];
}

NSRect contentRectFittingWorkArea(NSWindow *window, NSRect content)
{
  NSScreen *screen = [NSScreen mainScreen];
  NSRect area = [screen visibleFrame];

  /* Without a published work area the screen less the menu bar is what
   * there is to go by. */
  [[GWX11WindowManager sharedManager] workAreaForScreenHeight: NSHeight([screen frame])
                                                      outRect: &area];
  return GWViewerContentRectFittingArea(
      content, NSHeight(frameRectForScreenContentRect(window, content)) - NSHeight(content), area);
}

void GWProcessStartupRunLoop(NSTimeInterval delay)
{
  [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode
                           beforeDate: [NSDate dateWithTimeIntervalSinceNow: delay]];
  [NSApp setWindowsNeedUpdate: YES];
  [NSApp updateWindows];
  NSArray *wins = [NSApp windows];
  NSUInteger wc = [wins count];
  for (NSUInteger wi = 0; wi < wc; wi++) {
    NSWindow *w = [wins objectAtIndex: wi];
    if ([w isVisible]) {
      [w displayIfNeeded];
      [w flushWindowIfNeeded];
    }
  }
}

/* Opening more items than this at once asks first. */
static const NSUInteger GWItemsOpenedWithoutAsking = 8;

BOOL GWConfirmOpeningCount(NSUInteger count)
{
  if (count <= GWItemsOpenedWithoutAsking)
    {
      return YES;
    }
  /* The default button cancels. */
  return NSRunAlertPanel(nil, @"%@ %lu %@", NSLocalizedString(@"Cancel", @""),
                         NSLocalizedString(@"Yes", @""), nil,
                         NSLocalizedString(@"Are you sure you want to open", @""),
                         (unsigned long)count, NSLocalizedString(@"items?", @""))
         == NSAlertAlternateReturn;
}
