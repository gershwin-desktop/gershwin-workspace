/* FSNIcon.m
 *
 * Copyright (C) 2004-2024 Free Software Foundation, Inc.
 *
 * Authors: Enrico Sersale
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

#include <math.h>

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import <GNUstepBase/GNUstep.h>

#import "FSNIcon.h"
#import "FSNTextCell.h"
#import "FSNode.h"
#import "FSNFunctions.h"
#import "FSNIconDragSession.h"
#import "FSNMetadataProvider.h"
#import "FSNLocationFile.h"
#import "FSNIconPreview.h"
#import "FSNArrangement.h"
#import "FSNIconPlacement.h"
#import "FSNIconsView.h"
#import "FSNRenamePolicy.h"
#import "FSNRenameController.h"

/* Private extension for FSNIcon */
@interface FSNIcon (Private)
- (void)loadLabelColorFromMetadata;
@end

/* Forward declaration for batch repositioning called on container (FSNIconsView) */
@interface NSView (FSNIconContainerMethods)
- (void)batchRepositionIcons:(NSArray *)icons toCenterPoints:(NSArray *)points;
- (void)duplicateIcons:(NSArray *)icons toCenterPoints:(NSArray *)points;
- (BOOL)foreignWindowIsUnderPointer;
@end

/* Forward declaration to expose class methods used for ISO drop handling */
@interface ISOWriteHandler : NSObject
+ (BOOL)canHandleISODrop:(NSString *)path ontoNode:(FSNode *)node;
+ (BOOL)handleISODrop:(NSString *)path ontoNode:(FSNode *)node;
/* Return nil if the drop is valid and will be handled, otherwise an explanatory
   message describing why the ISO drop would be rejected. */
+ (NSString *)validationMessageForISODrop:(NSString *)path ontoNode:(FSNode *)node;
@end

#define BRANCH_SIZE 7
#define ARROW_ORIGIN_X (BRANCH_SIZE + 4)

#define DOUBLE_CLICK_LIMIT  300
#define EDIT_CLICK_LIMIT   1000

/* we redefine the dockstyle to read the preferences without including Dock.h" */
typedef enum DockStyle
{
  DockStyleClassic = 0,
  DockStyleModern = 1
} DockStyle;

static id <DesktopApplication> desktopApp = nil;

static NSImage *branchImage;

/* The file operation a negotiated drag operation stands for. */
static NSString *FSNOperationForDragMask(NSDragOperation op)
{
  switch (op)
    {
      case NSDragOperationMove:
	return NSWorkspaceMoveOperation;
      case NSDragOperationLink:
	return FSNLinkDropOperation();
      case NSDragOperationCopy:
      default:
	return NSWorkspaceCopyOperation;
    }
}

/* The rect grown to whole pixels of its window, whose base coordinates are
 * device pixels.  At a fractional scale factor a rect's edge can fall inside
 * a pixel, and a redraw clipped there blends that pixel row half old, half
 * new: a line is left across whatever the edge cut through. */
static NSRect FSNPixelAlignedRect(NSView *view, NSRect r)
{
  NSRect w = NSIntegralRect([view convertRect: r toView: nil]);

  return [view convertRect: w fromView: nil];
}

/* Redraws part of an icon view right away.  A moving icon has to show up
 * under the pointer before the next mouse-moved event is read, and the drag
 * loop does not return to the run loop that would otherwise redraw it. */
static void FSNRedrawContainerRect(NSView *container, NSRect dirty)
{
  if (container == nil || NSIsEmptyRect(dirty))
    return;

  [container setNeedsDisplayInRect: FSNPixelAlignedRect(container, dirty)];
  [container displayIfNeeded];
}

/* Asking the window server what lies under the pointer costs several
 * synchronous round trips, and motion arrives far faster than that: asking
 * for every event alone makes a drag stutter.  Ten times a second is soon
 * enough to notice the pointer reaching another application's window, and in
 * between the last answer stands.  The answer is dropped when a drag starts
 * so that no gesture begins on one left over from the previous one. */
static NSTimeInterval foreignCheckTime = 0.0;
static BOOL foreignCheckAnswer = NO;

/* Following the pointer faster than the screen refreshes shows nothing more,
 * and a mouse reports its position up to a thousand times a second: looking
 * up what lies under every report kept a drag from keeping up. */
static const NSTimeInterval FSNMoveFrameInterval = 1.0 / 60.0;

static void FSNForgetForeignWindowAnswer(void)
{
  foreignCheckTime = 0.0;
  foreignCheckAnswer = NO;
}

@implementation FSNIcon

@synthesize placementData = _placementData;

- (void)dealloc
{
  /* Drop pending loader items referencing self before anything else. */
  [[FSNIconLoader sharedLoader] cancelClient: self];

  if (trectTag != -1)
    {
      [self removeTrackingRect: trectTag];
    }
  /* Stop watching BEFORE releasing node: stopWatchingCurrentNode reads it
   * to find what to stop watching. */
  [self stopWatchingCurrentNode];
  RELEASE (node);
  RELEASE (selection);
  RELEASE (selectionTitle);
  RELEASE (extInfoType);
  RELEASE (icon);
  RELEASE (selectedicon);
  RELEASE (highlightPath);
  RELEASE (label);
  RELEASE (infolabel);
  RELEASE (labelFrameColor);
  RELEASE (tagColor);
  RELEASE (savedLabelColor);
  RELEASE (savedInfoLabelColor);
  RELEASE (spotlightComment);
  RELEASE (itemInfoText);
  RELEASE (_placementData);
  [super dealloc];
}

+ (void)initialize
{
  static BOOL initialized = NO;

  if (initialized == NO)
    {
      if (desktopApp == nil)
        {
          NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
          NSString *appName = [defaults stringForKey: @"DesktopApplicationName"];
          NSString *selName = [defaults stringForKey: @"DesktopApplicationSelName"];

          if (appName && selName)
            {
              Class desktopAppClass = [[NSBundle mainBundle] classNamed: appName];
              SEL sel = NSSelectorFromString(selName);
              desktopApp = [desktopAppClass performSelector: sel];
            }
        }

      branchImage = [NSBrowserCell branchImage];
      initialized = YES;
    }
}

+ (NSImage *)branchImage
{
  return branchImage;
}

- (NSString*) description
{
  NSString *s;

  s = [super description];
  s = [s stringByAppendingString:@" {"];
  s = [s stringByAppendingString:[node path]];
  if ([node isMountPoint])
    s = [s stringByAppendingString:@" isMountPoint "];
  if (_placementData)
    s = [s stringByAppendingString: [NSString stringWithFormat:@" mode:%lu iloc:(%.0f,%.0f)",
                (unsigned long)_placementData.placementMode,
                _placementData.ilocPosition.x,
                _placementData.ilocPosition.y]];
  s = [s stringByAppendingString:@" }"];
  return s;
}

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
        slideBack:(BOOL)slback
{
  self = [super init];

  if (self)
    {
      NSFontManager *fmanager = [NSFontManager sharedFontManager];
      NSFont *infoFont;
      NSRect r = NSZeroRect;
      NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];

      fsnodeRep = [FSNodeRep sharedInstance];

      /* On by default: Finder's own default, and what the thumbnails the
       * user already has were showing before the option existed. */
      showsPreview = YES;

      iconSize = isize;
      icnBounds = NSMakeRect(0, 0, iconSize, iconSize);
      icnPoint = NSZeroPoint;
      brImgBounds = NSMakeRect(0, 0, BRANCH_SIZE, BRANCH_SIZE);

      ASSIGN (node, anode);
      selection = nil;
      selectionTitle = nil;

      /* The icon image loads later via -decorate (FSNIconLoader): a large
       * directory must not pay the icon pipeline per icon at fill time. */
      icon = nil;
      drawicon = nil;
      decorated = NO;
      selectedicon = nil;

      [self updateBadgeCount];
      [self startWatchingCurrentNode];

      /* Initialize placement data */
      _placementData = [[FSNIconItemData alloc] init];
      [_placementData setFilename: [anode name]];

      /* The label is read when the icon is decorated: a folder makes all
       * its icons at once, and each label is a metadata read. */

      dndSource = dndsrc;
      acceptDnd = dndaccept;
      slideBack = slback;

      selectable = YES;
      isLeaf = YES;

      hlightRect = NSZeroRect;
      hlightRect.size.width = iconSize + 6;
      hlightRect.size.height = hlightRect.size.width;
      hlightRect = NSIntegralRect(hlightRect);
      ASSIGN (highlightPath, [fsnodeRep highlightPathOfSize: hlightRect.size]);

      label = [FSNTextCell new];
      [label setFont: lfont];
      [label setTextColor: tcolor];

      infoFont = [fmanager convertFont: lfont
				toSize: ([lfont pointSize] - 2)];
      infoFont = [fmanager convertFont: infoFont
			   toHaveTrait: NSItalicFontMask];

      infolabel = [FSNTextCell new];
      [infolabel setFont: infoFont];
      [infolabel setTextColor: tcolor];

      if (exttype)
	{
	  [self setExtendedShowType: exttype];
	}
      else
	{
	  [self setNodeInfoShowType: type];
	}

      labelRect = NSZeroRect;
      labelRect.size.width = [label uncutTitleLenght] + [fsnodeRep labelMargin];
      labelRect.size.height = [fsnodeRep heightOfFont: [label font]];
      labelRect = NSIntegralRect(labelRect);

      infoRect = NSZeroRect;
      if ([self hasInfoLine] && [[infolabel stringValue] length])
	{
	  infoRect.size.width = [infolabel uncutTitleLenght] + [fsnodeRep labelMargin];
	}
      else
	{
	  infoRect.size.width = labelRect.size.width;
	}
      infoRect.size.height = [fsnodeRep heightOfFont: [infolabel font]];
      infoRect = NSIntegralRect(infoRect);

      icnPosition = ipos;
      gridIndex = gindex;

      if (icnPosition == NSImageLeft)
	{
	  [label setAlignment: NSLeftTextAlignment];
	  [infolabel setAlignment: NSLeftTextAlignment];

	  r.size.width = hlightRect.size.width + labelRect.size.width;
	  r.size.height = hlightRect.size.height;

	  if ([self hasInfoLine])
	    {
	      float lbsh = labelRect.size.height + infoRect.size.height;

	      if (lbsh > hlightRect.size.height)
		{
		  r.size.height = lbsh;
		}
	    }

	}
      else if (icnPosition == NSImageAbove)
	{
	  [label setAlignment: NSCenterTextAlignment];
	  [infolabel setAlignment: NSCenterTextAlignment];

	  if (labelRect.size.width > hlightRect.size.width)
	    {
	      r.size.width = labelRect.size.width;
	    }
	  else
	    {
	      r.size.width = hlightRect.size.width;
	    }

	  r.size.height = labelRect.size.height + hlightRect.size.height;

	  if ([self hasInfoLine])
	    {
	      r.size.height += infoRect.size.height;
	    }

	  // Add space for lblmargin/2 bottom padding + 1px gap + 1px top safety
	  r.size.height += [fsnodeRep labelMargin] / 2 + 2;
	}
      else if (icnPosition == NSImageOnly)
	{
	  r.size.width = hlightRect.size.width;
	  r.size.height = hlightRect.size.height;
	}
      else
	{
	  r.size = icnBounds.size;
	}

      trectTag = -1;
      [self setFrame: NSIntegralRect(r)];

      if (acceptDnd)
	{
	  NSArray *pbTypes = [NSArray arrayWithObjects: NSFilenamesPboardType,
				      @"GWRemoteFilenamesPboardType",
				      NSURLPboardType,
				      NSStringPboardType,
				      nil];
	  [self registerForDraggedTypes: pbTypes];
	}

      isLocked = [node isLocked];

      /* Set tooltip to well-known directory description if applicable.
         Must happen after setFrame: so the tooltip tracking rect has valid bounds. */
      if (node)
        {
          NSString *desc = GSDirectoryDescriptionForPath([node path]);
          if (desc)
            {
              [self setToolTip: desc];
            }
        }

      container = nil;

      isSelected = NO;
      isOpened = NO;
      nameEdited = NO;
      editstamp = 0.0;

      dragdelay = 0;
      isDragTarget = NO;
      onSelf = NO;

      labelFrameColor = [NSColor controlColor];
      if ([[defaults objectForKey: @"dockstyle"] intValue] == DockStyleModern)
	{
	  labelFrameColor = [labelFrameColor colorUsingColorSpaceName:NSCalibratedRGBColorSpace];
	  labelFrameColor = [labelFrameColor colorWithAlphaComponent:0.5];
	}
      [labelFrameColor retain];

      drawLabelBackground = NO;

      /* The icon image loads through the FSNIconLoader instead of here, so
       * a large directory fills without the per-icon pipeline.  Icons
       * created outside a decorated container (desktop, shelf, dock,
       * path components) are covered by this self-enqueue; containers that
       * schedule decoration themselves just promote or dedup against it. */
      [[FSNIconLoader sharedLoader] enqueueNode: anode
                                         client: self
                                         urgent: NO];
    }

  return self;
}

- (void)setSelectable:(BOOL)value
{
  if ((icnPosition == NSImageOnly) && (selectable != value))
    {
      selectable = value;
      [self tile];
    }
}

- (void)setSuppressSelectionDrawing:(BOOL)flag
{
  if (suppressSelectionDrawing != flag)
    {
      suppressSelectionDrawing = flag;
      [self setNeedsDisplay: YES];
    }
}

- (NSRect)iconBounds
{
  return icnBounds;
}

- (NSRect)iconImageRect
{
  NSSize sz;

  if (icon == nil)
    {
      return icnBounds;
    }
  /* -drawRect: centers the image in the highlight, and icnBounds is
     centered there too, so centering in icnBounds lands on the same pixels
     whether the view is flipped or not. */
  sz = [icon size];
  return NSMakeRect (NSMidX (icnBounds) - sz.width / 2,
                     NSMidY (icnBounds) - sz.height / 2,
                     sz.width, sz.height);
}

- (NSRect)nodeBounds
{
  if (icnPosition == NSImageOnly)
    return icnBounds;

  return NSUnionRect(icnBounds, labelRect);
}

- (float)labelTextWidth
{
  return [label uncutTitleLenght] + [fsnodeRep labelMargin];
}

- (void)tile
{
  NSRect frameRect = [self bounds];
  NSSize sz = [icon size];
  int lblmargin = [fsnodeRep labelMargin];
  BOOL hasinfo = ([[infolabel stringValue] length] > 0);

  if (icnPosition == NSImageAbove)
    {
      float hlx, hly;

      CGFloat room = [self labelRoom];
      NSArray *lines = [label titleLinesForWidth: room];
      CGFloat lineh = [self labelLineHeight];
      /* With room for two lines kept under every icon, a name on one line
       * sits as high as one on two would. */
      CGFloat pitch = FSNWrappedLinePitch ([label font]);
      CGFloat spare = ([label wrapsTitle] && [lines count] == 1) ? pitch : 0;

      labelRect.size.width = [label uncutTitleLenght] + lblmargin;
      if ([lines count] == 2)
        {
          labelRect.size.width = [self widestLabelLine: lines] + lblmargin;
          labelRect.size.height = lineh + pitch;
        }
      else if ([label wrapsTitle])
        {
          labelRect.size.height = lineh;
        }

      if (labelRect.size.width > room)
	{
	  labelRect.size.width = room;
	}
      labelRect.origin.x = (frameRect.size.width - labelRect.size.width) / 2;

      if ([self hasInfoLine])
	{
	  if (hasinfo)
	    {
	      infoRect.size.width = [infolabel uncutTitleLenght] + lblmargin;
	    }
	  else
	    {
	      infoRect.size.width = labelRect.size.width;
	    }

	  if (infoRect.size.width >= frameRect.size.width)
	    {
	      infoRect.size.width = frameRect.size.width;
	      infoRect.origin.x = 0;
	    }
	  else
	    {
	      infoRect.origin.x = (frameRect.size.width - infoRect.size.width) / 2;
	    }
	}

      if (![self hasInfoLine])
	{
	  labelRect.origin.y = spare;
	  labelRect.origin.y += lblmargin / 2;
	  labelRect = NSIntegralRect(labelRect);
	  infoRect = labelRect;
	}
      else
	{
	  infoRect.origin.y = spare;
	  infoRect.origin.y += lblmargin / 2;
	  infoRect = NSIntegralRect(infoRect);

	  labelRect.origin.y = infoRect.origin.y + infoRect.size.height;
	  labelRect = NSIntegralRect(labelRect);
	}

      hlx = myrintf((frameRect.size.width - hlightRect.size.width) / 2);
      // Position hlightRect so its bottom edge is 1px above the top of the label
      hly = myrintf(labelRect.origin.y + labelRect.size.height + 1);

      if ((hlightRect.origin.x != hlx) || (hlightRect.origin.y != hly))
	{
	  NSAffineTransform *transform = [NSAffineTransform transform];

	  [transform translateXBy: hlx - hlightRect.origin.x
			      yBy: hly - hlightRect.origin.y];

	  [highlightPath transformUsingAffineTransform: transform];

	  hlightRect.origin.x = hlx;
	  hlightRect.origin.y = hly;
	}

      icnBounds.origin.x = hlightRect.origin.x + ((hlightRect.size.width - iconSize) / 2);
      icnBounds.origin.y = hlightRect.origin.y + ((hlightRect.size.height - iconSize) / 2);
      icnBounds = NSIntegralRect(icnBounds);

      icnPoint.x = myrintf(hlightRect.origin.x + ((hlightRect.size.width - sz.width) / 2));
      icnPoint.y = myrintf(hlightRect.origin.y + ((hlightRect.size.height - sz.height) / 2));

    }
  else if (icnPosition == NSImageLeft)
    {
      float icnspacew = hlightRect.size.width;
      float hryorigin = 0;

      if (isLeaf == NO)
	{
	  icnspacew += BRANCH_SIZE;
	}

      labelRect.size.width = myrintf([label uncutTitleLenght] + lblmargin);

      if (labelRect.size.width >= (frameRect.size.width - icnspacew))
	{
	  labelRect.size.width = (frameRect.size.width - icnspacew);
	}

      if ([self hasInfoLine])
	{
	  if (hasinfo)
	    {
	      infoRect.size.width = [infolabel uncutTitleLenght] + lblmargin;
	    }
	  else
	    {
	      infoRect.size.width = labelRect.size.width;
	    }

	  if (infoRect.size.width >= (frameRect.size.width - icnspacew))
	    {
	      infoRect.size.width = (frameRect.size.width - icnspacew);
	    }
	}
      else
	{
	  infoRect.size.width = labelRect.size.width;
	}

      infoRect = NSIntegralRect(infoRect);

      if ([self hasInfoLine])
	{
	  float lbsh = labelRect.size.height + infoRect.size.height;

	  if (lbsh > hlightRect.size.height)
	    {
	      hryorigin = myrintf((lbsh - hlightRect.size.height) / 2);
	    }
	}

      if ((hlightRect.origin.x != 0) || (hlightRect.origin.y != hryorigin))
	{
	  NSAffineTransform *transform = [NSAffineTransform transform];

	  [transform translateXBy: 0 - hlightRect.origin.x
			      yBy: hryorigin - hlightRect.origin.y];

	  [highlightPath transformUsingAffineTransform: transform];

	  hlightRect.origin.x = 0;
	  hlightRect.origin.y = hryorigin;
	}

      icnBounds.origin.x = (hlightRect.size.width - iconSize) / 2;
      icnBounds.origin.y = hlightRect.origin.y + ((hlightRect.size.height - iconSize) / 2);
      icnBounds = NSIntegralRect(icnBounds);

      icnPoint.x = myrintf((hlightRect.size.width - sz.width) / 2);
      icnPoint.y = myrintf(hlightRect.origin.y + ((hlightRect.size.height - sz.height) / 2));

      labelRect.origin.x = hlightRect.size.width;
      infoRect.origin.x = hlightRect.size.width;

      if ([self hasInfoLine])
	{
	  float lbsh = labelRect.size.height + infoRect.size.height;

	  infoRect.origin.y = 0;

	  if (hasinfo){
	    if (hlightRect.size.height > lbsh) {
	      infoRect.origin.y = (hlightRect.size.height - lbsh) / 2;
	    }

	    labelRect.origin.y = infoRect.origin.y + infoRect.size.height;
	  }
	  else
	    {
	      if (hlightRect.size.height > lbsh)
		{
		  labelRect.origin.y = (hlightRect.size.height - labelRect.size.height) / 2;
		}
	      else
		{
		  labelRect.origin.y = (lbsh - labelRect.size.height) / 2;
		}
	    }

	}
      else
	{
	  labelRect.origin.y = (hlightRect.size.height - labelRect.size.height) / 2;
	}

      infoRect = NSIntegralRect(infoRect);
      labelRect = NSIntegralRect(labelRect);

    }
  else if (icnPosition == NSImageOnly)
    {
      if (selectable)
	{
	  float hlx = myrintf((frameRect.size.width - hlightRect.size.width) / 2);
	  float hly = myrintf((frameRect.size.height - hlightRect.size.height) / 2);

	  if ((hlightRect.origin.x != hlx) || (hlightRect.origin.y != hly))
	    {
	      NSAffineTransform *transform = [NSAffineTransform transform];

	      [transform translateXBy: hlx - hlightRect.origin.x
				  yBy: hly - hlightRect.origin.y];

	      [highlightPath transformUsingAffineTransform: transform];

	      hlightRect.origin.x = hlx;
	      hlightRect.origin.y = hly;
	    }
	}

      icnBounds.origin.x = (frameRect.size.width - iconSize) / 2;
      icnBounds.origin.y = (frameRect.size.height - iconSize) / 2;
      icnBounds = NSIntegralRect(icnBounds);

      icnPoint.x = myrintf((frameRect.size.width - sz.width) / 2);
      icnPoint.y = myrintf((frameRect.size.height - sz.height) / 2);
    }

  brImgBounds.origin.x = frameRect.size.width - ARROW_ORIGIN_X;
  brImgBounds.origin.y = myrintf(icnBounds.origin.y + (icnBounds.size.height / 2) - (BRANCH_SIZE / 2));
  brImgBounds = NSIntegralRect(brImgBounds);

  if ([self window])
    {
      if (trectTag != -1)
	{
	  [self removeTrackingRect: trectTag];
	}

      trectTag = [self addTrackingRect: icnBounds
				 owner: self
			      userData: nil
			  assumeInside: NO];
    }

  [self setNeedsDisplay: YES];
}

#pragma mark - Item info, preview and label index

/* Decoding an image on the main thread to draw its thumbnail is the price of
 * the preview; above this size the generic icon is cheaper than the wait. */
static const unsigned long long FSNPreviewMaxFileSize = 4ULL * 1000 * 1000;

/* The framework's own strings, not the application's: the application
 * cannot be expected to translate what FSNode puts under an icon. */
#define itemInfoString(key, comment) \
  NSLocalizedStringFromTableInBundle(key, nil, [NSBundle bundleForClass: [FSNode class]], comment)

+ (NSString *)itemInfoForItemCount:(NSUInteger)count
{
  if (count == 0)
    return itemInfoString(@"Zero items", @"Item info under an empty folder");
  return (count == 1)
    ? itemInfoString(@"1 item", @"Item info under a folder with one entry")
    : [NSString stringWithFormat:
         itemInfoString(@"%lu items", @"Item info under a folder"),
         (unsigned long)count];
}

+ (NSString *)itemInfoForPixelWidth:(NSInteger)width height:(NSInteger)height
{
  return [self itemInfoForPixelWidth: width height: height groupingSeparator: nil];
}

+ (NSString *)itemInfoForPixelWidth:(NSInteger)width
                             height:(NSInteger)height
                  groupingSeparator:(NSString *)separator
{
  return [NSString stringWithFormat: itemInfoString(@"%@ x %@", @"Item info under an image: width and height in pixels"),
                   FSNGroupedInteger (width, separator),
                   FSNGroupedInteger (height, separator)];
}

- (BOOL)hasInfoLine
{
  return (showType != FSNInfoNameType) || showsItemInfo;
}

- (BOOL)showsItemInfo
{
  return showsItemInfo;
}

- (NSString *)itemInfo
{
  return (showsItemInfo && itemInfoText) ? itemInfoText : @"";
}

/* Folders are counted without the entries Finder hides. */
- (NSUInteger)visibleEntryCountOfPath:(NSString *)path
{
  NSArray *names = [[NSFileManager defaultManager]
                     directoryContentsAtPath: path];
  NSUInteger n = 0;
  NSUInteger i;

  for (i = 0; i < [names count]; i++)
    {
      if ([[names objectAtIndex: i] hasPrefix: @"."] == NO)
        n++;
    }
  return n;
}

- (BOOL)isPlainImageFile
{
  return (selection == nil && [FSNIconPreview isPlainImageNode: node]);
}

- (NSString *)computeItemInfo
{
  if (node == nil || selection != nil)
    return @"";

  if ([node isDirectory])
    {
      /* A package is one item to the user; counting what is inside it
       * would tell them nothing about it. */
      if ([node isPackage] || [node isApplication] || [node isMountPoint])
        return @"";
      return [FSNIcon itemInfoForItemCount:
                        [self visibleEntryCountOfPath: [node path]]];
    }

  if ([self isPlainImageFile] && [node fileSize] <= FSNPreviewMaxFileSize)
    {
      NSImageRep *rep = [NSImageRep imageRepWithContentsOfFile: [node path]];

      if (rep != nil && [rep pixelsWide] > 0 && [rep pixelsHigh] > 0)
        return [FSNIcon itemInfoForPixelWidth: [rep pixelsWide]
                                       height: [rep pixelsHigh]];
    }

  /* Finder says nothing about plain files and applications. */
  return @"";
}

/* Re-run the info type switch so the line shows the new text and the
 * label rects follow. */
- (void)refreshInfoLine
{
  if (extInfoType)
    {
      [self setExtendedShowType: extInfoType];
    }
  else
    {
      [self setNodeInfoShowType: showType];
    }
  [self setFont: [label font]];
}

- (void)setShowsItemInfo:(BOOL)flag
{
  if (showsItemInfo == flag)
    return;

  showsItemInfo = flag;
  /* Counting a folder reads it, so the text waits for -decorate. */
  ASSIGN (itemInfoText, (flag && decorated) ? [self computeItemInfo] : nil);
  [self refreshInfoLine];
}

- (void)setWrapsLabel:(BOOL)flag
{
  if ([label wrapsTitle] == flag) {
    return;
  }
  [label setWrapsTitle:flag];
  labelRect.size.height = [self labelLineHeight];
  [self tile];
  [self setNeedsDisplay:YES];
}

- (BOOL)wrapsLabel
{
  return [label wrapsTitle];
}

/* As the container sizes a line of the name in its grid. */
- (CGFloat)labelLineHeight
{
  return ceil([fsnodeRep heightOfFont:[label font]]);
}

/* The width the name may take: the icon's, less the room its selection
 * plate leaves on either side of the text, which would otherwise be cut
 * off at the icon's edges for a name as wide as the icon. */
- (CGFloat)labelRoom
{
  return NSWidth([self bounds]) - 2 * FSNNamePlatePadding([self labelLineHeight]);
}

- (CGFloat)widthOfLabelLine:(NSString *)line
{
  NSDictionary *attrs = [NSDictionary dictionaryWithObject:[label font] forKey:NSFontAttributeName];

  return ceil([line sizeWithAttributes:attrs].width);
}

- (CGFloat)widestLabelLine:(NSArray *)lines
{
  CGFloat widest = 0;
  NSUInteger i;

  for (i = 0; i < [lines count]; i++) {
    widest = MAX(widest, [self widthOfLabelLine:[lines objectAtIndex:i]]);
  }
  return widest;
}

/* The rects the lines of the name take within labelRect, the first on
 * top, each as wide as its own text; the plates of the two lines overlap,
 * the second line following at the pitch of FSNWrappedLinePitch(). */
- (NSArray *)labelLineRects
{
  NSArray *lines = [label titleLinesForWidth:[self labelRoom]];
  CGFloat lineh = [self labelLineHeight];
  CGFloat pitch = FSNWrappedLinePitch([label font]);
  NSMutableArray *rects = [NSMutableArray array];
  NSUInteger i;

  if ([lines count] == 1) {
    return [NSArray arrayWithObject:[NSValue valueWithRect:labelRect]];
  }
  for (i = 0; i < [lines count]; i++) {
    CGFloat w = [self widthOfLabelLine:[lines objectAtIndex:i]] + [fsnodeRep labelMargin];
    NSRect r =
        NSMakeRect(0, NSMaxY(labelRect) - lineh - i * pitch, MIN(w, NSWidth(labelRect)), lineh);

    r.origin.x = myrintf(NSMidX(labelRect) - r.size.width / 2);
    [rects addObject:[NSValue valueWithRect:r]];
  }
  return rects;
}

- (NSRect)nameFieldRect
{
  return [[[self labelLineRects] objectAtIndex:0] rectValue];
}

- (BOOL)showsPreview
{
  return showsPreview;
}

- (void)setShowsPreview:(BOOL)flag
{
  if (showsPreview == flag)
    return;

  showsPreview = flag;
  if (decorated && selection == nil && [self isPlainImageFile])
    {
      ASSIGN (icon, [self loadedIconImage]);
      drawicon = icon;
      DESTROY (selectedicon);
      [self tile];
    }
}

- (NSImage *)iconImage
{
  return icon;
}

- (NSImage *)loadedIconImage
{
  if (selection != nil)
    return [fsnodeRep iconOfSize: iconSize forNode: node];
  return [FSNIconPreview iconForNode: node size: iconSize showsPreview: showsPreview];
}

- (NSInteger)labelIndex
{
  if (labelIndexLoaded == NO)
    {
      [self loadLabelIndex];
    }
  return labelIndex;
}

- (void)setLabelIndex:(NSInteger)index
{
  labelIndex = index;
  labelIndexLoaded = YES;
}

/* The metadata provider hands out the colour; the number behind it is an
 * optional second question, which a provider that cannot answer leaves as
 * "no label". */
- (void)reloadLabel
{
  ASSIGN (tagColor, [[fsnodeRep metadataProvider] labelColorForPath: [node path]]);
  labelChecked = YES;
  [self loadLabelIndex];
  [self setNeedsDisplay: YES];
}

- (void)loadLabelIndex
{
  id<FSNMetadataProvider> provider = [fsnodeRep metadataProvider];

  labelIndex = 0;
  labelIndexLoaded = YES;
  /* The method returns a scalar, so it must be sent directly:
   * performSelector: would treat the integer as an object pointer. */
  if ([provider respondsToSelector: @selector(labelIndexForPath:)])
    {
      labelIndex = [provider labelIndexForPath: [node path]];
    }
}


// DS_Store tag/label color support
- (void)setTagColor:(NSColor *)color
{
  ASSIGN(tagColor, color);
  [self setNeedsDisplay: YES];
}

- (NSColor *)tagColor
{
  return tagColor;
}

- (void)setSpotlightComment:(NSString *)comment
{
  ASSIGN(spotlightComment, comment);
  // Could update tooltip here if desired
  if (comment && [comment length] > 0) {
    [self setToolTip:comment];
  }
}

- (NSString *)spotlightComment
{
  return spotlightComment;
}

//
// Private: Attempt to load the Finder label colour from the metadata provider.
// Called during draws when tagColor is nil (fallback/lazy-load path).
// Sets tagColor if a non-zero label is found, so the existing draw code picks it up.
// Once tagColor is set, subsequent draws skip this method entirely.
//
- (void)loadLabelColorFromMetadata
{
  if (tagColor != nil)
    return;  // Already have a colour (e.g., from DS_Store lclr).

  if (labelChecked)
    return;  // Probed already and found no label — don't re-check every draw.

  if (node == nil)
    return;

  NSString *path = [node path];
  if (path == nil || [path length] == 0)
    return;

  labelChecked = YES;

  NSColor *color = [[[FSNodeRep sharedInstance] metadataProvider]
                     labelColorForPath: path];
  if (color)
    [self setTagColor: color];
}

- (NSMenu *)menuForEvent:(NSEvent *)theEvent
{
  if ([theEvent type] == NSRightMouseDown)
    {
      /* Beside the image and name a left click belongs to the view behind
         the icon, so a right click there must not select the icon either. */
      if ([self pointIsOnNode:
	     [self convertPoint: [theEvent locationInWindow] fromView: nil]] == NO)
	{
	  return [container menuForEvent: theEvent];
	}

      /* The menu of an unselected icon is about that icon alone, as in the
         reference, so it becomes the selection; a selected icon's menu
         covers the whole selection. */
      if (!isSelected && selectable)
        {
          [container stopRepNameEditing];
          [container setSelectionMask: NSSingleSelectionMask];
          [self select];
          [container selectionDidChange];
        }
      return [container menuForEvent: theEvent];
    }
  return [super menuForEvent: theEvent];
}

- (void)viewDidMoveToSuperview
{
  [super viewDidMoveToSuperview];
  container = (NSView <FSNodeRepContainer> *)[self superview];
}

- (void)mouseUp:(NSEvent *)theEvent
{
  NSPoint location = [theEvent locationInWindow];
  BOOL onself = NO;

  location = [self convertPoint: location fromView: nil];

  if (icnPosition == NSImageOnly)
    {
      onself = [self mouse: location inRect: icnBounds];
    }
  else
    {
      onself = ([self mouse: location inRect: icnBounds]
		|| [self mouse: location inRect: labelRect]);
    }

  if ([container respondsToSelector: @selector(setSelectionMask:)])
    {
      [container setSelectionMask: NSSingleSelectionMask];
    }

  if (onself)
    {
      if (([node isLocked] == NO) && ([theEvent clickCount] > 1))
	{
	  if ([container respondsToSelector: @selector(openSelectionInNewViewer:)]) {
	    BOOL newv = (([theEvent modifierFlags] & NSControlKeyMask)
			 || ([theEvent modifierFlags] & NSAlternateKeyMask));

	    [container openSelectionInNewViewer: newv];
	  }
	}
    }
  else
    {
      [container mouseUp: theEvent];
    }
}

- (void)mouseDown:(NSEvent *)theEvent
{
  NSPoint location = [theEvent locationInWindow];
  NSPoint selfloc = [self convertPoint: location fromView: nil];
  BOOL onself = NO;
  NSEvent *nextEvent = nil;
  BOOL startdnd = NO;
  BOOL editing = NO;
  NSSize offset;

  if (icnPosition == NSImageOnly)
    {
      onself = [self mouse: selfloc inRect: icnBounds];
    }
  else
    {
      onself = ([self mouse: selfloc inRect: icnBounds]
		|| [self mouse: selfloc inRect: labelRect]);
    }

  if (onself)
    {
      BOOL modeled = [container respondsToSelector: @selector(iconMouseDown:event:)];
      BOOL wasSelected = isSelected;
      BOOL renames = NO;

      /* Keys act on what was clicked: Command-Down opens it, the arrows move
         on from it.  Left with the sidebar (or a search field) they went
         there instead. */
      if ([container respondsToSelector: @selector(acceptsFirstResponder)]
          && [container acceptsFirstResponder]
          && [[self window] firstResponder] != container)
        {
          [[self window] makeFirstResponder: container];
        }

      if (modeled)
	{
	  /* A second press (the second click of a double click) opens rather
	     than renames; any press ends editing another name. */
	  [[FSNRenameController sharedController] cancelScheduledRename];
	  [[FSNRenameController sharedController] commitActiveEditing];
	}

      if (selectable == NO)
	{
	  return;
	}

      /* Control-click is the context menu, which a one-button mouse has no
	 other way to ask for; the menu decides about the selection. */
      if ([theEvent modifierFlags] & NSControlKeyMask)
	{
	  NSEvent *menuEvent = [NSEvent mouseEventWithType: NSRightMouseDown
						  location: [theEvent locationInWindow]
					     modifierFlags: [theEvent modifierFlags]
						 timestamp: [theEvent timestamp]
					      windowNumber: [theEvent windowNumber]
						   context: [theEvent context]
					       eventNumber: [theEvent eventNumber]
						clickCount: 1
						  pressure: [theEvent pressure]];
	  NSMenu *menu = [self menuForEvent: menuEvent];

	  if (menu != nil)
	    [NSMenu popUpContextMenu: menu withEvent: menuEvent forView: self];
	  return;
	}

      if (modeled && [theEvent clickCount] == 1)
	{
	  [(FSNIconsView *)container iconMouseDown: self event: theEvent];

	  /* A modifier click that deselected the icon is done: there is
	     nothing left to drag. */
	  if (isSelected == NO)
	    return;

	  renames = [FSNRenamePolicy clickStartsRenamingWithCount: [theEvent clickCount]
							   onName: [self mouse: selfloc inRect: labelRect]
						  wasOnlySelected: (wasSelected && [[container selectedReps] count] == 1)
							modifiers: FSNSelectionModifiersFromEventFlags([theEvent modifierFlags])];
	}
      else if ([theEvent clickCount] == 1)
	{
	  if (isSelected == NO)
	    {
	      if ([container respondsToSelector: @selector(stopRepNameEditing)])
		{
		  [container stopRepNameEditing];
		}
	    }

	  if ([theEvent modifierFlags] & NSShiftKeyMask)
	    {
	      if ([container respondsToSelector: @selector(setSelectionMask:)])
		{
		  [container setSelectionMask: FSNMultipleSelectionMask];
		}

	      if (isSelected)
		{
		  if ([container selectionMask] == FSNMultipleSelectionMask)
		    {
		      [self unselect];
		      if ([container respondsToSelector: @selector(selectionDidChange)])
			{
			  [container selectionDidChange];
			}
		      return;
		    }
		}
	      else
		{
		  [self select];
		}
	    }
	  else
	    {
	      if ([container respondsToSelector: @selector(setSelectionMask:)])
		{
		  [container setSelectionMask: NSSingleSelectionMask];
		}

	      if (isSelected == NO)
		{
		  [self select];
		}
	      else
		{
		  NSTimeInterval interval = ([theEvent timestamp] - editstamp);

		  /* labelRect is in our own coordinates, so the hit test needs
		   * the converted point: with the window location a click
		   * anywhere on an icon near the window origin started
		   * renaming, while clicking the name of any other icon
		   * never did. */
		  if ((interval > DOUBLE_CLICK_LIMIT)
		      && [self mouse: selfloc inRect: labelRect])
		    {
		      if ([container respondsToSelector: @selector(setNameEditorForRep:)])
			{
			  [container setNameEditorForRep: self];
			  editing = YES;
			}
		    }
		}
	    }
	}

      /* A press that follows a click closely comes as the second click of a
       * double click, and it drags the icon just the same: the item opens
       * when the button comes up where it went down, not before.  Only the
       * single click used to start a drag, so an icon clicked and then
       * quickly pulled away stayed put.  Once the name editor is up the
       * label belongs to the text field, so a drag there selects text
       * instead of moving the icon. */
      if (dndSource && (editing == NO))
	{
	  while (1)
	    {
	      nextEvent = FSNNextMouseUpOrDraggedEvent([self window]);

	      if ([nextEvent type] == NSLeftMouseUp)
		{
		  if (modeled)
		    {
		      [(FSNIconsView *)container iconMouseUp: self dragged: NO];
		      if (renames)
			[[FSNRenameController sharedController]
			  scheduleRenameOfRep: self inHost: (id<FSNRenameHost>)container];
		    }
		  if ([container respondsToSelector: @selector(repSelected:)])
		    {
		      [container repSelected: self];
		    }

		  break;

		}
	      /* Anywhere the press selects the icon also starts a drag:
	       * requiring the image swallowed every drag begun on the
	       * name, and with it the events until the mouse came up. */
	      else if ([nextEvent type] == NSLeftMouseDragged)
		{
		  NSPoint p = [nextEvent locationInWindow];
		  offset = NSMakeSize(p.x - location.x, p.y - location.y);
		  startdnd = YES;
		  break;
		}
	    }
	}

      if (startdnd)
	{
	  /* Local reposition only in position-honoring containers; a
	   * pure-reflow container (browser icon view) has no meaningful
	   * icon positions, so a drag is an external file drag. */
	  BOOL canReposition =
	    [container respondsToSelector: @selector(repositionIcon:toCenterPoint:)];
	  if (canReposition
	      && [container respondsToSelector: @selector(honorsSavedPositions)])
	    canReposition = [(FSNIconsView *)container honorsSavedPositions];

	  if ([container respondsToSelector: @selector(stopRepNameEditing)])
	    [container stopRepNameEditing];

	  if (canReposition)
	    {
	      [self repositionLocal: theEvent offset: offset];
	    }
	  else
	    {
	      if ([container respondsToSelector: @selector(setFocusedRep:)])
		[container setFocusedRep: nil];

	      [self startExternalDragOnEvent: theEvent withMouseOffset: offset];
	    }
	}

      if ([theEvent clickCount] == 1)
	editstamp = [theEvent timestamp];
    }
  else
    {
      [container mouseDown: theEvent];
    }
}

- (void)mouseEntered:(NSEvent *)theEvent
{
  if ([container respondsToSelector: @selector(setFocusedRep:)])
    {
      [container setFocusedRep: self];
    }
}

- (void)mouseExited:(NSEvent *)theEvent
{
  if ([container respondsToSelector: @selector(setFocusedRep:)])
    {
      [container setFocusedRep: nil];
    }
}

- (BOOL)acceptsFirstMouse:(NSEvent *)theEvent
{
  return YES;
}

/* A press on the image or the name may become a drag into the window in
 * front; raised on the press, this window would cover the place the icon is
 * dragged to.  It waits for the release instead, and a drag keeps it behind
 * (see FSNIconDragSession).  The padding around the node is empty space to
 * the user, so a press there raises the window at once. */
- (BOOL)shouldDelayWindowOrderingForEvent:(NSEvent *)theEvent
{
  NSPoint selfloc = [self convertPoint: [theEvent locationInWindow] fromView: nil];

  return [self pointIsOnNode: selfloc];
}

- (void)setFrame:(NSRect)frameRect
{
  [super setFrame: frameRect];
  [self tile];
}

- (void)resizeWithOldSuperviewSize:(NSSize)oldBoundsSize
{
  [self tile];
}

- (void)drawRect:(NSRect)rect
{
  [self updateLabelColorForSelectionState];
  if (isSelected && !suppressSelectionDrawing)
    {
      /* The icon on a grey box that darkens what is behind it, and the
       * name on a rounded plate of the selection color.  The box belongs
       * to the window the icon stands in: carried along, the icon is
       * picked up from it. */
      if (drawsDragLook == NO)
        {
          [[NSColor colorWithCalibratedWhite: 0.0 alpha: 0.18] set];
          [highlightPath fill];
        }

      if (nameEdited == NO)
        {
          NSArray *plates = [self labelLineRects];
          NSUInteger i;

          /* A plate for each line of the name, as wide as its text and
           * some, within the icon; corners where the two plates meet are
           * square, so they read as one. */
          NSRect padded[2];
          NSUInteger count = MIN ([plates count], 2);

          [[self selectionHighlightColor] set];
          for (i = 0; i < count; i++)
            {
              NSRect line = [[plates objectAtIndex: i] rectValue];

              padded[i] = NSIntersectionRect (NSInsetRect (line,
                                               -FSNNamePlatePadding (NSHeight (line)), 0),
                                              [self bounds]);
            }
          for (i = 0; i < count; i++)
            {
              NSUInteger square = 0;

              if (count == 2)
                {
                  square = FSNPlateSquareCorners (padded[i], padded[1 - i], (i == 0));
                }
              [FSNPlatePath (padded[i], square) fill];
            }
        }
    }
  else
    {
      if (nameEdited == NO)
        {
          [[container backgroundColor] set];
        }
    }
  if (decorated && icnPosition != NSImageOnly)
    {
      if (nameEdited == NO)
        {
          if (isSelected && !suppressSelectionDrawing)
            {
              /* The plate behind the name was filled above in the highlight's
               * own color; the cell must not paint another one over it. */
              [label setDrawsBackground: NO];
            }
          else
            {
              [label setBackgroundColor:labelFrameColor];
              [label setDrawsBackground: drawLabelBackground];
            }

          [self drawLabelCell: label inFrame: labelRect];
        }

      if ([self hasInfoLine] && [[infolabel stringValue] length])
        {
          [self drawLabelCell: infolabel inFrame: infoRect];
        }
    }

  if (drawsDragLook)
    {
      /* The drag picture may be drawn at the window's pixel density
       * (FSNDeviceImage), where compositing would copy the icon's pixels
       * one to one and leave it that much too small. */
      CGFloat fraction = isLocked ? 0.3 : (isOpened ? 0.5 : 1.0);

      [drawicon drawAtPoint: icnPoint
                   fromRect: NSZeroRect
                  operation: NSCompositeSourceOver
                   fraction: fraction];
    }
  else if (isLocked == NO)
    {
      if (isOpened == NO)
        {
          [drawicon compositeToPoint: icnPoint operation: NSCompositeSourceOver];
        }
      else
        {
          [drawicon dissolveToPoint: icnPoint fraction: 0.5];
        }
    }
  else
    {
      [drawicon dissolveToPoint: icnPoint fraction: 0.3];
    }

  /* Gate all icon overlays on decorated so they appear atomically with the
   * icon image, matching the label gating above. */
  if (decorated)
    {
      if (isLeaf == NO && drawsDragLook)
        {
          [[object_getClass(self) branchImage] drawAtPoint: brImgBounds.origin
                                                  fromRect: NSZeroRect
                                                 operation: NSCompositeSourceOver
                                                  fraction: 1.0];
        }
      else if (isLeaf == NO)
        {
          [[object_getClass(self) branchImage] compositeToPoint: brImgBounds.origin
                                                      operation: NSCompositeSourceOver];
        }

      // Draw tag color indicator (from DS_Store lclr or FinderInfo fdFlags).
      // Lazily check the metadata provider if no colour has been set yet.
      if (tagColor == nil)
        [self loadLabelColorFromMetadata];

      if (tagColor)
        {
          NSRect dotRect = FSNLabelDotRect([self iconImageRect], [self isFlipped]);

          FSNDrawLabelDot(dotRect, tagColor);
        }

      /* Red git change-count badge: a rounded pill with the number in white,
       * drawn at the icon's top-right corner (>= 48px icons only), mirroring
       * the Dock's app-icon badge.  The count arrives asynchronously; until
       * then badgeCount is 0 / pending and nothing is drawn here. */
      if (gitBadgeCount > 0 && iconSize >= 48)
        {
          NSString *countStr = (gitBadgeCount > 99)
            ? @"99+"
            : [NSString stringWithFormat: @"%ld", (long) gitBadgeCount];
          CGFloat badgeH = MAX (12.0, round ((CGFloat) iconSize * 0.34));
          NSDictionary *attrs = @{
            NSFontAttributeName: [NSFont boldSystemFontOfSize: badgeH * 0.6],
            NSForegroundColorAttributeName: [NSColor whiteColor]
          };
          NSSize strSize = [countStr sizeWithAttributes: attrs];
          CGFloat pad = badgeH * 0.375;
          CGFloat badgeW = strSize.width + pad * 2.0;
          if (badgeW < badgeH)
            {
              badgeW = badgeH;
            }
          CGFloat margin = 2.0;
          NSRect badgeRect = NSMakeRect (
            icnBounds.origin.x + icnBounds.size.width - badgeW - margin,
            icnBounds.origin.y + icnBounds.size.height - badgeH - margin,
            badgeW, badgeH);
          [[NSColor redColor] set];
          [[NSBezierPath bezierPathWithRoundedRect: badgeRect
                                           xRadius: badgeH / 2.0
                                           yRadius: badgeH / 2.0] fill];
          NSPoint strPoint = NSMakePoint (
            badgeRect.origin.x + (badgeW - strSize.width) / 2.0,
            badgeRect.origin.y + (badgeH - strSize.height) / 2.0);
          [countStr drawAtPoint: strPoint withAttributes: attrs];
        }
    }

  /* The git-repository badge (the git logo) is already baked into the icon
   * image by FSNodeRep's iconOfSize:forNode:, so nothing else is drawn here. */
}


//
// FSNodeRep protocol
//

/* Query the decoration delegate for the git change-count of this node.  Returns
 * immediately: a known count (possibly 0) is stored, while an in-flight
 * computation yields -1 and the badge is filled in later when
 * +badgeCountDidChange: passes the count on.  Non-directories are skipped. */
- (void)updateBadgeCount
{
  gitBadgeCount = 0;
  if (node == nil || [node isDirectory] == NO)
    {
      return;
    }
  id dd = [fsnodeRep decorationDelegate];
  if (dd != nil && [dd respondsToSelector: @selector (badgeCountForNode:)])
    {
      NSInteger c = [dd badgeCountForNode: node];
      if (c > 0)
        {
          gitBadgeCount = c;
        }
    }
}

/* Folder icons by path, not retained: each icon takes itself out when it
 * stops showing the folder.  One observer for all of them, as thousands of
 * observers would each cost time to remove when a window closes. */
static NSMutableDictionary *badgeIconsByPath = nil;

/* A background git count finished: the icons of that folder show it,
 * without blocking the UI to count again. */
+ (void)badgeCountDidChange:(NSNotification *)note
{
  NSArray *icons = [[badgeIconsByPath objectForKey: [note object]] allObjects];

  for (NSValue *value in icons)
    {
      FSNIcon *icon = [value pointerValue];

      [icon updateBadgeCount];
      [icon setNeedsDisplay: YES];
    }
}

/* Follows the badge count of the folder shown, and asks the decoration
 * delegate to watch its backing repository so the count can refresh on
 * external changes.  Guarded by respondsToSelector because not every
 * decoration delegate implements watching (and the delegate may be nil
 * while extensions are still loading). */
- (void)startWatchingCurrentNode
{
  NSMutableSet *icons;

  if (node == nil || [node isDirectory] == NO)
    {
      return;
    }
  if (badgeIconsByPath == nil)
    {
      badgeIconsByPath = [NSMutableDictionary new];
      [[NSNotificationCenter defaultCenter] addObserver: [FSNIcon class]
                                               selector: @selector (badgeCountDidChange:)
                                                   name: FSNBadgeCountDidChangeNotification
                                                 object: nil];
    }
  icons = [badgeIconsByPath objectForKey: [node path]];
  if (icons == nil)
    {
      icons = [NSMutableSet set];
      [badgeIconsByPath setObject: icons forKey: [node path]];
    }
  [icons addObject: [NSValue valueWithPointer: self]];

  id dd = [fsnodeRep decorationDelegate];
  if (dd != nil && [dd respondsToSelector: @selector (startWatchingNode:)])
    {
      @try { [dd performSelector: @selector (startWatchingNode:) withObject: node]; }
      @catch (NSException *e) { /* ignore: watching is best-effort */ }
    }
}

- (void)stopWatchingCurrentNode
{
  NSMutableSet *icons;

  if (node == nil || [node isDirectory] == NO)
    {
      return;
    }
  icons = [badgeIconsByPath objectForKey: [node path]];
  [icons removeObject: [NSValue valueWithPointer: self]];
  if (icons != nil && [icons count] == 0)
    {
      [badgeIconsByPath removeObjectForKey: [node path]];
    }

  id dd = [fsnodeRep decorationDelegate];
  if (dd != nil && [dd respondsToSelector: @selector (stopWatchingNode:)])
    {
      @try { [dd performSelector: @selector (stopWatchingNode:) withObject: node]; }
      @catch (NSException *e) { /* ignore: watching is best-effort */ }
    }
}

- (void)setNode:(FSNode *)anode
{
  [self stopWatchingCurrentNode];
  DESTROY (selection);
  DESTROY (selectionTitle);

  ASSIGN (node, anode);
  if (decorated)
    {
      ASSIGN (icon, [self loadedIconImage]);
      drawicon = icon;
    }
  DESTROY (selectedicon);
  [self updateBadgeCount];
  [self startWatchingCurrentNode];

  /* Read eagerly rather than at the next draw, so the label survives
   * updateIcons and other setNode: callers even without a redraw; an icon
   * not decorated yet reads it when it is. */
  if (decorated)
    {
      [self reloadLabel];
    }
  else
    {
      DESTROY (tagColor);
      labelChecked = NO;
      labelIndexLoaded = NO;
    }

  if (showsItemInfo && decorated)
    {
      ASSIGN (itemInfoText, [self computeItemInfo]);
    }

  /* The git-repository badge (git logo) is baked into the icon image by
   * FSNodeRep's iconOfSize:forNode:, so FSNIcon needs no separate badge
   * handling here. */

  if (extInfoType)
    {
      [self setExtendedShowType: extInfoType];
    }
  else
    {
      [self setNodeInfoShowType: showType];
    }

  [self setLocked: [node isLocked]];
  [self tile];

  /* The well-known directory description of the new node, or none: the
   * old node's tip must not stay. */
  [self setToolTip: (node != nil) ? GSDirectoryDescriptionForPath([node path]) : nil];
}

- (void)setNode:(FSNode *)anode
   nodeInfoType:(FSNInfoType)type
   extendedType:(NSString *)exttype
{
  [self setNode: anode];

  if (exttype)
    {
      [self setExtendedShowType: exttype];
    }
  else
    {
      [self setNodeInfoShowType: type];
    }
}

- (FSNode *)node
{
  return node;
}

- (void)showSelection:(NSArray *)selnodes
{
  NSUInteger i;

  ASSIGN (node, [selnodes objectAtIndex: 0]);
  ASSIGN (selection, selnodes);
  ASSIGN (selectionTitle, ([NSString stringWithFormat: @"%lu %@",
                                     (unsigned long)[selection count], NSLocalizedString(@"elements", @"")]));
  ASSIGN (icon, [fsnodeRep multipleSelectionIconOfSize: iconSize]);
  drawicon = icon;
  DESTROY (selectedicon);

  [label setStringValue: selectionTitle];
  [infolabel setStringValue: @""];

  [self setLocked: NO];
  for (i = 0; i < [selnodes count]; i++)
    {
      if ([fsnodeRep isNodeLocked: [selnodes objectAtIndex: i]])
	{
	  [self setLocked: YES];
	  break;
	}
    }

  [self tile];
}

- (BOOL)isShowingSelection
{
  return (selection != nil);
}

- (NSArray *)selection
{
  return selection;
}

- (NSArray *)pathsSelection
{
  if (selection)
    {
      NSMutableArray *selpaths = [NSMutableArray array];
      NSUInteger i;

      for (i = 0; i < [selection count]; i++)
	{
	  [selpaths addObject: [[selection objectAtIndex: i] path]];
	}

      return [NSArray arrayWithArray: selpaths];
    }

  return nil;
}

- (void)setFont:(NSFont *)fontObj
{
  NSFontManager *fmanager = [NSFontManager sharedFontManager];
  int lblmargin = [fsnodeRep labelMargin];
  NSFont *infoFont;

  [label setFont: fontObj];

  infoFont = [fmanager convertFont: fontObj
                            toSize: ([fontObj pointSize] - 2)];
  infoFont = [fmanager convertFont: infoFont
                       toHaveTrait: NSItalicFontMask];

  [infolabel setFont: infoFont];

  labelRect.size.width = myrintf([label uncutTitleLenght] + lblmargin);
  labelRect.size.height = myrintf([fsnodeRep heightOfFont: [label font]]);
  labelRect = NSIntegralRect(labelRect);

  infoRect = NSZeroRect;
  if ([self hasInfoLine] && [[infolabel stringValue] length])
    {
      infoRect.size.width = [infolabel uncutTitleLenght] + lblmargin;
    }
  else
    {
      infoRect.size.width = labelRect.size.width;
    }
  infoRect.size.height = [fsnodeRep heightOfFont: infoFont];
  infoRect = NSIntegralRect(infoRect);

  [self tile];
}

- (NSFont *)labelFont
{
  return [label font];
}

- (void)setLabelTextColor:(NSColor *)acolor
{
  [label setTextColor: acolor];
  [infolabel setTextColor: acolor];
  /* The next draw puts the inactive color back on top if it is still needed. */
  labelColorOverridden = NO;
}

- (void)drawLabelCell:(FSNTextCell *)cell inFrame:(NSRect)frame
{
  [cell drawWithFrame: frame inView: self];
}

- (BOOL)drawsSelectionPlate
{
  return isSelected && !suppressSelectionDrawing;
}

/* Whether the selection is kept while another window has the focus. */
- (BOOL)selectionIsInactive
{
  /* Picked up, the icon is in the hand, whichever window has the focus. */
  if (drawsDragLook)
    return NO;
  return [container respondsToSelector: @selector(drawsSelectionInactive)]
         && [container drawsSelectionInactive];
}

/* The color of the plate behind a selected icon's name: grey for a
 * selection that is kept while another window has the focus. */
- (NSColor *)selectionHighlightColor
{
  return FSNSelectionPlateColor (![self selectionIsInactive]);
}

/* The name on the plate is white on the selection color and dark on the
 * grey of an inactive selection; off the plate it has the container's
 * color, kept aside meanwhile. */
- (void)updateLabelColorForSelectionState
{
  NSColor *onPlate = nil;

  if (isSelected && !suppressSelectionDrawing && nameEdited == NO)
    {
      onPlate = FSNSelectionPlateTextColor (![self selectionIsInactive]);
    }

  if (onPlate)
    {
      if (!labelColorOverridden)
        {
          ASSIGN (savedLabelColor, [label textColor]);
          ASSIGN (savedInfoLabelColor, [infolabel textColor]);
          labelColorOverridden = YES;
        }
      [label setTextColor: onPlate];
      [infolabel setTextColor: onPlate];
    }
  else if (labelColorOverridden)
    {
      [label setTextColor: savedLabelColor];
      [infolabel setTextColor: savedInfoLabelColor];
      labelColorOverridden = NO;
    }
}

- (NSColor *)labelTextColor
{
  return labelColorOverridden ? savedLabelColor : [label textColor];
}

- (void)setIconSize:(int)isize
{
  iconSize = isize;
  icnBounds = NSMakeRect(0, 0, iconSize, iconSize);
  if (decorated)
    {
      if (selection == nil)
        {
          ASSIGN (icon, [self loadedIconImage]);
        }
      else
        {
          ASSIGN (icon, [fsnodeRep multipleSelectionIconOfSize: iconSize]);
        }
    }
  drawicon = icon;
  DESTROY (selectedicon);
  hlightRect.size.width = myrintf(iconSize + 6);
  hlightRect.size.height = myrintf(hlightRect.size.width);
  hlightRect.origin.x = 0;
  hlightRect.origin.y = 0;
  ASSIGN (highlightPath, [fsnodeRep highlightPathOfSize: hlightRect.size]);

  labelRect.size.width = [label uncutTitleLenght] + [fsnodeRep labelMargin];
  labelRect.size.height = [fsnodeRep heightOfFont: [label font]];

  [self tile];
}

- (int)iconSize
{
  return iconSize;
}

- (void)decorate
{
  if (decorated || node == nil || selection != nil)
    {
      return;
    }

  ASSIGN (icon, [self loadedIconImage]);
  drawicon = icon;
  decorated = YES;
  /* A label the view settings gave already (setTagColor:) is kept; the
   * label number is read when asked for. */
  [self loadLabelColorFromMetadata];

  if (showsItemInfo)
    {
      ASSIGN (itemInfoText, [self computeItemInfo]);
      [self refreshInfoLine];
    }

  /* The icon image may arrive after the last -tile (a lazy icon is laid
   * out and tiled while its image is still nil), and tile computes the
   * drawing point from [icon size].  Re-tile so the image is centered in
   * its highlight rect instead of drawn from its bottom-left. */
  [self tile];

  [self setNeedsDisplay: YES];
}

- (BOOL)isDecorated
{
  return decorated;
}

//
// FSNDecorationClient (self-decorate through the FSNIconLoader)
//

/* The loader item IS this icon, so there is no separate generation to
 * track; staleness is covered by -dealloc (cancelClient) and the no-op
 * -decorate when the state moved on. */
- (NSInteger)fsnDecorationGeneration
{
  return 0;
}

- (BOOL)fsnLoaderDecorateNode:(FSNode *)anode
{
  [self decorate];

  return YES;
}

- (void)setIconPosition:(NSCellImagePosition)ipos
{
  icnPosition = ipos;

  if (icnPosition == NSImageLeft)
    {
      [label setAlignment: NSLeftTextAlignment];
      [infolabel setAlignment: NSLeftTextAlignment];
    }
  else if (icnPosition == NSImageAbove)
    {
      [label setAlignment: NSCenterTextAlignment];
      [infolabel setAlignment: NSCenterTextAlignment];
    }

  [self tile];
}

- (NSCellImagePosition)iconPosition
{
  return icnPosition;
}

- (NSRect)labelRect
{
  return labelRect;
}

- (void)setNodeInfoShowType:(FSNInfoType)type
{
  showType = type;
  DESTROY (extInfoType);

  if (selection)
    {
      [label setStringValue: selectionTitle];
      [infolabel setStringValue: @""];
      return;
    }

  [label setStringValue: [node displayName]];

  switch(showType) {
    case FSNInfoNameType:
      [infolabel setStringValue: [self itemInfo]];
      break;
    case FSNInfoKindType:
      [infolabel setStringValue: [node typeDescription]];
      break;
    case FSNInfoDateType:
      [infolabel setStringValue: [node modDateDescription]];
      break;
    case FSNInfoSizeType:
      [infolabel setStringValue: [node sizeDescription]];
      break;
    case FSNInfoOwnerType:
      [infolabel setStringValue: [node owner]];
      break;
    default:
      [infolabel setStringValue: @""];
      break;
  }
}

- (BOOL)setExtendedShowType:(NSString *)type
{
  ASSIGN (extInfoType, type);
  showType = FSNInfoExtendedType;

  [self setNodeInfoShowType: showType];

  if (selection == nil)
    {
      NSDictionary *info = [fsnodeRep extendedInfoOfType: type forNode: node];

      if (info)
	{
	  [infolabel setStringValue: [info objectForKey: @"labelstr"]];
	  return YES;
	}
    }

  return NO;
}

- (FSNInfoType)nodeInfoShowType
{
  return showType;
}

- (NSString *)shownInfo
{
  return [label stringValue];
}

- (void)setNameEdited:(BOOL)value
{
  if (nameEdited != value)
    {
      nameEdited = value;
      [self setNeedsDisplay: YES];
    }
}

- (void)setLeaf:(BOOL)flag
{
  if (isLeaf != flag)
    {
      isLeaf = flag;
      [self tile];
    }
}

- (BOOL)isLeaf
{
  return isLeaf;
}

- (void)select
{
  if (isSelected)
    {
      return;
    }
  isSelected = YES;

  if ([container respondsToSelector: @selector(unselectOtherReps:)])
    {
      [container unselectOtherReps: self];
    }
  if ([container respondsToSelector: @selector(selectionDidChange)])
    {
      [container selectionDidChange];
    }

  [self setNeedsDisplay: YES];
}

- (void)unselect
{
  if (isSelected == NO) {
    return;
  }
	isSelected = NO;
  [self setNeedsDisplay: YES];
}

- (BOOL)isSelected
{
  return isSelected;
}

- (void)setOpened:(BOOL)value
{
  if (isOpened == value)
    {
      return;
    }
  isOpened = value;
  [self setNeedsDisplay: YES];
}

- (BOOL)isOpened
{
  return isOpened;
}

- (void)setLocked:(BOOL)value
{
  if (isLocked == value)
    {
      return;
    }
  isLocked = value;
  [label setTextColor: (isLocked ? [container disabledTextColor]
			: [container textColor])];
  [infolabel setTextColor: (isLocked ? [container disabledTextColor]
			    : [container textColor])];

  [self setNeedsDisplay: YES];
}

- (void)checkLocked
{
  if (selection == nil)
    {
      [self setLocked: [node isLocked]];
    }
  else
    {
      NSUInteger i;
    
      [self setLocked: NO];
    
      for (i = 0; i < [selection count]; i++)
	{
	  if ([[selection objectAtIndex: i] isLocked])
	    {
	      [self setLocked: YES];
	      break;
	    }
	}
    }
}

- (BOOL)isLocked
{
  return isLocked;
}

- (void)setGridIndex:(NSUInteger)index
{
  gridIndex = index;
}

- (NSUInteger)gridIndex
{
  return gridIndex;
}

- (int)compareAccordingToName:(id)aIcon
{
  return [node compareAccordingToName: [aIcon node]];
}

- (int)compareAccordingToKind:(id)aIcon
{
  return [node compareAccordingToKind: [aIcon node]];
}

- (int)compareAccordingToDate:(id)aIcon
{
  return [node compareAccordingToDate: [aIcon node]];
}

- (int)compareAccordingToSize:(id)aIcon
{
  return [node compareAccordingToSize: [aIcon node]];
}

- (int)compareAccordingToCrDate:(id)aIcon
{
  return [node compareAccordingToCrDate: [aIcon node]];
}

- (NSString *)labelName
{
  id<FSNMetadataProvider> provider = [fsnodeRep metadataProvider];

  if (labelIndex != 0 && [provider respondsToSelector: @selector(labelNameForPath:)])
    {
      return [provider labelNameForPath: [node path]];
    }
  return nil;
}

/* Finder: unlabelled first, then alphabetical by the label's localized name,
 * which is not the order of the label numbers. */
- (int)compareAccordingToLabel:(id)aIcon
{
  int result = FSNCompareLabels ([self labelIndex], [self labelName],
                                 [aIcon labelIndex], [aIcon labelName]);

  /* Among items of one label the name decides, as everywhere items are put
     in order, so the same items always come out in the same order. */
  return (result != NSOrderedSame) ? result : [self compareAccordingToName: aIcon];
}

- (int)compareAccordingToOwner:(id)aIcon
{
  return [node compareAccordingToOwner: [aIcon node]];
}

- (int)compareAccordingToGroup:(id)aIcon
{
  return [node compareAccordingToGroup: [aIcon node]];
}

- (int)compareAccordingToIndex:(id)aIcon
{
  return (gridIndex <= [aIcon gridIndex]) ? NSOrderedAscending : NSOrderedDescending;
}

- (BOOL)pointIsOnNode:(NSPoint)selfPoint
{
  if (icnPosition == NSImageOnly)
    return [self mouse: selfPoint inRect: icnBounds];

  return ([self mouse: selfPoint inRect: icnBounds]
	  || [self mouse: selfPoint inRect: labelRect]);
}

- (NSImage *)dragLookImage
{
  NSImage *image = AUTORELEASE ([[NSImage alloc] initWithSize: [self bounds].size]);

  [image setBackgroundColor: [NSColor clearColor]];
  [image lockFocus];
  [self drawDragLook];
  [image unlockFocus];

  return image;
}

- (void)drawDragLook
{
  BOOL wasSelected = isSelected;
  BOOL wasSuppressed = suppressSelectionDrawing;
  NSRect b = [self bounds];

  /* The flags are changed only around this one drawing, without asking for
   * a redisplay: the icon on screen must not flicker.  What is dragged is
   * selected, and its name keeps the selection plate: the solid plate also
   * keeps the name legible over whatever the picture passes, where the
   * window it travels in cannot blend the edges of bare letters. */
  isSelected = YES;
  suppressSelectionDrawing = NO;
  drawsDragLook = YES;
  [NSGraphicsContext saveGraphicsState];
  if ([self isFlipped])
    {
      NSAffineTransform *flip = [NSAffineTransform transform];

      [flip translateXBy: 0 yBy: b.size.height];
      [flip scaleXBy: 1 yBy: -1];
      [flip concat];
    }
  [self drawRect: b];
  [NSGraphicsContext restoreGraphicsState];
  drawsDragLook = NO;
  suppressSelectionDrawing = wasSuppressed;
  isSelected = wasSelected;
}

/* The flash before a folder springs open inverts the look it rests in - lit
 * for a folder that takes the drop, plain for one that does not - and then
 * restores it. */
- (void)setSpringHighlightVisible:(BOOL)visible
{
  if (selectedicon == nil)
    ASSIGN (selectedicon, [fsnodeRep openFolderIconOfSize: iconSize forNode: node]);
  if (selectedicon == nil)
    return;

  if (visible)
    {
      if (springRestingIcon != nil)
	drawicon = springRestingIcon;
      springRestingIcon = nil;
    }
  else
    {
      if (springRestingIcon == nil)
	springRestingIcon = drawicon;
      drawicon = (springRestingIcon == selectedicon) ? icon : selectedicon;
    }

  FSNRedrawContainerRect(container, [self frame]);
}

- (void)setDropHighlighted:(BOOL)flag
{
  if (flag)
    {
      if (selectedicon == nil)
	ASSIGN (selectedicon, [fsnodeRep openFolderIconOfSize: iconSize forNode: node]);

      if (drawicon == selectedicon)
	return;

      drawicon = selectedicon;
    }
  else
    {
      if (drawicon == icon)
	return;

      drawicon = icon;
    }

  FSNRedrawContainerRect(container, [self frame]);
}

/* Redraws the areas right away, each on its own.  A view keeps one dirty
 * rectangle, so marking icons spread over it would redraw everything in
 * between; areas that overlap are joined so nothing is drawn twice. */
static void FSNRedrawContainerRects(NSView *container, NSMutableArray *rects)
{
  NSUInteger i, j;

  for (i = 0; i < [rects count]; i++)
    {
      for (j = i + 1; j < [rects count]; j++)
        {
          NSRect a = [[rects objectAtIndex: i] rectValue];
          NSRect b = [[rects objectAtIndex: j] rectValue];

          if (NSIntersectsRect(a, b))
            {
              [rects replaceObjectAtIndex: i
                               withObject: [NSValue valueWithRect: NSUnionRect(a, b)]];
              [rects removeObjectAtIndex: j];
              /* The joined area may now reach ones already passed over. */
              j = i;
            }
        }
    }

  for (i = 0; i < [rects count]; i++)
  for (i = 0; i < [rects count]; i++)
    [container displayRect: FSNPixelAlignedRect(container,
                                                [[rects objectAtIndex: i] rectValue])];
}

/* Where the icons dragged from frames by (dx, dy) come to rest: as far as
 * FSNClampedGroupDelta lets the group leave the container. */
static NSArray *FSNDroppedFrames(NSView *container, NSArray *frames, CGFloat dx, CGFloat dy)
{
  NSMutableArray *dropped = [NSMutableArray arrayWithCapacity: [frames count]];
  NSRect group = NSZeroRect;
  NSSize delta;
  NSUInteger i;

  for (i = 0; i < [frames count]; i++)
    {
      NSRect orig = [[frames objectAtIndex: i] rectValue];
      group = (i == 0) ? orig : NSUnionRect(group, orig);
    }
  delta = FSNClampedGroupDelta(group, [container bounds], NSMakeSize(dx, dy));

  for (i = 0; i < [frames count]; i++)
    {
      NSRect orig = [[frames objectAtIndex: i] rectValue];

      [dropped addObject: [NSValue valueWithRect: NSOffsetRect(orig, delta.width, delta.height)]];
    }
  return dropped;
}

/* The centers of the frames FSNDroppedFrames gives: where the icons of a
 * drop are placed, or their copies are. */
static NSArray *FSNDroppedCenters(NSView *container, NSArray *frames, CGFloat dx, CGFloat dy)
{
  NSArray *dropped = FSNDroppedFrames(container, frames, dx, dy);
  NSMutableArray *centers = [NSMutableArray arrayWithCapacity: [dropped count]];
  NSUInteger i;

  for (i = 0; i < [dropped count]; i++)
    {
      NSRect frm = [[dropped objectAtIndex: i] rectValue];

      [centers addObject: [NSValue valueWithPoint: NSMakePoint(NSMidX(frm), NSMidY(frm))]];
    }
  return centers;
}

/* Moves the dragged icons to where FSNDroppedFrames puts them.
 *
 * Only the area each icon is leaving and the one it now covers is redrawn;
 * redisplaying the window would redraw every icon in it.
 */
static void FSNMoveDraggedIcons(NSView *container, NSArray *dragged,
                                NSArray *frames, CGFloat dx, CGFloat dy)
{
  NSArray *dropped;
  NSMutableArray *dirty;
  NSUInteger i, count = [dragged count];

  if (count == 0 || container == nil)
    return;

  dropped = FSNDroppedFrames(container, frames, dx, dy);
  dirty = [NSMutableArray arrayWithCapacity: count];
  for (i = 0; i < count; i++)
    {
      FSNIcon *ic = [dragged objectAtIndex: i];
      NSRect was = [ic frame];

      [ic setFrame: [[dropped objectAtIndex: i] rectValue]];
      [dirty addObject: [NSValue valueWithRect: NSUnionRect(was, [ic frame])]];
    }

  FSNRedrawContainerRects(container, dirty);
}

/* Icons let go in their own window, on no folder, are moved there - or,
 * with Option alone held, duplicated there, as Duplicate would, with the
 * copies at the drop point. */
static NSDragOperation FSNRearrangeOperation(void)
{
  return (dragOperationForCurrentModifierFlags() == NSDragOperationCopy)
    ? NSDragOperationCopy : NSDragOperationMove;
}

typedef struct
{
  NSArray *order;
  NSArray *dragged;
} FSNStackingContext;

static NSComparisonResult FSNDraggedIconsOnTop(id a, id b, void *context)
{
  FSNStackingContext *ctx = (FSNStackingContext *)context;
  BOOL aDragged = [ctx->dragged indexOfObjectIdenticalTo: a] != NSNotFound;
  BOOL bDragged = [ctx->dragged indexOfObjectIdenticalTo: b] != NSNotFound;
  NSUInteger ia, ib;

  if (aDragged != bDragged)
    return aDragged ? NSOrderedDescending : NSOrderedAscending;

  ia = [ctx->order indexOfObjectIdenticalTo: a];
  ib = [ctx->order indexOfObjectIdenticalTo: b];
  if (ia == ib)
    return NSOrderedSame;
  return (ia < ib) ? NSOrderedAscending : NSOrderedDescending;
}

/* Views draw in the order of their superview's subviews, so icons let go
 * on top of one that comes later would end up underneath it.  The dragged
 * icons move to the end; every other icon keeps its place, so overlapping
 * ones do not swap. */
static void FSNRaiseDraggedIcons(NSView *container, NSArray *dragged)
{
  FSNStackingContext ctx;

  ctx.order = [NSArray arrayWithArray: [container subviews]];
  ctx.dragged = dragged;
  [container sortSubviewsUsingFunction: FSNDraggedIconsOnTop context: &ctx];
}

/* Whether another application's window is under the pointer.  Such a window
 * can only be reached through GNUstep's drag machinery, which talks to other
 * applications; the application's own windows are handled by the move
 * itself (see FSNIconDragSession). */
- (BOOL)otherApplicationIsUnderPointer
{
  NSTimeInterval now;

  if ([container respondsToSelector: @selector(foreignWindowIsUnderPointer)] == NO)
    return NO;

  now = [NSDate timeIntervalSinceReferenceDate];
  if ((now - foreignCheckTime) >= 0.1)
    {
      foreignCheckTime = now;
      foreignCheckAnswer = [container foreignWindowIsUnderPointer];
    }

  return foreignCheckAnswer;
}

/* The icon whose image or name is under the pointer, leaving out the ones
 * being dragged; nil when there is none. */
- (FSNIcon *)localIconAtPoint:(NSPoint)containerPoint
                    excluding:(NSArray *)dragged
{
  NSArray *reps;
  NSUInteger i;

  if ([container respondsToSelector: @selector(reps)] == NO)
    return nil;

  reps = [container reps];
  for (i = 0; i < [reps count]; i++)
    {
      FSNIcon *ic = [reps objectAtIndex: i];

      if ([ic isKindOfClass: [FSNIcon class]] == NO)
	continue;
      if ([dragged containsObject: ic])
	continue;
      if ([ic pointIsOnNode: [ic convertPoint: containerPoint fromView: container]])
	return ic;
    }

  return nil;
}

/* Whether the dragged files could be filed into this icon.  Candidates are
 * all siblings of what is being dragged, which is what makes the test this
 * short: the long validation in -draggingEntered: guards drops that cross
 * folders, and none of what it rules out - a folder into itself or into its
 * own subtree, a name already taken by a directory over there, an
 * unwritable source - can arise between siblings of one folder. */
- (BOOL)iconTakesLocalDrop:(FSNIcon *)ic
{
  FSNode *nd = [ic node];

  if (ic == nil)
    return NO;
  /* An application opens what is dropped on it; that it is not writable
     (every one in /System is not) only matters for filing into a folder. */
  if ([nd isApplication])
    {
      return YES;
    }
  if (([nd isDirectory] == NO) || [nd isLocked] || ([nd isWritableWithAuthorization] == NO))
    return NO;
  if ([nd isPackage] && ([nd isApplication] == NO))
    return NO;

  return YES;
}

/* What letting go of the dragged icons on target does with the keys held
 * now.  A folder of the same window can still be on another volume - a
 * mount point, a volume on the desktop - and files that cannot go there are
 * copied, as anywhere else they are dropped.  An application opens them. */
- (NSDragOperation)localDropOperationOnIcon:(FSNIcon *)target
{
  NSDragOperation keysAsk = dragOperationForCurrentModifierFlags();

  if ([[target node] isApplication])
    {
      return keysAsk;
    }
  return FSNDropOperationForKeys(keysAsk,
                                 FSNDropMustCopy([[node path] stringByDeletingLastPathComponent],
                                                 [[target node] path]));
}

/* File the dragged icons into the icon they were dropped on: hand them to it
 * if it is an application, otherwise run what -localDropOperationOnIcon:
 * says. */
- (void)finishLocalDrop:(NSArray *)dragged onIcon:(FSNIcon *)target
{
  NSMutableArray *paths = [NSMutableArray arrayWithCapacity: [dragged count]];
  NSUInteger i;

  for (i = 0; i < [dragged count]; i++)
    [paths addObject: [[[dragged objectAtIndex: i] node] path]];

  if ([[target node] isApplication])
    [target openDroppedPaths: paths];
  else
    [target fileDroppedPaths: paths
		   operation: FSNOperationForDragMask([self localDropOperationOnIcon: target])];
}

/* Icons dropped into another window stay hidden while their files move
 * away: showing them back at the old place first would look like the drop
 * had failed.  A copy or link leaves the originals, so they come back at
 * once; a move that did not happen - cancelled in its confirmation, or
 * refused - brings them back once there has been time for it.  op is what
 * the drop did, NSDragOperationNone when nothing took it. */
- (void)revealIconsAfterDrop:(NSArray *)dragged operation:(NSDragOperation)op
{
  if (op == NSDragOperationNone || (op & (NSDragOperationCopy | NSDragOperationLink)))
    {
      [self revealIconsStillPresent: dragged];
      return;
    }

  [self performSelector: @selector(revealIconsStillPresent:)
             withObject: dragged
             afterDelay: 1.5];
}

- (void)revealIconsStillPresent:(NSArray *)dragged
{
  NSFileManager *fm = [NSFileManager defaultManager];
  NSUInteger i;

  for (i = 0; i < [dragged count]; i++)
    {
      FSNIcon *ic = [dragged objectAtIndex: i];

      if ([fm fileExistsAtPath: [[ic node] path]] && [ic isHidden])
	{
	  FSNIconSetHidden (ic, NO);
	}
    }
}

/*
 * Local icon repositioning (free positioning mode).
 * Moves ALL selected icons together, keeping labels visible.
 * On drop persists every moved icon's position via the container.
 *
 * Over the view the icons live in, they follow the pointer as views.  Over
 * any other of the application's windows, or another drop view of this one,
 * they travel on as an image and that window's drop views get the drag (see
 * FSNIconDragSession).  Only another application's window needs GNUstep's
 * drag machinery, and the move hands over to it there.
 */
- (void)repositionLocal:(NSEvent *)firstEvent offset:(NSSize)initialOffset
{
  NSWindow *win = [self window];
  NSPoint startLoc = [firstEvent locationInWindow];
  NSPoint curLoc = NSMakePoint(startLoc.x + initialOffset.width,
                               startLoc.y + initialOffset.height);
  NSPoint lastLoc = NSMakePoint(-1, -1);
  /* The window server's requests to redraw come as application events:
   * left in the queue until the drag ends, every window the dragged icons
   * passed over kept whatever had been on the screen there. */
  NSUInteger mask = NSLeftMouseDraggedMask | NSLeftMouseUpMask | NSPeriodicMask
    | NSAppKitDefinedMask | NSFlagsChangedMask | NSKeyDownMask;
  FSNSpringLoader *loader = [FSNSpringLoader sharedLoader];
  FSNIconDragSession *session;
  NSView *home;
  NSEvent *event;
  FSNIcon *dropTarget = nil;
  FSNIcon *springIcon = nil;
  BOOL didMove = NO;
  NSSize delta = NSZeroSize;
  NSTimeInterval lastFrame = 0.0;
  BOOL framePending = NO;

  /* Collect all selected icons and record their original frames */
  NSMutableArray *allIcons = [NSMutableArray arrayWithObject: self];
  NSMutableArray *origFrames = [NSMutableArray array];
  [origFrames addObject: [NSValue valueWithRect: [self frame]]];

  if ([container respondsToSelector: @selector(selectedReps)])
    {
      NSArray *sel = [container selectedReps];
      NSUInteger i;
      for (i = 0; i < [sel count]; i++)
        {
          id rep = [sel objectAtIndex: i];
          if (rep != self && [rep isKindOfClass: [FSNIcon class]])
            {
              [allIcons addObject: rep];
              [origFrames addObject: [NSValue valueWithRect: [rep frame]]];
            }
        }
    }

  /* Drag deltas must be expressed in the container's coordinate space,
   * not window base coords: the spatial container (GWSpatialIconsView)
   * is flipped, so window Y-up would move frames the wrong way.
   * -convertPoint:fromView:nil accounts for the flip; for non-flipped
   * containers (browser/desktop) the container delta equals the window
   * delta, so this is a no-op there. */
  NSPoint startLocal = [container convertPoint: startLoc fromView: nil];

  home = [container enclosingScrollView];
  if (home == nil)
    home = container;

  session = AUTORELEASE ([[FSNIconDragSession alloc] initWithIcons: allIcons
                                                            source: self
                                                          inWindow: win
                                                         grabPoint: startLoc]);

  FSNForgetForeignWindowAnswer();
  FSNRaiseDraggedIcons(container, allIcons);

  /* The icons travel in a window of their own from the start, over their
   * own view as over any other: drawn two ways - in the view here, in the
   * window elsewhere - they changed looks on the way.  They leave their
   * places meanwhile, so it is they that are carried and not a copy of
   * them.  The first drag event is consumed by mouseDown's while-loop
   * before we're called, so the picture is placed here. */
  [session followPointerAtScreenPoint: [win convertBaseToScreen: curLoc]];
  [session hideIcons];
  {
    NSPoint seedEndLocal = [container convertPoint: curLoc fromView: nil];

    delta = NSMakeSize(seedEndLocal.x - startLocal.x, seedEndLocal.y - startLocal.y);
    didMove = (fabs(delta.width) > 0.5 || fabs(delta.height) > 0.5);
  }

  /* Periodic events keep the loop turning while the pointer rests: that is
   * what times a folder springing open under it. */
  [NSEvent startPeriodicEventsAfterDelay: 0.05 withPeriod: 0.05];

  while (1)
    {
      NSEvent *pendingUp = nil;
      NSPoint screen;
      NSWindow *under;
      NSView *hit;
      BOOL overHome = NO;

      /* A position held back until the next frame is acted on when that
       * frame is due, whether or not the pointer moves on by then. */
      event = [NSApp nextEventMatchingMask: mask
                                 untilDate: framePending
          ? [NSDate dateWithTimeIntervalSinceReferenceDate: lastFrame + FSNMoveFrameInterval]
          : [NSDate distantFuture]
                                    inMode: NSEventTrackingRunLoopMode
                                   dequeue: YES];
      if ([event type] == NSAppKitDefined)
        {
          [NSApp sendEvent: event];
          continue;
        }
      /* Escape takes the drag back: the icons stay where they were. */
      if ([event type] == NSKeyDown)
        {
          if ([[event charactersIgnoringModifiers] isEqualToString: @"\e"])
            {
              [NSEvent stopPeriodicEvents];
              [session finish];
              [session showIcons];
              [dropTarget setDropHighlighted: NO];
              [loader pointerLeftView: springIcon];
              [loader dragEnded];
              return;
            }
          continue;
        }
      /* A key that changes what letting go does is shown at once, with the
       * pointer where it is. */
      if ([event type] == NSFlagsChanged)
        {
          lastLoc = NSMakePoint(-1, -1);
        }

      /* X11 delivers motion faster than it can be followed, so only the
       * newest position is acted on - but it is always acted on, even when the
       * button has already come up behind it.  That last position is the one
       * that decides where the icons land and whether a folder takes them, so
       * dropping it would lose the drop. */
      while ([event type] != NSLeftMouseUp)
        {
          NSEvent *queued;

          if ([event type] == NSLeftMouseDragged)
            curLoc = [event locationInWindow];

          queued = [NSApp nextEventMatchingMask: mask
                                      untilDate: [NSDate distantPast]
                                         inMode: NSEventTrackingRunLoopMode
                                        dequeue: YES];
          if (queued == nil)
            break;
          if ([queued type] == NSAppKitDefined)
            {
              [NSApp sendEvent: queued];
              continue;
            }
          if ([queued type] == NSLeftMouseUp)
            {
              pendingUp = queued;
              break;
            }
          /* A key is dealt with on the next turn, after this position. */
          if ([queued type] == NSKeyDown || [queued type] == NSFlagsChanged)
            {
              [NSApp postEvent: queued atStart: YES];
              break;
            }
          event = queued;
        }

      /* The release can arrive before the position it belongs to has been
       * acted on: a busy app finds the whole gesture already waiting, so
       * mouseDown's loop hands the last dragged event over and the release
       * is the next event here, and a position can also be held back for
       * the next frame.  Breaking straight out would lose that position,
       * and with it the folder the icons were let go over: the drop did
       * not happen and nothing was asked. */
      if ([event type] == NSLeftMouseUp)
        {
          if (NSEqualPoints(curLoc, lastLoc))
            break;
          pendingUp = event;
        }

      /* A tick with the pointer at rest only times a spring: nothing moved,
       * so nothing needs to be looked up or moved again. */
      if (NSEqualPoints(curLoc, lastLoc))
        {
          if ([session isAway])
            {
              [session dragAwayRests];
            }
          else
            {
              if (springIcon != nil)
                [loader pointerRestsOnNode: [springIcon node]
                                    inView: springIcon
                                   flasher: springIcon
                              draggedPaths: [session paths]];
              [loader dragIsOverWindow: win];
            }

          if (pendingUp != nil)
            break;
          continue;
        }
      if (pendingUp == nil
          && [NSDate timeIntervalSinceReferenceDate] - lastFrame < FSNMoveFrameInterval)
        {
          framePending = YES;
          continue;
        }
      framePending = NO;
      lastFrame = [NSDate timeIntervalSinceReferenceDate];
      lastLoc = curLoc;

      screen = [win convertBaseToScreen: curLoc];

      /* Another application's window: only GNUstep's drag machinery reaches
       * it. */
      if ([self otherApplicationIsUnderPointer])
        {
          [NSEvent stopPeriodicEvents];
          [session finish];
          [session showIcons];
          [dropTarget setDropHighlighted: NO];
          [loader pointerLeftView: springIcon];
          [self startExternalDragOnEvent: firstEvent withMouseOffset: initialOffset];
          return;
        }

      under = [session windowAtScreenPoint: screen];
      if (under == win)
        {
          for (hit = [[[win contentView] superview] hitTest: curLoc];
               hit != nil; hit = [hit superview])
            {
              if (hit == home)
                {
                  overHome = YES;
                  break;
                }
            }
        }

      if (overHome)
        {
          NSPoint localInContainer;
          FSNIcon *hover;

          [session returnToSource];

          /* Reach the parts of a canvas larger than its viewport.  The
           * deltas below are in container coordinates, which scrolling does
           * not change, so this composes with the move. */
          if ([event type] == NSLeftMouseDragged)
            [container autoscroll: event];

          /* Delta in container space (see startLocal above): correct for
           * both the flipped spatial container and non-flipped ones. */
          localInContainer = [container convertPoint: curLoc fromView: nil];

          hover = [self localIconAtPoint: localInContainer excluding: allIcons];

          /* A folder under the pointer opens up to say that letting go here
           * files the icons into it instead of leaving them on the spot. */
          {
            FSNIcon *target = [self iconTakesLocalDrop: hover] ? hover : nil;

            if (target != dropTarget)
              {
                [dropTarget setDropHighlighted: NO];
                dropTarget = target;
                [dropTarget setDropHighlighted: YES];
              }
          }

          /* A folder the icons rest on springs open - also one that cannot
           * take them itself, since the move may be heading further down. */
          if (hover != springIcon)
            {
              [loader pointerLeftView: springIcon];
              springIcon = hover;
            }
          if (springIcon != nil)
            [loader pointerRestsOnNode: [springIcon node]
                                inView: springIcon
                               flasher: springIcon
                          draggedPaths: [session paths]];

          [session followPointerAtScreenPoint: screen];
          /* Rearranging moves the icons, or duplicates them; filing them
           * into a folder does what the held keys ask for, or copies to
           * another volume. */
          [session showOperation: (dropTarget != nil)
                                    ? [self localDropOperationOnIcon: dropTarget]
                                    : FSNRearrangeOperation()];
          delta = NSMakeSize(localInContainer.x - startLocal.x,
                             localInContainer.y - startLocal.y);
          didMove = YES;

          [loader dragIsOverWindow: win];
        }
      else
        {
          [dropTarget setDropHighlighted: NO];
          dropTarget = nil;
          [loader pointerLeftView: springIcon];
          springIcon = nil;

          [session dragAwayOverWindow: under atScreenPoint: screen];
        }

      if (pendingUp != nil)
        break;
    }

  [NSEvent stopPeriodicEvents];
  [loader pointerLeftView: springIcon];

  if ([session isAway])
    {
      NSDragOperation op = [session operation];

      /* Gone from here while their files move away; back if they do not. */
      [session hideIcons];
      if ([session dropAtScreenPoint: [win convertBaseToScreen: curLoc]] == NO)
        {
          op = NSDragOperationNone;
        }
      [self revealIconsAfterDrop: allIcons operation: op];
      return;
    }

  [session finish];

  /* The drop lands in this window, where the gesture started: nothing a
   * folder sprang open in stays open. */
  [loader dragDroppedInWindow: win];

  /* Let go over a folder: the files go into it, and the icons stay away
   * while they do.  A free-position drag never reaches the drag machinery,
   * so this is the only place such a drop can be recognised. */
  if (dropTarget)
    {
      [dropTarget setDropHighlighted: NO];
      [self finishLocalDrop: allIcons onIcon: dropTarget];
      /* An application opens the files and leaves them where they are. */
      [self revealIconsAfterDrop: allIcons
                       operation: ([[dropTarget node] isApplication]
                                   ? NSDragOperationNone
                                   : [self localDropOperationOnIcon: dropTarget])];
      return;
    }

  if (didMove && FSNRearrangeOperation() == NSDragOperationCopy
      && [container respondsToSelector: @selector(duplicateIcons:toCenterPoints:)])
    {
      [container duplicateIcons: allIcons
                 toCenterPoints: FSNDroppedCenters(container, origFrames,
                                                   delta.width, delta.height)];
    }
  else if (didMove
           && [container respondsToSelector: @selector(batchRepositionIcons:toCenterPoints:)])
    {
      FSNMoveDraggedIcons(container, allIcons, origFrames,
                          delta.width, delta.height);
      /* Tiles once and stores the positions once for all moved icons. */
      [container batchRepositionIcons: allIcons
                       toCenterPoints: FSNDroppedCenters(container, origFrames,
                                                         delta.width, delta.height)];
    }
  [session showIcons];
}

@end


@implementation FSNIcon (DraggingSource)

- (void)startExternalDragOnEvent:(NSEvent *)event
                 withMouseOffset:(NSSize)offset
{
  if ([container respondsToSelector: @selector(selectedPaths)])
    {
      NSArray *selectedPaths = [container selectedPaths];
      NSPasteboard *pb = [NSPasteboard pasteboardWithName: NSDragPboard];

      [pb declareTypes: [NSArray arrayWithObject: NSFilenamesPboardType]
		 owner: nil];

      if ([pb setPropertyList: selectedPaths forType: NSFilenamesPboardType])
	{
	  NSMutableArray *dragged = [NSMutableArray arrayWithObject: self];
	  NSImage *dragIcon;
	  NSRect group;
	  NSPoint corner;
	  NSUInteger i;

	  /* The icons themselves travel, with their names, as they stand in
	   * the view - one or many. */
	  if ([container respondsToSelector: @selector(selectedReps)])
	    {
	      NSArray *sel = [container selectedReps];

	      for (i = 0; i < [sel count]; i++)
		{
		  id rep = [sel objectAtIndex: i];

		  if (rep != self && [rep isKindOfClass: [FSNIcon class]])
		    {
		      [dragged addObject: rep];
		    }
		}
	    }
	  dragIcon = FSNDragImageOfIcons(dragged, &group);
	  /* The image is placed by its lower left corner in the window. */
	  corner = NSMakePoint(NSMinX(group),
			       [container isFlipped] ? NSMaxY(group) : NSMinY(group));

	  /* Command+Alternate drags create Alias records - mark the drag
	   * with the alias arrow so the user can tell it from a copy or
	   * symlink. */
	  if (FSNLinkDropCreatesAlias())
	    {
	      dragIcon = FSNLinkBadgedImage(dragIcon);
	    }

	  /* Check if all selected paths are mountpoints and notify the Dock */
	  [self notifyDockAboutDragWithPaths: selectedPaths];

	  [[self window] dragImage: dragIcon
				at: [container convertPoint: corner toView: nil]
			    offset: offset
			     event: event
			pasteboard: pb
			    source: self
			 slideBack: slideBack];
	}
    }
}

- (NSDragOperation)draggingSourceOperationMaskForLocal:(BOOL)flag
{
  return NSDragOperationEvery;
}

- (void)draggedImage:(NSImage *)anImage
             endedAt:(NSPoint)aPoint
           deposited:(BOOL)flag
{
  dragdelay = 0;
  onSelf = NO;

  /* Notify the Dock that the drag has ended */
  [[NSNotificationCenter defaultCenter] postNotificationName: @"GWDragMountpointEnded" object: nil];

  if ([container respondsToSelector: @selector(restoreLastSelection)])
    {
      [container restoreLastSelection];
    }

  if (flag == NO)
    {
      if ([container respondsToSelector: @selector(removeUndepositedRep:)])
	{
	  [container removeUndepositedRep: self];
	}
    }
}

- (void)notifyDockAboutDragWithPaths:(NSArray *)paths
{
  NSWorkspace *workspace = [NSWorkspace sharedWorkspace];
  NSArray *volumePaths = [workspace mountedLocalVolumePaths];
  BOOL allAreMountpoints = YES;
  NSUInteger i;

  if ([paths count] == 0) {
    allAreMountpoints = NO;
  } else {
    for (i = 0; i < [paths count]; i++) {
      NSString *path = [paths objectAtIndex: i];
      if (![volumePaths containsObject: path]) {
        allAreMountpoints = NO;
        break;
      }
    }
  }

  /* Post notification to update the Dock's Trash icon */
  NSDictionary *userInfo = [NSDictionary dictionaryWithObject: [NSNumber numberWithBool: allAreMountpoints]
                                                      forKey: @"allAreMountpoints"];
  [[NSNotificationCenter defaultCenter] postNotificationName: @"GWDragMountpointStarted" 
                                                      object: nil 
                                                    userInfo: userInfo];
}

@end


@implementation FSNIcon (DraggingDestination)

/* The drag machinery picks its destination by view frame, and ours also
 * covers the padding around the image and the name.  Only image and name
 * stand for the node, so anywhere else the icon steps aside and lets the view
 * behind it handle the drag: a drop in the padding around a plain file used
 * to do nothing at all, and one in the padding around a folder went into that
 * folder although nothing had highlighted to say so. */
/* Only a container that implements the whole NSDraggingDestination sequence
 * can be handed a drag: the path view, for one, answers -draggingUpdated:
 * alone, and the rest of the sequence would be sent into nothing. */
- (BOOL)containerTakesDrags
{
  return ([container respondsToSelector: @selector(draggingEntered:)]
          && [container respondsToSelector: @selector(draggingUpdated:)]
          && [container respondsToSelector: @selector(prepareForDragOperation:)]
          && [container respondsToSelector: @selector(performDragOperation:)]
          && [container respondsToSelector: @selector(concludeDragOperation:)]);
}

- (BOOL)draggingPointIsOnNode:(id <NSDraggingInfo>)sender
{
  NSPoint p = [self convertPoint: [sender draggingLocation] fromView: nil];

  if (icnPosition == NSImageOnly)
    return [self mouse: p inRect: icnBounds];

  return ([self mouse: p inRect: icnBounds] || [self mouse: p inRect: labelRect]);
}

- (NSDragOperation)draggingEntered:(id <NSDraggingInfo>)sender
{
  NSPasteboard *pb;
  NSDragOperation sourceDragMask;
  NSArray *sourcePaths;
  NSString *fromPath;
  NSString *nodePath;
  NSString *prePath;
  NSUInteger i, count;

  isDragTarget = NO;
  onSelf = NO;

  if ([self draggingPointIsOnNode: sender] == NO && [self containerTakesDrags])
    {
      dragProxied = YES;
      return [container draggingEntered: sender];
    }
  dragProxied = NO;

  pb = [sender draggingPasteboard];
  sourcePaths = nil;

  /* A link dropped on a folder becomes an Internet location file in it. */
  if ([FSNLocationFile URLForPasteboard: pb] != nil)
    {
      if (selection || isLocked || [node isDirectory] == NO
	  || [node isPackage] || [node isWritableWithAuthorization] == NO
	  || [node isSubnodeOfPath: [desktopApp trashPath]])
	{
	  return NSDragOperationNone;
	}
      isDragTarget = YES;
      negotiatedDragOp = NSDragOperationCopy;
      return NSDragOperationCopy;
    }

  if ([[pb types] containsObject: NSFilenamesPboardType])
    {
      sourcePaths = [pb propertyListForType: NSFilenamesPboardType];
    }
  
  /* Check for ISO drop onto mount point BEFORE general writability checks */
  if (sourcePaths && [sourcePaths count] == 1 && [node isMountPoint])
    {
      NSString *droppedPath = [sourcePaths objectAtIndex: 0];
      Class handlerClass = NSClassFromString(@"ISOWriteHandler");


      if ([handlerClass respondsToSelector:@selector(validationMessageForISODrop:ontoNode:)]) {
        NSString *diag = [handlerClass validationMessageForISODrop:droppedPath ontoNode:node];
        if (diag == nil) {
          isDragTarget = YES;
          return NSDragOperationCopy;
        }
      } else if ([handlerClass respondsToSelector: @selector(canHandleISODrop:ontoNode:)]) {
        if ([handlerClass canHandleISODrop: droppedPath ontoNode: node]) {
          isDragTarget = YES;
          return NSDragOperationCopy;
        }
      }
    }

  if (selection || isLocked || ([node isDirectory] == NO)
      || (([node isWritableWithAuthorization] == NO) && ([node isApplication] == NO)))
    {
      return NSDragOperationNone;
    }

  if ([node isDirectory])
    {
      if ([node isSubnodeOfPath: [desktopApp trashPath]])
	{
	  return NSDragOperationNone;
	}
    }

  if ([node isPackage] && ([node isApplication] == NO))
    {
      if ([container respondsToSelector: @selector(baseNode)])
	{
	  if ([node isEqual: [container baseNode]] == NO)
	    {
	      return NSDragOperationNone;
	    }
	}
      else
	{
	  return NSDragOperationNone;
	}
    }

  if (sourcePaths == nil && [[pb types] containsObject: NSFilenamesPboardType])
    {
      sourcePaths = [pb propertyListForType: NSFilenamesPboardType];
    }
  else if ([[pb types] containsObject: @"GWRemoteFilenamesPboardType"])
    {
      if ([node isPackage] == NO)
	{
	  NSData *pbData = [pb dataForType: @"GWRemoteFilenamesPboardType"];
	  NSDictionary *pbDict = [NSUnarchiver unarchiveObjectWithData: pbData];

	  sourcePaths = [pbDict objectForKey: @"paths"];
	}
    }

  if (sourcePaths == nil)
    {
    return NSDragOperationNone;
    }

  count = [sourcePaths count];
  if (count == 0)
    {
      return NSDragOperationNone;
    }

  nodePath = [node path];

  if (selection)
    {
      if ([selection isEqual: sourcePaths])
	{
	  onSelf = YES;
	}
    }
  else if (count == 1)
    {
      if ([nodePath isEqual: [sourcePaths objectAtIndex: 0]])
	{
	  onSelf = YES;
	}
    }

  if (onSelf)
    {
      isDragTarget = YES;
      return NSDragOperationMove;
    }

  fromPath = [[sourcePaths objectAtIndex: 0] stringByDeletingLastPathComponent];

  if ([nodePath isEqual: fromPath])
    {
      return NSDragOperationNone;
    }

  if ([sourcePaths containsObject: nodePath])
    {
      return NSDragOperationNone;
    }

  prePath = [NSString stringWithString: nodePath];

  while (![prePath isEqual: path_separator()])
    {
      if ([sourcePaths containsObject: prePath])
        return NSDragOperationNone;
      prePath = [prePath stringByDeletingLastPathComponent];
    }


  if ([node isDirectory] && [node isParentOfPath: fromPath])
    {
      NSArray *subNodes = [node subNodes];

      for (i = 0; i < [subNodes count]; i++)
	{
	  FSNode *nd = [subNodes objectAtIndex: i];

	  if ([nd isDirectory])
	    {
	      NSUInteger j;

	      for (j = 0; j < count; j++) {
		NSString *fname = [[sourcePaths objectAtIndex: j] lastPathComponent];

		if ([[nd lastPathComponent] isEqual: fname])
		  {
		    return NSDragOperationNone;
		  }
	      }
	    }
	}
    }

  if ([node isApplication])
    {
      if (([container respondsToSelector: @selector(baseNode)] == NO)
	  || ([node isEqual: [container baseNode]] == NO))
	{
	  for (i = 0; i < count; i++)
	    {
	      CREATE_AUTORELEASE_POOL(arp);
	      FSNode *nd = [FSNode nodeWithPath: [sourcePaths objectAtIndex: i]];

	      if (([nd isPlain] == NO) && ([nd isPackage] == NO))
		{
		  RELEASE (arp);
		  return NSDragOperationNone;
		}
	      RELEASE (arp);
	    }
	}
      else if ([node isEqual: [container baseNode]] == NO)
	{
	  return NSDragOperationNone;
	}
    }

  isDragTarget = YES;
  forceCopy = NO;

  onApplication = ([node isApplication]
		   && [container respondsToSelector: @selector(baseNode)]
		   && [node isEqual: [container baseNode]]);

  sourceDragMask = dragOperationForCurrentModifierFlags();
  if (sourceDragMask & NSDragOperationMove)
    {
      if (([[NSFileManager defaultManager] isWritableFileAtPath: fromPath]
	   && pathsAreOnSameVolume(fromPath, nodePath))
	  || ([node isApplication] && (onApplication == NO)))
	{
	  negotiatedDragOp = NSDragOperationMove;
	  return NSDragOperationMove;
	}
      else if (([node isApplication] == NO) || onApplication)
	{
	  forceCopy = YES;
	  negotiatedDragOp = NSDragOperationCopy;
	  return NSDragOperationCopy;
	}
    }

  if (sourceDragMask & NSDragOperationCopy)
    {
      if ([node isApplication])
	{
	  negotiatedDragOp = (onApplication ? NSDragOperationCopy : NSDragOperationMove);
	  return negotiatedDragOp;
	}
      else
	{
	  negotiatedDragOp = NSDragOperationCopy;
	  return NSDragOperationCopy;
	}
    }

  if (sourceDragMask & NSDragOperationLink)
    {
      if ([node isApplication])
	{
	  negotiatedDragOp = (onApplication ? NSDragOperationLink : NSDragOperationMove);
	  return negotiatedDragOp;
	}
      else
	{
	  negotiatedDragOp = NSDragOperationLink;
	  return NSDragOperationLink;
	}
    }

  return NSDragOperationNone;
}

- (NSDragOperation)draggingUpdated:(id <NSDraggingInfo>)sender
{
  NSDragOperation sourceDragMask = dragOperationForCurrentModifierFlags();

  if ([self draggingPointIsOnNode: sender] == NO)
    {
      [[FSNSpringLoader sharedLoader] pointerLeftView: self];

      if (drawicon == selectedicon)
	{
	  drawicon = icon;
	  [self setNeedsDisplay: YES];
	}
      /* The view behind us never saw the drag enter, so announce it there
	 before asking it what it makes of the drag. */
      if (dragProxied == NO && [self containerTakesDrags])
	{
	  isDragTarget = NO;
	  dragProxied = YES;
	  [container draggingEntered: sender];
	}
      return [container draggingUpdated: sender];
    }
  else
    {
      if (dragProxied)
	{
	  dragProxied = NO;
	  [container draggingExited: sender];
	  return [self draggingEntered: sender];
	}

      if ((selectedicon == nil) && isDragTarget && (onSelf == NO))
	{
	  ASSIGN (selectedicon, [fsnodeRep openFolderIconOfSize: iconSize forNode: node]);
	}
      if (selectedicon && (drawicon == icon) && isDragTarget && (onSelf == NO))
	{
	  drawicon = selectedicon;
	  [self setNeedsDisplay: YES];
	}

      /* A folder the drag rests on springs open after a while - also one
	 that cannot take the drop itself, since the drag may be heading for
	 a folder further down. */
      if (onSelf == NO)
	{
	  [[FSNSpringLoader sharedLoader]
	    pointerRestsOnNode: node
			inView: self
		       flasher: self
		  draggedPaths: [FSNSpringLoader draggedPathsOfDraggingInfo: sender]];
	}
    }

  if (isDragTarget == NO)
    {
      return NSDragOperationNone;
    }

  if (sourceDragMask & NSDragOperationMove)
    {
      negotiatedDragOp = forceCopy ? NSDragOperationCopy : NSDragOperationMove;
      return negotiatedDragOp;
    }

  if (sourceDragMask & NSDragOperationCopy)
    {
      if ([node isApplication])
	{
	  negotiatedDragOp = (onApplication ? NSDragOperationCopy : NSDragOperationMove);
	  return negotiatedDragOp;
	}
      else
	{
	  negotiatedDragOp = NSDragOperationCopy;
	  return NSDragOperationCopy;
	}
    }

  if (sourceDragMask & NSDragOperationLink)
    {
      if ([node isApplication])
	{
	  negotiatedDragOp = (onApplication ? NSDragOperationLink : NSDragOperationMove);
	  return negotiatedDragOp;
	}
      else
	{
	  negotiatedDragOp = NSDragOperationLink;
	  return NSDragOperationLink;
	}
    }

  return NSDragOperationNone;
}

- (void)draggingExited:(id <NSDraggingInfo>)sender
{
  [[FSNSpringLoader sharedLoader] pointerLeftView: self];
  isDragTarget = NO;

  if (dragProxied)
    {
      dragProxied = NO;
      [container draggingExited: sender];
    }

  if (onSelf == NO)
    {
      drawicon = icon;
      [container setNeedsDisplayInRect: [self frame]];
      [self setNeedsDisplay: YES];
    }

  onSelf = NO;
}

- (BOOL)prepareForDragOperation:(id <NSDraggingInfo>)sender
{
  if (dragProxied)
    return [container prepareForDragOperation: sender];

  return isLocked ? NO : isDragTarget;
}

- (BOOL)performDragOperation:(id <NSDraggingInfo>)sender
{
  if (dragProxied)
    return [container performDragOperation: sender];

  if (isDragTarget && isLocked == NO
      && [FSNLocationFile URLForPasteboard: [sender draggingPasteboard]] != nil)
    {
      /* Written here, not on conclude, so a failure refuses the drop. */
      return [FSNLocationFile
	       writeWeblocFromPasteboard: [sender draggingPasteboard]
			     inDirectory: [node path]] != nil;
    }

  return isLocked ? NO : isDragTarget;
}

- (void)concludeDragOperation:(id <NSDraggingInfo>)sender
{
  NSPasteboard *pb;
  NSArray *sourcePaths;
  NSString *operation;
  NSString *source;
  NSString *trashPath;

  isDragTarget = NO;
  operation = nil;

  if (dragProxied)
    {
      dragProxied = NO;
      [container concludeDragOperation: sender];
      return;
    }

  if (isLocked)
    {
      return;
    }

  if (onSelf)
    {
      [container resizeWithOldSuperviewSize: [container frame].size];
      onSelf = NO;
      return;
    }

  drawicon = icon;
  [self setNeedsDisplay: YES];

  pb = [sender draggingPasteboard];

  if ([FSNLocationFile URLForPasteboard: pb] != nil)
    {
      return;
    }

  if ([node isPackage] == NO)
    {
      if ([[pb types] containsObject: @"GWRemoteFilenamesPboardType"])
	{
	  NSData *pbData = [pb dataForType: @"GWRemoteFilenamesPboardType"];

	  [desktopApp concludeRemoteFilesDragOperation: pbData
					   atLocalPath: [node path]];
	  return;

	}
    }

  sourcePaths = [pb propertyListForType: NSFilenamesPboardType];

  /* Check for ISO file drop onto physical device mount point */
  if ([sourcePaths count] == 1 && [node isMountPoint])
    {
      NSString *droppedPath = [sourcePaths objectAtIndex: 0];
      Class handlerClass = NSClassFromString(@"ISOWriteHandler");
      
      if (handlerClass && 
          [handlerClass respondsToSelector: @selector(canHandleISODrop:ontoNode:)] &&
          [handlerClass canHandleISODrop: droppedPath ontoNode: node])
        {
          /* Let ISOWriteHandler handle this - it will show confirmation dialog */
          if ([handlerClass handleISODrop: droppedPath ontoNode: node])
            {
              return; /* ISO write flow handled it */
            }
          /* If handleISODrop returns NO, user chose to copy file normally */
        }
    }

  if (([node isApplication] == NO) || onApplication)
    {
      source = [[sourcePaths objectAtIndex: 0] stringByDeletingLastPathComponent];
      trashPath = [desktopApp trashPath];

      if ([source isEqual: trashPath])
	{
	  operation = @"WorkspaceRecycleOutOperation";
	}
      else
	{
	  operation = FSNOperationForDragMask(negotiatedDragOp);
	}

      [self fileDroppedPaths: sourcePaths operation: operation];
    }
  else
    {
      [self openDroppedPaths: sourcePaths];
    }
}

- (void)openDroppedPaths:(NSArray *)paths
{
  FSNOpenPathsWithApplication(paths, node);
}

- (void)fileDroppedPaths:(NSArray *)paths operation:(NSString *)operation
{
  NSMutableArray *files = [NSMutableArray arrayWithCapacity: [paths count]];
  NSMutableDictionary *opDict = [NSMutableDictionary dictionaryWithCapacity: 4];
  NSUInteger i;

  if ([paths count] == 0)
    return;

  for (i = 0; i < [paths count]; i++)
    [files addObject: [[paths objectAtIndex: i] lastPathComponent]];

  [opDict setObject: operation forKey: @"operation"];
  [opDict setObject: [[paths objectAtIndex: 0] stringByDeletingLastPathComponent]
	      forKey: @"source"];
  [opDict setObject: [node path] forKey: @"destination"];
  [opDict setObject: files forKey: @"files"];

  [desktopApp performFileOperation: opDict];
}

@end


@implementation FSNIconNameEditor

- (void)dealloc
{
  RELEASE (node);
  [super dealloc];
}

- (void)setNode:(FSNode *)anode
    stringValue:(NSString *)str
{
  DESTROY (node);
  if (anode)
    {
      ASSIGN (node, anode);
    }
  [self setStringValue: str];
}

- (FSNode *)node
{
  return node;
}

- (void)viewDidMoveToSuperview
{
  [super viewDidMoveToSuperview];
  container = (NSView <FSNodeRepContainer> *)[self superview];
}

- (void)mouseDown:(NSEvent *)theEvent
{
  /* Over a selected icon this field is just its name: the press belongs
     to the icon (select, drag, open, or rename after a pause). */
  if ([self isEditable] == NO
      && [container respondsToSelector: @selector(iconNameEditorMouseDown:)])
    {
      [(FSNIconsView *)container iconNameEditorMouseDown: theEvent];
      return;
    }

  if ([self isEditable] == NO)
    {
      if ([container respondsToSelector: @selector(canStartRepNameEditing)]
	  && [container canStartRepNameEditing])
	{
	  [self setAlignment: NSLeftTextAlignment];
	  [self setSelectable: YES];
	  [self setEditable: YES];
	  [[self window] makeFirstResponder: self];
	}
    }
  else
    {
      [super mouseDown: theEvent];
    }
}

/* Until renaming starts the field is the selected icon's name, on the
 * same rounded plate the icon draws. */
- (void)drawRect:(NSRect)rect
{
  NSCell *cell = [self cell];
  CGFloat radius = NSHeight ([self bounds]) / 2;

  if ([self isEditable] || [self drawsBackground] == NO)
    {
      [super drawRect: rect];
      return;
    }
  [[self backgroundColor] set];
  [[NSBezierPath bezierPathWithRoundedRect: [self bounds]
                                   xRadius: radius
                                   yRadius: radius] fill];
  [(NSTextFieldCell *)cell setDrawsBackground: NO];
  [cell drawWithFrame: [self bounds] inView: self];
  [(NSTextFieldCell *)cell setDrawsBackground: YES];
}

- (void)viewDidMoveToWindow
{
  [super viewDidMoveToWindow];
  /* The tip set before the icon had a window needs its tracking rect now;
   * it is the one already looked up, not looked up again. */
  if ([self window] && [self toolTip] != nil)
    {
      [self setToolTip: [self toolTip]];
    }
}

@end


void FSNIconSetHidden(FSNIcon *icon, BOOL hidden)
{
  NSView *container = [icon superview];

  if ([container respondsToSelector: @selector(setRep:hiddenForFlight:)])
    {
      [(id)container setRep: icon hiddenForFlight: hidden];
      return;
    }
  /* A container without a label view of its own. */
  [icon setHidden: hidden];
  [container setNeedsDisplayInRect: [icon frame]];
}
