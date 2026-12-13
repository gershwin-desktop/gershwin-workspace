/* Inspector.m
 *  
 * Copyright (C) 2004-2013 Free Software Foundation, Inc.
 *
 * Author: Enrico Sersale <enrico@imago.ro>
 * Date: January 2004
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

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>

#import "Inspector.h"
#import "InfoWindow.h"
#import "SummaryInfoWindow.h"

@implementation Inspector

- (void)dealloc
{
  [[NSNotificationCenter defaultCenter] removeObserver: self];
  RELEASE (summaryWindow);
  RELEASE (infoWindows);
  [super dealloc];
}

- (id)init
{
  self = [super init];

  if (self)
    {
      NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
      NSString *appName = [defaults stringForKey: @"DesktopApplicationName"];
      NSString *selName = [defaults stringForKey: @"DesktopApplicationSelName"];

      if (appName && selName)
        {
          Class desktopAppClass = [[NSBundle mainBundle] classNamed: appName];

          desktopApp = [desktopAppClass performSelector: NSSelectorFromString (selName)];
        }
      infoWindows = [NSMutableArray new];
    }
  return self;
}

/* More windows than this would bury the screen; their totals are shown. */
#define MAX_INFO_WINDOWS 10

- (void)showInfoForPaths:(NSArray *)paths
{
  NSEnumerator *e;
  NSString *path;

  if ([paths count] > MAX_INFO_WINDOWS)
    {
      [self showSummaryInfoForPaths: paths];
      return;
    }
  e = [paths objectEnumerator];
  while ((path = [e nextObject]) != nil)
    {
      InfoWindow *iw = nil;
      NSUInteger i;

      for (i = 0; i < [infoWindows count]; i++)
        {
          if ([[[infoWindows objectAtIndex: i] path] isEqual: path])
            {
              iw = [infoWindows objectAtIndex: i];
              break;
            }
        }
      if (iw == nil)
        {
          iw = [[InfoWindow alloc] initWithPath: path labelWriter: desktopApp];
          if (iw == nil)
            {
              continue;
            }
          [infoWindows addObject: iw];
          [iw release];
          [[NSNotificationCenter defaultCenter]
            addObserver: self
               selector: @selector(infoWindowWillClose:)
                   name: NSWindowWillCloseNotification
                 object: [iw window]];
        }
      [iw show];
    }
}

- (void)infoWindowWillClose:(NSNotification *)notification
{
  NSUInteger i;

  [[NSNotificationCenter defaultCenter] removeObserver: self
                                                  name: NSWindowWillCloseNotification
                                                object: [notification object]];
  for (i = 0; i < [infoWindows count]; i++)
    {
      InfoWindow *iw = [infoWindows objectAtIndex: i];

      if ([iw window] == [notification object])
        {
          /* The window is still sending its close notification. */
          [[iw retain] autorelease];
          [infoWindows removeObjectAtIndex: i];
          break;
        }
    }
}

- (void)showSummaryInfoForPaths:(NSArray *)paths
{
  if (summaryWindow == nil)
    {
      summaryWindow = [SummaryInfoWindow new];
    }
  [summaryWindow setLabelWriter: desktopApp];
  [summaryWindow showForPaths: paths];
}

@end
