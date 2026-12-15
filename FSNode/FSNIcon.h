/* FSNIcon.h
 *  
 * Copyright (C) 2004-2022 Free Software Foundation, Inc.
 *
 * Authors: Enrico Sersale <enrico@imago.ro>
 *          Riccardo Mottola <rm@gnu.org>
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

#ifndef FSN_ICON_H
#define FSN_ICON_H

#import <Foundation/Foundation.h>
#import <AppKit/NSView.h>
#import "FSNodeRep.h"
#import "FSNIconLoader.h"
#import "FSNSpringLoader.h"
#import "FSNFunctions.h"

@class NSImage;
@class NSFont;
@class NSBezierPath;
@class NSTextField;
@class FSNode;
@class FSNTextCell;
@class FSNIconItemData;

@interface FSNIcon : NSView <FSNodeRep, FSNDecorationClient, FSNSpringFlashing>
{
  FSNode *node;
  NSArray *selection;
  NSString *selectionTitle;
  NSString *extInfoType;

  NSImage *icon;
  NSImage *selectedicon;
  NSImage *drawicon;
  /* The look a folder rested in when it started to flash before springing
     open; not retained, it is icon or selectedicon. */
  NSImage *springRestingIcon;
  int iconSize;
  NSRect icnBounds;
  NSPoint icnPoint;
  NSCellImagePosition icnPosition;

  NSRect brImgBounds;
    
  NSBezierPath *highlightPath;
  NSRect hlightRect;
  
  NSTrackingRectTag trectTag;
  
  FSNTextCell *label;
  NSRect labelRect;
  FSNTextCell *infolabel;
  NSRect infoRect;
  FSNInfoType showType;

  NSUInteger gridIndex;
  
  BOOL isSelected;
  BOOL selectable;
  BOOL suppressSelectionDrawing;
  /* Drawing the picture that travels with the pointer (-dragLookImage). */
  BOOL drawsDragLook;
  /* The label colors in force while the selection is drawn inactive (grey),
   * when the text is drawn dark; saved to put back when it is active again. */
  BOOL labelColorOverridden;
  NSColor *savedLabelColor;
  NSColor *savedInfoLabelColor;
  
  BOOL isOpened;
  
  BOOL nameEdited;
  BOOL isLeaf;
  BOOL isLocked;

  /* NO between initForNode: and -decorate (lazy icon loading). */
  BOOL decorated;
  
  NSTimeInterval editstamp;  

  BOOL dndSource;
  BOOL acceptDnd;
  BOOL slideBack;
  int dragdelay;
  BOOL isDragTarget;
  /* YES while a drag sits in this icon's frame but outside its image and
     name, i.e. on the view behind it, which then gets the drag messages. */
  BOOL dragProxied;
  /* What the drop offers, settled when the drag entered. */
  FSNDropOffer dropOffer;
  NSDragOperation negotiatedDragOp;
  BOOL onApplication;
  BOOL onSelf;
  
  NSView <FSNodeRepContainer> *container;
  
  FSNodeRep *fsnodeRep;
  
  // DS_Store label color support
  NSColor *tagColor;        // Label/tag color from DS_Store (lclr)
  BOOL labelChecked;        // YES once metadata has been probed for a label
  NSString *spotlightComment;  // Spotlight comment from DS_Store (cmmt)

  // Git change-count badge: the number drawn as a red pill in the icon's
  // top-right corner (>= 48px icons only).  -1 while pending, >=0 once known.
  NSInteger gitBadgeCount;

  // Pixel placement data
  FSNIconItemData *_placementData;

  /* Finder's "show item info" and "show icon preview" options, and the
   * label (0 none, 1-7 as in the lclr record) arrange-by-label sorts on. */
  BOOL showsItemInfo;
  BOOL showsPreview;
  NSInteger labelIndex;
  BOOL labelIndexLoaded;     // labelIndex was read (or set) for this node
  NSString *itemInfoText;
}

@property (nonatomic, retain) FSNIconItemData *placementData;

+ (NSImage *)branchImage;

- (id)initForNode:(FSNode *)anode
     nodeInfoType:(FSNInfoType)type
     extendedType:(NSString *)exttype
         iconSize:(int)isize
     iconPosition:(NSUInteger)ipos
        labelFont:(NSFont *)lfont
        textColor:(NSColor *)tcolor
        gridIndex:(NSUInteger)gindex
        dndSource:(BOOL)dndsrc
        acceptDnd:(BOOL)dndaccept
        slideBack:(BOOL)slback;

- (void)setSelectable:(BOOL)value;

- (void)setSuppressSelectionDrawing:(BOOL)flag;

/* Load the icon image for the node (deferred from init so a large
 * directory fills lazily).  No-op when already decorated. */
- (void)decorate;

/* Draws the name or the info line under the icon; a subclass can draw more
 * around them, as the Desktop does a shadow. */
- (void)drawLabelCell:(FSNTextCell *)cell inFrame:(NSRect)frame;

/* Whether the name stands on the selection's plate. */
- (BOOL)drawsSelectionPlate;

- (BOOL)isDecorated;

- (NSRect)iconBounds;

/* Where the image the icon shows right now (-iconImage, a thumbnail when one
 * is shown) is drawn, in this view's coordinates, at its own size and
 * aspect; iconBounds while there is no image yet. */
- (NSRect)iconImageRect;

/* Image and name together: what the user sees of the node, and so what a
   rubber-band selection has to touch to catch it. */
- (NSRect)nodeBounds;

/* Whether the point (in this icon's own coordinates) is on what stands for
   the node - the image, or the name beside or below it.  The padding that
   fills the rest of the frame does not. */
- (BOOL)pointIsOnNode:(NSPoint)selfPoint;

/* Show the open-folder image while a drag that has not left the icon view
   hovers this icon, so the move into the folder is announced before the
   mouse is released. */
- (void)setDropHighlighted:(BOOL)flag;

/* The picture of the icon that travels with the pointer while it is
 * dragged: the icon, and its name on the selection plate. */
- (NSImage *)dragLookImage;

/* Draws that picture into the current context, its bounds at the origin,
 * at whatever pixel density the context has. */
- (void)drawDragLook;

- (void)tile;

/* The width the label would need to draw its full (untruncated) title,
 * including the label margin.  Used by the container to give a wide label
 * a frame up to 2x the grid cell so the text is not clipped to one cell. */
- (float)labelTextWidth;

/* Item count of a folder, as Finder words the line under its name. */
+ (NSString *)itemInfoForItemCount:(NSUInteger)count;

/* Pixel size of an image, "2,560 x 1,600" with the thousands separator of the
 * language (or the given one) and the multiplication sign. */
+ (NSString *)itemInfoForPixelWidth:(NSInteger)width height:(NSInteger)height;
+ (NSString *)itemInfoForPixelWidth:(NSInteger)width
                             height:(NSInteger)height
                  groupingSeparator:(NSString *)separator;

/* Show a second line under the name with the item count of a folder, the
 * size of a file or the pixel size of an image.  An explicitly chosen info
 * type (kind, date, ...) takes the line instead.  The line is worked out when
 * the icon is decorated, because counting a folder reads it. */
- (void)setShowsItemInfo:(BOOL)flag;
- (BOOL)showsItemInfo;

/* A name under the icon too wide for one line goes on two.  Room for both
 * is kept under every icon, so the icons of a row stay level; the frame
 * the container gives the icon has to have it (see -[FSNIconsView
 * setWrapsLabels:]). */
- (void)setWrapsLabel:(BOOL)flag;
- (BOOL)wrapsLabel;

/* The rects the lines of the name take, the first on top, each as wide as
 * its text: the selection plates. */
- (NSArray *)labelLineRects;

/* Where a field showing or renaming the whole name goes: over the first
 * line of the name. */
- (NSRect)nameFieldRect;

/* The text of that line; empty while the option is off, the icon is not yet
 * decorated, or the item has nothing to report (a package). */
- (NSString *)itemInfo;

/* Whether a second line is drawn at all: an info type or the item info. */
- (BOOL)hasInfoLine;

/* Draw image files as a thumbnail of their own pixels instead of the generic
 * type icon.  Other files are not affected. */
- (void)setShowsPreview:(BOOL)flag;
- (BOOL)showsPreview;

/* The image the icon is drawn with, nil until decorated. */
- (NSImage *)iconImage;

- (void)setLabelIndex:(NSInteger)index;
- (NSInteger)labelIndex;

/* Reads the item's label again: for an icon that outlives a reload, such
 * as a disk's on the Desktop, after its label changed. */
- (void)reloadLabel;

- (int)compareAccordingToCrDate:(id)aIcon;

/* In the order of FSNCompareLabels (unlabeled items first), then by name. */
- (int)compareAccordingToLabel:(id)aIcon;

/* The localized name of the icon's label, nil without one. */
- (NSString *)labelName;

// DS_Store tag/label color support
- (void)setTagColor:(NSColor *)color;
- (NSColor *)tagColor;
- (void)setSpotlightComment:(NSString *)comment;
- (NSString *)spotlightComment;

@end


@interface FSNIcon (DraggingSource)

- (void)startExternalDragOnEvent:(NSEvent *)event
                 withMouseOffset:(NSSize)offset;

- (NSDragOperation)draggingSourceOperationMaskForLocal:(BOOL)flag;

- (void)draggedImage:(NSImage *)anImage 
	     endedAt:(NSPoint)aPoint 
	   deposited:(BOOL)flag;

@end


@interface FSNIcon (DraggingDestination)

/* Whether a drag at this point is aimed at the node this icon shows.  The
   image and the name are; the padding around them is not - there the icon
   steps aside and the view behind it handles the drag.  Override to YES
   where the whole tile stands for the node, as in the Dock. */
- (BOOL)draggingPointIsOnNode:(id <NSDraggingInfo>)sender;

- (NSDragOperation)draggingEntered:(id <NSDraggingInfo>)sender;

- (NSDragOperation)draggingUpdated:(id <NSDraggingInfo>)sender;

- (void)draggingExited:(id <NSDraggingInfo>)sender;

- (BOOL)prepareForDragOperation:(id <NSDraggingInfo>)sender;

- (BOOL)performDragOperation:(id <NSDraggingInfo>)sender;

- (void)concludeDragOperation:(id <NSDraggingInfo>)sender;

/* Carry out a drop on this icon: hand the paths to the application it stands
   for, or run the named file operation with its folder as the destination.
   Used by -concludeDragOperation: and by a drop that never left the icon
   view, which the drag machinery therefore never hears about. */
- (void)openDroppedPaths:(NSArray *)paths;

- (void)fileDroppedPaths:(NSArray *)paths operation:(NSString *)operation;

@end


@interface FSNIconNameEditor : NSTextField
{
  FSNode *node;
  NSView <FSNodeRepContainer> *container;
}  

/* A borderless, centered, not yet editable name field drawn in the
 * colors of the view it edits names in. */
- (instancetype)initWithDelegate:(id)delegate
                            font:(NSFont *)font
                 backgroundColor:(NSColor *)backColor
                       textColor:(NSColor *)textColor;

- (void)setNode:(FSNode *)anode 
    stringValue:(NSString *)str;

- (FSNode *)node;


@end

/* Hides or shows icon where it stands, with the label view that shows its
   name when it is the one selected icon (-[FSNIconsView
   setRep:hiddenForFlight:]): hidden alone, the icon would leave its name
   behind. */
void FSNIconSetHidden(FSNIcon *icon, BOOL hidden);

#endif // FSN_ICON_H
