/* GWViewerScrollView.h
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
#import <AppKit/NSScrollView.h>
#import "FSNodeRep.h"

@interface GWViewerScrollView : NSScrollView
{
  id viewer;
  id nodeView;
  BOOL drawsTopSeparator;
  NSView *topSeparator;
  BOOL holdsScrollerDecision;
  int scrollerDecisionDepth;
  BOOL clearsGrowBox;
}

- (id)initWithFrame:(NSRect)frameRect
           inViewer:(id)aviewer;

- (void)setDrawsTopSeparator:(BOOL)flag;
- (BOOL)drawsTopSeparator;

/* Set while the scroll view reaches the window's bottom right corner, where
 * the grow box sits: a lone scroller then ends short of it, as one does
 * when the path bar is not there to hold the grow box. */
- (void)setClearsGrowBox:(BOOL)flag;

@end


@interface GWViewerScrollView (DraggingDestination)

- (NSDragOperation)draggingEntered:(id <NSDraggingInfo>)sender;

- (NSDragOperation)draggingUpdated:(id <NSDraggingInfo>)sender;

- (void)draggingExited:(id <NSDraggingInfo>)sender;

- (BOOL)prepareForDragOperation:(id <NSDraggingInfo>)sender;

- (BOOL)performDragOperation:(id <NSDraggingInfo>)sender;

- (void)concludeDragOperation:(id <NSDraggingInfo>)sender;

@end
