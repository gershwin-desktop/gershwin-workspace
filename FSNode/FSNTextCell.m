/* FSNTextCell.m
 *
 * Copyright (C) 2004-2021 Free Software Foundation, Inc.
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

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import "FSNTextCell.h"
#import "FSNBitmapImage.h"
#import "FSNCutMarker.h"
#import "FSNFunctions.h"
#import "FSNMetadataProvider.h"
#import "FSNodeRep.h"

/* The room kept before the title, which a title must leave free or it is
 * shortened. */
#define LEFT_MARGIN (2.0)

@implementation FSNTextCell

- (void)dealloc
{
  RELEASE (measuredTitle);
  RELEASE (uncutTitle);
  RELEASE (fittedTitle);
  RELEASE (fittedResult);
  RELEASE (fontAttr);
  RELEASE (icon);
  RELEASE (displayIcon);
  RELEASE (tagColor);
  RELEASE (nodePath);
  RELEASE (wrappedTitle);
  RELEASE (wrappedLines);
  [super dealloc];
}

/*
 * Build an icon image with the label coloured dot composited
 * directly onto it. Because the badge is part of the image
 * pixels it can never be obscured by selection highlights
 * or any later drawing.
 */
- (void)rebuildDisplayIcon
{
  DESTROY (displayIcon);

  if (icon == nil)
    return;

  if (tagColor == nil)
    {
      displayIcon = [icon retain];
      return;
    }

  NSSize sz = [icon size];
  NSImage *canvas = FSNBeginWindowlessImage(sz);

  [icon compositeToPoint: NSZeroPoint operation: NSCompositeSourceOver];

  /* An image is drawn into unflipped, whatever view shows it later. */
  FSNDrawLabelDot(FSNLabelDotRect(NSMakeRect(0, 0, sz.width, sz.height), NO), tagColor);

  displayIcon = RETAIN (FSNEndWindowlessImage(canvas));
}

- (id)init
{
  self = [super init];

  if (self)
    {
      ASSIGN (fontAttr, [NSDictionary dictionaryWithObject: [self font]
					      forKey: NSFontAttributeName]);
      titlesize = NSMakeSize(0, 0);
      icon = nil;
      displayIcon = nil;
      dateCell = NO;
      iconTextSpacing = 8.0;
    }

  return self;
}

- (void)setIconTextSpacing:(CGFloat)spacing
{
  iconTextSpacing = spacing;
}

- (id)copyWithZone:(NSZone *)zone
{
  FSNTextCell *c = [super copyWithZone: zone];

  c->fontAttr = [fontAttr copyWithZone: zone];

  c->dateCell = dateCell;
  c->cutsAtEnd = cutsAtEnd;
  c->iconTextSpacing = iconTextSpacing;

  if (uncutTitle) {
    c->uncutTitle = [uncutTitle copyWithZone: zone];
  } else {
    c->uncutTitle = nil;
  }

  /* The copy shares the pointers without owning them. */
  c->measuredTitle = [measuredTitle retain];
  c->fittedTitle = nil;
  c->fittedResult = nil;
  c->wrapsTitle = wrapsTitle;
  c->setsNameOnPlate = setsNameOnPlate;
  c->wrappedTitle = nil;
  c->wrappedLines = nil;

  c->icon = [icon retain];
  c->displayIcon = [displayIcon retain];
  c->tagColor = [tagColor retain];
  c->nodePath = [nodePath retain];
  c->tagColorLookedUp = tagColorLookedUp;

  return c;
}

/* Measured when first needed: an icon is given its label's font before
 * its name, and a table view hands its cells their text through
 * -setObjectValue:, past -setStringValue:. */
- (NSSize)titleSize
{
  NSString *title = [self stringValue];

  if (measuredTitle == nil || [measuredTitle isEqualToString:title] == NO) {
    ASSIGN(measuredTitle, title);
    titlesize = [measuredTitle sizeWithAttributes:fontAttr];
  }
  return titlesize;
}

- (void)setFont:(NSFont *)fontObj
{
  [super setFont: fontObj];
  ASSIGN (fontAttr, [NSDictionary dictionaryWithObject: [self font]
                                                forKey: NSFontAttributeName]);
  DESTROY(measuredTitle);
  DESTROY (wrappedLines);
  DESTROY (fittedTitle);
}

- (void)setIcon:(NSImage *)icn
{
  ASSIGN (icon, icn);
  [self rebuildDisplayIcon];
}

- (NSImage *)icon
{
  return icon;
}

- (void)setTagColor:(NSColor *)color
{
  ASSIGN (tagColor, color);
  [self rebuildDisplayIcon];
}

- (NSColor *)tagColor
{
  return tagColor;
}

- (void)setNodePath:(NSString *)path
{
  /* A row's cell is reused across many draws with the same path; only a
   * real path change invalidates the "already looked up" state below. */
  if ([nodePath isEqualToString: path] == NO)
    {
      tagColorLookedUp = NO;
    }
  ASSIGN (nodePath, path);
}

- (float)uncutTitleLenght
{
  return [self titleSize].width;
}

- (void)setDateCell:(BOOL)value
{
  dateCell = value;
}

- (void)setCutsAtEnd:(BOOL)flag
{
  cutsAtEnd = flag;
}

- (BOOL)cutsAtEnd
{
  return cutsAtEnd;
}

- (void)setWrapsTitle:(BOOL)flag
{
  wrapsTitle = flag;
  DESTROY (wrappedLines);
}

- (BOOL)wrapsTitle
{
  return wrapsTitle;
}

- (void)setSetsNameOnPlate:(BOOL)flag
{
  setsNameOnPlate = flag;
}

- (BOOL)setsNameOnPlate
{
  return setsNameOnPlate;
}

- (NSArray *)titleLinesForWidth:(CGFloat)width
{
  NSString *title = [self stringValue];

  if (wrapsTitle == NO || icon != nil) {
    return [NSArray arrayWithObject:title];
  }
  /* Laying a title out measures it, and an icon view redraws its names
   * many times a second while icons are dragged; drawing takes the lines
   * kept here, laid out for the room the name has, not for its frame. */
  if (wrappedLines == nil || wrappedWidth != width || [wrappedTitle isEqualToString:title] == NO) {
    /* Most names fit on one line, which one measure of the title tells. */
    BOOL fits = ([self titleSize].width <= width - LEFT_MARGIN);

    ASSIGN(wrappedTitle, title);
    ASSIGN(wrappedLines, fits ? [NSArray arrayWithObject:title]
                              : FSNTwoLineTitle(title, fontAttr, width - LEFT_MARGIN));
    wrappedWidth = width;
  }
  return wrappedLines;
}

- (NSString *)cutTitle:(NSString *)title
            toFitWidth:(float)width
{
  if (cutsAtEnd)
    {
      return FSNEndTruncatedString (title, fontAttr, width);
    }
  return FSNMiddleTruncatedString (title, fontAttr, width);
}

/* The date text without its time: "08.10.2026 09:30" -> "08.10.2026",
 * "1/9/26 9:30 AM" -> "1/9/26", "Heute, 09:51" -> "Heute".  nil when the
 * text has no time. */
static NSString *
dateWithoutTime(NSString *title)
{
  NSMutableArray *words = [[[title componentsSeparatedByString: @" "] mutableCopy] autorelease];
  NSString *last = [words lastObject];

  if ([last length] && [last rangeOfString: @":"].location == NSNotFound
      && [words count] > 2)
    {
      /* An AM/PM marker follows the clock time. */
      [words removeLastObject];
      last = [words lastObject];
    }
  if ([words count] < 2 || [last rangeOfString: @":"].location == NSNotFound)
    {
      return nil;
    }
  [words removeLastObject];

  title = [words componentsJoinedByString: @" "];
  while ([title hasSuffix: @","])
    {
      title = [title substringToIndex: [title length] - 1];
    }
  return title;
}

/* "08.10.2026" -> "08.10.26": the four digit year of a numeric date as two. */
static NSString *
dateWithShortYear(NSString *date)
{
  NSUInteger i, n = [date length];

  for (i = 0; i + 4 <= n; i++)
    {
      NSRange r = NSMakeRange (i, 4);
      NSString *year = [date substringWithRange: r];
      BOOL digits = [[year stringByTrimmingCharactersInSet:
                       [NSCharacterSet decimalDigitCharacterSet]] length] == 0;
      BOOL edges = (i == 0 || ![[NSCharacterSet decimalDigitCharacterSet]
                                 characterIsMember: [date characterAtIndex: i - 1]])
                   && (i + 4 == n || ![[NSCharacterSet decimalDigitCharacterSet]
                                        characterIsMember: [date characterAtIndex: i + 4]]);

      if (digits && edges && i > 0)
        {
          return [date stringByReplacingCharactersInRange: r
                                               withString: [year substringFromIndex: 2]];
        }
    }
  return nil;
}

- (NSString *)cutDateTitle:(NSString *)title
                toFitWidth:(float)width
{
  NSString *candidate = dateWithoutTime (title);
  NSString *shorter;

  /* Finder drops the time before anything else of a date, then shows the
   * numeric short date; only when even that does not fit is it dotted. */
  if (candidate && [candidate sizeWithAttributes: fontAttr].width <= width)
    {
      return candidate;
    }
  if (candidate == nil)
    {
      candidate = title;
    }
  shorter = dateWithShortYear (candidate);
  if (shorter && [shorter sizeWithAttributes: fontAttr].width <= width)
    {
      return shorter;
    }
  return [self cutTitle: (shorter ? shorter : candidate) toFitWidth: width];
}

/* Each line of an icon's name at the font's measures from the top of the
 * frame: the capitals of the first FSNNameCapMargin() below it, the next
 * FSNWrappedLinePitch() lower. The text is laid out with its ascender at
 * the top of the rect it is drawn in. */
- (void)drawNameLines:(NSArray *)lines inFrame:(NSRect)cellFrame inView:(NSView *)controlView
{
  NSFont *font = [self font];
  NSMutableParagraphStyle *style = [[NSMutableParagraphStyle new] autorelease];
  NSDictionary *attrs;
  CGFloat lineh = ceil([font ascender] - [font descender]);
  CGFloat capsTop = FSNNameCapMargin(font) - ceil([font ascender] - [font capHeight]);
  CGFloat pitch = FSNWrappedLinePitch(font);
  BOOL flipped = [controlView isFlipped];
  NSUInteger i;

  [style setAlignment:[self alignment]];
  [style setLineBreakMode:NSLineBreakByClipping];
  attrs = [NSDictionary dictionaryWithObjectsAndKeys:font, NSFontAttributeName,
                                                     [self textColor], NSForegroundColorAttributeName,
                                                     style, NSParagraphStyleAttributeName, nil];
  for (i = 0; i < [lines count]; i++) {
    CGFloat down = capsTop + i * pitch;
    NSRect r = NSMakeRect(NSMinX(cellFrame), 0, NSWidth(cellFrame), lineh);

    r.origin.y = flipped ? NSMinY(cellFrame) + down : NSMaxY(cellFrame) - down - lineh;
    [[lines objectAtIndex:i] drawInRect:r withAttributes:attrs];
  }
}

/* The title shortened to fit the width, or nil when it fits; kept for the
 * title, width and font it was made for. */
- (NSString *)fittedTitleForWidth:(CGFloat)textlength
{
  NSSize size;

  ASSIGN (uncutTitle, [self stringValue]);
  size = [self titleSize];

  /* Measuring and shortening a title lays out its text several times over,
   * and an icon view redraws its labels many times a second while icons are
   * dragged across it.  The outcome only changes with the title, the width
   * or the font. */
  if (fittedTitle == nil || fittedWidth != textlength
      || [fittedTitle isEqualToString: uncutTitle] == NO)
    {
      NSString *fitted = nil;

      if (size.width > textlength) {
        if (dateCell)
          fitted = [self cutDateTitle:uncutTitle toFitWidth:textlength];
        else
          fitted = [self cutTitle:uncutTitle toFitWidth:textlength];
      }
      ASSIGN (fittedTitle, uncutTitle);
      ASSIGN (fittedResult, fitted);
      fittedWidth = textlength;
    }
  return fittedResult;
}

- (void)drawInteriorWithFrame:(NSRect)cellFrame
                       inView:(NSView *)controlView
{
  NSRect title_rect = cellFrame;
  CGFloat textlength;
  NSString *cutTitle;
  NSSize size;

  if (setsNameOnPlate && icon == nil) {
    /* The lines the owner laid the title out in, for the width its name
     * may take; the frame it is drawn in is only as wide as the widest
     * line. */
    NSArray *lines = wrapsTitle ? wrappedLines : nil;

    if (wrapsTitle
        && (lines == nil || [wrappedTitle isEqualToString:[self stringValue]] == NO)) {
      lines = [self titleLinesForWidth:cellFrame.size.width];
    }
    if ([lines count] != 2) {
      cutTitle = [self fittedTitleForWidth:cellFrame.size.width - LEFT_MARGIN];
      lines = [NSArray arrayWithObject:(cutTitle != nil) ? cutTitle : [self stringValue]];
    }
    [self drawNameLines:lines inFrame:cellFrame inView:controlView];
    return;
  }

  textlength = title_rect.size.width - LEFT_MARGIN;
  if (icon)
    textlength -= ([icon size].width + iconTextSpacing);

  [self fittedTitleForWidth:textlength];
  size = [self titleSize];

  /* Straight to NSCell: the title size kept here is that of the whole
   * title, and measuring the shortened one only to throw it away is what
   * this avoids. */
  cutTitle = fittedResult;
  if (cutTitle)
    [super setStringValue: cutTitle];

  title_rect.size.height = size.height;
  title_rect.origin.y += ((cellFrame.size.height - size.height) / 2.0);

  if (icon == nil) {
    [super drawInteriorWithFrame: title_rect inView: controlView];
  } else {
    NSRect icon_rect;

    /* The open animation starts from the same rect (FSNListView). */
    icon_rect = FSNIconRectInCellFrame(cellFrame, [icon size]);
    if ([controlView isFlipped]) {
      icon_rect.origin.y += icon_rect.size.height;
    }

    title_rect.origin.x += (icon_rect.size.width + iconTextSpacing);
    title_rect.size.width -= (icon_rect.size.width + iconTextSpacing);
    title_rect = NSIntegralRect(title_rect);

    [super drawInteriorWithFrame: title_rect inView: controlView];

    /* Lazily load tag colour from the metadata provider, but only once per
     * nodePath: "no label" (the common case) must not be re-queried on
     * every redraw of the same row. */
    if (tagColor == nil && nodePath != nil && tagColorLookedUp == NO)
      {
        NSColor *color = [[[FSNodeRep sharedInstance] metadataProvider]
                           labelColorForPath: nodePath];
        tagColorLookedUp = YES;
        if (color)
          [self setTagColor: color];
      }

    /* Draw the (possibly badged) icon. If a label is set the icon
     * already has the badge baked into its pixels. */
    if ([FSNCutMarker isPathCut: nodePath]) {
      [displayIcon dissolveToPoint: icon_rect.origin fraction: 0.5];
    } else {
      [displayIcon compositeToPoint: icon_rect.origin
			  operation: NSCompositeSourceOver];
    }
  }

  /* we reset the title to the orginal string */
  if (cutTitle)
    [super setStringValue: uncutTitle];
}

/* The width that draws the whole title uncut: what
 * -drawInteriorWithFrame:inView: takes from the frame before it decides to
 * shorten the title, as a table fitting a column to its cells asks for it. */
- (NSSize)cellSize
{
  NSSize size = [super cellSize];
  CGFloat title = [[self stringValue] sizeWithAttributes: fontAttr].width + LEFT_MARGIN;

  size.width = MAX(size.width, title);
  if (icon)
    {
      size.width += [icon size].width + iconTextSpacing;
    }
  return size;
}

- (BOOL)startTrackingAt:(NSPoint)startPoint inView:(NSView *)controlView
{
  return NO;
}

@end
