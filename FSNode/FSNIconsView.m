/* FSNIconsView.m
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
#include <unistd.h>
#include <sys/types.h>

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import <GNUstepGUI/GSVersion.h>

#import "FSNIconsView.h"
#import "FSNIcon.h"
#import "FSNArrangement.h"
#import "FSNFunctions.h"
#import "FSNMetadataProvider.h"
#import "FSNLocationFile.h"
#import "FSNIconPositionStore.h"
#import "FSNPlacementEnumerator.h"
#import "FSNRenamePolicy.h"

#define DEF_ICN_SIZE 48
#define DEF_TEXT_SIZE 12
#define DEF_ICN_POS NSImageAbove

/* Left margin from view edge.  This is distinct from COLUMN_GAP_X below
 * because DS_Store positions use a ~26px left margin but 32px column gap.
 * Using the same value for both would cause AUTO-mode and DS_Store icons
 * in the rightmost column to be at different x positions (the 6px offset
 * bug).  Keep them separate and never conflate them. */
#define X_MARGIN (26)
/* Horizontal gap BETWEEN grid columns (not the left margin).
 * Matches the 128px column spacing (96px icon + 32px gap) used by DS_Store.
 * Must be separate from X_MARGIN — see above. */
#define COLUMN_GAP_X (32)
/* Between the names of two neighbouring icons with the names under them:
 * the names take the rest of the room between the columns. */
#define LABEL_GAP_X (4)
#define Y_MARGIN (12)

#define EDIT_MARGIN (4)

#ifndef max
  #define max(a,b) ((a) >= (b) ? (a):(b))
#endif

#ifndef min
  #define min(a,b) ((a) <= (b) ? (a):(b))
#endif

#define CHECK_SIZE(s) \
if (s.width < 1) s.width = 1; \
if (s.height < 1) s.height = 1; \
if (s.width > maxr.size.width) s.width = maxr.size.width; \
if (s.height > maxr.size.height) s.height = maxr.size.height

#define SETRECT(o, x, y, w, h) { \
NSRect rct = NSMakeRect(x, y, w, h); \
if (rct.size.width < 0) rct.size.width = 0; \
if (rct.size.height < 0) rct.size.height = 0; \
[o setFrame: NSIntegralRect(rct)]; \
}

/* we redefine the dockstyle to read the preferences without including Dock.h" */
typedef enum DockStyle
{
  DockStyleClassic = 0,
  DockStyleModern = 1
} DockStyle;

static void GWHighlightFrameRect(NSRect aRect)
{
  NSFrameRectWithWidthUsingOperation(aRect, 1.0, GSCompositeHighlight);
}


const int FSNMinLabelTextSize = 10;
const int FSNMaxLabelTextSize = 16;

@interface FSNIconsView ()
- (NSMutableDictionary *)iconsByPath;
- (void)selectRepsWithPaths:(NSSet *)paths;
- (void)removeRepsOfSubnodePaths:(NSArray *)paths;
- (void)recordAutoPosition:(NSPoint)iloc forName:(NSString *)filename;
@end

@implementation FSNIconsView

- (void)dealloc
{
  [[FSNIconLoader sharedLoader] cancelClient: self];
  [[NSNotificationCenter defaultCenter] removeObserver: self
                                                  name: NSWindowDidBecomeKeyNotification
                                                object: nil];
  [[NSNotificationCenter defaultCenter] removeObserver: self
                                                  name: NSWindowDidResignKeyNotification
                                                object: nil];

  [[NSNotificationCenter defaultCenter] removeObserver: self
                                                  name: NSUserDefaultsDidChangeNotification
                                                object: nil];
  if (_observedClipView)
    {
      [[NSNotificationCenter defaultCenter] removeObserver: self
                                                      name: NSViewFrameDidChangeNotification
                                                    object: _observedClipView];
      [[NSNotificationCenter defaultCenter] removeObserver: self
                                                      name: NSViewBoundsDidChangeNotification
                                                    object: _observedClipView];
      _observedClipView = nil;
    }
  RELEASE (node);
  RELEASE (extInfoType);
  RELEASE (icons);
  RELEASE (labelFont);
  RELEASE (nameEditor);
  RELEASE (horizontalImage);
  RELEASE (verticalImage);
  RELEASE (lastSelection);
  RELEASE (selectionModel);
  RELEASE (backColor);
  RELEASE (textColor);
  RELEASE (disabledTextColor);
  RELEASE (backgroundImage);
  RELEASE (customIconPositions);
  RELEASE (autoIconPositions);

  [super dealloc];
}

/* The window's first key view loop runs through the icons, so this view's
 * next key view is an icon.  An icon taken out, when another folder is shown,
 * can outlive the view in the selection, and is freed only while the clip
 * view lets go of this view: NSClipView then hands the stale icon on as its
 * own next key view, and closing the window crashed. */
- (void)willRemoveSubview:(NSView *)subview
{
  if ([self nextKeyView] == subview)
    {
      [self setNextKeyView: nil];
    }
  [super willRemoveSubview: subview];
}

- (id)init
{
  self = [super init];

  if (self)
    {
      NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
      NSString *appName = [defaults stringForKey: @"DesktopApplicationName"];
      NSString *selName = [defaults stringForKey: @"DesktopApplicationSelName"];
      id defentry;

      fsnodeRep = [FSNodeRep sharedInstance];
      showsIconPreview = YES;

      if (appName && selName)
	{
	  Class desktopAppClass = [[NSBundle mainBundle] classNamed: appName];
	  SEL sel = NSSelectorFromString(selName);
	  desktopApp = [desktopAppClass performSelector: sel];
	}

      /* we tie the transparent selection to the modern dock style */
      transparentSelection = NO;
      defentry = [defaults objectForKey: @"dockstyle"];
      if ([defentry intValue] == DockStyleModern)
	transparentSelection = YES;

      ASSIGN (backColor, [NSColor windowBackgroundColor]);
      ASSIGN (textColor, [NSColor controlTextColor]);
      ASSIGN (disabledTextColor, [NSColor disabledControlTextColor]);

      defentry = [defaults objectForKey: @"iconsize"];
      iconSize = defentry ? [defentry intValue] : DEF_ICN_SIZE;

      defentry = [defaults objectForKey: FSNLabelTextSizeDefaultsKey];
      labelTextSize = defentry ? [defentry intValue] : DEF_TEXT_SIZE;
      ASSIGN (labelFont, [NSFont systemFontOfSize: labelTextSize]);

      defentry = [defaults objectForKey: @"iconposition"];
      iconPosition = defentry ? [defentry intValue] : DEF_ICN_POS;

      wrapsLabels = [self wrapsLabelsDefault];

      /* Baseline for defaultsChanged: - only a real change of the extension
       * display mode warrants relabeling every icon. */
      lastDisplayMode = GSCurrentExtensionDisplayMode();

      {
        NSString *ext = nil;

        [fsnodeRep loadInfoType: &infoType
               extendedInfoType: &ext
                   fromDefaults: defaults];
        ASSIGN (extInfoType, ext);
      }


      nameEditor = [FSNIconNameEditor new];
      [nameEditor setDelegate: self];
      [nameEditor setFont: labelFont];
      [nameEditor setBezeled: NO];
      [nameEditor setAlignment: NSCenterTextAlignment];
      [nameEditor setBackgroundColor: backColor];
      [nameEditor setTextColor: textColor];
      [nameEditor setEditable: NO];
      [nameEditor setSelectable: NO];
      editIcon = nil;

      icons = [NSMutableArray new];
      isDragTarget = NO;
      selectionModel = [[FSNSelectionModel alloc] initWithStyle: FSNSelectionStyleIcon];
      [selectionModel setDelegate: self];
      selectionMask = NSSingleSelectionMask;
      
      // DS_Store free positioning support
      customIconPositions = nil;
      dsStoreIconHeight = 64.0; // Default icon height for coordinate conversion

      [self calculateGridSize];

      [self registerForDraggedTypes: [NSArray arrayWithObjects:
						NSFilenamesPboardType,
					      @"GWRemoteFilenamesPboardType",
					      NSURLPboardType,
					      NSStringPboardType,
					      nil]];

      /* Enable resize notification so resizeWithOldSuperviewSize:
       * (which calls tile) is actually invoked. */
      [self setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];

      [[NSNotificationCenter defaultCenter]
        addObserver: self
           selector: @selector(defaultsChanged:)
               name: NSUserDefaultsDidChangeNotification
             object: nil];
    }

  return self;
}

- (void)defaultsChanged:(NSNotification *)not
{
  /* Only the filename-extension display mode and whether long names go on
   * two lines (each a no-op while unchanged) change what the icons show
   * here; icon size, label size and position are applied
   * through their targeted setters.  Unrelated defaults writes - viewer
   * windows persisting per-folder state on open, navigation and close,
   * window geometry saves - land on this notification too, and re-tiling
   * and repainting every icon in every icons view (the whole desktop)
   * made it flicker for nothing. */
  GSFilenameExtensionDisplayMode mode = GSCurrentExtensionDisplayMode();

  [self setWrapsLabels: [self wrapsLabelsDefault]];
  if (mode == lastDisplayMode)
    {
      return;
    }
  lastDisplayMode = mode;

  {
    NSUInteger i;
    for (i = 0; i < [icons count]; i++)
      {
        FSNIcon *icon = [icons objectAtIndex: i];
        [icon setNodeInfoShowType: [icon nodeInfoShowType]];
        [icon tile];
        [icon setNeedsDisplay: YES];
      }
  }

  /* A name that grew or shrank needs a frame of its own width; without
   * laying the view out again the labels stayed cut to the old names until
   * some other change did it. */
  [self tile];
  [self setNeedsDisplay: YES];
}

/* Arrange By, in the orders shared with the column view (FSNArrangement);
 * the label order uses the label each icon already loaded. */
static NSComparisonResult
compareForArrangement(FSNIcon *a, FSNIcon *b, void *context)
{
  FSNIconsArrangement arrangement = (FSNIconsArrangement)(intptr_t)context;

  if (arrangement == FSNIconsArrangeLabel)
    {
      NSComparisonResult result = [a compareAccordingToLabel: b];

      if (result != NSOrderedSame)
        return result;
    }
  return FSNCompareNodesForArrangement ([a node], [b node], arrangement);
}

- (void)sortIcons
{
  if (arrangement != FSNIconsArrangeNone)
    {
      [icons sortUsingFunction: compareForArrangement
                       context: (void *)(intptr_t)arrangement];
    }
  else if (infoType == FSNInfoExtendedType)
    {
      [icons sortUsingFunction: compareWithExtType
		       context: (void *)NULL];
    }
  else
    {
      [icons sortUsingSelector: [fsnodeRep compareSelectorForDirectory: [node path]]];
    }
}

- (void)calculateGridSize
{
  NSSize highlightSize = NSZeroSize;
  NSSize labelSize = NSZeroSize;
  int lblmargin = [fsnodeRep labelMargin];

  highlightSize.width = ceil(iconSize + 6);
  highlightSize.height = highlightSize.width;

  labelSize.height = floor([fsnodeRep heightOfFont: labelFont]);
  labelSize.width = [fsnodeRep labelWFactor] * labelTextSize;

  gridSize.height = highlightSize.height;

  if (infoType != FSNInfoNameType || showsItemInfo)
    {
      /* The very fonts and roundings FSNIcon lays the name and the info line
       * out with; sizing the cell by twice the name's height left the line
       * overlapping the icon below. */
      NSFontManager *fmanager = [NSFontManager sharedFontManager];
      NSFont *infoFont = [fmanager convertFont:
                            [fmanager convertFont: labelFont
                                           toSize: [labelFont pointSize] - 2]
                                   toHaveTrait: NSItalicFontMask];
      float lbsh = ceil ([fsnodeRep heightOfFont: labelFont])
                   + ceil ([fsnodeRep heightOfFont: infoFont]);

      if (iconPosition == NSImageAbove)
	{
	  gridSize.height += lbsh;
	  gridSize.width = (labelSize.width > highlightSize.width) ? labelSize.width : highlightSize.width;
	}
      else
	{
	  if (lbsh > gridSize.height) {
	    gridSize.height = lbsh;
	  }
	  gridSize.width = highlightSize.width + labelSize.width + lblmargin;
	}
    }
  else
    {
      if (iconPosition == NSImageAbove)
	{
	  gridSize.height += labelSize.height;
	  gridSize.width = (labelSize.width > highlightSize.width) ? labelSize.width : highlightSize.width;
	}
      else
	{
	  gridSize.width = highlightSize.width + labelSize.width + lblmargin;
	}
    }

  /* A name under its icon may be as wide as the columns are apart, less a
   * small gap, so two word names such as "System Preferences" fit whole;
   * the icons stand where they did. */
  if (iconPosition == NSImageAbove)
    {
      CGFloat pitch = (gridSpacing > gridSize.width) ? gridSpacing
                                                      : gridSize.width + COLUMN_GAP_X;

      gridSize.width = MAX (gridSize.width, pitch - LABEL_GAP_X);
    }

  /* The second line of a long name; see -[FSNIcon setWrapsLabel:]. */
  if ([self iconsWrapLabels])
    {
      gridSize.height += FSNWrappedLinePitch (labelFont);
    }

  // Add extra height matching FSNIcon's lblmargin/2 + 2 padding
  gridSize.height += lblmargin / 2 + 2;

  if (gridSpacing > gridSize.height)
    gridSize.height = gridSpacing;
    
}

#pragma mark - Icon view options

+ (int)clampedLabelTextSize:(int)size
{
  return (size < FSNMinLabelTextSize) ? FSNMinLabelTextSize
    : ((size > FSNMaxLabelTextSize) ? FSNMaxLabelTextSize : size);
}

- (NSSize)gridCellSize
{
  if (_gridCached == NO)
    [self calculateGridSize];
  return _gridCached ? _cachedCellSize : gridSize;
}

- (CGFloat)gridColumnGap
{
  CGFloat width = [self gridCellSize].width;

  if (gridSpacing > width)
    {
      return gridSpacing - width;
    }
  return (iconPosition == NSImageAbove) ? (CGFloat)LABEL_GAP_X : (CGFloat)COLUMN_GAP_X;
}

- (void)setGridSpacing:(CGFloat)spacing
{
  spacing = (spacing > 0) ? spacing : 0;
  if (spacing == gridSpacing)
    return;

  gridSpacing = spacing;
  _gridCached = NO;
  [self calculateGridSize];
  [self tile];
}

- (CGFloat)gridSpacing
{
  return gridSpacing;
}

/* An icon made after an option was set has to start out with it. */
- (void)applyOptionsToIcon:(FSNIcon *)icon
{
  [icon setShowsItemInfo: showsItemInfo];
  [icon setShowsPreview: showsIconPreview];
  [icon setWrapsLabel: [self iconsWrapLabels]];
}

/* The width an icon's name takes on one line; a name that goes on two
 * when it is too wide never takes more than its cell. */
- (CGFloat)labelWidthOfIcon:(FSNIcon *)icon inCellOfWidth:(CGFloat)cellWidth
{
  CGFloat width = [icon labelTextWidth];

  return [icon wrapsLabel] ? MIN(width, cellWidth) : width;
}

- (BOOL)wrapsLabelsDefault
{
  id value = [[NSUserDefaults standardUserDefaults] objectForKey:FSNWrapsIconLabelsDefaultsKey];

  return (value == nil) || [value boolValue];
}

/* Only a name under its icon has the room of a second line. */
- (BOOL)iconsWrapLabels
{
  return wrapsLabels && iconPosition == NSImageAbove;
}

- (void)applyWrapsLabelsToIcons
{
  NSUInteger i;

  _gridCached = NO;
  [self calculateGridSize];
  for (i = 0; i < [icons count]; i++) {
    [[icons objectAtIndex:i] setWrapsLabel:[self iconsWrapLabels]];
  }
  [self tile];
}

- (void)setWrapsLabels:(BOOL)flag
{
  if (wrapsLabels == flag) {
    return;
  }
  wrapsLabels = flag;
  [self applyWrapsLabelsToIcons];
}

- (BOOL)wrapsLabels
{
  return wrapsLabels;
}

- (void)setShowsItemInfo:(BOOL)flag
{
  NSUInteger i;

  if (showsItemInfo == flag)
    return;

  showsItemInfo = flag;
  _gridCached = NO;
  [self calculateGridSize];

  for (i = 0; i < [icons count]; i++)
    [[icons objectAtIndex: i] setShowsItemInfo: flag];

  [self tile];
}

- (BOOL)showsItemInfo
{
  return showsItemInfo;
}

- (void)setShowsIconPreview:(BOOL)flag
{
  NSUInteger i;

  if (showsIconPreview == flag)
    return;

  showsIconPreview = flag;
  for (i = 0; i < [icons count]; i++)
    [[icons objectAtIndex: i] setShowsPreview: flag];

  [self setNeedsDisplay: YES];
}

- (BOOL)showsIconPreview
{
  return showsIconPreview;
}

- (void)setArrangement:(FSNIconsArrangement)value
{
  if (arrangement == value)
    return;

  arrangement = value;
  [self sortIcons];
  [self tile];
  [self setNeedsDisplay: YES];
}

- (FSNIconsArrangement)arrangement
{
  return arrangement;
}

- (void)setSnapsToGrid:(BOOL)flag
{
  if (snapsToGrid == flag)
    return;

  snapsToGrid = flag;
  [self tile];
  [self setNeedsDisplay: YES];
}

- (BOOL)snapsToGrid
{
  return snapsToGrid;
}

- (NSPoint)scrollPosition
{
  NSRect visible = [self visibleRect];
  NSRect all = [self bounds];

  return NSMakePoint(NSMinX(visible) - NSMinX(all),
                     [self isFlipped] ? NSMinY(visible) - NSMinY(all)
                                      : NSMaxY(all) - NSMaxY(visible));
}

/* Scroll so that _savedScroll is the corner of the visible part, held inside
 * the content. */
- (void)applySavedScroll
{
  NSScrollView *scroll = [self enclosingScrollView];
  NSClipView *clip = [scroll contentView];
  NSRect all = [self bounds];
  NSSize visible = [clip bounds].size;
  CGFloat x, top, y;

  if (clip == nil)
    return;

  x = MIN (MAX (_savedScroll.x, 0), MAX (NSWidth(all) - visible.width, 0));
  top = MIN (MAX (_savedScroll.y, 0), MAX (NSHeight(all) - visible.height, 0));
  y = [self isFlipped] ? NSMinY(all) + top : NSMaxY(all) - top - visible.height;

  /* Not the user scrolling, so it must not end the hold on the position. */
  _applyingScroll = YES;
  [clip scrollToPoint: [clip constrainScrollPoint: NSMakePoint(NSMinX(all) + x, y)]];
  [scroll reflectScrolledClipView: clip];
  _applyingScroll = NO;
}

- (void)setScrollPosition:(NSPoint)position
{
  _savedScroll = position;
  _hasSavedScroll = YES;
  [self applySavedScroll];
}

- (void)tile
{
  /* A pass sets this view's frame, so a surrounding scroll view resizes the
   * clip view and tiles this view again from inside the pass.  That settles
   * after a few rounds for a normal folder - and the layout depends on those
   * rounds running - but with autohiding scrollers the two sizes need not
   * settle at all: a folder of a few thousand entries recursed until the
   * stack was gone and the process died inside the drawing library.  So let
   * the nesting happen and only stop it where no real layout goes. */
  static const NSUInteger maximumDepth = 32;

  if (_tileDepth >= maximumDepth)
    return;

  _tileDepth++;
  [self tilePass];
  _tileDepth--;
}

- (void)tilePass
{
  CREATE_AUTORELEASE_POOL (pool);
  NSUInteger count = [icons count];
  NSUInteger i;
  /* The area of the superview, in the coordinates this view's frame is
   * given in - used to fill the parent on the desktop (no scroll view).  Not
   * its frame: at a scale factor other than 1 that is in the window's
   * pixels, and the desktop came out taller than the screen. */
  NSRect svr = [[self superview] bounds];

  [self calculateGridSize];

  /* Cache grid cell dimensions on the first call so they stay consistent
   * across tile calls and Clean Up.  calculateGridSize can return different
   * widths (label-width dependent), which would shift the AUTO grid
   * mid-layout; caching once avoids that.  Invalidated by setters that
   * change icon properties (icon/label size, etc.). */
  if (!_gridCached)
    {
      _cachedCellSize = gridSize;
      _cachedGapX = [self gridColumnGap];
      _gridCached = YES;
    }

  if (!customIconPositions)
    customIconPositions = [[NSMutableDictionary alloc] init];

  /* Layout policy: set every icon's frame and fill _contentExtent. */
  [self layoutIcons];

  /* Size the document view from the reported content extent. */
  {
    CGFloat visibleWidth = [self windowContentWidthForLayout];
    CGFloat maxX = _contentExtent.width + X_MARGIN;
    /* Snap trivial overflow so a few pixels of grid rounding don't add a
     * horizontal scrollbar; keep the natural width for content genuinely
     * outside the visible area (off-screen manual positions). */
    if (maxX - X_MARGIN <= visibleWidth)
      {
        /* The frame is made integral below, so handing over the visible
           width unrounded would round UP and leave the view a fraction
           wider than what holds it.  At a fractional scale factor that
           fraction is always there: the scroll view then shows scrollers,
           which makes the visible area smaller, which lays the icons out
           again - a fight between the two that never settles and locks up
           the process while it opens a folder. */
        maxX = floor(visibleWidth);
      }

    CGFloat fh = _contentExtent.height + Y_MARGIN;
    /* Inside a scroll view the document owns its height (>= visible so icons
     * start at the top and scrollbars are proportional); on the desktop the
     * view must fill the parent. */
    if ([[self superview] isKindOfClass: [NSClipView class]] == NO)
      {
        /* A view that cannot scroll is exactly as big as what holds it.
         * Growing it to reach an icon placed beyond the edge showed nothing
         * more, but saved positions are measured from its height: every
         * icon shifted, and the next layout placed them all anew. */
        maxX = svr.size.width;
        fh = svr.size.height;
      }
    else
      {
        CGFloat visibleHeight = [self visibleContentHeightForLayout];
        if (fh < visibleHeight)
          fh = floor(visibleHeight);
      }
    SETRECT (self, 0, 0, maxX, fh);
  }

  /* Tile each icon's internal layout (highlight, label, icon image). */
  for (i = 0; i < count; i++)
    [[icons objectAtIndex: i] tile];

  /* A position the owner restored holds until the user scrolls; so does the
   * start of a folder just shown, which the first layouts move as the view
   * finds its size.  Past that, a layout - a file created, a window resized -
   * leaves the scroll position to the user. */
  if (_hasSavedScroll)
    {
      [self applySavedScroll];
    }
  else if (_scrollsToStart)
  {
    NSArray *selection = [self selectedReps];
    _applyingScroll = YES;
    if ([selection count])
      [self scrollIconToVisible: [selection objectAtIndex: 0]];
    else
      {
        /* No selection — show the first row regardless of prior scroll pos.
         * The visual top is y=0 in a flipped view but the document's max y
         * in the bottom-left model (the scroll view clamps the point). */
        CGFloat topY = [self isFlipped] ? 0 : [self bounds].size.height;
        [self scrollPoint: NSMakePoint(0, topY)];
      }
    _applyingScroll = NO;
  }

  if ([[self subviews] containsObject: nameEditor])
    [self updateNameEditor];

  RELEASE (pool);
}

/* Layout policy for every view: honored icons (desktop, spatial) are placed
 * at their saved iloc mapped through -viewCenterForIlocCenter:; unhonored
 * icons (browser) and any unplaced icon flow into the next free grid cell and
 * reflow to the width.  Subclasses pick their behavior via -isFlipped,
 * -honorsSavedPositions, the iloc<->view mapping and -gridOriginForLayout —
 * none override this method.  Sets each icon's frame and reports the content
 * extent in _contentExtent. */
- (void)layoutIcons
{
  NSUInteger count = [icons count];
  NSUInteger i;
  NSRect *irects = NULL;

  /* Use the current window content width (always up to date after resize)
   * rather than the superview frame which can lag. */
  CGFloat visibleWidth = [self windowContentWidthForLayout];

  /* Browser icon views do not honor saved positions — they always auto-grid
   * and reflow to the current width.  Position-honoring views (desktop, and
   * the spatial view via its own override) keep their icons put. */
  BOOL honor = [self honorsSavedPositions];

  /* An arrangement owns the order of the icons, so what the user dragged
   * where is not consulted while it is on.  The cells it hands out are
   * recorded like any other, so the icons stay where it put them once it is
   * switched off, as in Finder. */
  BOOL useSaved = honor && (arrangement == FSNIconsArrangeNone);
  NSDictionary *snappedCenters = (useSaved && snapsToGrid)
    ? [self snappedCentersOfSavedPositions] : nil;

  float maxX = visibleWidth;
  float maxY = 0;

  /* Direction-aware grid enumerator for AUTO-mode (unplaced) icons.
   * Lazily initialized when the first auto-placed icon is encountered.
   * Uses gridOriginForLayout (desktop subclass accounts for Dock/menu)
   * and respects _placementDirection so new icons appear at the correct
   * end of the grid (e.g., top-right for desktop's TopToBottomRightToLeft). */
  FSNPlacementEnumerator *autoEnumerator = nil;
  FSNPlacementEnumerator *overflowEnumerator = nil;
  NSUInteger autoCols = 0, autoRows = 0;
  NSMutableSet *occupiedCells = nil;
  NSPoint autoGOrigin = NSZeroPoint;
  CGFloat autoCellW = 0, autoCellH = 0, autoGapX = 0;
  BOOL autoInitDone = NO;
  /* Fallback row-flood counters (used only when enumerator is exhausted). */
  float gridX = X_MARGIN;
  float gridY = Y_MARGIN;

  irects = NSZoneMalloc (NSDefaultMallocZone(), sizeof(NSRect) * count);

  /* A scroll-hosted view sizes its document to fit any saved position, so
   * every honored position is reachable there.  A non-scrollable view (the
   * desktop) cannot scroll, so a saved position that maps off-screen — e.g.
   * one written by a windowed spatial viewer of the same folder, which uses
   * a different coordinate reference — would hide the icon.  On such views we
   * reject off-screen manual positions and let the icon fall back to AUTO
   * placement, guaranteeing it stays visible. */
  BOOL scrollHosted = ([self enclosingScrollView] != nil);
  NSRect usableRect = [self usableContentRect];

  for (i = 0; i < count; i++)
    {
      FSNIcon *icon = [icons objectAtIndex: i];
      /* Position keys use the never-translated on-disk name: .DS_Store /
       * customIconPositions are keyed by the real filename, not the
       * localized display name (FSNode.name may translate directories). */
      NSString *filename = [[icon node] lastPathComponent];
      FSNIconItemData *data = [icon placementData];
      NSValue *posValue = useSaved ? [customIconPositions objectForKey: filename] : nil;
      NSPoint cellOrigin = NSZeroPoint;
      NSPoint placedCenter = NSZeroPoint;
      BOOL placed = NO;

      /* A wide label must not be clipped to the grid cell: give the icon a
       * frame wide enough to draw its full title, up to 2x the cell width.
       * Only icons put somewhere by the user or kept from disk get the room.
       * The AUTO grid packs cells tightly and has no spare columns - and the
       * position it hands out is recorded like any other, so asking whether
       * a position is recorded would widen the icon from the next layout
       * on, over its neighbours. */
      float frameW = _cachedCellSize.width;
      if (data.placementMode == FSNIconPlacementModeManual
          && [icon respondsToSelector: @selector(labelTextWidth)])
        {
        float labelW = [self labelWidthOfIcon:icon inCellOfWidth:frameW];
          float maxW = _cachedCellSize.width * 2;
          if (labelW > frameW)
            frameW = (labelW < maxW) ? labelW : maxW;
        }

      if (posValue)
        {
          /* customIconPositions stores iloc-style (DS_Store top-down)
           * coordinates; map into this view's coordinates through the
           * overridable conversion (identity in a flipped view).
           * Uses _cachedCellSize so icons stay at their assigned grid
           * position even when gridSize.width varies with label width. */
          NSPoint center = [self viewCenterForIlocCenter: [posValue pointValue]];
          NSValue *snap = [snappedCenters objectForKey: filename];
          if (snap)
            center = [snap pointValue];
          cellOrigin.x = center.x - (frameW / 2);
          cellOrigin.y = center.y - (_cachedCellSize.height / 2);
          placedCenter = center;
          placed = YES;
        }
      else if (useSaved && data.placementMode == FSNIconPlacementModeManual
               && data.ilocPosition.x >= 0)
        {
          /* The stored iloc (the only stored representation) maps through
           * the overridable conversion at layout time, so positions are
           * correct regardless of when showContentsOfNode ran.  A MANUAL
           * icon without iloc falls through to AUTO placement. */
          NSPoint center = [self viewCenterForIlocCenter: data.ilocPosition];
          NSValue *snap = [snappedCenters objectForKey: filename];
          if (snap)
            center = [snap pointValue];
          cellOrigin.x = center.x - (frameW / 2);
          cellOrigin.y = center.y - (_cachedCellSize.height / 2);
          placedCenter = center;
          placed = YES;
        }

      /* Legacy/corrupt-data rescue: with a single canonical iloc<->view
       * transform, an honored position should map on-screen.  If a stored
       * position still lands outside a non-scrollable view's usable area
       * (e.g. data written by an older build with a different convention),
       * discard it and fall through to AUTO so the icon can never be hidden.
       * Reset the placement state so nothing downstream re-honors the bad
       * value. */
      /* The icon's own centre: measured from a frame widened for a long
       * name, a cell-wide box would sit left of it, and an icon in the
       * leftmost column counted as off-screen. */
      if (placed && !scrollHosted)
        {
          if (!NSPointInRect(placedCenter, usableRect))
            {
              placed = NO;
              data.placementMode = FSNIconPlacementModeAuto;
              data.ilocPosition = NSMakePoint(-1, -1);
              [customIconPositions removeObjectForKey: filename];
            }
        }

      if (!placed)
        {
          /* AUTO cells are packed at the plain cell width; a wide-label icon
           * that fell through to AUTO must not keep its widened frame or it
           * would overlap the neighbours. */
          frameW = _cachedCellSize.width;

          /* No usable saved position (none stored, or one rejected as
           * off-screen above): use the direction-aware grid enumerator to
           * place the icon in the next free grid cell.  Respects
           * _placementDirection (LeftToRightTopToBottom for file-viewer
           * panels, TopToBottomRightToLeft for the desktop). */
          if (!autoInitDone)
            {
              autoCellW = _cachedCellSize.width;
              autoCellH = _cachedCellSize.height;
              autoGapX = _cachedGapX;
              autoGOrigin = [self gridOriginForLayout];
              CGFloat gWidth = [self windowContentWidthForLayout];
              CGFloat availableWidth = gWidth - autoGOrigin.x;
              if (availableWidth < autoCellW + autoGapX)
                availableWidth = gWidth;
              NSUInteger nCols = (NSUInteger)((availableWidth + autoGapX) / (autoCellW + autoGapX));
              if (nCols < 1) nCols = 1;
              NSUInteger nRows = [self isFlipped]
                ? 1 : (NSUInteger)(autoGOrigin.y / autoCellH);
              if (!scrollHosted)
                {
                  /* A view that cannot scroll only has the cells that lie
                   * wholly in its usable area.  Cells under the Dock or past
                   * the screen edge were handed out here and then rejected
                   * as off-screen by the next layout, so the icons in them
                   * moved every time the view was laid out again. */
                  CGFloat span = [self isFlipped]
                    ? NSMaxY(usableRect) - autoGOrigin.y
                    : autoGOrigin.y - NSMinY(usableRect);
                  nRows = (span > 0) ? (NSUInteger)(span / autoCellH) : 0;
                }
              if (nRows < 1) nRows = 1;
              if (scrollHosted)
                {
                  NSUInteger neededRows = ([icons count] + nCols - 1) / nCols;
                  if (nRows < neededRows) nRows = neededRows;
                }
              autoCols = nCols;
              autoRows = nRows;

              /* Pure reflow (no honored positions) owns its document height:
               * anchor the grid to the height the rows actually need, so in
               * the bottom-left model rows past the visible area don't run
               * into negative y (outside the document, unreachable by
               * scrolling). */
              if (!honor && ![self isFlipped])
                {
                  CGFloat neededH = (CGFloat)nRows * autoCellH + (CGFloat)Y_MARGIN;
                  if (neededH > autoGOrigin.y)
                    autoGOrigin.y = neededH;
                }

              switch (_placementDirection)
                {
                case FSNPlacementDirectionTopToBottomRightToLeft:
                  autoEnumerator = [[FSNTopToBottomRightToLeftEnumerator alloc]
                                     initWithColumns: nCols rows: nRows];
                  break;
                default:
                  autoEnumerator = [[FSNLeftToRightTopToBottomEnumerator alloc]
                                     initWithColumns: nCols rows: nRows];
                  break;
                }

              /* Pre-compute grid cells occupied by icons that already have
               * saved positions so the enumerator skips them.  Only for
               * position-honoring views: in a pure-reflow view no saved
               * position is honored, so no cell is occupied by one (stale
               * MANUAL flags or customIconPositions entries must not punch
               * phantom holes in the reflow grid). */
              occupiedCells = [[NSMutableSet alloc] init];
              if (useSaved)
                {
              NSUInteger j;
              for (j = 0; j < count; j++)
                {
                  FSNIcon *otherIcon = [icons objectAtIndex: j];
                  NSString *otherName = [[otherIcon node] lastPathComponent];
                  FSNIconItemData *odata = [otherIcon placementData];
                  NSPoint otherCenter = NSZeroPoint;
                  BOOL hasPos = NO;

                  NSValue *oval = [customIconPositions objectForKey: otherName];
                  if (oval)
                    {
                      otherCenter = [self viewCenterForIlocCenter: [oval pointValue]];
                      hasPos = YES;
                    }
                  else if (odata.placementMode == FSNIconPlacementModeManual
                           && odata.ilocPosition.x >= 0)
                    {
                      otherCenter = [self viewCenterForIlocCenter: odata.ilocPosition];
                      hasPos = YES;
                    }

                  if (hasPos)
                    {
                      NSValue *osnap = [snappedCenters objectForKey: otherName];
                      if (osnap)
                        otherCenter = [osnap pointValue];
                      FSNGridCell ocell = [self gridCellForCenter: otherCenter
                                                         cellSize: NSMakeSize(autoCellW, autoCellH)
                                                             gapX: autoGapX
                                                           origin: autoGOrigin];
                      if (!FSNGridCellsEqual(ocell, FSNGridCellNone)
                          && ocell.col < nCols && ocell.row < nRows)
                        {
                          [occupiedCells addObject:
                            [NSString stringWithFormat: @"%lu:%lu",
                                       (unsigned long)ocell.col,
                                       (unsigned long)ocell.row]];
                        }
                    }
                }
                }
              autoInitDone = YES;
            }

          /* Advance the direction-aware enumerator to the next free
           * grid cell (skipping cells occupied by existing icons). */
          {
            FSNGridCell cell;
            BOOL found = NO;
            while ([autoEnumerator nextCell: &cell])
              {
                NSString *cellKey = [NSString stringWithFormat: @"%lu:%lu",
                                              (unsigned long)cell.col,
                                              (unsigned long)cell.row];
                if ([occupiedCells containsObject: cellKey])
                  continue;

                /* Mark this cell as taken for subsequent AUTO-mode icons. */
                [occupiedCells addObject: cellKey];

                NSPoint center = [self centerForGridCell: cell
                                                cellSize: NSMakeSize(autoCellW, autoCellH)
                                                    gapX: autoGapX
                                                  origin: autoGOrigin];
                cellOrigin.x = center.x - (_cachedCellSize.width / 2);
                cellOrigin.y = center.y - (_cachedCellSize.height / 2);

                /* Record the assigned position only for position-honoring
                 * views; browser views must recompute the grid each layout
                 * (reflow) rather than stick to the first assignment. */
                if (honor)
                  {
                    [self recordAutoPosition:
                            [self ilocCenterForViewCenter: center]
                                     forName: filename];
                  }
                found = YES;
                break;
              }

            /* More icons than a view that cannot scroll has cells for: the
             * rest go round the grid again, on top of the icons already
             * there.  They stay in view, and in the same place each time. */
            if (!found && !scrollHosted)
              {
                if (overflowEnumerator == nil
                    || [overflowEnumerator nextCell: &cell] == NO)
                  {
                    [overflowEnumerator release];
                    if (_placementDirection == FSNPlacementDirectionTopToBottomRightToLeft)
                      overflowEnumerator = [[FSNTopToBottomRightToLeftEnumerator alloc]
                                             initWithColumns: autoCols rows: autoRows];
                    else
                      overflowEnumerator = [[FSNLeftToRightTopToBottomEnumerator alloc]
                                             initWithColumns: autoCols rows: autoRows];
                    [overflowEnumerator nextCell: &cell];
                  }

                NSPoint center = [self centerForGridCell: cell
                                                cellSize: NSMakeSize(autoCellW, autoCellH)
                                                    gapX: autoGapX
                                                  origin: autoGOrigin];
                cellOrigin.x = center.x - (_cachedCellSize.width / 2);
                cellOrigin.y = center.y - (_cachedCellSize.height / 2);
                if (honor)
                  {
                    [self recordAutoPosition:
                            [self ilocCenterForViewCenter: center]
                                     forName: filename];
                  }
                found = YES;
              }

            if (!found)
              {
                /* Grid is full or no cells available — fallback to the
                 * simple row flood so the icon is still placed somewhere
                 * visible, even if cells wrap around. */
                cellOrigin.x = gridX;
                cellOrigin.y = gridY;
                gridX += (gridSize.width + _cachedGapX);
                if (gridX > (visibleWidth - gridSize.width))
                  {
                    gridX = X_MARGIN;
                    gridY += gridSize.height;
                  }
                NSPoint gsCenter = NSMakePoint(
                  cellOrigin.x + _cachedCellSize.width / 2.0,
                  cellOrigin.y + _cachedCellSize.height / 2.0);
                if (honor)
                  {
                    [self recordAutoPosition:
                            [self ilocCenterForViewCenter: gsCenter]
                                     forName: filename];
                  }
              }
          }
        }

      irects[i] = NSMakeRect(cellOrigin.x, cellOrigin.y,
                              frameW, _cachedCellSize.height);

      if (NSEqualRects(irects[i], [icon frame]) == NO)
        {
          [icon setFrame: irects[i]];
        }

      float rightEdge = cellOrigin.x + _cachedCellSize.width;
      float topEdge  = cellOrigin.y + _cachedCellSize.height;
      if (rightEdge > maxX) maxX = rightEdge;
      if (topEdge  > maxY) maxY = topEdge;
    }

  [autoEnumerator release];
  [overflowEnumerator release];
  [occupiedCells release];

  if (irects)
    NSZoneFree (NSDefaultMallocZone(), irects);

  /* Report the content extent (raw max right/top edge) to -tile, which
   * adds margins, clamps, and sizes the document view. */
  _contentExtent = NSMakeSize(maxX, maxY);
}

/* The cell nearest to a point, never left of or above the grid's first. */
- (FSNGridCell)nearestGridCellForCenter:(NSPoint)center
                                 origin:(NSPoint)origin
{
  CGFloat pitchX = _cachedCellSize.width + _cachedGapX;
  CGFloat dx = center.x - origin.x - _cachedCellSize.width / 2.0;
  CGFloat dy = ([self isFlipped] ? center.y - origin.y : origin.y - center.y)
               - _cachedCellSize.height / 2.0;
  long col = lround(dx / pitchX);
  long row = lround(dy / _cachedCellSize.height);

  return FSNGridCellMake((col < 0) ? 0 : (NSUInteger)col,
                         (row < 0) ? 0 : (NSUInteger)row);
}

/* Snap to Grid.  Every icon with a saved position gets the center of the
 * cell nearest to it; two icons that want one cell share it, as in Finder. */
- (NSDictionary *)snappedCentersOfSavedPositions
{
  NSMutableDictionary *result = [NSMutableDictionary dictionary];
  NSPoint origin = [self gridOriginForLayout];
  NSSize cell = _cachedCellSize;
  NSUInteger i;

  if (cell.width <= 0 || cell.height <= 0)
    return result;

  for (i = 0; i < [icons count]; i++)
    {
      FSNIcon *icon = [icons objectAtIndex: i];
      NSString *filename = [[icon node] lastPathComponent];
      FSNIconItemData *data = [icon placementData];
      NSValue *saved = [customIconPositions objectForKey: filename];
      NSPoint center;
      FSNGridCell want, best;

      if (saved)
        center = [self viewCenterForIlocCenter: [saved pointValue]];
      else if (data.placementMode == FSNIconPlacementModeManual
               && data.ilocPosition.x >= 0)
        center = [self viewCenterForIlocCenter: data.ilocPosition];
      else
        continue;

      want = [self nearestGridCellForCenter: center origin: origin];

      /* Finder does not avoid a cell that is taken: both icons sit in it (E25). */
      best = want;

      [result setObject:
                [NSValue valueWithPoint:
                           [self centerForGridCell: best
                                          cellSize: cell
                                              gapX: _cachedGapX
                                            origin: origin]]
                 forKey: filename];
    }

  return result;
}

- (void)scrollIconToVisible:(FSNIcon *)icon
{
  NSRect irect = [icon frame];
  float border = floor(irect.size.height * 0.2);

  irect.origin.y -= border;
  irect.size.height += border * 2;
  [self scrollRectToVisible: irect];
}

#pragma mark - Selection model

- (FSNSelectionModel *)selectionModel
{
  return selectionModel;
}

/* The icons as they are read on screen, row by row from the top: the first
   and last item for the arrow keys, wherever the icons were placed. */
- (NSArray *)iconsInReadingOrder
{
  BOOL flipped = [self isFlipped];

  return [icons sortedArrayUsingComparator: ^NSComparisonResult(id a, id b) {
    NSRect ra = [a frame];
    NSRect rb = [b frame];
    CGFloat dy = NSMidY(ra) - NSMidY(rb);

    if (fabs(dy) > MIN(NSHeight(ra), NSHeight(rb)) / 2)
      {
        if (flipped)
          return (dy < 0) ? NSOrderedAscending : NSOrderedDescending;
        return (dy > 0) ? NSOrderedAscending : NSOrderedDescending;
      }
    if (NSMinX(ra) == NSMinX(rb))
      return NSOrderedSame;
    return (NSMinX(ra) < NSMinX(rb)) ? NSOrderedAscending : NSOrderedDescending;
  }];
}

- (void)syncSelectionModel
{
  [selectionModel setItems: [self iconsInReadingOrder]];
  [selectionModel setSelectedItems: [self selectedReps]];
}

- (void)applySelectionModelNotifying:(BOOL)notify
{
  NSUInteger i;

  /* Selecting an icon normally deselects the others and reports the
     change at once; here the model has already decided the whole set. */
  selectionMask = FSNMultipleSelectionMask | FSNCreatingSelectionMask;
  for (i = 0; i < [icons count]; i++)
    {
      FSNIcon *icon = [icons objectAtIndex: i];

      if ([selectionModel isItemSelected: icon])
        [icon select];
      else
        [icon unselect];
    }
  selectionMask = NSSingleSelectionMask;

  if (notify)
    {
      if ([[self selectedReps] count] == 0)
        DESTROY (lastSelection);
      [self selectionDidChange];
    }
}

- (void)scrollSelectionCursorToVisible
{
  FSNIcon *cursor = [selectionModel cursor];

  if (cursor != nil && [selectionModel isItemSelected: cursor])
    [self scrollIconToVisible: cursor];
}

- (NSString *)selectionModel:(FSNSelectionModel *)model nameOfItem:(id)item
{
  return [(FSNIcon *)item shownInfo];
}

- (id)selectionModel:(FSNSelectionModel *)model
            itemFrom:(id)item
         inDirection:(FSNSelectionDirection)direction
{
  NSUInteger count = [icons count];
  NSUInteger from = [icons indexOfObjectIdenticalTo: item];
  NSRect *rects;
  NSUInteger i, found;

  if (from == NSNotFound || count == 0)
    return nil;

  /* By where the icons are, not their order: icons placed by hand or
     loaded from another system's layout sit anywhere. */
  rects = malloc(sizeof(NSRect) * count);
  for (i = 0; i < count; i++)
    rects[i] = [[icons objectAtIndex: i] frame];
  found = [FSNSelectionModel indexOfNeighborOfRect: from
                                           inRects: rects
                                             count: count
                                         direction: direction
                                           flipped: [self isFlipped]];
  free(rects);
  return (found == NSNotFound) ? nil : [icons objectAtIndex: found];
}

- (void)iconMouseDown:(FSNIcon *)icon event:(NSEvent *)event
{
  BOOL wasSelected = [icon isSelected];

  [self syncSelectionModel];
  [selectionModel mouseDownOnItem: icon
                        modifiers: FSNSelectionModifiersFromEventFlags([event modifierFlags])];
  if (wasSelected == NO || [icon isSelected] == NO)
    [self stopRepNameEditing];
  [self applySelectionModelNotifying: YES];
}

- (void)iconMouseUp:(FSNIcon *)icon dragged:(BOOL)dragged
{
  [selectionModel mouseUpOnItem: icon dragged: dragged];
  [self applySelectionModelNotifying: YES];
}

- (void)beginSelectionBandWithEvent:(NSEvent *)event
{
  [self syncSelectionModel];
  [selectionModel beginBandWithModifiers:
                    FSNSelectionModifiersFromEventFlags([event modifierFlags])];
}

- (void)updateSelectionBandWithRect:(NSRect)bandRect
{
  NSMutableArray *touched = [NSMutableArray array];
  NSUInteger i;

  for (i = 0; i < [icons count]; i++)
    {
      FSNIcon *icon = [icons objectAtIndex: i];

      /* The name is part of the icon as far as the user is concerned, so a
	 band that only touches the label selects too. */
      if (NSIsEmptyRect(bandRect) == NO
          && NSIntersectsRect(bandRect, [self convertRect: [icon nodeBounds] fromView: icon]))
        [touched addObject: icon];
    }

  [selectionModel updateBandWithItems: touched];
  /* The icons show the band's selection while it is dragged; the rest of
     Workspace hears about it when it is let go. */
  [self applySelectionModelNotifying: NO];
}

- (void)endSelectionBand
{
  [selectionModel endBand];
  [self applySelectionModelNotifying: YES];
}

#pragma mark - DS_Store Free Positioning Support

/* A cell the grid handed out goes into customIconPositions, so the icon keeps
 * it while other icons come and go; autoIconPositions remembers that the grid,
 * not the user, chose it. */
- (void)recordAutoPosition:(NSPoint)iloc forName:(NSString *)filename
{
  NSValue *value = [NSValue valueWithPoint: iloc];

  [customIconPositions setObject: value forKey: filename];
  if (autoIconPositions == nil)
    {
      autoIconPositions = [[NSMutableDictionary alloc] init];
    }
  [autoIconPositions setObject: value forKey: filename];
}

- (void)forgetAutoPlacedPositions
{
  NSEnumerator *e = [[autoIconPositions allKeys] objectEnumerator];
  NSString *filename;

  /* An entry that has changed since (a drag, a drop, a restored position)
   * is the user's: only the grid's own values go. */
  while ((filename = [e nextObject]) != nil)
    {
      NSValue *assigned = [autoIconPositions objectForKey: filename];

      if ([[customIconPositions objectForKey: filename] isEqual: assigned])
        {
          [customIconPositions removeObjectForKey: filename];
        }
    }
  [autoIconPositions removeAllObjects];
}

- (void)setCustomIconPositions:(NSDictionary *)positions
{
  if (positions != customIconPositions)
    {
      [customIconPositions release];
      customIconPositions = [positions mutableCopy];
    }
}

- (NSDictionary *)customIconPositions
{
  return customIconPositions;
}

- (NSDictionary *)liveIconPositions
{
  NSMutableDictionary *result = [NSMutableDictionary dictionary];
  NSUInteger i;
  for (i = 0; i < [icons count]; i++)
    {
      FSNIcon *icon = [icons objectAtIndex: i];
      FSNode *nd = [icon node];
      if (!nd) continue;
      NSString *name = [nd lastPathComponent];
      if (!name) continue;

      NSPoint iloc;
      BOOL has = NO;

      /* Dragged / auto-placed icons live in customIconPositions. */
      NSValue *v = [customIconPositions objectForKey: name];
      if (v)
        {
          iloc = [v pointValue];
          has = YES;
        }
      /* Restored manual icons carry their iloc on the placement data. */
      else
        {
          FSNIconItemData *data = [icon placementData];
          if (data.placementMode == FSNIconPlacementModeManual
              && data.ilocPosition.x >= 0)
            {
              iloc = data.ilocPosition;
              has = YES;
            }
        }

      if (has)
        [result setObject: [NSValue valueWithPoint: iloc] forKey: name];
    }
  return result;
}

- (NSArray *)icons
{
  return icons;
}

- (void)persistStoredPositionsForIcons:(NSArray *)iconList
{
  /* Persist the auto-assigned positions of icons just added to an already-open
   * window, so a newly created/dropped file keeps its spot on reopen.  Only
   * position-honoring views (spatial, desktop) persist; the browser reflows
   * and stores nothing.  The iloc was recorded into customIconPositions during
   * the preceding tile's layout; group by folder and hand off to the injected
   * store (same write home as drags).  A no-op when nothing was placed, so the
   * common bulk case (folder open) writes nothing here. */
  if (![self honorsSavedPositions] || [iconList count] == 0)
    return;

  NSMutableDictionary *folders = [NSMutableDictionary dictionary];
  NSUInteger i;
  for (i = 0; i < [iconList count]; i++)
    {
      FSNIcon *icon = [iconList objectAtIndex: i];
      FSNode *nd = [icon node];
      if (!nd) continue;

      NSString *folder = [[nd path] stringByDeletingLastPathComponent];
      NSString *name = [nd lastPathComponent];
      if (!folder || !name) continue;

      NSValue *v = [customIconPositions objectForKey: name];
      if (!v) continue;   /* not laid out yet / unhonored — skip */
      NSPoint iloc = [v pointValue];

      NSMutableArray *batch = [folders objectForKey: folder];
      if (!batch)
        {
          batch = [NSMutableArray array];
          [folders setObject: batch forKey: folder];
        }
      [batch addObject: @[name, [NSNumber numberWithInt: (int)iloc.x],
                                [NSNumber numberWithInt: (int)iloc.y]]];
    }

  if ([folders count])
    [[fsnodeRep iconPositionStore] saveIconPositionsByFolder: folders];
}

- (void)repositionIcon:(FSNIcon *)icon toCenterPoint:(NSPoint)point
{
  /* Thin wrapper — all real work is in batchRepositionIcons:toCenterPoints:. */
  if (!icon) return;
  [self batchRepositionIcons: [NSArray arrayWithObject: icon]
              toCenterPoints: [NSArray arrayWithObject: [NSValue valueWithPoint: point]]];
}

/* Batch reposition — moves many icons at once, tiles once, persists once.
 * Each entry in `icons` is an FSNIcon *, each entry in `points` is an
 * NSValue wrapping the NSPoint center.  The arrays must have equal length. */
- (BOOL)honorsSavedPositions
{
  return YES;
}

/* Both directions go through the single canonical transform (FSNFunctions).
 * refHeight is this view's own content height and the flip is its own, so the
 * mapping is fully determined by the view — no window/host dependency.  A
 * flipped subclass (GWSpatialIconsView) needs no override: the flip branch is
 * the identity it used to hard-code. */
- (NSPoint)ilocCenterForViewCenter:(NSPoint)center
{
  return FSNIlocFromViewCenter(center, [self bounds].size.height, [self isFlipped]);
}

- (NSPoint)viewCenterForIlocCenter:(NSPoint)iloc
{
  return FSNViewCenterFromIloc(iloc, [self bounds].size.height, [self isFlipped]);
}

- (void)batchRepositionIcons:(NSArray *)iconList toCenterPoints:(NSArray *)points
{
  NSUInteger count = [iconList count];
  if (count == 0 || [points count] != count) return;

  /* A pure-reflow view has no positions to update or persist: just re-tile
   * (the reflow grid reasserts itself) and write nothing to disk. */
  if (![self honorsSavedPositions])
    {
      [self tile];
      return;
    }

  /* ---- Pass 1: update all placement data in memory ---- */
  NSUInteger i;
  for (i = 0; i < count; i++)
    {
      FSNIcon *icon = [iconList objectAtIndex: i];
      NSPoint point = [[points objectAtIndex: i] pointValue];
      FSNIconItemData *data = [icon placementData];

      /* Manual placement is pixel-precise — no grid snapping.  Store the
       * canonical iloc representation (view coords mapped through the
       * overridable conversion) and sync customIconPositions so the next
       * tile uses the dragged position, not a stale one. */
      NSPoint ilocPoint = [self ilocCenterForViewCenter: point];
      data.ilocPosition = ilocPoint;
      data.placementMode = FSNIconPlacementModeManual;

      NSString *name = [[icon node] lastPathComponent];
      if (!customIconPositions)
        customIconPositions = [[NSMutableDictionary alloc] init];
      [customIconPositions setObject: [NSValue valueWithPoint: ilocPoint]
                              forKey: name];
    }

  /* ---- Pass 2: single tile ---- */
  [self tile];

  /* ---- Pass 3: single DS_Store write batch ---- */
  {
    /* Group icons by parent folder so we open each .DS_Store only once */
    NSMutableDictionary *folders = [NSMutableDictionary dictionary];

    for (i = 0; i < count; i++)
      {
        FSNIcon *icon = [iconList objectAtIndex: i];
        NSPoint point = [[points objectAtIndex: i] pointValue];
        FSNode *nd = [icon node];
        if (!nd) continue;

        NSString *fp = [nd path];
        NSString *folder = [fp stringByDeletingLastPathComponent];
        NSString *name = [nd lastPathComponent];
        if (!folder || !name) continue;

        /* View-center -> DS_Store iloc (top-left); identity in a flipped view. */
        NSPoint iloc = [self ilocCenterForViewCenter: point];
        int ilocX = (int)iloc.x;
        int ilocY = (int)iloc.y;

        NSMutableArray *batch = [folders objectForKey: folder];
        if (!batch)
          {
            batch = [NSMutableArray array];
            [folders setObject: batch forKey: folder];
          }
        [batch addObject: @[name, [NSNumber numberWithInt: ilocX],
                                  [NSNumber numberWithInt: ilocY]]];
      }

    /* All persistence goes through the injected icon-position store (the
     * Workspace application), which owns the folder .DS_Store / per-volume
     * cache / fdLocation xattr writes.  FSNode no longer writes those stores
     * directly. */
    [[fsnodeRep iconPositionStore] saveIconPositionsByFolder: folders];
  }
}

/* A drop does not bring files in: it starts a file operation, and the icons
 * turn up later when the watcher reports the new names.  Writing the wanted
 * positions now, keyed by name, is what makes -layoutIcons place each
 * arriving icon where the user let go of it - by the time it could be asked,
 * the drop location is long gone.  Several files are laid out in a row from
 * the drop point, wrapping at the right edge, so they do not pile up on one
 * spot.  A name that never arrives (the operation was cancelled, or the copy
 * was renamed around a clash) leaves an unused entry, which nothing reads and
 * nothing writes to disk. */
- (void)recordDropPositionsForFiles:(NSArray *)names atPoint:(NSPoint)winPoint
{
  NSRect area;
  NSPoint p;
  CGFloat cellW, cellH, x, y;
  NSUInteger i;

  if ([self honorsSavedPositions] == NO || [names count] == 0)
    return;

  if (customIconPositions == nil)
    customIconPositions = [[NSMutableDictionary alloc] init];

  /* The same area -layoutIcons measures a stored position against: a view
     that cannot scroll drops positions outside it and falls back to the
     grid, so placing one there would be pointless. */
  area = ([self enclosingScrollView] != nil) ? [self bounds] : [self usableContentRect];

  cellW = (_cachedCellSize.width > 0) ? _cachedCellSize.width : gridSize.width;
  cellH = (_cachedCellSize.height > 0) ? _cachedCellSize.height : gridSize.height;
  if (cellW <= 0 || cellH <= 0)
    return;

  p = [self convertPoint: winPoint fromView: nil];
  x = p.x;
  y = p.y;

  for (i = 0; i < [names count]; i++)
    {
      NSRect cell = NSMakeRect(x - cellW / 2, y - cellH / 2, cellW, cellH);
      NSSize adjust = FSNClampedGroupDelta(cell, area, NSZeroSize);
      NSPoint center = NSMakePoint(x + adjust.width, y + adjust.height);

      [customIconPositions setObject:
	 [NSValue valueWithPoint: [self ilocCenterForViewCenter: center]]
			      forKey: [names objectAtIndex: i]];

      x += cellW + _cachedGapX;
      if ((x + cellW / 2) > NSMaxX(area))
	{
	  x = p.x;
	  y += [self isFlipped] ? cellH : -cellH;
	}
    }
}

/* The part of "a" that "b" does not cover, as up to four rects. */
static NSUInteger FSNSubtractRect(NSRect a, NSRect b, NSRect *out)
{
  NSRect isect = NSIntersectionRect(a, b);
  NSUInteger n = 0;

  if (NSIsEmptyRect(a))
    return 0;

  if (NSIsEmptyRect(isect))
    {
      out[0] = a;
      return 1;
    }

  if (NSMinY(a) < NSMinY(isect))
    out[n++] = NSMakeRect(NSMinX(a), NSMinY(a),
			  NSWidth(a), NSMinY(isect) - NSMinY(a));
  if (NSMaxY(isect) < NSMaxY(a))
    out[n++] = NSMakeRect(NSMinX(a), NSMaxY(isect),
			  NSWidth(a), NSMaxY(a) - NSMaxY(isect));
  if (NSMinX(a) < NSMinX(isect))
    out[n++] = NSMakeRect(NSMinX(a), NSMinY(isect),
			  NSMinX(isect) - NSMinX(a), NSHeight(isect));
  if (NSMaxX(isect) < NSMaxX(a))
    out[n++] = NSMakeRect(NSMaxX(isect), NSMinY(isect),
			  NSMaxX(a) - NSMaxX(isect), NSHeight(isect));

  return n;
}

/* The one-point wide frame of aRect, as four rects. */
static NSUInteger FSNFrameRects(NSRect aRect, NSRect *out)
{
  if (NSIsEmptyRect(aRect))
    return 0;

  out[0] = NSMakeRect(NSMinX(aRect), NSMinY(aRect), NSWidth(aRect), 1.0);
  out[1] = NSMakeRect(NSMinX(aRect), NSMaxY(aRect) - 1.0, NSWidth(aRect), 1.0);
  out[2] = NSMakeRect(NSMinX(aRect), NSMinY(aRect), 1.0, NSHeight(aRect));
  out[3] = NSMakeRect(NSMaxX(aRect) - 1.0, NSMinY(aRect), 1.0, NSHeight(aRect));

  return 4;
}

- (void)redrawSelectionBandFrom:(NSRect)oldRect to:(NSRect)newRect
{
  NSRect dirty[16];
  NSUInteger count = 0;
  NSUInteger i;

  if (NSEqualRects(oldRect, newRect))
    return;

  /* Where the band is growing or shrinking, plus where its frame was and
     where it now is - everywhere else it looks the same as a moment ago. */
  count += FSNSubtractRect(oldRect, newRect, dirty + count);
  count += FSNSubtractRect(newRect, oldRect, dirty + count);
  count += FSNFrameRects(oldRect, dirty + count);
  count += FSNFrameRects(newRect, dirty + count);

  for (i = 0; i < count; i++)
    [self setNeedsDisplayInRect: dirty[i]];

  [[self window] displayIfNeeded];

  if (NSIsEmptyRect(newRect))
    return;

  [self lockFocus];
  [NSGraphicsContext saveGraphicsState];

  /* Clipping to what was just erased keeps the translucent fill from being
     composited a second time over the part of the band that stayed put. */
  {
    NSBezierPath *clip = [NSBezierPath bezierPath];

    for (i = 0; i < count; i++)
      [clip appendBezierPathWithRect: dirty[i]];
    [clip addClip];
  }

  if (transparentSelection)
    {
      [[NSColor darkGrayColor] set];
      NSFrameRect(newRect);
      [[[NSColor darkGrayColor] colorWithAlphaComponent: 0.33] set];
      NSRectFillUsingOperation(newRect, NSCompositeSourceOver);
    }
  else
    {
      GWHighlightFrameRect(newRect);
    }

  [NSGraphicsContext restoreGraphicsState];
  [self unlockFocus];
}

- (BOOL)foreignWindowIsUnderPointer
{
  return NO;
}

- (BOOL)pathsAreAllOurIcons:(NSArray *)paths
{
  NSDictionary *byPath;
  NSUInteger i;

  if ([paths count] == 0)
    {
      return NO;
    }

  byPath = [self iconsByPath];
  for (i = 0; i < [paths count]; i++)
    {
      if ([byPath objectForKey: [paths objectAtIndex: i]] == nil)
        {
          return NO;
        }
    }

  return YES;
}

/* Icons of this view dropped back into it: that is a move inside the view,
 * not a file operation.  The group goes down where it was dropped, keeping
 * the icons' offsets to each other, and is persisted like any other move.
 *
 * Such a drop only happens when the drag left the view and came back - a
 * move that stays inside never becomes a drag - and until now the Desktop
 * answered it by asking the file system to move the files onto themselves,
 * while the spatial view refused it and left the icons where they were. */
- (BOOL)repositionIconsOfPaths:(NSArray *)paths atDropPoint:(NSPoint)winPoint
{
  NSDictionary *byPath;
  NSMutableArray *dropped;
  NSMutableArray *centers;
  NSRect group = NSZeroRect;
  NSPoint p;
  NSSize delta;
  NSUInteger i;

  if ([self honorsSavedPositions] == NO || [self pathsAreAllOurIcons: paths] == NO)
    return NO;

  byPath = [self iconsByPath];
  dropped = [NSMutableArray arrayWithCapacity: [paths count]];
  for (i = 0; i < [paths count]; i++)
    {
      FSNIcon *icon = [byPath objectForKey: [paths objectAtIndex: i]];

      group = (i == 0) ? [icon frame] : NSUnionRect(group, [icon frame]);
      [dropped addObject: icon];
    }

  p = [self convertPoint: winPoint fromView: nil];
  delta = FSNClampedGroupDelta(group, [self bounds],
                               NSMakeSize(p.x - NSMidX(group),
                                          p.y - NSMidY(group)));

  centers = [NSMutableArray arrayWithCapacity: [dropped count]];
  for (i = 0; i < [dropped count]; i++)
    {
      NSRect frm = [[dropped objectAtIndex: i] frame];

      [centers addObject: [NSValue valueWithPoint:
        NSMakePoint(NSMidX(frm) + delta.width, NSMidY(frm) + delta.height)]];
    }

  [self batchRepositionIcons: dropped toCenterPoints: centers];

  return YES;
}

/* Animate the icons from their pre-move frames to the current ones.  The
 * caller snapshots the frames BEFORE moving (keyed by node name), moves the
 * icons (which sets the new frames), then calls this.  We invalidate both the
 * old and the new icon areas on the container BEFORE reverting the frames:
 * the move only marked the new positions dirty, and reverting to the old
 * frames leaves stale dirty rects pointing at the wrong coordinates. */
- (void)animateIconsFromOldFrames:(NSDictionary *)oldFrames
{
  if (!oldFrames || [oldFrames count] == 0 || [icons count] == 0)
    return;

  /* Invalidate old + new icon areas on the container. */
  NSUInteger i, count = [icons count];
  for (i = 0; i < count; i++)
    {
      FSNIcon *ic = [icons objectAtIndex: i];
      NSString *name = [[ic node] name];
      NSValue *oldVal = [oldFrames objectForKey: name];
      if (oldVal)
        {
          [self setNeedsDisplayInRect: [oldVal rectValue]];
          [self setNeedsDisplayInRect: [ic frame]];
        }
    }

  /* Animate icons smoothly from old positions to new positions */
  NSMutableArray *animations = [NSMutableArray array];
  for (i = 0; i < count; i++)
    {
      FSNIcon *ic = [icons objectAtIndex: i];
      NSString *name = [[ic node] name];
      NSValue *oldVal = [oldFrames objectForKey: name];
      if (oldVal)
        {
          NSRect oldFrame = [oldVal rectValue];
          NSRect newFrame = [ic frame];
          if (!NSEqualRects(oldFrame, newFrame))
            {
              /* Set icon back to its old frame so NSViewAnimation has a
               * visible starting position to interpolate from. */
              [ic setFrame: oldFrame];
              [animations addObject:
                [NSDictionary dictionaryWithObjectsAndKeys:
                  ic, NSViewAnimationTargetKey,
                  [NSValue valueWithRect: oldFrame], NSViewAnimationStartFrameKey,
                  [NSValue valueWithRect: newFrame], NSViewAnimationEndFrameKey,
                  nil]];
            }
        }
    }

  if ([animations count] > 0)
    {
      NSViewAnimation *animation =
        [[NSViewAnimation alloc] initWithViewAnimations: animations];
      [animation setDuration: 0.35];
      [animation setAnimationCurve: NSAnimationEaseInOut];
      [animation setAnimationBlockingMode: NSAnimationNonblocking];
      [animation startAnimation];
      /* Don't release - NSAnimation releases itself on completion
       * via animatorDidStop (NSAnimation.m:990). External release
       * causes use-after-free in GSAnimator's dealloc chain. */

      /* Flush dirty rects at every run loop iteration during the
       * animation so intermediate icon positions are cleaned up.
       * NSViewAnimation's setFrame: does not invalidate the prior
       * frame on the container, leaving ghost pixels. */
      NSTimeInterval flushDuration = [animation duration] + 0.05;
      NSTimer *flushTimer =
        [NSTimer scheduledTimerWithTimeInterval: 1.0 / 60.0
                                         target: self
                                       selector: @selector(displayIfNeeded)
                                       userInfo: nil
                                        repeats: YES];
      [flushTimer performSelector: @selector(invalidate)
                       withObject: nil
                       afterDelay: flushDuration];
      [self performSelector: @selector(display)
                 withObject: nil
                 afterDelay: flushDuration];
    }
}

#pragma mark - DS_Store Tag Colors and Comments Support

- (void)setTagColorsFromDictionary:(NSDictionary *)tagDict
{
  if (!tagDict || [tagDict count] == 0)
    return;
    
  
  for (FSNIcon *icon in icons)
    {
      FSNode *iconNode = [icon node];
      if (iconNode)
        {
          NSString *filename = [iconNode name];
          NSColor *tagColor = [tagDict objectForKey:filename];
          if (tagColor)
            {
              [icon setTagColor:tagColor];
            }
        }
    }
  
}

- (void)setCommentsFromDictionary:(NSDictionary *)commentsDict
{
  if (!commentsDict || [commentsDict count] == 0)
    return;
    
  
  for (FSNIcon *icon in icons)
    {
      FSNode *iconNode = [icon node];
      if (iconNode)
        {
          NSString *filename = [iconNode name];
          NSString *comment = [commentsDict objectForKey:filename];
          if (comment)
            {
              [icon setSpotlightComment:comment];
            }
        }
    }
  
}

/* Returns the visible content width for determining virtual grid
 * dimensions.  Walks up to the enclosing NSScrollView (if any) and
 * uses its contentSize, which always reflects the current window size
 * after autoresize and already excludes sidebar / border overhead.
 * Falls back to the window content view, then superview frame. */
- (CGFloat)windowContentWidthForLayout
{
  NSView *v;

  /* The enclosing scroll view's contentSize is always up to date (autoresized
   * with the window) and already accounts for sidebar, borders, scrollers. */
  NSScrollView *sv = [self enclosingScrollView];
  if (sv)
    {
      CGFloat cw = [sv contentSize].width;

      /* Lay out as if the vertical scroller were always there.  Its width
         is part of the content size only while it is shown, and with
         autohiding scrollers that makes the layout chase itself: a wider
         content area needs fewer rows, fewer rows fit without scrolling,
         the scroller goes, the area grows - the scroll view and this view
         then swap sizes forever and the process stops answering.  A folder
         of a few thousand entries reached that state every time.
         The scroller takes more than its own width: NSScrollView also
         draws a line between it and the clip view.  Reserving only the
         scroller width left a band of widths where the content fits one
         more column without the scroller than with it, so the layout
         depended on whether the window had been growing or shrinking.
         NSScrollView's own formula counts that line. */
      if ([sv autohidesScrollers] && [sv hasVerticalScroller] == NO)
        cw = [NSScrollView contentSizeForFrameSize: NSMakeSize(cw, 0)
                             hasHorizontalScroller: NO
                               hasVerticalScroller: YES
                                        borderType: NSNoBorder].width;
      if (cw > 0) return cw;
    }

  /* Fallback: window content view (always resized synchronously). */
  NSWindow *w = [self window];
  if (w) {
    NSView *cv = [w contentView];
    if (cv) {
      CGFloat cw = [cv bounds].size.width;
      if (cw > 0) {
        /* For browser-mode windows the content view is a vertical
         * NSSplitView — subtract the sidebar (first subview). */
        if ([cv isKindOfClass: [NSSplitView class]]
            && [(NSSplitView *)cv isVertical]
            && [[cv subviews] count] > 1) {
          cw -= [[[cv subviews] objectAtIndex: 0] frame].size.width;
          cw -= [(NSSplitView *)cv dividerThickness];
        }
        return cw;
      }
    }
  }
  /* Last resort: superview frame, then own bounds. */
  v = [self superview];
  if (v) {
    CGFloat width = [v frame].size.width;
    if (width > 0) return width;
  }
  return [self bounds].size.width;
}

/* Returns the visible content height for determining icon layout: the
 * enclosing NSScrollView's contentSize height (up to date after autoresize),
 * then the window content view height, then superview frame, then own bounds. */
- (CGFloat)visibleContentHeightForLayout
{
  NSView *v;
  NSScrollView *sv = [self enclosingScrollView];
  if (sv)
    {
      CGFloat ch = [sv contentSize].height;
      if (ch > 0) return ch;
    }
  /* Fallback: window content view. */
  NSWindow *w = [self window];
  if (w) {
    NSView *cv = [w contentView];
    if (cv) {
      CGFloat ch = [cv bounds].size.height;
      if (ch > 0) return ch;
    }
  }
  /* Last resort: superview frame, then own bounds. */
  v = [self superview];
  if (v) {
    CGFloat h = [v frame].size.height;
    if (h > 0) return h;
  }
  return [self bounds].size.height;
}

/* Usable content area for the off-screen rescue guard: the region where an
 * honored position is actually reachable/visible.  Scroll-hosted views grow
 * their document to fit, so the whole view is usable; the desktop overrides
 * this to exclude the Dock and menu-bar reserved strips. */
- (NSRect)usableContentRect
{
  NSRect r = [self visibleRect];
  if (NSIsEmptyRect(r))
    r = [self bounds];
  return r;
}

- (NSPoint)gridOriginForLayout
{
  /* The visual top-left corner where the grid starts, in this view's own
   * coordinates: (margin, margin) in a flipped view; (margin, height -
   * margin) in the default bottom-left model, using the visible content
   * height so icons sit relative to the visible area.  Subclasses
   * (GWDesktopView) override for Dock/menu adjustments. */
  if ([self isFlipped])
    return NSMakePoint((CGFloat)X_MARGIN, (CGFloat)Y_MARGIN);

  CGFloat visibleHeight = [self visibleContentHeightForLayout];
  return NSMakePoint((CGFloat)X_MARGIN, visibleHeight - (CGFloat)Y_MARGIN);
}

- (NSPoint)centerForGridCell:(FSNGridCell)cell
                    cellSize:(NSSize)cellSize
                        gapX:(CGFloat)gapX
                      origin:(NSPoint)gridOrigin
{
  /* Rows grow visually downward from the origin: +y in a flipped view,
   * -y in the default bottom-left model. */
  if ([self isFlipped])
    return FSNGridCellCenter(cell, gridOrigin,
                             cellSize.width, cellSize.height, gapX);

  return NSMakePoint(gridOrigin.x + (CGFloat)cell.col * (cellSize.width + gapX)
                                  + cellSize.width / 2.0,
                     gridOrigin.y - (CGFloat)(cell.row + 1) * cellSize.height
                                  + cellSize.height / 2.0);
}

- (FSNGridCell)gridCellForCenter:(NSPoint)center
                        cellSize:(NSSize)cellSize
                            gapX:(CGFloat)gapX
                          origin:(NSPoint)gridOrigin
{
  if ([self isFlipped])
    return FSNGridCellForCenter(center, gridOrigin,
                                cellSize.width, cellSize.height, gapX);

  {
    CGFloat dx = center.x - gridOrigin.x;
    CGFloat dy = gridOrigin.y - center.y;
    if (dx < 0 || dy < 0 || cellSize.width <= 0 || cellSize.height <= 0)
      return FSNGridCellNone;
    return FSNGridCellMake((NSUInteger)(dx / (cellSize.width + gapX)),
                           (NSUInteger)(dy / cellSize.height));
  }
}

- (void)setPlacementDirection:(FSNPlacementDirection)direction
{
  _placementDirection = direction;
}

- (FSNPlacementDirection)placementDirection
{
  return _placementDirection;
}

#pragma mark - Cleanup and Sort Operations

- (void)cleanupIconPositions
{
  /* "Clean Up" — snap all icons to the virtual grid. */

  [customIconPositions release];
  customIconPositions = nil;

  /* In a pure-reflow view there are no positions to snap: reset every icon
   * to AUTO and let the layout policy re-grid.  (Setting MANUAL here would
   * leave phantom placement state a reflow view never honors.) */
  if (![self honorsSavedPositions])
    {
      NSUInteger i;
      for (i = 0; i < [icons count]; i++)
        {
          FSNIconItemData *data = [[icons objectAtIndex: i] placementData];
          data.ilocPosition = NSMakePoint(-1, -1);
          data.placementMode = FSNIconPlacementModeAuto;
        }
      [self tile];
      return;
    }

  /* Use cached grid cell dimensions so Clean Up stays in sync with
   * the AUTO-mode tile positioning.  If tile hasn't been called yet,
   * compute the cache first. */
  if (!_gridCached)
    {
      [self calculateGridSize];
      _cachedCellSize = gridSize;
      _cachedGapX = [self gridColumnGap];
      _gridCached = YES;
    }

  CGFloat cellW = _cachedCellSize.width;
  CGFloat cellH = _cachedCellSize.height;
  CGFloat gapX = _cachedGapX;
  NSPoint gOrigin = [self gridOriginForLayout];
  CGFloat gridWidth = [self windowContentWidthForLayout];
  CGFloat availableWidth = gridWidth - gOrigin.x;
  if (availableWidth < cellW + gapX) availableWidth = gridWidth;
  NSUInteger nCols = (NSUInteger)((availableWidth + gapX) / (cellW + gapX));
  if (nCols < 1) nCols = 1;
  NSUInteger nRows = [self isFlipped] ? 1 : (NSUInteger)(gOrigin.y / cellH);
  if (nRows < 1) nRows = 1;
  if (![self isFlipped]) {
    /* Only rows whose centre lies inside the usable rect: layoutIcons
     * rescues a placed icon whose centre falls outside it back to AUTO,
     * and the auto placer has no wide-label spacing - in a full grid the
     * rescued icons land beside long labels and the labels overlap.
     * floor(gOrigin.y / cellH) counts rows down to y = 0, under the Dock;
     * at a fractional GSScaleFactor the last row's centre lands a fraction
     * of a point below the Dock line and the whole row was rescued (Clean
     * Up overlapped labels at GSScaleFactor 1.1 but not at 1.0).  A folder
     * too big for the usable rows still bumps nRows below and keeps the
     * rescue-and-stack overflow behaviour it had before. */
    CGFloat usableBottom = NSMinY([self usableContentRect]);
    NSUInteger usableRows;
    if (cellH <= 0) {
      usableRows = 1;
    }
    else {
      usableRows = (NSUInteger)floor((gOrigin.y + (cellH / 2.0) - usableBottom) / cellH);
    }
    if (usableRows < 1) {
      usableRows = 1;
    }
    if (nRows > usableRows) {
      nRows = usableRows;
    }
  }
  {
    NSUInteger neededRows = ([icons count] + nCols - 1) / nCols;
    if (nRows < neededRows) nRows = neededRows;
  }

  /* Each icon's label text width, capped at 2x the cell width (beyond that
   * the label is truncated in FSNIcon tile:).  Clean Up must leave empty grid
   * positions between two icons only when their label texts - which are what
   * could overlap - would touch.  The cap mirrors the laid-out frame width,
   * but a short label keeps its true width so a long label next to a short
   * one does not waste an empty column. */
  {
    NSUInteger count = [icons count];
    CGFloat *frameWs = calloc(count ? count : 1, sizeof(CGFloat));
    NSUInteger ci;
    for (ci = 0; ci < count; ci++)
      {
        FSNIcon *icon = [icons objectAtIndex: ci];
        CGFloat fw = cellW;
        if ([icon respondsToSelector: @selector(labelTextWidth)])
          {
          CGFloat lw = [self labelWidthOfIcon:icon inCellOfWidth:cellW];
            CGFloat maxW = cellW * 2;
            fw = (lw < maxW) ? lw : maxW;
          }
        frameWs[ci] = fw;
      }

    /* Wide-label-aware grid cells: row-major leaves a column gap between
     * consecutive icons, column-major lays out each row independently so a
     * wide label only pushes apart its own row's neighbour.  This replaces
     * the plain one-icon-per-cell enumerator so Clean Up never produces
     * overlapping labels. */
    FSNGridCell *cells = FSNPlacementCellsForWidths(count, frameWs,
                                                    nCols, nRows,
                                                    _placementDirection,
                                                    cellW + gapX);
    for (ci = 0; ci < count; ci++)
      {
        NSPoint gCenter = [self centerForGridCell: cells[ci]
                                         cellSize: NSMakeSize(cellW, cellH)
                                             gapX: gapX
                                           origin: gOrigin];
        FSNIcon *icon = [icons objectAtIndex: ci];
        FSNIconItemData *data = [icon placementData];
        data.ilocPosition = [self ilocCenterForViewCenter: gCenter];
        data.placementMode = FSNIconPlacementModeManual;
        NSRect f = NSMakeRect(gCenter.x - cellW / 2.0,
                              gCenter.y - cellH / 2.0,
                              cellW, cellH);
        /* Invalidate old position so the container redraws its background. */
        [self setNeedsDisplayInRect: [icon frame]];
        [icon setFrame: NSIntegralRect(f)];
      }
    free(cells);
    free(frameWs);
  }

  [self tile];
}


- (void)mouseUp:(NSEvent *)theEvent
{
  [self setSelectionMask: NSSingleSelectionMask];
}

- (void)mouseDown:(NSEvent *)theEvent
{
  [self selectNothingForBackgroundEvent: theEvent];
}

- (void)selectNothingForBackgroundEvent:(NSEvent *)theEvent
{
  [[FSNRenameController sharedController] cancelScheduledRename];
  /* The press that ends renaming does only that; the renamed item stays
     selected, as in the reference. */
  if ([[FSNRenameController sharedController] commitActiveEditing])
    return;
  [self syncSelectionModel];
  [selectionModel mouseDownOnEmptySpaceWithModifiers:
                    FSNSelectionModifiersFromEventFlags([theEvent modifierFlags])];
  if ([[selectionModel selectedItems] count] == 0)
    {
      [self applySelectionModelNotifying: YES];
      [self stopRepNameEditing];
    }
}

- (FSNIcon *)iconWithNodeAtWindowPoint:(NSPoint)location
{
  NSUInteger i;

  for (i = 0; i < [icons count]; i++)
    {
      FSNIcon *icon = [icons objectAtIndex: i];

      if ([icon pointIsOnNode: [icon convertPoint: location fromView: nil]])
	return icon;
    }
  return nil;
}

- (void)mouseDragged:(NSEvent *)theEvent
{
  unsigned int eventMask = NSLeftMouseUpMask | NSLeftMouseDraggedMask | NSPeriodicMask;
  NSDate *future = [NSDate distantFuture];
  NSPoint sp;
  NSPoint p, pp;
  NSRect visibleRect;
  NSRect oldRect;
  NSRect r;
  NSRect selrect;
  float x, y, w, h;

  pp = NSMakePoint(0,0);

#define scrollPointToVisible(p)		\
  {						\
    NSRect sr;					\
    sr.origin = p;				\
    sr.size.width = sr.size.height = 1.0;	\
    [self scrollRectToVisible: sr];		\
  }

#define CONVERT_CHECK				\
  {						\
    NSRect br = [self bounds];			\
    pp = [self convertPoint: p fromView: nil];	\
    if (pp.x < 1)				\
      pp.x = 1;				\
    if (pp.x >= NSMaxX(br))			\
      pp.x = NSMaxX(br) - 1;			\
    if (pp.y < 0)				\
      pp.y = -1;				\
    if (pp.y > NSMaxY(br))			\
      pp.y = NSMaxY(br) + 1;			\
  }

  p = [theEvent locationInWindow];
  sp = [self convertPoint: p  fromView: nil];

  oldRect = NSZeroRect;

  [self beginSelectionBandWithEvent: theEvent];

  [[self window] disableFlushWindow];

  [NSEvent startPeriodicEventsAfterDelay: 0.02 withPeriod: 0.05];

  while ([theEvent type] != NSLeftMouseUp)
    {
      CREATE_AUTORELEASE_POOL (arp);

      NSEvent *pendingUp = nil;

      theEvent = [NSApp nextEventMatchingMask: eventMask
				    untilDate: future
				       inMode: NSEventTrackingRunLoopMode
				      dequeue: YES];

      /* X11 delivers motion faster than the band can be redrawn, so only the
	 newest position is acted on - but it is always acted on, even when the
	 button has already come up behind it: that last position is the one
	 the selection is taken from. */
      while ([theEvent type] != NSLeftMouseUp)
	{
	  NSEvent *queued = [NSApp nextEventMatchingMask: eventMask
					       untilDate: [NSDate distantPast]
						  inMode: NSEventTrackingRunLoopMode
						 dequeue: YES];
	  if (queued == nil)
	    break;
	  if ([queued type] == NSLeftMouseUp)
	    {
	      pendingUp = queued;
	      break;
	    }
	  theEvent = queued;
	}

      if ([theEvent type] != NSPeriodic)
	{
	  p = [theEvent locationInWindow];
	}

      if (pendingUp != nil)
	theEvent = pendingUp;

      CONVERT_CHECK;

      visibleRect = [self visibleRect];

      if ([self mouse: pp inRect: visibleRect] == NO)
	{
	  scrollPointToVisible(pp);
	  CONVERT_CHECK;
	}

      x = min(sp.x, pp.x);
      y = min(sp.y, pp.y);
      w = max(1, max(pp.x, sp.x) - min(pp.x, sp.x));
      h = max(1, max(pp.y, sp.y) - min(pp.y, sp.y));

      r = NSMakeRect(x, y, w, h);

      if (NSEqualRects(r, oldRect))
	{
	  DESTROY (arp);
	  continue;
	}

      /* Select what letting go now would select, before the redraw below
	 picks the changed icons up together with the old band. */
      [self updateSelectionBandWithRect: r];

      [self redrawSelectionBandFrom: oldRect to: r];

      oldRect = r;

      [[self window] enableFlushWindow];
      [[self window] flushWindow];
      [[self window] disableFlushWindow];

      DESTROY (arp);
    }

  [NSEvent stopPeriodicEvents];
  FSNPutBackDequeuedEvent([self window], theEvent);

  // Erase the previous rect

  [self setNeedsDisplayInRect: oldRect];
  [[self window] displayIfNeeded];

  [[self window] enableFlushWindow];
  [[self window] flushWindow];

  x = min(sp.x, pp.x);
  y = min(sp.y, pp.y);
  w = max(1, max(pp.x, sp.x) - min(pp.x, sp.x));
  h = max(1, max(pp.y, sp.y) - min(pp.y, sp.y));

  selrect = NSMakeRect(x, y, w, h);

  [self updateSelectionBandWithRect: selrect];
  [self endSelectionBand];
}

/* Runs one keyboard decision of the selection model and shows its result. */
- (void)performSelectionKey:(BOOL (^)(FSNSelectionModel *model))step
{
  [self syncSelectionModel];
  if (step(selectionModel))
    {
      [self stopRepNameEditing];
      [self applySelectionModelNotifying: YES];
      [self scrollSelectionCursorToVisible];
    }
}

- (void)keyDown:(NSEvent *)theEvent
{
  NSString *characters = [theEvent characters];
  NSUInteger flags = [theEvent modifierFlags];
  BOOL extend = ((flags & NSShiftKeyMask) != 0);
  unichar character = 0;
  FSNSelectionDirection direction;

  if ([characters length] > 0)
    character = [characters characterAtIndex: 0];

  switch (character)
    {
    /* Paging, Home and End only scroll; the selection stays. */
    case NSPageUpFunctionKey:
    case NSPageDownFunctionKey:
      FSNScrollViewByPage(self, character == NSPageDownFunctionKey);
      return;

    case NSHomeFunctionKey:
    case NSEndFunctionKey:
      FSNScrollViewToEdge(self, character == NSHomeFunctionKey);
      return;

    case NSUpArrowFunctionKey:
    case NSDownArrowFunctionKey:
    case NSLeftArrowFunctionKey:
    case NSRightArrowFunctionKey:
      /* Command-Up and Command-Down open things, Control-arrows scroll:
	 both belong to whoever handles them further up. */
      if (flags & (NSCommandKeyMask | NSControlKeyMask))
        break;
      if (character == NSUpArrowFunctionKey)
        direction = FSNSelectionDirectionUp;
      else if (character == NSDownArrowFunctionKey)
        direction = FSNSelectionDirectionDown;
      else if (character == NSLeftArrowFunctionKey)
        direction = FSNSelectionDirectionLeft;
      else
        direction = FSNSelectionDirectionRight;
      [self performSelectionKey: ^BOOL(FSNSelectionModel *model) {
        return [model moveInDirection: direction extend: extend];
      }];
      return;

    case NSCarriageReturnCharacter:
    case NSEnterCharacter:
      {
	NSArray *selected = [self selectedReps];

	/* Return renames, as in the reference; opening is Command-Down and
	   Command-O. */
	if ([FSNRenamePolicy keyStartsRenaming: character
				     modifiers: FSNSelectionModifiersFromEventFlags(flags)
				selectionCount: [selected count]])
	  {
	    if ([[FSNRenameController sharedController]
		  beginRenameOfRep: [selected lastObject] inHost: self] == NO)
	      NSBeep();
	    return;
	  }
	if (flags & (NSAlternateKeyMask | NSControlKeyMask))
	  [self openSelectionInNewViewer: YES];
	return;
      }

    /* Tab walks the names instead of leaving the view, as in the
       reference, whose sidebar never takes the focus. */
    case NSTabCharacter:
    case NSBackTabCharacter:
      if (flags & (NSCommandKeyMask | NSControlKeyMask))
        break;
      [self performSelectionKey: ^BOOL(FSNSelectionModel *model) {
        return [model selectNextInNameOrder: (character == NSTabCharacter && extend == NO)];
      }];
      return;

    case 0x01B: // Escape
      [self performSelectionKey: ^BOOL(FSNSelectionModel *model) {
        [model resetTypeSelect];
        return [model deselectAllItems];
      }];
      return;

    default:
      break;
    }

  if (character >= 0x20 && character < 0xF700
      && (flags & (NSCommandKeyMask | NSControlKeyMask)) == 0)
    {
      NSString *typed = characters;
      NSTimeInterval when = [theEvent timestamp];

      [self performSelectionKey: ^BOOL(FSNSelectionModel *model) {
        return [model typeSelect: typed atTime: when];
      }];
      return;
    }

  [super keyDown: theEvent];
}

- (void)cancelOperation:(id)sender
{
  // Escape key - deselect all items
  [self performSelectionKey: ^BOOL(FSNSelectionModel *model) {
    [model resetTypeSelect];
    return [model deselectAllItems];
  }];
}

- (NSMenu *)menuForEvent:(NSEvent *)theEvent
{
  NSArray *selnodes;
  NSMenu *menu;
  NSMenuItem *menuItem;
  NSString *firstext;
  NSDictionary *apps;
  NSEnumerator *app_enum;
  id key;
  NSUInteger i;

  if ([theEvent modifierFlags] == NSControlKeyMask)
    {
      return [super menuForEvent: theEvent];
    }

  selnodes = [self selectedNodes];

  if ([selnodes count]) {
    NSAutoreleasePool *pool;

    firstext = [[[selnodes objectAtIndex: 0] path] pathExtension];

    for (i = 0; i < [selnodes count]; i++)
      {
	FSNode *snode = [selnodes objectAtIndex: i];
	NSString *selpath = [snode path];
	NSString *ext = [selpath pathExtension];

	if ([ext isEqual: firstext] == NO)
	  {
	    return [super menuForEvent: theEvent];
	  }

	if ([snode isDirectory] == NO)
	  {
	    if ([snode isPlain] == NO) {
	      return [super menuForEvent: theEvent];
	    }
	  }
	else
	  {
	    if (([snode isPackage] == NO) || [snode isApplication])
	      {
		return [super menuForEvent: theEvent];
	      }
	  }
      }

    menu = [[NSMenu alloc] initWithTitle: NSLocalizedStringFromTableInBundle(@"Open with", nil, [NSBundle bundleForClass:[self class]], @"")];
    apps = [[NSWorkspace sharedWorkspace] infoForExtension: firstext];
    app_enum = [[apps allKeys] objectEnumerator];

    pool = [NSAutoreleasePool new];

    while ((key = [app_enum nextObject]))
      {
	menuItem = [NSMenuItem new];
	key = [key stringByDeletingPathExtension];
	[menuItem setTitle: key];
	[menuItem setTarget: desktopApp];
	[menuItem setAction: @selector(openSelectionWithApp:)];
	[menuItem setRepresentedObject: key];
	[menu addItem: menuItem];
	RELEASE (menuItem);
      }

    RELEASE (pool);

    return [menu autorelease];
  }

  return [super menuForEvent: theEvent];
}

- (void)resizeWithOldSuperviewSize:(NSSize)oldFrameSize
{
  [self tile];
}

- (void)viewDidMoveToSuperview
{
  [super viewDidMoveToSuperview];

  /* Tear down any previous clip-view observer before setting up a new one.
   * This handles the case where the view is moved from one clip view
   * to another, or is removed from the view hierarchy entirely. */
  if (_observedClipView)
    {
      [[NSNotificationCenter defaultCenter] removeObserver: self
                                                      name: NSViewFrameDidChangeNotification
                                                    object: _observedClipView];
      [[NSNotificationCenter defaultCenter] removeObserver: self
                                                      name: NSViewBoundsDidChangeNotification
                                                    object: _observedClipView];
      _observedClipView = nil;
    }

  /* Register for NSViewFrameDidChangeNotification on the enclosing
   * NSClipView so that tile is called reliably when the window is
   * resized, even if NSClipView does not propagate the standard
   * resizeWithOldSuperviewSize: chain to its document view. */
  if ([self superview]
      && [[self superview] isKindOfClass: [NSClipView class]])
    {
      _observedClipView = [self superview];
      [[NSNotificationCenter defaultCenter] addObserver: self
                                               selector: @selector(clipViewFrameDidChange:)
                                                   name: NSViewFrameDidChangeNotification
                                                 object: _observedClipView];
      /* Bounds changes (scrolling) drive lazy icon decoration of the
       * icons that just scrolled into view. */
      [(NSClipView *)_observedClipView setPostsBoundsChangedNotifications: YES];
      [[NSNotificationCenter defaultCenter] addObserver: self
                                               selector: @selector(clipViewBoundsDidChange:)
                                                   name: NSViewBoundsDidChangeNotification
                                                 object: _observedClipView];
    }

  if ([self superview])
    {
      [[self window] setBackgroundColor: backColor];
    }
}

/* Called when the enclosing NSClipView's frame changes (window resize,
 * split-view drag, etc.).  Re-tiles the icon layout so scrollbars
 * and content positioning are correct for the new visible area. */
- (void)clipViewFrameDidChange:(NSNotification *)notif
{
  [self tile];
}

/* Called when the enclosing NSClipView scrolls: decorate icons that just
 * became visible. */
- (void)clipViewBoundsDidChange:(NSNotification *)notif
{
  /* Scrolling by the user (or by anything but this view's own layout) means
   * the restored position is no longer wanted. */
  if (_applyingScroll == NO)
    {
      _hasSavedScroll = NO;
      _scrollsToStart = NO;
    }
  [self decorateVisibleIcons];
}

//
// Lazy decoration (FSNIconLoader client)
//

/* Decorate the icons intersecting the visible rect synchronously (so the
 * first paint is complete); every icon already queued itself (bulk) at
 * creation, so the prefetch neighborhood is promoted to urgent and the
 * rest simply stay queued. */
- (void)decorateVisibleIcons
{
  NSRect vr = [self visibleRect];
  /* Prefetch: extend the visible rect by two screens vertically and one
   * horizontally (icon grids grow mostly downward). */
  NSRect prefetchRect = NSInsetRect(vr, -vr.size.width, -2 * vr.size.height);
  NSUInteger i;
  BOOL decoratedAny = NO;

  for (i = 0; i < [icons count]; i++)
    {
      FSNIcon *icon = [icons objectAtIndex: i];
      NSRect fr = [icon frame];

      if ([icon isDecorated])
        {
          continue;
        }

      if (NSIntersectsRect(fr, vr))
        {
          [icon decorate];
          decoratedAny = YES;
        }
      else
        {
          [[FSNIconLoader sharedLoader]
            enqueueNode: [icon node]
                 client: icon
                 urgent: NSIntersectsRect(fr, prefetchRect)];
        }
    }

  /* Decorate already marks the icons it changed; only the background
   * beneath newly decorated icons needs a repaint, so skip the full-view
   * redraw when nothing was decorated (this runs on every scroll tick). */
  if (decoratedAny)
    {
      [self setNeedsDisplay: YES];
    }
}

- (NSInteger)fsnDecorationGeneration
{
  return generation;
}

- (BOOL)fsnLoaderDecorateNode:(FSNode *)anode
{
  FSNIcon *icon = [self repOfSubnode: anode];

  if (icon == nil || [icon isDecorated])
    {
      return NO;
    }

  [icon decorate];

  return YES;
}

- (void)drawRect:(NSRect)rect
{
  [super drawRect: rect];
  
  /* The colour stays under the picture: a picture smaller than the view
   * leaves the rest as it would be without one. */
  [backColor set];
  NSRectFill(rect);

  if (backgroundImage)
    {
      [backgroundImage drawInRect: [self backgroundImageRect]
                         fromRect: NSZeroRect
                        operation: NSCompositeSourceOver
                         fraction: 1.0
                   respectFlipped: YES
                            hints: nil];
    }
}

- (BOOL)acceptsFirstMouse:(NSEvent *)theEvent
{
  return YES;
}

- (BOOL)acceptsFirstResponder
{
  return YES;
}


/* Operations on many items look each one up in a table built once.  Asking
 * -repOfSubnode: for every item compares it with all the icons, which in a
 * folder of thousands of files took seconds for one reload or selection. */
- (NSMutableDictionary *)iconsByPath
{
  NSMutableDictionary *byPath = [NSMutableDictionary dictionaryWithCapacity: [icons count]];
  NSUInteger i = [icons count];

  /* Backwards, so that of two icons for one path the first wins, as it does
   * for -repOfSubnodePath:. */
  while (i-- > 0)
    {
      FSNIcon *icon = [icons objectAtIndex: i];
      NSString *path = [[icon node] path];

      if (path != nil)
        {
          [byPath setObject: icon forKey: path];
        }
    }
  return byPath;
}

/* Selects exactly the icons whose paths are in the set. */
- (void)selectRepsWithPaths:(NSSet *)paths
{
  NSUInteger i;

  selectionMask = NSSingleSelectionMask;
  selectionMask |= FSNCreatingSelectionMask;

  [self unselectOtherReps: nil];

  selectionMask = FSNMultipleSelectionMask;
  selectionMask |= FSNCreatingSelectionMask;

  for (i = 0; i < [icons count]; i++)
    {
      FSNIcon *icon = [icons objectAtIndex: i];

      if ([paths containsObject: [[icon node] path]])
        {
          [icon select];
        }
    }

  selectionMask = NSSingleSelectionMask;

  [self selectionDidChange];
}

/* -removeRepOfSubnodePath: for many paths: the icons are found in one pass
 * and taken out of the icon list in another, rather than each search and
 * each removal going through the whole list again. */
- (void)removeRepsOfSubnodePaths:(NSArray *)paths
{
  NSDictionary *byPath = [self iconsByPath];
  NSHashTable *removed = [NSHashTable hashTableWithOptions:
                                        NSPointerFunctionsObjectPointerPersonality];
  NSMutableIndexSet *indexes = [NSMutableIndexSet indexSet];
  NSUInteger i;

  for (i = 0; i < [paths count]; i++)
    {
      NSString *path = [paths objectAtIndex: i];
      FSNIcon *icon = [byPath objectForKey: path];

      if (icon == nil || [removed containsObject: icon])
        {
          continue;
        }
      /* As in -removeRepOfSubnode:, a file recreated under the same name
       * this session is placed afresh. */
      [customIconPositions removeObjectForKey: [path lastPathComponent]];
      if (icon == editIcon)
        {
          editIcon = nil;
        }
      [icon removeFromSuperview];
      [removed addObject: icon];
    }

  for (i = 0; i < [icons count]; i++)
    {
      if ([removed containsObject: [icons objectAtIndex: i]])
        {
          [indexes addIndex: i];
        }
    }
  [icons removeObjectsAtIndexes: indexes];
}
@end


@implementation FSNIconsView (NodeRepContainer)

- (void)showContentsOfNode:(FSNode *)anode
{
  CREATE_AUTORELEASE_POOL(arp);
  NSArray *subNodes = [anode lazySubNodes];
  NSUInteger i;

  for (i = 0; i < [icons count]; i++)
    {
      [[icons objectAtIndex: i] removeFromSuperview];
    }
  [icons removeAllObjects];
  editIcon = nil;

  /* Another folder starts at its top; the same one read again stays where
   * the user has it. */
  if ([anode isEqual: node] == NO)
    {
      _hasSavedScroll = NO;   /* the position belonged to the old folder */
      _scrollsToStart = YES;
    }
  ASSIGN (node, anode);
  generation++;   /* pending loader items for the old contents are stale */
  [self readNodeInfo];
  _gridCached = NO; /* icon properties may have changed */
  [self calculateGridSize];

  for (i = 0; i < [subNodes count]; i++)
    {
      FSNode *subnode = [subNodes objectAtIndex: i];
      FSNIcon *icon = [[FSNIcon alloc] initForNode: subnode
				      nodeInfoType: infoType
				      extendedType: extInfoType
					  iconSize: iconSize
				      iconPosition: iconPosition
					 labelFont: labelFont
					 textColor: textColor
					 gridIndex: -1
					 dndSource: YES
					 acceptDnd: YES
					 slideBack: YES];
      [self applyOptionsToIcon: icon];
      [icons addObject: icon];
      [self addSubview: icon];
      RELEASE (icon);
    }

  /* Restore icon positions from fdLocation xattr and DS_Store Iloc — only for
   * position-honoring views (desktop, spatial).  Browser icon views auto-grid
   * and reflow, so they neither read nor apply saved positions.
   * fdLocation (per-file extended attribute) is checked first since it
   * follows the file even when moved; DS_Store is the folder-level fallback.
   * Icons with saved positions get MANUAL placement mode. */
  if ([self honorsSavedPositions])
  {
    NSString *folderPath = [anode path];

    /* Source 1: fdLocation xattr (per-file extended attribute, primary).
     * FinderInfo writes (0,0) by default when no position exists,
     * so skip (0,0) and (-1,-1) which are both "no position" markers. */
    for (i = 0; i < [icons count]; i++)
      {
        FSNIcon *icon = [icons objectAtIndex: i];
        FSNode *nd = [icon node];
        if (!nd) continue;
        NSPoint floc = [[fsnodeRep metadataProvider] iconPositionForPath: [nd path]];
        if ((floc.x > 0 || floc.y > 0) && floc.x != -1 && floc.y != -1)
          {
            FSNIconItemData *data = [icon placementData];
            data.ilocPosition = floc;
            data.placementMode = FSNIconPlacementModeManual;
          }
      }

    /* Sources 2/3: folder .DS_Store Iloc, else the per-volume cache —
     * both provided by the injected position store (the app reads them via
     * the settings hierarchy).  Only fills icons not already positioned by
     * fdLocation.  Raw iloc (top-left) is stored; conversion to GNUstep
     * bottom-left happens at tile time with the correct refH.
     *
     * Deduplicate: a foreign Finder (or a stale write) can leave two files
     * with the same iloc, which would stack them on top of each other.
     * Only the first icon claiming a given iloc keeps it; later ones fall
     * through to AUTO placement so nothing overlaps. */
    NSDictionary *stored =
      [[fsnodeRep iconPositionStore] storedIconPositionsForFolder: folderPath];
    if ([stored count])
      {
        NSMutableSet *claimed = [NSMutableSet set];
        for (i = 0; i < [icons count]; i++)
          {
            FSNIcon *icon = [icons objectAtIndex: i];
            FSNIconItemData *data = [icon placementData];
            if (data.placementMode == FSNIconPlacementModeManual) continue;

            NSValue *v = [stored objectForKey: [[icon node] lastPathComponent]];
            if (v == nil) continue;
            NSPoint iloc = [v pointValue];
            if (iloc.x != 0 || iloc.y != 0)
              {
                NSString *key = [NSString stringWithFormat: @"%.0f,%.0f", iloc.x, iloc.y];
                if ([claimed containsObject: key]) continue;  /* already taken */
                [claimed addObject: key];
                data.ilocPosition = iloc;
                data.placementMode = FSNIconPlacementModeManual;
              }
          }
      }
  }

  [self sortIcons];
  [self tile];
  [self decorateVisibleIcons];

  DESTROY (lastSelection);
  [self selectionDidChange];
  RELEASE (arp);
}

- (NSDictionary *)readNodeInfo
{
  /* Read per-folder view settings from user defaults only.
   * Icon positions are restored separately from DS_Store / fdLocation. */
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  NSString *prefsname = [NSString stringWithFormat: @"viewer_at_%@", [node path]];
  NSDictionary *nodeDict = [defaults dictionaryForKey: prefsname];

  if (nodeDict)
    {
      id entry = [nodeDict objectForKey: @"iconsize"];
      iconSize = entry ? [entry intValue] : iconSize;

      entry = [nodeDict objectForKey: @"labeltxtsize"];
      if (entry)
	{
	  labelTextSize = [entry intValue];
	  ASSIGN (labelFont, [NSFont systemFontOfSize: labelTextSize]);
	}

      entry = [nodeDict objectForKey: @"iconposition"];
      iconPosition = entry ? [entry intValue] : iconPosition;

      entry = [nodeDict objectForKey: @"fsn_info_type"];
      infoType = entry ? [entry intValue] : infoType;

      if (infoType == FSNInfoExtendedType)
	{
	  DESTROY (extInfoType);
	  entry = [nodeDict objectForKey: @"ext_info_type"];

	  ASSIGN (extInfoType, [fsnodeRep validExtendedInfoName: entry]);

	  if (extInfoType == nil)
	    infoType = FSNInfoNameType;
	}
    }

  return nodeDict;
}

- (NSMutableDictionary *)updateNodeInfo:(BOOL)ondisk
{
  /* Persist per-folder view settings to user defaults only.
   * Icon positions are stored via DS_Store / fdLocation, not here. */
  CREATE_AUTORELEASE_POOL(arp);
  NSMutableDictionary *updatedInfo = nil;

  if ([node isValid])
    {
      NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
      NSString *prefsname = [NSString stringWithFormat: @"viewer_at_%@", [node path]];

      NSDictionary *prefs = [defaults dictionaryForKey: prefsname];
      if (prefs)
        updatedInfo = [prefs mutableCopy];
      else
        updatedInfo = [NSMutableDictionary new];

      [updatedInfo setObject: [NSNumber numberWithInt: iconSize]
                      forKey: @"iconsize"];
      [updatedInfo setObject: [NSNumber numberWithInt: labelTextSize]
                      forKey: @"labeltxtsize"];
      [updatedInfo setObject: [NSNumber numberWithInt: iconPosition]
                      forKey: @"iconposition"];
      [updatedInfo setObject: [NSNumber numberWithInt: infoType]
                      forKey: @"fsn_info_type"];

      if (infoType == FSNInfoExtendedType)
        [updatedInfo setObject: extInfoType forKey: @"ext_info_type"];

      if (ondisk)
        [defaults setObject: updatedInfo forKey: prefsname];
    }

  RELEASE (arp);
  return (AUTORELEASE (updatedInfo));
}

- (void)reloadContents
{
  NSArray *selection = [self selectedNodes];
  NSMutableArray *opennodes = [NSMutableArray array];
  NSDictionary *byPath;
  NSUInteger i;

  /* A reload re-reads the directory from disk; drop its cached file
   * metadata so labels/positions reflect any external change. */
  [[fsnodeRep metadataProvider] invalidateCachesInDirectory: [node path] names: nil];

  RETAIN (selection);

  for (i = 0; i < [icons count]; i++)
    {
      FSNIcon *icon = [icons objectAtIndex: i];

      if ([icon isOpened])
	{
	  [opennodes addObject: [icon node]];
	}
    }

  RETAIN (opennodes);

  [self showContentsOfNode: node];

  selectionMask = FSNMultipleSelectionMask;
  selectionMask |= FSNCreatingSelectionMask;

  byPath = [self iconsByPath];
  for (i = 0; i < [selection count]; i++)
    {
      FSNode *nd = [selection objectAtIndex: i];

      if ([nd isValid])
	{
	  FSNIcon *icon = [byPath objectForKey: [nd path]];

	  if (icon)
	    {
	      [icon select];
	    }
	}
    }

  selectionMask = NSSingleSelectionMask;

  RELEASE (selection);

  for (i = 0; i < [opennodes count]; i++)
    {
      FSNode *nd = [opennodes objectAtIndex: i];

      if ([nd isValid])
	{
	  FSNIcon *icon = [byPath objectForKey: [nd path]];

	  if (icon)
	    {
	      [icon setOpened: YES];
	    }
	}
    }

  RELEASE (opennodes);

  [self checkLockedReps];
  [self tile];

  selection = [self selectedReps];

  if ([selection count])
    {
      [self scrollIconToVisible: [selection objectAtIndex: 0]];
    }

  [self selectionDidChange];
}

- (void)reloadFromNode:(FSNode *)anode
{
  if ([node isEqual: anode])
    {
      [self reloadContents];

    }
  else if ([node isSubnodeOfNode: anode])
    {
      NSArray *components = [FSNode nodeComponentsFromNode: anode toNode: node];
      int i;

      for (i = 0; i < [components count]; i++)
	{
	  FSNode *component = [components objectAtIndex: i];

	  if ([component isValid] == NO)
	    {
	      component = [FSNode nodeWithPath: [component parentPath]];
	      [self showContentsOfNode: component];
	      break;
	    }
	}
    }
}

- (FSNode *)baseNode
{
  return node;
}

- (FSNode *)shownNode
{
  return node;
}

- (BOOL)isSingleNode
{
  return YES;
}

- (BOOL)isShowingNode:(FSNode *)anode
{
  return [node isEqual: anode];
}

- (BOOL)isShowingPath:(NSString *)path
{
  return [[node path] isEqual: path];
}

- (void)sortTypeChangedAtPath:(NSString *)path
{
  if ((path == nil) || [[node path] isEqual: path])
    {
      [self reloadContents];
    }
}

- (void)nodeContentsWillChange:(NSDictionary *)info
{
  [self checkLockedReps];
}

- (void)nodeContentsDidChange:(NSDictionary *)info
{
  NSString *operation = [info objectForKey: @"operation"];
  NSString *source = [info objectForKey: @"source"];
  NSString *destination = [info objectForKey: @"destination"];
  NSArray *files = [info objectForKey: @"files"];
  NSString *ndpath = [node path];
  NSMutableArray *newlyAdded = nil;
  NSUInteger i;

  if ([operation isEqual: @"WorkspaceRenameOperation"])
    {
      files = [NSArray arrayWithObject: [source lastPathComponent]];
      source = [source stringByDeletingLastPathComponent];
    }

  if (([ndpath isEqual: source] == NO) && ([ndpath isEqual: destination] == NO))
    {
      [self reloadContents];
      return;
    }

  if ([ndpath isEqual: source])
    {
      if ([operation isEqual: NSWorkspaceMoveOperation]
	  || [operation isEqual: NSWorkspaceDestroyOperation]
	  || [operation isEqual: @"WorkspaceRenameOperation"]
	  || [operation isEqual: NSWorkspaceRecycleOperation]
	  || [operation isEqual: @"WorkspaceRecycleOutOperation"]) {

	if ([operation isEqual: NSWorkspaceRecycleOperation]) {
	  files = [info objectForKey: @"origfiles"];
	}

	[self removeRepsOfSubnodePaths: [ndpath stringsByAppendingPaths: files]];
      }
    }

  if ([operation isEqual: @"WorkspaceRenameOperation"])
    {
      files = [NSArray arrayWithObject: [destination lastPathComponent]];
      destination = [destination stringByDeletingLastPathComponent];
    }

  if ([ndpath isEqual: destination]
      && ([operation isEqual: NSWorkspaceMoveOperation]
	  || [operation isEqual: NSWorkspaceCopyOperation]
	  || [operation isEqual: NSWorkspaceLinkOperation]
	  || [operation isEqual: NSWorkspaceDuplicateOperation]
	  || [operation isEqual: @"WorkspaceCreateDirOperation"]
	  || [operation isEqual: @"WorkspaceCreateFileOperation"]
	  || [operation isEqual: NSWorkspaceRecycleOperation]
	  || [operation isEqual: @"WorkspaceRenameOperation"]
	  || [operation isEqual: @"WorkspaceRecycleOutOperation"]))
    {
      if ([operation isEqual: NSWorkspaceRecycleOperation])
	{
	  files = [info objectForKey: @"files"];
	}

      NSMutableDictionary *byPath = [self iconsByPath];

      for (i = 0; i < [files count]; i++)
	{
	  NSString *fname = [files objectAtIndex: i];
	  FSNode *subnode = [FSNode nodeWithRelativePath: fname parent: node];
	  FSNIcon *icon = [byPath objectForKey: [subnode path]];

	  if (icon){
	    [icon setNode: subnode];
	  } else {
	    FSNIcon *added = [self addRepForSubnode: subnode];
	    if (added)
	      {
		if (!newlyAdded) newlyAdded = [NSMutableArray array];
		[newlyAdded addObject: added];
		[byPath setObject: added forKey: [subnode path]];
	      }
	  }
	}

      [self sortIcons];
    }

  [self checkLockedReps];
  [self tile];
  /* Persist positions of any items added to this open window (honor views). */
  [self persistStoredPositionsForIcons: newlyAdded];
  [self setNeedsDisplay: YES];
  [self selectionDidChange];
  /* Last: a selection change ends a rename, and a new folder's starts
   * here. */
  [self selectItemsBroughtInBy: info];
}

/* Items pasted, dropped, duplicated or put back into the folder shown come
 * up selected, so the user sees at once what arrived. */
- (void)selectItemsBroughtInBy:(NSDictionary *)opinfo
{
  NSString *destination = [opinfo objectForKey: @"destination"];

  if ([destination isEqual: [node path]]
      && FSNOperationSelectsArrivals ([opinfo objectForKey: @"operation"]))
    {
      NSArray *files = [opinfo objectForKey: @"files"];

      [self selectRepsOfPaths: [destination stringsByAppendingPaths: files]];
      [self scrollSelectionToVisible];
      if ([files count] == 1
          && FSNOperationNamesArrival ([opinfo objectForKey: @"operation"]))
        {
          [[FSNRenameController sharedController]
            beginRenameOfRep: [[self selectedReps] lastObject] inHost: self];
        }
    }
}

- (void)watchedPathChanged:(NSDictionary *)info
{
  NSString *event = [info objectForKey: @"event"];
  NSArray *files = [info objectForKey: @"files"];
  NSString *ndpath = [node path];
  NSMutableArray *newlyAdded = nil;
  NSUInteger i;

  /* Files under the watched directory changed on disk: drop their cached
   * metadata (all of the folder's when the event names none) so the
   * re-read reflects the new state. */
  [[fsnodeRep metadataProvider] invalidateCachesInDirectory: ndpath names: files];

  if ([event isEqual: @"GWFileDeletedInWatchedDirectory"])
    {
      [self removeRepsOfSubnodePaths: [ndpath stringsByAppendingPaths: files]];
    }
  else if ([event isEqual: @"GWFileCreatedInWatchedDirectory"])
    {
      NSMutableDictionary *byPath = [self iconsByPath];

      for (i = 0; i < [files count]; i++)
	{
	  NSString *fname = [files objectAtIndex: i];
	  FSNode *subnode = [FSNode nodeWithRelativePath: fname parent: node];

	  if (subnode && [subnode isValid])
	    {
	      FSNIcon *icon = [byPath objectForKey: [subnode path]];

	      if (icon)
		{
		  [icon setNode: subnode];
		}
	      else
		{
		  FSNIcon *added = [self addRepForSubnode: subnode];
		  if (added)
		    {
		      if (!newlyAdded) newlyAdded = [NSMutableArray array];
		      [newlyAdded addObject: added];
		      [byPath setObject: added forKey: [subnode path]];
		    }
		}
	    }
	}
    }

  [self sortIcons];
  [self tile];
  /* Persist positions of any items created in this open window (honor views). */
  [self persistStoredPositionsForIcons: newlyAdded];
  [self setNeedsDisplay: YES];
  [self selectionDidChange];
}

- (void)setShowType:(FSNInfoType)type
{
  if (infoType != type)
    {
      NSUInteger i;

      infoType = type;
      DESTROY (extInfoType);

      _gridCached = NO;
      [self calculateGridSize];

      for (i = 0; i < [icons count]; i++)
	{
	  FSNIcon *icon = [icons objectAtIndex: i];

	  [icon setNodeInfoShowType: infoType];
	  [icon tile];
	}

      [self sortIcons];
      [self tile];
    }
}

- (void)setExtendedShowType:(NSString *)type
{
  if ((extInfoType == nil) || ([extInfoType isEqual: type] == NO))
    {
      int i;

      infoType = FSNInfoExtendedType;
      ASSIGN (extInfoType, type);

      _gridCached = NO;
      [self calculateGridSize];

      for (i = 0; i < [icons count]; i++)
	{
	  FSNIcon *icon = [icons objectAtIndex: i];

	  [icon setExtendedShowType: extInfoType];
	  [icon tile];
	}

      [self sortIcons];
      [self tile];
    }
}

- (FSNInfoType)showType
{
  return infoType;
}

- (void)setIconSize:(int)size
{
  NSUInteger i;

  iconSize = size;
  _gridCached = NO;
  [self calculateGridSize];

  for (i = 0; i < [icons count]; i++)
    {
      FSNIcon *icon = [icons objectAtIndex: i];
      [icon setIconSize: iconSize];
    }

  [self tile];
}

- (int)iconSize
{
  return iconSize;
}

- (void)setLabelTextSize:(int)size
{
  NSUInteger i;

  labelTextSize = size;
  ASSIGN (labelFont, [NSFont systemFontOfSize: labelTextSize]);
  _gridCached = NO;
  [self calculateGridSize];

  for (i = 0; i < [icons count]; i++)
    {
      FSNIcon *icon = [icons objectAtIndex: i];
      [icon setFont: labelFont];
    }

  [nameEditor setFont: labelFont];

  [self tile];
}

- (int)labelTextSize
{
  return labelTextSize;
}

- (void)setIconPosition:(NSCellImagePosition)pos
{
  NSUInteger i;

  iconPosition = pos;
  _gridCached = NO;
  [self calculateGridSize];

  for (i = 0; i < [icons count]; i++)
    {
      FSNIcon *icon = [icons objectAtIndex: i];
      [icon setIconPosition: iconPosition];
    }

    [self applyWrapsLabelsToIcons];
}

- (NSCellImagePosition)iconPosition
{
  return iconPosition;
}

- (void)updateIcons
{
  NSUInteger i;

  for (i = 0; i < [icons count]; i++)
    {
      FSNIcon *icon = [icons objectAtIndex: i];
      FSNode *inode = [icon node];
      [icon setNode: inode];
    }
}

- (id)repOfSubnode:(FSNode *)anode
{
  NSUInteger i;

  for (i = 0; i < [icons count]; i++)
    {
      FSNIcon *icon = [icons objectAtIndex: i];

      if ([[icon node] isEqualToNode: anode]) {
	return icon;
      }
    }

  return nil;
}

- (id)repOfSubnodePath:(NSString *)apath
{
  NSUInteger i;

  for (i = 0; i < [icons count]; i++)
    {
      FSNIcon *icon = [icons objectAtIndex: i];

      if ([[[icon node] path] isEqual: apath])
	{
	  return icon;
	}
    }

  return nil;
}

- (id)addRepForSubnode:(FSNode *)anode
{
  /* Never display internal metadata files */
  NSString *fname = [anode name];
  if ([FSNodeRep isInternalMetadataName: fname])
    return nil;

  CREATE_AUTORELEASE_POOL(arp);
  FSNIcon *icon = [[FSNIcon alloc] initForNode: anode
                                  nodeInfoType: infoType
                                  extendedType: extInfoType
                                      iconSize: iconSize
                                  iconPosition: iconPosition
                                     labelFont: labelFont
                                     textColor: textColor
                                     gridIndex: -1
                                     dndSource: YES
                                     acceptDnd: YES
                                     slideBack: YES];
  [self applyOptionsToIcon: icon];
  [icons addObject: icon];
  [self addSubview: icon];
  RELEASE (icon);
  RELEASE (arp);

  /* Newly created/moved-in files: decorate through the loader (urgent -
   * it is a handful of items at most). */
  [[FSNIconLoader sharedLoader] enqueueNode: anode client: self urgent: YES];

  return icon;
}

- (id)addRepForSubnodePath:(NSString *)apath
{
  FSNode *subnode = [FSNode nodeWithRelativePath: apath parent: node];
  return [self addRepForSubnode: subnode];
}

- (void)removeRepOfSubnode:(FSNode *)anode
{
  FSNIcon *icon = [self repOfSubnode: anode];

  if (icon)
    {
      /* Genuine removal (delete/move-out/unmount): drop the transient
       * position cache entry so a same-name file recreated this session is
       * placed fresh.  The .DS_Store record is left as macOS leaves it —
       * overwritten if the name is reused. */
      [customIconPositions removeObjectForKey: [anode name]];
      [self removeRep: icon];
    }
}

- (void)removeRepOfSubnodePath:(NSString *)apath
{
  FSNIcon *icon = [self repOfSubnodePath: apath];

  if (icon)
    {
      /* See -removeRepOfSubnode:: drop the transient position cache entry. */
      [customIconPositions removeObjectForKey: [apath lastPathComponent]];
      [self removeRep: icon];
    }
}

- (void)removeRep:(id)arep
{
  if (arep == editIcon)
    {
      editIcon = nil;
    }
  [arep removeFromSuperview];
  [icons removeObject: arep];
}

- (void)unloadFromNode:(FSNode *)anode
{
  FSNode *parent = [FSNode nodeWithPath: [anode parentPath]];
  [self showContentsOfNode: parent];
}

- (void)repSelected:(id)arep
{
}

- (void)unselectOtherReps:(id)arep
{
  NSUInteger i;

  if (selectionMask & FSNMultipleSelectionMask)
    {
      return;
    }

  for (i = 0; i < [icons count]; i++)
    {
      FSNIcon *icon = [icons objectAtIndex: i];

      if (icon != arep)
	{
	  [icon unselect];
	}
    }
}

- (void)selectReps:(NSArray *)reps
{
  NSUInteger i;

  selectionMask = NSSingleSelectionMask;
  selectionMask |= FSNCreatingSelectionMask;

  [self unselectOtherReps: nil];

  selectionMask = FSNMultipleSelectionMask;
  selectionMask |= FSNCreatingSelectionMask;

  for (i = 0; i < [reps count]; i++)
    {
      [[reps objectAtIndex: i] select];
    }

  selectionMask = NSSingleSelectionMask;

  [self selectionDidChange];
}

- (void)selectRepsOfSubnodes:(NSArray *)nodes
{
  [self selectRepsWithPaths: [NSSet setWithArray: [nodes valueForKey: @"path"]]];
}

- (void)selectRepsOfPaths:(NSArray *)paths
{
  [self selectRepsWithPaths: [NSSet setWithArray: paths]];
}

- (void)selectAll
{
  NSUInteger i;

  selectionMask = NSSingleSelectionMask;
  selectionMask |= FSNCreatingSelectionMask;

  [self unselectOtherReps: nil];

  selectionMask = FSNMultipleSelectionMask;
  selectionMask |= FSNCreatingSelectionMask;

  for (i = 0; i < [icons count]; i++)
    {
      FSNIcon *icon = [icons objectAtIndex: i];
      FSNode *inode = [icon node];

      if ([inode isReserved] == NO) {
	[icon select];
      }
    }

  selectionMask = NSSingleSelectionMask;

  [self selectionDidChange];
}

- (void)selectAll:(id)sender
{
  [self selectAll];
}

- (void)scrollSelectionToVisible
{
  NSArray *selection = [self selectedReps];

  if ([selection count])
    {
      [self scrollIconToVisible: [selection objectAtIndex: 0]];
    }
  else
    {
      /* The top is the far end only for an unflipped view; viewer windows
       * use a flipped one, where this showed the last row on opening. */
      FSNScrollViewToEdge(self, YES);
    }
}

/* A selection is kept while another window has the focus, and then drawn grey
 * (and its label text dark), as in every window that is not the key window. */
- (BOOL)drawsSelectionInactive
{
  return [self window] != nil && ![[self window] isKeyWindow];
}

- (void)viewWillMoveToWindow:(NSWindow *)newWindow
{
  NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];

  if ([self window] != nil)
    {
      [nc removeObserver: self name: NSWindowDidBecomeKeyNotification object: [self window]];
      [nc removeObserver: self name: NSWindowDidResignKeyNotification object: [self window]];
    }
  if (newWindow != nil)
    {
      [nc addObserver: self
             selector: @selector(keyStateDidChange:)
                 name: NSWindowDidBecomeKeyNotification
               object: newWindow];
      [nc addObserver: self
             selector: @selector(keyStateDidChange:)
                 name: NSWindowDidResignKeyNotification
               object: newWindow];
    }
  [super viewWillMoveToWindow: newWindow];
}

/* Until renaming starts the name editor lies over the label of the
 * selected icon, so it has the plate that the icon itself would draw. */
- (NSColor *)selectionPlateColor
{
  return FSNSelectionPlateColor (![self drawsSelectionInactive]);
}

/* A renamed name is typed in black on white, whatever the selection. */
- (void)styleNameEditorAsPlate:(BOOL)plate
{
  if (plate)
    {
      /* The plate is the field's background. Set it every time: the theme
         takes the background from a field made read-only while it is
         still white, as it is when renaming ends. */
      [nameEditor setDrawsBackground: YES];
      [nameEditor setBackgroundColor: [self selectionPlateColor]];
      [nameEditor setTextColor: [editIcon isLocked]
                    ? [NSColor disabledControlTextColor]
                    : FSNSelectionPlateTextColor (![self drawsSelectionInactive])];
    }
  else
    {
      [nameEditor setBackgroundColor: [NSColor textBackgroundColor]];
      [nameEditor setTextColor: [NSColor textColor]];
    }
}

- (void)keyStateDidChange:(NSNotification *)notification
{
  NSUInteger i;

  if ([nameEditor superview] == self && [nameEditor isEditable] == NO)
    {
      [self styleNameEditorAsPlate: YES];
      [nameEditor setNeedsDisplay: YES];
    }

  for (i = 0; i < [icons count]; i++)
    {
      id icon = [icons objectAtIndex: i];

      if ([icon respondsToSelector: @selector(isSelected)] && [icon isSelected])
        {
          [icon setNeedsDisplay: YES];
        }
    }
}

- (NSArray *)reps
{
  return icons;
}

- (NSArray *)selectedReps
{
  NSMutableArray *selectedReps = [NSMutableArray array];
  NSUInteger i;

  for (i = 0; i < [icons count]; i++)
    {
      FSNIcon *icon = [icons objectAtIndex: i];

      if ([icon isSelected])

	[selectedReps addObject: icon];
    }

  return [selectedReps makeImmutableCopyOnFail: NO];
}

/* The image travels shrinking towards the Trash icon's size, so it has to
   be a genuinely high-resolution source to begin with - drawing it smaller
   every later frame only ever downsamples, which stays sharp, but nothing
   recovers detail a low-resolution source never had.  -dragLookImage is
   the wrong source for that: it is a lockFocus snapshot of the icon's own
   view (-imageOfCurrentLook), rasterized at whatever pixel density that
   lockFocus happened to use, not necessarily this window's real backing
   scale - flying it looked pixelated at GSScaleFactor 1.5 even on the very
   first frame.  A real drag does not make this mistake (FSNIconDragSession.m,
   the shaped-drag-window skill): it draws from the icon's own high-resolution
   image and only shapes the composited result at device size.  Asking
   FSNodeRep for the icon's image at iconSize*scale (rather than the plain
   point size) is the same idea - the returned image then has enough actual
   pixels for this screen, at this icon's current size, before anything
   scales it at all.  Only the icon graphic flies, not the name label:
   -iconBounds (not -bounds, which also spans the label) is the matching
   rect on screen. */
- (NSArray *)flightSourcesForSelectedReps
{
  return [self flightSourcesForReps: [self selectedReps]];
}

/* An external caller asking for a flight is given paths, not a selection in
   the key window (Workspace -trashExternalPaths:), so the same sources have
   to be resolvable for an arbitrary set of items.  Only the icons this view
   is actually showing can fly: an item whose folder is not on screen here
   has no rect to fly from, and is simply left out, exactly as an icon whose
   window cannot be resolved is left out above. */
- (NSArray *)flightSourcesForPaths:(NSArray *)paths
{
  NSArray *reps = [self reps];
  NSMutableArray *matched = [NSMutableArray arrayWithCapacity: [paths count]];
  NSSet *wanted;
  NSUInteger i;

  if (paths == nil)
    return matched;

  wanted = [NSSet setWithArray: paths];
  for (i = 0; i < [reps count]; i++)
    {
      FSNIcon *icon = [reps objectAtIndex: i];
      NSString *path = [[icon node] path];

      if (path != nil && [wanted containsObject: path])
        [matched addObject: icon];
    }

  return [self flightSourcesForReps: matched];
}

- (NSArray *)flightSourcesForReps:(NSArray *)reps
{
  NSMutableArray *sources = [NSMutableArray arrayWithCapacity: [reps count]];
  NSUInteger i;

  for (i = 0; i < [reps count]; i++)
    {
      FSNIcon *icon = [reps objectAtIndex: i];
      NSWindow *win = [icon window];
      NSRect rectInWindow, rectOnScreen;
      NSImage *image;
      NSString *path;
      CGFloat scale;
      int hiResSize;

      if (win == nil)
        continue;

      rectInWindow = [icon convertRect: [icon iconBounds] toView: nil];
      rectOnScreen = [win convertRectToScreen: rectInWindow];
      path = [[icon node] path];

      if (path == nil)
        continue;

      scale = [win userSpaceScaleFactor];
      hiResSize = (int)lrint ([icon iconSize] * scale);
      image = [fsnodeRep iconOfSize: hiResSize forNode: [icon node]];

      if (image == nil)
        continue;

      [sources addObject: [NSDictionary dictionaryWithObjectsAndKeys:
        path, @"path",
        [NSValue valueWithRect: rectOnScreen], @"rect",
        image, @"image",
        icon, @"rep",
        nil]];
    }

  return sources;
}

/* editIcon (and the shared nameEditor label showing its name) is only ever
   set when exactly one item is selected (-updateNameEditor), which is
   exactly the case a single-item flight leaves showing a leftover label:
   with several items flying, each keeps drawing its own label itself, so
   there is nothing extra here to hide. */
- (void)setRep:(id)arep hiddenForFlight:(BOOL)hidden
{
  FSNIcon *icon = (FSNIcon *)arep;

  [icon setHidden: hidden];
  [self setNeedsDisplayInRect: [icon frame]];

  if (editIcon == icon && [[self subviews] containsObject: nameEditor])
    {
      [nameEditor setHidden: hidden];
      [self setNeedsDisplayInRect: [nameEditor frame]];
    }
}

/* Unconditionally shows the shared name-label editor again, regardless of
   which rep (if any) it is currently positioned for.  The flight that
   called -setRep:hiddenForFlight: above may, by the time it ends, have
   already had its rep's node removed by the recycle it was animating - so
   that method's own editIcon == icon check can no longer find anything to
   restore through.  A GWTrashFlight completion calls this instead, on
   every view it hid a rep in, so the label is never left stuck hidden
   regardless of what became of the icon it was showing. */
- (void)showNameEditor
{
  [nameEditor setHidden: NO];
  [self setNeedsDisplayInRect: [nameEditor frame]];
}

- (NSArray *)selectedNodes
{
  NSMutableArray *selectedNodes = [NSMutableArray array];
  NSUInteger i;

  for (i = 0; i < [icons count]; i++)
    {
      FSNIcon *icon = [icons objectAtIndex: i];

      if ([icon isSelected])
	{
	  NSArray *selection = [icon selection];

	  if (selection)
	    {
	      [selectedNodes addObjectsFromArray: selection];
	    }
	  else
	    {
	      [selectedNodes addObject: [icon node]];
	    }
	}
    }

  return [selectedNodes makeImmutableCopyOnFail: NO];
}

- (NSArray *)selectedPaths
{
  NSMutableArray *selectedPaths = [NSMutableArray array];
  NSUInteger i, j;

  for (i = 0; i < [icons count]; i++)
    {
      FSNIcon *icon = [icons objectAtIndex: i];

      if ([icon isSelected])
	{
	  NSArray *selection = [icon selection];

	  if (selection)
	    {
	      for (j = 0; j < [selection count]; j++)
		{
		  [selectedPaths addObject: [[selection objectAtIndex: j] path]];
		}
	    }
	  else
	    {
	      [selectedPaths addObject: [[icon node] path]];
	    }
	}
    }

  return [selectedPaths makeImmutableCopyOnFail: NO];
}

- (void)selectionDidChange
{
  if (!(selectionMask & FSNCreatingSelectionMask))
    {
      NSArray *selection = [self selectedNodes];

      if ([selection count] == 0)
	{
	  selection = [NSArray arrayWithObject: node];
	}

      if ((lastSelection == nil) || ([selection isEqual: lastSelection] == NO))
	{
	  ASSIGN (lastSelection, selection);
	  [desktopApp selectionChanged: selection];
	}

      [self updateNameEditor];
    }
}

- (void)checkLockedReps
{
  NSUInteger i;

  for (i = 0; i < [icons count]; i++)
    {
      [[icons objectAtIndex: i] checkLocked];
    }
}

- (void)setSelectionMask:(FSNSelectionMask)mask
{
  selectionMask = mask;
}

- (FSNSelectionMask)selectionMask
{
  return selectionMask;
}

- (void)openSelectionInNewViewer:(BOOL)newv
{
  [desktopApp openSelectionInNewViewer: newv];
}

- (void)restoreLastSelection
{
  if (lastSelection)
    {
      [self selectRepsOfSubnodes: lastSelection];
    }
}

- (void)setLastShownNode:(FSNode *)anode
{
}

- (BOOL)needsDndProxy
{
  return NO;
}

- (BOOL)involvedByFileOperation:(NSDictionary *)opinfo
{
  return [node involvedByFileOperation: opinfo];
}

- (BOOL)validatePasteOfFilenames:(NSArray *)names
			  wasCut:(BOOL)cut
{
  NSString *nodePath = [node path];
  NSString *prePath = [NSString stringWithString: nodePath];
  NSString *basePath;

  if ([names count] == 0)
    {
      return NO;
    }

  if ([node isWritableWithAuthorization] == NO)
    {
      return NO;
    }

  basePath = [[names objectAtIndex: 0] stringByDeletingLastPathComponent];
  if ([basePath isEqual: nodePath]) {
    return NO;
  }

  if ([names containsObject: nodePath]) {
    return NO;
  }

  while (1)
    {
      if ([names containsObject: prePath])
	{
	  return NO;
	}
      if ([prePath isEqual: path_separator()])
	{
	  break;
	}
      prePath = [prePath stringByDeletingLastPathComponent];
    }

  return YES;
}

- (void)setBackgroundColor:(NSColor *)acolor
{
  ASSIGN (backColor, acolor);
  [[self window] setBackgroundColor: backColor];
  [self setNeedsDisplay: YES];
}

- (NSColor *)backgroundColor
{
  return backColor;
}

- (void)setBackgroundImage:(NSImage *)image
{
  ASSIGN (backgroundImage, image);
  [self setNeedsDisplay: YES];
}

- (NSImage *)backgroundImage
{
  return backgroundImage;
}

- (NSRect)backgroundImageRect
{
  NSRect bounds = [self bounds];
  NSSize imageSize = [backgroundImage size];

  /* Neither scaled nor tiled, anchored at the top left as Finder draws it;
   * the top is the maximum y unless the view is flipped. */
  return NSMakeRect (bounds.origin.x,
                     [self isFlipped] ? NSMinY (bounds) : NSMaxY (bounds) - imageSize.height,
                     imageSize.width, imageSize.height);
}

- (void)setTextColor:(NSColor *)acolor
{
  NSUInteger i;

  for (i = 0; i < [icons count]; i++)
    {
      [[icons objectAtIndex: i] setLabelTextColor: acolor];
    }

  [nameEditor setTextColor: acolor];

  ASSIGN (textColor, acolor);
}

- (NSColor *)textColor
{
  return textColor;
}

- (NSColor *)disabledTextColor
{
  return disabledTextColor;
}

@end


@implementation FSNIconsView (DraggingDestination)

- (NSDragOperation)draggingEntered:(id <NSDraggingInfo>)sender
{
  NSPasteboard *pb;
  NSDragOperation sourceDragMask;
  NSArray *sourcePaths;
  NSString *basePath;
  NSString *nodePath;
  NSString *prePath;
  NSUInteger count;

  isDragTarget = NO;

  pb = [sender draggingPasteboard];

  /* A link dropped into the view becomes an Internet location file. */
  if ([FSNLocationFile URLForPasteboard: pb] != nil)
    {
      if ([node isWritable] == NO)
	{
	  return NSDragOperationNone;
	}
      isDragTarget = YES;
      negotiatedDragOp = NSDragOperationCopy;
      return NSDragOperationCopy;
    }

  if (pb && [[pb types] containsObject: NSFilenamesPboardType])
    {
      sourcePaths = [pb propertyListForType: NSFilenamesPboardType];
    }
  else if ([[pb types] containsObject: @"GWRemoteFilenamesPboardType"])
    {
      NSData *pbData = [pb dataForType: @"GWRemoteFilenamesPboardType"];
      NSDictionary *pbDict = [NSUnarchiver unarchiveObjectWithData: pbData];

      sourcePaths = [pbDict objectForKey: @"paths"];
    }
  else
    {
      return NSDragOperationNone;
    }

  count = [sourcePaths count];
  if (count == 0)
    {
      return NSDragOperationNone;
    }

  /* Icons of this view coming back into it.  Accepting the drop here is what
     makes it possible at all: the same-folder check below refuses it, and
     -concludeDragOperation: answers it by moving the icons, not the files. */
  if ([self honorsSavedPositions] && [self pathsAreAllOurIcons: sourcePaths])
    {
      isDragTarget = YES;
      forceCopy = NO;
      negotiatedDragOp = NSDragOperationMove;
      return NSDragOperationMove;
    }

  if ([node isWritableWithAuthorization] == NO)
    {
      return NSDragOperationNone;
    }

  nodePath = [node path];

  basePath = [[sourcePaths objectAtIndex: 0] stringByDeletingLastPathComponent];
  if ([basePath isEqual: nodePath])
    {
      return NSDragOperationNone;
    }

  if ([sourcePaths containsObject: nodePath])
    {
      return NSDragOperationNone;
    }

  prePath = [NSString stringWithString: nodePath];

  while (1)
    {
      if ([sourcePaths containsObject: prePath])
	{
	  return NSDragOperationNone;
	}
      if ([prePath isEqual: path_separator()])
	{
	  break;
	}
      prePath = [prePath stringByDeletingLastPathComponent];
    }

  if ([node isDirectory] && [node isParentOfPath: basePath])
    {
      NSArray *subNodes = [node subNodes];
      NSUInteger i;

      for (i = 0; i < [subNodes count]; i++)
	{
	  FSNode *nd = [subNodes objectAtIndex: i];

	  if ([nd isDirectory]) {
	    NSUInteger j;

	    for (j = 0; j < count; j++)
	      {
		NSString *fname = [[sourcePaths objectAtIndex: j] lastPathComponent];

		if ([[nd lastPathComponent] isEqual: fname])
		  {
		    return NSDragOperationNone;
		  }
	      }
	  }
	}
    }

  isDragTarget = YES;
  forceCopy = NO;

  sourceDragMask = dragOperationForCurrentModifierFlags();

  if (sourceDragMask & NSDragOperationMove)
    {
      if ([[NSFileManager defaultManager] isWritableFileAtPath: basePath]
	  && pathsAreOnSameVolume(basePath, nodePath))
	{
	  negotiatedDragOp = NSDragOperationMove;
	  return NSDragOperationMove;
	}
      forceCopy = YES;
      negotiatedDragOp = NSDragOperationCopy;
      return NSDragOperationCopy;
    }
  if (sourceDragMask & NSDragOperationCopy)
    {
      negotiatedDragOp = NSDragOperationCopy;
      return NSDragOperationCopy;
    }
  if (sourceDragMask & NSDragOperationLink)
    {
      negotiatedDragOp = NSDragOperationLink;
      return NSDragOperationLink;
    }

  isDragTarget = NO;
  return NSDragOperationNone;
}

- (NSDragOperation)draggingUpdated:(id <NSDraggingInfo>)sender
{
  NSDragOperation sourceDragMask = dragOperationForCurrentModifierFlags();
  NSRect vr = [self visibleRect];
  NSRect scr = vr;
  int xsc = 0.0;
  int ysc = 0.0;
  int sc = 0;
  float margin = 4.0;
  NSRect ir = NSInsetRect(vr, margin, margin);
  NSPoint p = [sender draggingLocation];
  int i;

  p = [self convertPoint: p fromView: nil];

  if ([self mouse: p inRect: ir] == NO)
    {
      if (p.x < (NSMinX(vr) + margin))
	{
	  xsc = -gridSize.width;
	}
      else if (p.x > (NSMaxX(vr) - margin))
	{
	  xsc = gridSize.width;
	}

      if (p.y < (NSMinY(vr) + margin))
	{
	  ysc = -gridSize.height;
	}
      else if (p.y > (NSMaxY(vr) - margin))
	{
	  ysc = gridSize.height;
	}

      sc = (abs(xsc) >= abs(ysc)) ? xsc : ysc;

      for (i = 0; i < (int)fabsf(sc / margin); i++)
	{
	  CREATE_AUTORELEASE_POOL (pool);
	  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow: 0.01];
	  int x = (abs(xsc) >= i) ? (xsc > 0 ? margin : -margin) : 0;
	  int y = (abs(ysc) >= i) ? (ysc > 0 ? margin : -margin) : 0;

	  scr = NSOffsetRect(scr, x, y);
	  [self scrollRectToVisible: scr];

	  vr = [self visibleRect];
	  ir = NSInsetRect(vr, margin, margin);

	  p = [[self window] mouseLocationOutsideOfEventStream];
	  p = [self convertPoint: p fromView: nil];

	  if ([self mouse: p inRect: ir])
	    {
	      RELEASE (pool);
	      break;
	    }

	  [[NSRunLoop currentRunLoop] runUntilDate: limit];
	  RELEASE (pool);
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
      negotiatedDragOp = NSDragOperationCopy;
      return NSDragOperationCopy;
    }
  if (sourceDragMask & NSDragOperationLink)
    {
      negotiatedDragOp = NSDragOperationLink;
      return NSDragOperationLink;
    }

  return NSDragOperationNone;
}

- (void)draggingExited:(id <NSDraggingInfo>)sender
{
  isDragTarget = NO;
}

- (BOOL)prepareForDragOperation:(id <NSDraggingInfo>)sender
{
  return isDragTarget;
}

- (BOOL)performDragOperation:(id <NSDraggingInfo>)sender
{
  NSPasteboard *pb = [sender draggingPasteboard];

  /* The location file is written here, not in -concludeDragOperation:, so a
   * failure can still refuse the drop. */
  if ([FSNLocationFile URLForPasteboard: pb] != nil)
    {
      return [FSNLocationFile writeWeblocFromPasteboard: pb
					    inDirectory: [node path]] != nil;
    }
  return YES;
}

- (void)concludeDragOperation:(id <NSDraggingInfo>)sender
{
  NSPasteboard *pb;
  NSArray *sourcePaths;
  NSString *operation;
  NSString *source;
  NSMutableArray *files;
  NSMutableDictionary *opDict;
  NSString *trashPath;
  NSUInteger i;

  isDragTarget = NO;
  operation = nil;

  pb = [sender draggingPasteboard];

  if ([FSNLocationFile URLForPasteboard: pb] != nil)
    {
      return;
    }

  if ([[pb types] containsObject: @"GWRemoteFilenamesPboardType"])
    {
      NSData *pbData = [pb dataForType: @"GWRemoteFilenamesPboardType"];

      [desktopApp concludeRemoteFilesDragOperation: pbData
				       atLocalPath: [node path]];
      return;
    }

  sourcePaths = [pb propertyListForType: NSFilenamesPboardType];

  if ([sourcePaths count] == 0)
    {
      return;
    }

  if ([self repositionIconsOfPaths: sourcePaths
                       atDropPoint: [sender draggingLocation]])
    {
      return;
    }

  source = [[sourcePaths objectAtIndex: 0] stringByDeletingLastPathComponent];

  trashPath = [desktopApp trashPath];

  if ([source isEqual: trashPath])
    {
      operation = @"WorkspaceRecycleOutOperation";
    }
  else
    {
      switch (negotiatedDragOp)
	{
	  case NSDragOperationMove:
	    operation = NSWorkspaceMoveOperation;
	    break;
	  case NSDragOperationCopy:
	    operation = NSWorkspaceCopyOperation;
	    break;
	  case NSDragOperationLink:
	    operation = FSNLinkDropOperation();
	    break;
	  default:
	    operation = NSWorkspaceCopyOperation;
	    break;
	}
    }

  files = [NSMutableArray array];
  for(i = 0; i < [sourcePaths count]; i++)
    {
      [files addObject: [[sourcePaths objectAtIndex: i] lastPathComponent]];
    }

  [self recordDropPositionsForFiles: files
			    atPoint: [sender draggingLocation]];

  opDict = [NSMutableDictionary dictionary];
  [opDict setObject: operation forKey: @"operation"];
  [opDict setObject: source forKey: @"source"];
  [opDict setObject: [node path] forKey: @"destination"];
  [opDict setObject: files forKey: @"files"];

  [desktopApp performFileOperation: opDict];
}

@end


@implementation FSNIconsView (IconNameEditing)

- (void)updateNameEditor
{
  /* A layout pass while a name is being typed (a folder watcher reporting
   * the item just created, say) moves the field along with its icon and
   * keeps what was typed. */
  if ([[FSNRenameController sharedController] isEditingInHost: self]
      && editIcon != nil && [icons containsObject: editIcon])
    {
      NSRect labr = [self convertRect: [editIcon nameFieldRect] fromView: editIcon];
      NSRect edrect = [nameEditor frame];
      CGFloat dx = ([editIcon iconPosition] == NSImageAbove)
                     ? NSMidX(labr) - NSMidX(edrect)
                     : NSMinX(labr) - NSMinX(edrect);

      edrect.origin.x += dx;
      edrect.origin.y += NSMidY(labr) - NSMidY(edrect);
      [nameEditor setFrame: NSIntegralRect(edrect)];
      return;
    }

  [self stopRepNameEditing];

  if (lastSelection && ([lastSelection count] == 1))
    {
      editIcon = [self repOfSubnode: [lastSelection objectAtIndex: 0]];
    }

  if (editIcon)
    {
      FSNode *ednode = [editIcon node];
      /* Until renaming starts the field is only the selected icon's label,
	 so it shows what the label shows. */
      NSString *nodeDescr = [editIcon shownInfo];
      NSRect icnr = [editIcon frame];
      NSRect labr = [editIcon nameFieldRect];
      NSCellImagePosition ipos = [editIcon iconPosition];
      /* A name on two lines has a plate on each, which the icon draws;
       * the field waits unseen until the name is renamed. */
      BOOL iconDrawsPlate = [[editIcon labelLineRects] count] > 1;
      int margin = [fsnodeRep labelMargin];
      float bw = [self bounds].size.width - EDIT_MARGIN;
      float edwidth = 0.0;
      NSRect edrect;

      [editIcon setNameEdited: (iconDrawsPlate == NO)];

      edwidth = [[nameEditor font] widthOfString: nodeDescr];
      edwidth += margin;
      /* The field is the selection plate here; its text clears the
       * plate's rounded ends as on a plate the icon draws. */
      edwidth += 2 * FSNNamePlatePadding (NSHeight (labr));

      if (ipos == NSImageAbove)
	{
	  float centerx = icnr.origin.x + (icnr.size.width / 2);

	  if ((centerx + (edwidth / 2)) >= bw)
	    {
	      centerx -= (centerx + (edwidth / 2) - bw);
	    }
	  else if ((centerx - (edwidth / 2)) < margin)
	    {
	      centerx += fabs(centerx - (edwidth / 2)) + margin;
	    }

	  edrect = [self convertRect: labr fromView: editIcon];
	  edrect.origin.x = centerx - (edwidth / 2);
	  edrect.size.width = edwidth;

	}
      else if (ipos == NSImageLeft)
	{
	  edrect = [self convertRect: labr fromView: editIcon];
	  edrect.size.width = edwidth;

	  if ((edrect.origin.x + edwidth) >= bw)
	    {
	      edrect.size.width = bw - edrect.origin.x;
	    }
	}
      else
	{
	  return;
	}

      edrect = NSIntegralRect(edrect);

      [nameEditor setFrame: edrect];

      if (ipos == NSImageAbove)
	{
	  [nameEditor setAlignment: NSCenterTextAlignment];
	}
      else if (ipos == NSImageLeft)
	{
	  [nameEditor setAlignment: NSLeftTextAlignment];
	}

      [nameEditor setNode: ednode
	      stringValue: nodeDescr];

      [self styleNameEditorAsPlate: YES];

      [nameEditor setEditable: NO];
      [nameEditor setSelectable: NO];
      /* A previous selection's flight (-setRep:hiddenForFlight:) can have
       * left this shared editor hidden with no rep left to un-hide it
       * through - always show it again here, whatever it was doing
       * before, since it is about to represent a brand new selection. */
      [nameEditor setHidden: NO];
      if (iconDrawsPlate == NO)
        {
          [self addSubview: nameEditor];
        }
    }
}

- (void)setNameEditorForRep:(id)arep
{
}

- (void)stopRepNameEditing
{
  NSUInteger i;

  /* Whatever ends editing keeps the typed name, as in the reference; the
     controller comes back here once it has. */
  if ([[FSNRenameController sharedController] isEditingInHost: self])
    {
      [[FSNRenameController sharedController] commitActiveEditing];
      return;
    }

  if ([[self subviews] containsObject: nameEditor])
    {
      NSRect edrect = [nameEditor frame];
      [nameEditor abortEditing];
      [nameEditor setEditable: NO];
      [nameEditor setSelectable: NO];
      [nameEditor removeFromSuperview];
      [self setNeedsDisplayInRect: edrect];
    }
  /* Also when it waited unseen for a name on two lines. */
  [nameEditor setNode: nil stringValue: @""];

  for (i = 0; i < [icons count]; i++)
    {
      [[icons objectAtIndex: i] setNameEdited: NO];
    }

  editIcon = nil;
}

- (BOOL)canStartRepNameEditing
{
  return (editIcon && ([editIcon isLocked] == NO) &&
          [[FSNRenameController sharedController] canRenameNode:[editIcon node]]);
}

- (void)iconNameEditorMouseDown:(NSEvent *)event
{
  if (editIcon != nil)
    [editIcon mouseDown: event];
}

- (NSTextField *)nameEditorForRenamingRep:(id)rep
{
  if ([[self selectedReps] count] != 1 || [[self selectedReps] lastObject] != rep)
    return nil;

  if (editIcon != rep || [nameEditor node] == nil)
    {
      DESTROY (lastSelection);
      [self selectionDidChange];
    }
  if (editIcon != rep || [self canStartRepNameEditing] == NO)
    return nil;

  /* Above the icons, also those added after it (a reload after a rename
     adds them anew), or they draw over the field. */
  [nameEditor removeFromSuperview];
  [self addSubview: nameEditor];
  [editIcon setNameEdited: YES];

  /* The editor holds the whole name, extension included, as the
     reference's does; the label above showed the shortened one. */
  [nameEditor setNode: [editIcon node] stringValue: [[editIcon node] name]];
  [self styleNameEditorAsPlate: NO];
  [self controlTextDidChange: nil];
  /* Larger by the field's bezel and by room for typing, as the frame
     follows the text once editing has begun (-controlTextDidChange:). */
  {
    CGFloat extra = 12 + [[nameEditor font] pointSize];
    NSRect r = [nameEditor frame];

    r = NSInsetRect(r, -extra / 2, -3);
    [nameEditor setFrame: NSIntegralRect(r)];
  }
  [self scrollIconToVisible: editIcon];
  return nameEditor;
}

- (BOOL)control:(NSControl *)control
       textView:(NSTextView *)textView
doCommandBySelector:(SEL)command
{
  return [[FSNRenameController sharedController] control: control
                                                textView: textView
                                     doCommandBySelector: command];
}

- (void)controlTextDidChange:(NSNotification *)aNotification
{
  NSRect icnr = [editIcon frame];
  NSCellImagePosition ipos = [editIcon iconPosition];
  float edwidth = [[nameEditor font] widthOfString: [nameEditor stringValue]];
  int margin = [fsnodeRep labelMargin];
  float bw = [self bounds].size.width - EDIT_MARGIN;
  NSRect edrect = [nameEditor frame];

  edwidth += margin;
  /* The white margin of the field while renaming (FSNRenameController)
     takes room too, and room for the next character keeps the field from
     scrolling the start of the name away while it grows. */
  if ([[FSNRenameController sharedController] isEditingInHost: self])
    edwidth += 12 + [[nameEditor font] pointSize];

  if (ipos == NSImageAbove)
    {
      float centerx = icnr.origin.x + (icnr.size.width / 2);

      while ((centerx + (edwidth / 2)) > bw) {
	centerx --;
	if (centerx < EDIT_MARGIN) {
	  break;
	}
      }

      while ((centerx - (edwidth / 2)) < EDIT_MARGIN)
	{
	  centerx ++;
	  if (centerx >= bw) {
	    break;
	  }
	}

      edrect.origin.x = centerx - (edwidth / 2);
      edrect.size.width = edwidth;
    }
  else if (ipos == NSImageLeft)
    {
      edrect.size.width = edwidth;

      if ((edrect.origin.x + edwidth) >= bw)
	{
	  edrect.size.width = bw - edrect.origin.x;
	}
    }

  [self setNeedsDisplayInRect: [nameEditor frame]];
  [nameEditor setFrame: NSIntegralRect(edrect)];

  /* The field editor keeps the size the field had when editing began, and
     scrolls the start of a growing name out of sight; it grows along. */
  {
    NSText *fieldEditor = [nameEditor currentEditor];
    NSView *clip = [fieldEditor superview];

    if (fieldEditor != nil && [clip isKindOfClass: [NSClipView class]])
      {
        /* Same inset from the field's edges as when editing began. */
        NSRect inner = [clip frame];

        inner.size.width = NSWidth([nameEditor bounds]) - 2 * NSMinX(inner);
        [clip setFrame: inner];
        [fieldEditor setFrameSize: NSMakeSize(NSWidth(inner), NSHeight([fieldEditor frame]))];
        [fieldEditor scrollRangeToVisible: NSMakeRange(0, 0)];
        [fieldEditor scrollRangeToVisible: [fieldEditor selectedRange]];
      }
  }
  /* The field's own bezel has to be drawn at its new size. */
  [nameEditor setNeedsDisplay: YES];
}

- (void)controlTextDidEndEditing:(NSNotification *)aNotification
{
  [[FSNRenameController sharedController] editorDidEndEditing: aNotification
                                                         node: [nameEditor node]
                                                         host: self];
}

@end
