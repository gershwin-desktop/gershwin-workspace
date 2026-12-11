/* Inspector.h
 *
 * Copyright (C) 2004-2014 Free Software Foundation, Inc.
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

#ifndef INSPECTOR_H
#define INSPECTOR_H

#import "FSNodeRep.h"
#import <Foundation/Foundation.h>

/* Opens the Info windows: one for each item, or one with the totals of
 * many.  The application that shows the items labels them for the windows
 * and is named by the DesktopApplicationName and DesktopApplicationSelName
 * defaults, as for the rest of the frameworks. */
@interface Inspector : NSObject {
  id summaryWindow;
  NSMutableArray *infoWindows;
  id<DesktopApplication> desktopApp;
}

/* One Info window per item; an item's window is brought forward when it is
 * already open.  Many items get one window with their totals instead. */
- (void)showInfoForPaths:(NSArray *)paths;

/* One window with the totals of several items. */
- (void)showSummaryInfoForPaths:(NSArray *)paths;

@end

#endif // INSPECTOR_H
