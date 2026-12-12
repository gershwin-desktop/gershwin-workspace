/* GWViewerListView.h
 *  
 * Copyright (C) 2004-2012 Free Software Foundation, Inc.
 *
 * Author: Enrico Sersale <enrico@imago.ro>
 * Date: December 2004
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
#import "FSNListView.h"

@class GWViewersManager;

@interface GWViewerListViewDataSource : FSNListViewDataSource
{
  id viewer;
  id manager;
}

- (void)setViewer:(id)vwr;

@end


@interface GWViewerListView : FSNListView
{
  id viewer;
  id manager;
}

- (id)initWithFrame:(NSRect)rect 
          forViewer:(id)vwr;

/* The same with a data source of a subclass of
 * GWViewerListViewDataSource, for a list of other items than a folder's. */
- (id)initWithFrame:(NSRect)rect forViewer:(id)vwr dataSourceClass:(Class)dsclass;

/* The viewer is going away: the view can outlive it in its closed window,
 * and must not message it any more. */
- (void)viewerWillDeallocate;

@end
