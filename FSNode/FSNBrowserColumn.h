/* FSNBrowserColumn.h
 *  
 * Copyright (C) 2004-2022 Free Software Foundation, Inc.
 *
 * Author: Enrico Sersale <enrico@imago.ro>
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

#ifndef FSN_BROWSER_COLUMN_H
#define FSN_BROWSER_COLUMN_H

#include <Foundation/Foundation.h>
#include <AppKit/NSView.h>
#include "FSNodeRep.h"
#include "FSNIconLoader.h"
#import "FSNFunctions.h"

@class FSNBrowser;
@class FSNBrowserCell;
@class FSNBrowserMatrix;
@class FSNBrowserScroll;
@class FSNBrowserPreviewView;

@interface FSNBrowserColumn : NSView <FSNDecorationClient>
{
  FSNBrowserScroll *scroll;
  FSNBrowserMatrix *matrix;
  FSNBrowserCell *cellPrototype;

  int cellsHeight;
  BOOL cellsIcon;
  BOOL acceptsDnd;
    
  FSNode *shownNode;
  FSNode *oldNode;
  /* path -> device:inode of the selected cells, to find them after a rename */
  NSDictionary *selectionIdentities;
  FSNInfoType infoType;
  NSString *extInfoType;  
  NSInteger index;
  BOOL isLoaded;
  BOOL isLeaf;

  BOOL isDragTarget;
  /* What the drop offers, settled when the drag entered. */
  FSNDropOffer dropOffer;
  NSDragOperation negotiatedDragOp;

  /* Bumped on every contents change; pending FSNIconLoader items carrying
   * an older generation are dropped. */
  NSInteger generation;
  /* Where -cellOfNode: last found a row: the icon loader asks for the rows
   * in their order, so the next one is usually right after it. */
  NSUInteger lastCellIndex;

  FSNBrowser *browser;
  /* Set while the column is the preview column of a selected file. */
  FSNBrowserPreviewView *previewView;
  NSColor *backColor;

  FSNodeRep *fsnodeRep;
}

- (id)initInBrowser:(FSNBrowser *)abrowser
            atIndex:(NSInteger)ind
      cellPrototype:(FSNBrowserCell *)acell
          cellsIcon:(BOOL)cicon
         acceptsDnd:(BOOL)dnd
       nodeInfoType:(FSNInfoType)type
       extendedType:(NSString *)exttype          
    backgroundColor:(NSColor *)acolor;

- (void)setShowType:(FSNInfoType)type;

- (void)setExtendedShowType:(NSString *)type;

- (void)showContentsOfNode:(FSNode *)anode;

- (FSNode *)shownNode;

/* Makes the column the preview column of anode (a file selected in the
 * column before); nil turns it back into an empty column.  A preview
 * column shows no folder: -shownNode is nil and it is not loaded. */
- (void)showPreviewOfNode:(FSNode *)anode;
- (FSNode *)previewNode;
- (FSNBrowserPreviewView *)previewView;

/* Puts the rows in the browser's arrangement again (the selection stays). */
- (void)sortCells;

/* The browser's prototype cell changed its icon options: the rows follow. */
- (void)iconOptionsDidChange;

- (FSNBrowser *)browser;

/* The visible row range changed (scroll): decorate rows that just came
 * into view.  Called by FSNBrowserScroll. */
- (void)visibleRowsChanged;

- (void)createRowsInMatrix;

- (void)addCellsWithNames:(NSArray *)names;

- (void)removeCellsWithNames:(NSArray *)names;

- (NSArray *)selectedCells;

- (NSArray *)selectedNodes;

- (NSArray *)selectedPaths;

- (void)selectCell:(FSNBrowserCell *)cell
        sendAction:(BOOL)act;

- (FSNBrowserCell *)selectCellOfNode:(FSNode *)node
                          sendAction:(BOOL)act;

- (void)selectCells:(NSArray *)cells 
         sendAction:(BOOL)act;

- (void)rememberSelectionIdentities;

- (void)selectCellsOfNodes:(NSArray *)nodes 
                sendAction:(BOOL)act;
                
- (void)selectCellsWithPaths:(NSArray *)paths 
                  sendAction:(BOOL)act;

- (void)selectCellsWithNames:(NSArray *)names 
                  sendAction:(BOOL)act;

- (BOOL)selectFirstCell;

- (void)selectAll;

- (void)unselectAllCells;

- (void)setEditorForCell:(FSNBrowserCell *)cell;

- (void)stopCellEditing;

- (void)checkLockedReps;

- (FSNBrowserCell *)cellOfNode:(FSNode *)node;                

- (FSNBrowserCell *)cellWithPath:(NSString *)path;                

- (FSNBrowserCell *)cellWithName:(NSString *)name;                
                
- (void)adjustMatrix;

- (void)doClick:(id)sender;

- (void)doDoubleClick:(id)sender;
                                
- (NSMatrix *)cmatrix;
                
- (NSInteger)index;                

- (BOOL)isLoaded;                

/* Whether the column shows a folder or a preview, and not just its
 * background as the columns past the last one do. */
- (BOOL)showsContents;

- (BOOL)isSelected;

- (void)setBackgroundColor:(NSColor *)acolor;

@end


@interface FSNBrowserColumn (DraggingDestination)

- (NSDragOperation)draggingEntered:(id <NSDraggingInfo>)sender;

- (NSDragOperation)draggingUpdated:(id <NSDraggingInfo>)sender;

- (void)draggingExited:(id <NSDraggingInfo>)sender;

- (BOOL)prepareForDragOperation:(id <NSDraggingInfo>)sender;

- (BOOL)performDragOperation:(id <NSDraggingInfo>)sender;

- (void)concludeDragOperation:(id <NSDraggingInfo>)sender;

- (NSDragOperation)draggingEntered:(id <NSDraggingInfo>)sender
                      inMatrixCell:(id)cell;

- (void)concludeDragOperation:(id <NSDraggingInfo>)sender
                 inMatrixCell:(id)cell;

@end

#endif // FSN_BROWSER_COLUMN_H
