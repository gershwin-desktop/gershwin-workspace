/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* What a layout offers the item collection controller.  Layouts only lay
 * out, draw, hit-test and scroll; selection, type-ahead, keyboard
 * navigation, renaming, drops and Cut dimming are written once in the
 * controller (PLAN section 7, item 2). */

#import "GWImageDrawing.h"
#import <AppKit/AppKit.h>
#import <GWCore/GWDecorationQueue.h>
#import <GWPlatform/GWNetwork.h>

@class GWItem, GWItemCollectionController, GWFolderChange;

typedef NS_ENUM(NSInteger, GWItemPart) { GWItemPartWhole = 0, GWItemPartIcon, GWItemPartLabel };

/* Arrow directions, y growing downward as in every layout. */
typedef NS_ENUM(NSInteger, GWDirection) {
  GWDirectionLeft = 0,
  GWDirectionRight,
  GWDirectionUp,
  GWDirectionDown
};

/* The fill and the text of a selected name (S-CORE-054): in the window with
 * the key the theme's colour of a selected row with light text, black where a
 * theme has none; light grey otherwise. */
NSColor *GWSelectionColor(BOOL active);
NSColor *GWSelectionTextColor(BOOL active);

/* A layout is the decoration queue's client: it redraws when items are read. */
@protocol GWLayoutView <GWDecorationClient>
@property (nonatomic, weak) GWItemCollectionController *collection;
/* The item list or the view options changed. */
- (void)reloadItems;
/* Selection or decoration changed; nothing moved. */
- (void)refreshSelection;
/* The items in the order a reader meets them on screen. */
- (NSArray *)displayedItems;
/* In the coordinates of -documentView; NSZeroRect when not shown. */
- (NSRect)rectOfPart:(GWItemPart)part forItem:(GWItem *)item;
- (GWItem *)itemAtPoint:(NSPoint)point;
- (NSArray *)itemsInRect:(NSRect)rect;
/* The arrow key target from item (nil: the first arrow with nothing
 * selected, S-CORE-066), or nil when there is none. */
- (GWItem *)itemInDirection:(GWDirection)direction from:(GWItem *)item;
- (void)scrollItemToVisible:(GWItem *)item;
/* The view the items are drawn in, inside the scroll view. */
- (NSView *)documentView;
/* Shift extends a range (list and column) or toggles (icons) (S-CORE-058). */
- (BOOL)extendsRanges;
@optional
/* The collection's items are a folder's, which changed as change says
 * (a GWFolderChange): a layout that has this applies the change instead of
 * being sent -reloadItems, and does nothing per item that stayed. */
- (void)itemsDidChange:(GWFolderChange *)change;
/* Every row the layout shows for items, in the order on screen, when it
 * differs from items: a list sorts them by its own column and adds the rows
 * of expanded folders.  The selection keeps this order, so a Shift range
 * covers the rows between (S-CORE-053). */
- (NSArray *)rowsShowingItems:(NSArray *)items;
/* (S-VIEW-216) Escape leaves the selection of a column view alone; the
 * other views drop it (S-CORE-099). */
- (BOOL)escapeKeepsSelection;
/* (S-CORE-067) Left and Right on item in a list expand, collapse, or move
 * between a folder and its rows.  Does the expanding and returns the item
 * to select instead (an open folder's first row only for a plain Right), or nil when the selection
 * stays (or there is no such key action). */
- (GWItem *)disclosureTargetForKey:(GWDirection)direction onItem:(GWItem *)item plain:(BOOL)plain;
/* (S-CORE-076) Where the name field of a rename goes and its font, when the view places
 * it otherwise than over the name's rectangle. */
- (NSRect)renameRectForItem:(GWItem *)item;
- (NSFont *)renameFont;
/* The rubber band of a selection drag, NSZeroRect when it ends. */
- (void)setBandRect:(NSRect)band;
/* The folder item a drag would drop into, highlighted; nil for none
 * (S-CORE-116). */
- (void)setDropTargetItem:(GWItem *)item;
/* The name of item as it shows selected, in rect, a rectangle the size of its
 * label part in the drawing of the drag picture.  That drawing is not
 * flipped: the name is drawn the right way up whichever way y runs in the
 * focused view.
 * Only a view whose drag picture shows the names has it: the icon view's
 * shows them, the list's and the column view's the icons alone
 * (S-CORE-085). */
- (void)drawDragNameOfItem:(GWItem *)item inRect:(NSRect)rect;
@end

/* The picture of an item at a square size; cached by kind and extension
 * so a folder of thousands of files asks the system a handful of times. */
NSImage *GWIconForItem(GWItem *item, CGFloat size);
/* The picture of an item a layout draws.  An item whose decoration (label,
 * alias flag, own icon) is not read yet shows its plain type picture and is
 * queued, urgent, for layout (S-CORE-027, S-VIEW-116); layout redraws when
 * it is read. */
NSImage *GWIconForItemInLayout(id<GWLayoutView> layout, GWItem *item, CGFloat size, BOOL preview);
/* (T-036) The same; without preview never the picture of the content
 * (S-VIEW-009). */
NSImage *GWIconForItemShowingPreview(GWItem *item, CGFloat size, BOOL preview);

/* The offset that moves group, the frame around the icons being moved, by
 * offset as far as it stays inside bounds.  One offset for the whole group
 * keeps a multiple selection in formation at an edge; a group larger than
 * bounds keeps to its left (or near) edge. */
static inline NSSize GWClampedGroupOffset(NSRect group, NSRect bounds, NSSize offset)
{
  NSRect moved = NSOffsetRect(group, offset.width, offset.height);
  offset.width -= MAX(0, NSMaxX(moved) - NSMaxX(bounds));
  moved.origin.x = NSMinX(group) + offset.width;
  offset.width += MAX(0, NSMinX(bounds) - NSMinX(moved));
  offset.height -= MAX(0, NSMaxY(moved) - NSMaxY(bounds));
  moved.origin.y = NSMinY(group) + offset.height;
  offset.height += MAX(0, NSMinY(bounds) - NSMinY(moved));
  return offset;
}

/* The place to use for a stored icon centre, or nil for "none, use the
 * grid".  The icon must lie whole inside usable.  A view that scrolls moves
 * a place before its near edges onto the nearest one (its far side is
 * reachable by scrolling); one that cannot scroll drops any place outside. */
static inline NSValue *GWUsablePosition(NSPoint point, CGFloat iconSize, NSRect usable,
                                        BOOL scrolls)
{
  CGFloat half = iconSize / 2;
  CGFloat minX = NSMinX(usable) + half;
  CGFloat minY = NSMinY(usable) + half;
  if (scrolls) {
    return [NSValue valueWithPoint:NSMakePoint(MAX(point.x, minX), MAX(point.y, minY))];
  }
  if (point.x < minX || point.y < minY || point.x > NSMaxX(usable) - half ||
      point.y > NSMaxY(usable) - half) {
    return nil;
  }
  return [NSValue valueWithPoint:point];
}

/* What an item's picture is cached under besides kind and size: items
 * that look alike share a key. */
static inline NSString *GWIconCacheToken(NSString *path, BOOL folder)
{
  NSString *extension = [[path pathExtension] lowercaseString];
  /* Bundles carry their own picture, so each is its own key. */
  if ([extension isEqualToString:@"app"]) {
    return path;
  }
  if (!folder) {
    return extension;
  }
  /* So do the root, the home folder and the folders in them, which the
   * system may draw as a disk or a special folder rather than a plain one.
   * Every drawn icon asks, and the home folder is a user database lookup,
   * so it is looked up once: it does not change while the process runs. */
  static NSArray *places;
  if (places == nil) {
    places = [[NSArray alloc] initWithObjects:@"/", NSHomeDirectory(), nil];
  }
  if ([places containsObject:path] ||
      [places containsObject:[path stringByDeletingLastPathComponent]]) {
    return path;
  }
  /* The servers, workgroups and shares of the Network folder wear pictures
   * of their own, which their folders hold (S-NET-111). */
  static NSString *network;
  if (network == nil) {
    network = [[[GWNetworkFolder defaultPath] stringByAppendingString:@"/"] copy];
  }
  if ([path hasPrefix:network]) {
    return path;
  }
  return extension;
}

/* S-VIEW-343: the size of a document whose content needs extent where room
 * is available.  Content that overshoots the room by up to a point is the
 * rounding of a fractional scale factor, not something to scroll to, so it
 * gets the room and the scroller stays hidden.  The scroll view allows the
 * same point before it shows a scroller, so a document one point too big
 * would show none and still not fit (S-VIEW-382). */
static inline CGFloat GWDocumentExtent(CGFloat extent, CGFloat room)
{
  return extent - room <= 1 ? room : extent;
}

/* Whether content of the given extent needs a scroller in room. */
static inline BOOL GWOverflows(CGFloat extent, CGFloat room)
{
  return GWDocumentExtent(extent, room) > room;
}

/* The room a document of the given height and needed width gets in the
 * scroll view around view, below a header of headerHeight.  A scroller takes
 * its thickness only when the document overflows, so a document sized to this
 * never shows a needless scroller of the other direction, and a document
 * that needs the horizontal scroller is not left taller than what remains. */
static inline NSSize GWRoomForDocument(NSView *view, CGFloat height, CGFloat width,
                                       CGFloat headerHeight)
{
  NSScrollView *scroll = [view enclosingScrollView];
  if (scroll == nil) {
    return [view frame].size;
  }
  NSSize frame = [scroll frame].size;
  frame.height -= headerHeight;
  NSBorderType border = [scroll borderType];
  BOOL vertical = GWOverflows(height, [NSScrollView contentSizeForFrameSize:frame
                                                      hasHorizontalScroller:NO
                                                        hasVerticalScroller:NO
                                                                 borderType:border]
                                          .height);
  BOOL horizontal = GWOverflows(width, [NSScrollView contentSizeForFrameSize:frame
                                                       hasHorizontalScroller:NO
                                                         hasVerticalScroller:vertical
                                                                  borderType:border]
                                           .width);
  if (horizontal && !vertical) {
    vertical = GWOverflows(height, [NSScrollView contentSizeForFrameSize:frame
                                                   hasHorizontalScroller:YES
                                                     hasVerticalScroller:NO
                                                              borderType:border]
                                       .height);
  }
  return [NSScrollView contentSizeForFrameSize:frame
                         hasHorizontalScroller:horizontal
                           hasVerticalScroller:vertical
                                    borderType:border];
}
