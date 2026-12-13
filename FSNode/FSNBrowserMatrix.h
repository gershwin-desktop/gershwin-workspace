/* FSNBrowserMatrix.h
 *  
 * Copyright (C) 2004-2022 Free Software Foundation, Inc.
 *
 * Authors: Enrico Sersale <enrico@imago.ro>
 *          Riccardo Mottola <rm@gnu.org>
 * Date: July 2004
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

#ifndef FSN_BROWSER_MATRIX_H
#define FSN_BROWSER_MATRIX_H

#include <Foundation/Foundation.h>
#include <AppKit/NSMatrix.h>
#include "FSNodeRep.h"
#import "FSNSpringLoader.h"
#import "FSNSelectionModel.h"

@class FSNBrowserColumn;
@class FSNBrowserCell;

@interface FSNBrowserMatrix : NSMatrix <FSNSelectionModelDelegate, FSNSelectionModelOwner>
{
  /* What clicks and keys do to this column's selection. */
  FSNSelectionModel *selectionModel;
  FSNBrowserColumn *column;
  NSUInteger mouseFlags;
  BOOL acceptDnd;
  FSNBrowserCell *dndTarget;
  /* The cell a drag rests on, for the flash before it springs open; not
     retained, it is one of the matrix's own cells. */
  FSNBrowserCell *springCell;
  BOOL springFlashing;
  BOOL springRestingLit;
  unsigned int dragOperation;
}

- (id)initInColumn:(FSNBrowserColumn *)col
         withFrame:(NSRect)frameRect 
              mode:(NSMatrixMode)aMode
         prototype:(FSNBrowserCell *)aCell 
      numberOfRows:(NSInteger)numRows
   numberOfColumns:(NSInteger)numColumns
         acceptDnd:(BOOL)dnd;

- (void)visibleCellsNodes:(NSArray **)nodes
          scrollTuneSpace:(float *)tspace;

/* Range of rows currently visible in the clip view (empty when nothing is
 * displayed yet). */
- (NSRange)visibleRowRange;

- (void)scrollToFirstPositionCell:(id)aCell withScrollTune:(float)vtune;

/* Selects exactly the cells in these rows.  Unlike one -selectCell: per
 * cell, which searches the whole matrix for each, this costs as much as
 * the rows it selects. */
- (void)selectCellsInRows:(NSIndexSet *)rows;

- (void)selectIconOfCell:(id)aCell;

- (void)unSelectIconsOfCellsDifferentFrom:(id)aCell;

- (NSUInteger)mouseFlags;

- (void)setMouseFlags:(NSUInteger)flags;

@end


@interface FSNBrowserMatrix (DraggingSource)

- (void)startExternalDragOnEvent:(NSEvent *)event;

- (void)declareAndSetShapeOnPasteboard:(NSPasteboard *)pb;

- (NSDragOperation)draggingSourceOperationMaskForLocal:(BOOL)flag;

@end


@interface FSNBrowserMatrix (DraggingDestination) <FSNSpringFlashing>

- (void)dragRestsOnCell:(FSNBrowserCell *)cell
           draggingInfo:(id <NSDraggingInfo>)sender;

- (void)dragLeftCells;

- (NSDragOperation)checkReturnValueForCell:(FSNBrowserCell *)acell
                          withDraggingInfo:(id <NSDraggingInfo>)sender;

- (NSDragOperation)draggingEntered:(id <NSDraggingInfo>)sender;

- (NSDragOperation)draggingUpdated:(id <NSDraggingInfo>)sender;

- (void)draggingExited:(id <NSDraggingInfo>)sender;

- (BOOL)prepareForDragOperation:(id <NSDraggingInfo>)sender;

- (BOOL)performDragOperation:(id <NSDraggingInfo>)sender;

- (void)concludeDragOperation:(id <NSDraggingInfo>)sender;

@end

#endif // FSN_BROWSER_MATRIX_H

