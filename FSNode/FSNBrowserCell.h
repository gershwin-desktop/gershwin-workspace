/* FSNBrowserCell.h
 *  
 * Copyright (C) 2004-2013 Free Software Foundation, Inc.
 *
 * Author: Enrico Sersale <enrico@imago.ro>
 * Date: March 2004
 *
 * This file is part of the GNUstep FSNode framework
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

#ifndef FSN_BROWSER_CELL_H
#define FSN_BROWSER_CELL_H

#import <Foundation/Foundation.h>
#import <AppKit/NSBrowserCell.h>
#import "FSNodeRep.h"

@class FSNode;
@class NSImage;
@class NSColor;
@class NSTextFieldCell;

@interface FSNBrowserCell : NSBrowserCell <FSNodeRep>
{
  FSNode *node;
  NSArray *selection;
  NSString *selectionTitle;
  NSString *uncutTitle;
  NSString *extInfoType;

  FSNInfoType showType;
  NSCell *infoCell;
  NSRect titleRect;
  NSRect infoRect;

  NSImage *icon;
  NSImage *selectedicon;
  NSColor *tagColor;
  int icnsize;
  float icnh;

  BOOL isLocked;
  BOOL iconSelected;
  BOOL isOpened;

  BOOL nameEdited;
  /* While a lit title is drawn: the color its text takes on the light. */
  NSColor *litTextColor;

  /* NO between -setNodeBasic: and -decorate (lazy-filled columns). */
  BOOL decorated;
  /* The column view's "Show icons" and "Show icon preview". */
  BOOL showsIcon;
  BOOL showsIconPreview;

  FSNodeRep *fsnodeRep;
}

- (void)setIcon;

/* The cell's own icon image, as last set by -setIcon/-decorate - the same
 * picture the cell draws.  Used to fly a selected cell's icon to the Trash
 * the way a drag there would look (Workspace -moveToTrash via
 * FSNBrowser's -flightSourcesForSelectedReps). */
- (NSImage *)icon;

- (NSString *)path;

- (BOOL)selectIcon;

- (BOOL)unselectIcon;

- (NSString *)cutTitle:(NSString *)title
            toFitWidth:(float)width;

- (void)setTagColor:(NSColor *)color;

- (NSColor *)tagColor;

/* Lightweight setup for lazy-filled columns: node and name only - no icon,
 * no info line, no tag color.  The column's decoration pass (visible rows
 * first) completes the cell via -decorate. */
- (void)setNodeBasic:(FSNode *)anode
        nodeInfoType:(FSNInfoType)type
        extendedType:(NSString *)exttype;

/* Complete a lazily-set-up cell: icon, Finder tag color, info line and
 * locked state.  No-op when already decorated or when no node is set. */
- (void)decorate;

- (BOOL)isDecorated;

/* Where the cell draws its name when it fills the frame in the view: past
 * its icon and above its info line. */
- (NSRect)nameRectInFrame:(NSRect)cellFrame inView:(NSView *)controlView;

/* Finder's column view options "Show icons" (without, the row shows the
 * name alone) and "Show icon preview" (an image file shows its own picture
 * rather than the icon of its type).  Both are on by default and are copied
 * from the prototype cell into new cells. */
- (void)setShowsIcon:(BOOL)flag;
- (BOOL)showsIcon;
- (void)setShowsIconPreview:(BOOL)flag;
- (BOOL)showsIconPreview;

@end


@interface FSNCellNameEditor : NSTextField
{
  FSNode *node;
  int index;
}  

- (void)setNode:(FSNode *)anode 
    stringValue:(NSString *)str
          index:(int)idx;

- (FSNode *)node;

- (int)index;

@end

#endif // FSN_BROWSER_CELL_H
