/* FSNTextCell.h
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

#ifndef FSN_TEXT_CELL_H
#define FSN_TEXT_CELL_H

#import <Foundation/Foundation.h>
#import <AppKit/NSTextFieldCell.h>
#import "FSNodeRep.h"

@class NSImage;
@class NSColor;

@interface FSNTextCell : NSTextFieldCell
{
  NSDictionary *fontAttr;
  NSSize titlesize;
  /* The title titlesize was measured for; nil until it is needed. */
  NSString *measuredTitle;
  BOOL dateCell;
  /* Shortened at the end, not in the middle as a name is. */
  BOOL cutsAtEnd;
  NSString *uncutTitle;
  /* The title and width a label was last shortened for, with the result:
   * nil when the title fitted. */
  NSString *fittedTitle;
  CGFloat fittedWidth;
  NSString *fittedResult;
  NSImage *icon;
  NSImage *displayIcon;   /* icon with tagColor badge composited on */
  NSColor *tagColor;
  NSString *nodePath;
  /* Whether the label colour for nodePath has already been fetched from
   * the metadata provider, so "no label" is not retried on every draw. */
  BOOL tagColorLookedUp;
  /* From the icon's left edge plus 2 to the title, so 8 leaves 6 points
   * between icon and title. */
  CGFloat iconTextSpacing;
  /* A name under an icon goes on two lines when it is too wide for one;
   * the lines last laid out, for the title and width they were for. */
  BOOL wrapsTitle;
  /* The name of an icon, set on its plate: see -setSetsNameOnPlate:. */
  BOOL setsNameOnPlate;
  NSString *wrappedTitle;
  CGFloat wrappedWidth;
  NSArray *wrappedLines;
}

- (void)setIcon:(NSImage *)icn;

- (NSImage *)icon;

- (void)setTagColor:(NSColor *)color;

- (NSColor *)tagColor;

- (void)setNodePath:(NSString *)path;

/* Space from the icon to the title; see iconTextSpacing. */
- (void)setIconTextSpacing:(CGFloat)spacing;

- (float)uncutTitleLenght;

- (void)setDateCell:(BOOL)value;

/* Text other than a name, such as a kind or a comment, reads from its
 * start, so it is shortened at the end. */
- (void)setCutsAtEnd:(BOOL)flag;
- (BOOL)cutsAtEnd;

- (NSString *)cutTitle:(NSString *)title 
            toFitWidth:(float)width;

/* A title too wide for its frame is drawn on two lines, as
 * FSNTwoLineTitle() lays it out, rather than shortened on one; only a cell
 * without an icon that sets its name on a plate wraps. */
- (void)setWrapsTitle:(BOOL)flag;
- (BOOL)wrapsTitle;

/* The name of an icon: its lines are set from the top of the frame by the
 * font's own measures, FSNNameCapMargin() above the capitals and
 * FSNWrappedLinePitch() apart, so they sit centered on the plates the icon
 * draws behind them (FSNNamePlateRect()) whatever the theme does with the
 * text of other cells. Only a cell without an icon does. */
- (void)setSetsNameOnPlate:(BOOL)flag;
- (BOOL)setsNameOnPlate;

/* The lines the title is drawn on in a frame of the given width: one, or
 * two when the cell wraps and the title does not fit. */
- (NSArray *)titleLinesForWidth:(CGFloat)width;

- (NSString *)cutDateTitle:(NSString *)title 
                toFitWidth:(float)width;

@end

#endif // FSN_TEXT_CELL_H
