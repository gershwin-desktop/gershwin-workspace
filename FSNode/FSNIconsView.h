/* FSNIconsView.h
 *  
 * Copyright (C) 2004-2024 Free Software Foundation, Inc.
 *
 * Authors: Enrico Sersale
 *          Riccardo Mottola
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
#import <AppKit/NSView.h>
#import <AppKit/NSTextField.h>
#import "FSNodeRep.h"
#import "FSNFunctions.h"
#import "FSNIconPlacement.h"
#import "FSNSelectionModel.h"
#import "FSNRenameController.h"

@class NSColor;
@class NSFont;
@class FSNode;
@class FSNIcon;
@class FSNIconNameEditor;
@class FSNIcon;
@class FSNIconNameEditor;
@class FSNIconItemData;

#import "FSNIconLoader.h"

/* How an icon view orders its icons - Finder's "Arrange By".  Anything but
 * None lays the icons out in reading order in that sequence and ignores their
 * saved positions; None keeps the icons where they are, which after an
 * arrangement is where it put them. */
typedef NS_ENUM(NSInteger, FSNIconsArrangement) {
  FSNIconsArrangeNone = 0,
  FSNIconsArrangeName,
  FSNIconsArrangeKind,
  FSNIconsArrangeDateModified,
  FSNIconsArrangeDateCreated,
  FSNIconsArrangeSize,
  FSNIconsArrangeLabel
};

/* The smallest and largest name text size Finder offers. */
extern const int FSNMinLabelTextSize;
extern const int FSNMaxLabelTextSize;

@interface FSNIconsView : NSView <NSTextFieldDelegate, FSNDecorationClient,
                                   FSNSelectionModelDelegate, FSNSelectionModelOwner>
{
  FSNode *node;
  NSMutableArray *icons;
  FSNInfoType infoType;
  NSString *extInfoType;

  /* Bumped on every contents change; pending FSNIconLoader items carrying
   * an older generation are dropped. */
  NSInteger generation;

  /* Last-seen filename-extension display mode: defaultsChanged: only needs
   * to relabel icons when it actually changes. */
  GSFilenameExtensionDisplayMode lastDisplayMode;

  NSImage *verticalImage;
  NSImage *horizontalImage;

  FSNSelectionMask selectionMask;
  NSArray *lastSelection;

  FSNIconNameEditor *nameEditor;
  FSNIcon *editIcon;

  int iconSize;
  int labelTextSize;
  NSFont *labelFont;
  NSCellImagePosition iconPosition;

  NSSize gridSize;

  BOOL isDragTarget;
  BOOL forceCopy;
  NSDragOperation negotiatedDragOp;

  /* What clicks, bands and keys do to the selection (FSNSelectionModel). */
  FSNSelectionModel *selectionModel;

  NSColor *backColor;
  NSColor *textColor;
  NSColor *disabledTextColor;
  BOOL transparentSelection;

  // Cached grid cell dimensions (computed once, reused across tile calls + Clean Up)
  NSSize _cachedCellSize;
  CGFloat _cachedGapX;
  BOOL _gridCached;

  // How deep the current layout pass has re-entered itself
  NSUInteger _tileDepth;

  // The visible size the last layout pass was for
  NSSize _tiledVisibleSize;

  NSImage *backgroundImage;  // Background image for spatial views

  FSNodeRep *fsnodeRep;

  id <DesktopApplication> desktopApp;

  // Placement direction for Clean Up virtual grid enumeration
  FSNPlacementDirection _placementDirection;

  // DS_Store free positioning support for Mac interoperability
  NSMutableDictionary *customIconPositions; // filename -> NSValue(NSPoint) iloc top-left CENTER coords
  NSMutableDictionary *autoIconPositions;   // filename -> NSValue the grid put in customIconPositions
  CGFloat dsStoreIconHeight;                // Icon height for coordinate conversion

  // Non-retained reference to the enclosing NSClipView being observed
  // for frame-change notifications.  Used to trigger tile on resize
  // even when NSClipView does not propagate resizeWithOldSuperviewSize.
  NSView *_observedClipView;

  // Content extent (max right/top edge of laid-out icons) reported by
  // -layoutIcons and consumed by -tile to size the document view.
  NSSize _contentExtent;

  FSNIconsArrangement arrangement;
  BOOL snapsToGrid;
  CGFloat gridSpacing;
  BOOL showsItemInfo;
  BOOL showsIconPreview;
  BOOL wrapsLabels;

  // Scroll position asked for by the owner, kept until the user scrolls
  NSPoint _savedScroll;
  BOOL _hasSavedScroll;
  BOOL _applyingScroll;
  // A folder shown anew starts at its selection or top, until the user scrolls
  BOOL _scrollsToStart;
}

/* The text size forced into the range Finder offers (10 to 16 points). */
+ (int)clampedLabelTextSize:(int)size;

/* Arrange By.  Arranging sorts the icons and lays them out in the grid in
 * that order, as Finder does: dates newest first, sizes smallest first with
 * folders ahead, kinds and label names alphabetical (unlabelled first), names
 * A to Z with folders mixed in. */
- (void)setArrangement:(FSNIconsArrangement)value;
- (FSNIconsArrangement)arrangement;

/* Snap to Grid, a switch of its own: while no arrangement is set, icons that
 * have a saved position are drawn at the center of the nearest grid cell,
 * (two icons may share one cell, as in Finder).  The saved
 * positions themselves are left alone. */
- (void)setSnapsToGrid:(BOOL)flag;
- (BOOL)snapsToGrid;

/* Show Item Info: a second line under each name, see -[FSNIcon
 * setShowsItemInfo:]. */
- (void)setShowsItemInfo:(BOOL)flag;
- (BOOL)showsItemInfo;

/* Names too wide for one line on two under the icons, from
 * FSNWrapsIconLabelsDefaultsKey and kept up with it; the grid keeps room
 * for two lines.  Names beside their icons stay on one line. */
- (void)setWrapsLabels:(BOOL)flag;
- (BOOL)wrapsLabels;

/* Gives an icon made after these options were set the view's options; for
 * subclasses that make their icons themselves. */
- (void)applyOptionsToIcon:(FSNIcon *)icon;

/* Show Icon Preview: image files drawn as a thumbnail, on by default. */
- (void)setShowsIconPreview:(BOOL)flag;
- (BOOL)showsIconPreview;

/* Size of one grid cell, which follows icon size, text size and info line,
 * and the space between two columns. */
- (NSSize)gridCellSize;
- (CGFloat)gridColumnGap;

/* The icvp gridSpacing: the distance in points between the starts of two
 * neighbouring cells, in both directions.  0 (the default) keeps the spacing
 * the view computes from the icon and text size.  A spacing smaller than the
 * cell itself cannot overlap icons and leaves the cell as it is. */
- (void)setGridSpacing:(CGFloat)spacing;
- (CGFloat)gridSpacing;

/* The scrolled position as Finder keeps it per folder: points from the left
 * and from the top edge of the content to the corner of the visible part.
 * Setting it before the view has its size or its icons works too: it is
 * applied again by every layout until the user scrolls. */
- (NSPoint)scrollPosition;
- (void)setScrollPosition:(NSPoint)position;

/* Layout policy: position every icon (setFrame:) and set _contentExtent to
 * the laid-out content's max right/top edge.  -tile owns the surrounding
 * mechanics (grid caching, document sizing, per-icon tile, scrolling) and
 * calls this.  One implementation serves every view: subclasses select a
 * policy through -isFlipped, -honorsSavedPositions, the iloc<->view mapping
 * and -gridOriginForLayout, not by overriding this method. */
- (void)layoutIcons;

/* Whether this view honors saved (.DS_Store/fdLocation) icon positions.
 * YES, the default, for the desktop and the icon view of folder windows,
 * Spatial and Browsing alike, as Finder keeps icon positions per folder.  A
 * view that answers NO always auto-grids and reflows to the current width. */
- (BOOL)honorsSavedPositions;

/* Map an icon CENTER in this view's coordinates <-> a DS_Store iloc
 * (top-left) center.  The base view is bottom-left and flips about the
 * reference height; for a flipped (folder window) view both are the identity. */
- (NSPoint)ilocCenterForViewCenter:(NSPoint)center;
- (NSPoint)viewCenterForIlocCenter:(NSPoint)iloc;

/* Grid geometry in this view's own coordinates, flip-aware: rows grow
 * visually downward from gridOriginForLayout regardless of the coordinate
 * model.  Every operation that computes or assigns a grid position (layout,
 * Clean Up, first-free-cell, occupancy) goes through this pair so a layout
 * policy only has to define the coordinate model once. */
- (NSPoint)centerForGridCell:(FSNGridCell)cell
                    cellSize:(NSSize)cellSize
                        gapX:(CGFloat)gapX
                      origin:(NSPoint)gridOrigin;
- (FSNGridCell)gridCellForCenter:(NSPoint)center
                        cellSize:(NSSize)cellSize
                            gapX:(CGFloat)gapX
                          origin:(NSPoint)gridOrigin;

/* Placement direction access (used by Clean Up virtual grid) */
- (void)setPlacementDirection:(FSNPlacementDirection)direction;
- (FSNPlacementDirection)placementDirection;

/* Override point for subclasses to provide a custom grid origin.
 * Default: (X_MARGIN, viewHeight - Y_MARGIN).  The desktop subclass
 * overrides this to account for Dock position and menu bar. */
- (NSPoint)gridOriginForLayout;

/* Visible content width/height for layout, derived from the enclosing scroll
 * view (falls back to the window content view / own bounds).  Used by layout
 * policies to size the grid and canvas. */
- (CGFloat)windowContentWidthForLayout;
- (CGFloat)visibleContentHeightForLayout;

/* Usable content area for the off-screen icon rescue guard.  Base returns the
 * whole visible view; the desktop overrides it to exclude the Dock/menu-bar
 * reserved strips so an icon is never placed behind them. */
- (NSRect)usableContentRect;

/* Cleanup and sort operations (Finder-compatible) */
- (void)cleanupIconPositions;

- (void)sortIcons;

- (void)calculateGridSize;

- (void)tile;

- (void)scrollIconToVisible:(FSNIcon *)icon;

/* The selection model the clicks, bands and keys of this view go through.
 * -syncSelectionModel hands it the icons and the current selection before
 * an event; -applySelectionModelNotifying: selects the icons it chose, and
 * tells the rest of Workspace only when "notify" is YES (not while a band
 * is still being dragged). */
- (FSNSelectionModel *)selectionModel;
- (void)syncSelectionModel;
- (void)applySelectionModelNotifying:(BOOL)notify;

/* An icon passes its presses on here, so the model decides. "dragged" is
 * YES when the press turned into a drag. */
- (void)iconMouseDown:(FSNIcon *)icon event:(NSEvent *)event;
- (void)iconMouseUp:(FSNIcon *)icon dragged:(BOOL)dragged;

/* The selection a rubber band from startPoint to the event's location makes;
 * shared by the folder views and the Desktop, which track the mouse in
 * their own loops. */
- (void)beginSelectionBandWithEvent:(NSEvent *)event;
- (void)updateSelectionBandWithRect:(NSRect)bandRect;
- (void)endSelectionBand;

// DS_Store free positioning support for Mac interoperability
- (void)setCustomIconPositions:(NSDictionary *)positions;
- (NSDictionary *)customIconPositions;
- (NSArray *)icons;

/* The complete live layout: filename -> NSValue(NSPoint iloc) for every icon
 * currently placed in this view (dragged/auto icons come from
 * customIconPositions, restored manual icons from their placementData).  Used
 * to persist the real on-screen layout on window close instead of re-reading
 * a stale .DS_Store that may still carry foreign colliding positions. */
- (NSDictionary *)liveIconPositions;

/* Forget the cells the grid itself handed out (customIconPositions entries
 * nobody has moved since), so that the next layout lays those icons out on
 * the current grid.  For when the view's size changed under them, such as a
 * new screen resolution.  Icons the user placed keep their positions. */
- (void)forgetAutoPlacedPositions;

/* Free-positioning icon repositioning */
- (void)repositionIcon:(FSNIcon *)icon toCenterPoint:(NSPoint)point;

/* Batch reposition — moves many icons at once, tiles once, persists once */
- (void)batchRepositionIcons:(NSArray *)icons toCenterPoints:(NSArray *)points;

/* Remember where files a drop is about to bring in should be placed, so the
   icons land where they were dropped instead of in the next free grid cell.
   Keyed by file name; the files themselves appear later, when the file
   operation has run and the watcher reports them. */
- (void)recordDropPositionsForFiles:(NSArray *)names atPoint:(NSPoint)winPoint;

/* Duplicate the files of icons in this view's folder, each copy placed at
   the view center in points with the same index - an Option-drag let go in
   the icons' own window.  The originals stay where they are. */
- (void)duplicateIcons:(NSArray *)icons toCenterPoints:(NSArray *)points;

/* Whether a window of another application lies under the pointer, which ends
   a free-position icon move the same way one of our own windows does.  AppKit
   cannot tell ([NSApp windows] knows only our own windows, and the X11
   backend answers +windowNumberAtPoint: with a stub), so the application
   overrides this where it can ask the window server; the default is NO, the
   answer that keeps a move alive. */
- (BOOL)foreignWindowIsUnderPointer;

/* Move the rubber band from one rect to the other, redrawing only the pixels
   whose appearance changes.  Repainting the whole band on every mouse move
   means recompositing the desktop background under it, which is far too slow
   to follow the pointer. */
- (void)redrawSelectionBandFrom:(NSRect)oldRect to:(NSRect)newRect;

/* What a click on the view's background does to the selection: drop it,
   unless Shift or Command start a band that extends it.  A right click there does the same before its
   menu opens, so the menu acts on what the user sees selected. */
- (void)selectNothingForBackgroundEvent:(NSEvent *)theEvent;

/* The icon whose image or name is under the point (window coordinates) -
   the part of an icon a click hits - or nil for the background. */
- (FSNIcon *)iconWithNodeAtWindowPoint:(NSPoint)location;

/* YES when every one of the paths is shown by an icon of this view. */
- (BOOL)pathsAreAllOurIcons:(NSArray *)paths;

/* Put icons of this view that were dropped back into it down at the drop
   point (winPoint is in window coordinates), and persist the new positions.
   NO when the drop is not of that kind and has to be treated as a file
   drop. */
- (BOOL)repositionIconsOfPaths:(NSArray *)paths atDropPoint:(NSPoint)winPoint;

/* Smoothly animate the icons from the given pre-move frames to their current
 * frames.  `oldFrames` maps each icon's node name (via -name) to an NSValue
 * wrapping the NSRect it had before the caller moved it.  Call after the
 * repositioning has applied the new frames.  No-op when the map is empty. */
- (void)animateIconsFromOldFrames:(NSDictionary *)oldFrames;

/* Persist the auto-assigned positions of icons just added to an open window
 * (call after -tile).  Honor-gated and empty-safe; a reflowing view no-ops. */
- (void)persistStoredPositionsForIcons:(NSArray *)iconList;

// DS_Store tag colors and comments support
- (void)setTagColorsFromDictionary:(NSDictionary *)tagDict;
- (void)setCommentsFromDictionary:(NSDictionary *)commentsDict;

@end


@interface FSNIconsView (NodeRepContainer)

- (void)showContentsOfNode:(FSNode *)anode;
- (NSDictionary *)readNodeInfo;
- (NSMutableDictionary *)updateNodeInfo:(BOOL)ondisk;
- (void)reloadContents;
- (void)reloadFromNode:(FSNode *)anode;
- (FSNode *)baseNode;
- (FSNode *)shownNode;
- (BOOL)isSingleNode;
- (BOOL)isShowingNode:(FSNode *)anode;
- (BOOL)isShowingPath:(NSString *)path;
- (void)sortTypeChangedAtPath:(NSString *)path;
- (void)nodeContentsWillChange:(NSDictionary *)info;
- (void)nodeContentsDidChange:(NSDictionary *)info;
- (void)watchedPathChanged:(NSDictionary *)info;
/* Selects the items a file operation brought into the folder shown. */
- (void)selectItemsBroughtInBy:(NSDictionary *)opinfo;
- (void)setShowType:(FSNInfoType)type;
- (void)setExtendedShowType:(NSString *)type;
- (FSNInfoType)showType;
- (void)setIconSize:(int)size;
- (int)iconSize;
- (void)setLabelTextSize:(int)size;
- (int)labelTextSize;
- (void)setIconPosition:(NSCellImagePosition)pos;
- (NSCellImagePosition)iconPosition;
- (void)updateIcons;
- (id)repOfSubnode:(FSNode *)anode;
- (id)repOfSubnodePath:(NSString *)apath;
- (id)addRepForSubnode:(FSNode *)anode;
- (id)addRepForSubnodePath:(NSString *)apath;
- (void)removeRepOfSubnode:(FSNode *)anode;
- (void)removeRepOfSubnodePath:(NSString *)apath;
- (void)removeRep:(id)arep;
- (void)unloadFromNode:(FSNode *)anode;
- (void)repSelected:(id)arep;
- (void)unselectOtherReps:(id)arep;
- (void)selectReps:(NSArray *)reps;
- (void)selectRepsOfSubnodes:(NSArray *)nodes;
- (void)selectRepsOfPaths:(NSArray *)paths;
- (void)selectAll;
- (void)selectAll:(id)sender;
- (void)scrollSelectionToVisible;
- (NSArray *)reps;

/* YES while the selection is to be drawn in the inactive style, grey instead of
 * the selection color: the view keeps its selection while another window has
 * the focus (the Desktop, once a folder is open). Never, by default. */
- (BOOL)drawsSelectionInactive;
- (NSArray *)selectedReps;
- (NSArray *)selectedNodes;
- (NSArray *)selectedPaths;

/* One NSDictionary per selected icon, each with @"path" (NSString),
   @"rect" (NSValue-wrapped NSRect, the icon graphic's own on-screen rect -
   -iconBounds, not the label), @"image" (NSImage, the icon's own image at
   device-pixel resolution for this window's scale factor - not a
   lockFocus snapshot of the view, which stayed pixelated once flown at any
   scale factor above 1) and @"rep" (the FSNIcon itself, an NSView).  Used
   to fly the icons to the Trash the way a drag there would look (Workspace
   -moveToTrash), which also hides the rep's view for the duration of the
   flight; an icon whose window cannot be resolved (no window, unusual
   during any normal selection) is left out rather than reported with a
   zero rect. */
- (NSArray *)flightSourcesForSelectedReps;

/* The same sources for an arbitrary set of paths instead of the selection -
   what an external caller that was handed paths (Workspace
   -trashExternalPaths:) needs.  Only items this view is currently showing
   are returned; the rest have nothing on screen to fly from. */
- (NSArray *)flightSourcesForPaths:(NSArray *)paths;

/* The implementation both of the above share: one NSDictionary per rep. */
- (NSArray *)flightSourcesForReps:(NSArray *)reps;

/* Hides (or shows again) one rep's icon for the duration of a
   GWTrashFlight.  The selected item's name is drawn by a single shared
   label kept over whichever icon is selected (-updateNameEditor, editIcon),
   not by the icon's own view, so hiding the icon alone left that label
   sitting at the icon's old position for the whole flight; this hides (or
   restores) the label too, exactly when it is currently showing arep's
   name. */
- (void)setRep:(id)arep hiddenForFlight:(BOOL)hidden;

/* Unconditionally shows the shared name-label editor again, regardless of
   which rep (if any) it is currently positioned for - the safety net a
   GWTrashFlight's completion calls on every view it hid a rep in, since by
   the time it ends the rep's node - and so -setRep:hiddenForFlight:'s own
   way of finding the label - may already be gone. */
- (void)showNameEditor;

- (void)selectionDidChange;

- (void)checkLockedReps;
- (void)setSelectionMask:(FSNSelectionMask)mask;
- (FSNSelectionMask)selectionMask;
- (void)openSelectionInNewViewer:(BOOL)newv;
- (void)restoreLastSelection;
- (void)setLastShownNode:(FSNode *)anode;
- (BOOL)needsDndProxy;
- (BOOL)involvedByFileOperation:(NSDictionary *)opinfo;
- (BOOL)validatePasteOfFilenames:(NSArray *)names
                       wasCut:(BOOL)cut;
- (void)setBackgroundColor:(NSColor *)acolor;
- (NSColor *)backgroundColor;
- (void)setBackgroundImage:(NSImage *)image;
- (NSImage *)backgroundImage;
/* Where the background picture is drawn: its natural size at the top left. */
- (NSRect)backgroundImageRect;
- (void)setTextColor:(NSColor *)acolor;
- (NSColor *)textColor;
- (NSColor *)disabledTextColor;

@end


@interface FSNIconsView (DraggingDestination)

- (NSDragOperation)draggingEntered:(id <NSDraggingInfo>)sender;

- (NSDragOperation)draggingUpdated:(id <NSDraggingInfo>)sender;

- (void)draggingExited:(id <NSDraggingInfo>)sender;

/* What a drop of files from basePath does with the keys held now: Option
   copies, Command links, both make an alias, none moves - or copies, when
   the files cannot leave basePath or would change volume.  The view becomes
   a drag target and remembers the answer for the drop.  A drag between
   Workspace windows offers every operation, so the keys decide; the desktop
   asks the same of its own view. */
- (NSDragOperation)negotiateDropFromPath:(NSString *)basePath;

/* The operation of the drop under way for the keys held now, which may have
   changed since it was negotiated; NSDragOperationNone when the view is not
   a drag target. */
- (NSDragOperation)renegotiateDrop;

/* The file operation the drop of files from source performs, as last
   negotiated: files from the trash are put back. */
- (NSString *)fileOperationForDropFromPath:(NSString *)source;


- (BOOL)prepareForDragOperation:(id <NSDraggingInfo>)sender;

- (BOOL)performDragOperation:(id <NSDraggingInfo>)sender;

- (void)concludeDragOperation:(id <NSDraggingInfo>)sender;

@end


@interface FSNIconsView (IconNameEditing) <FSNRenameHost>

- (void)updateNameEditor;

- (void)setNameEditorForRep:(id)arep;

- (void)stopRepNameEditing;

- (BOOL)canStartRepNameEditing;

/* A press on the name label of the selected icon, which the label passes
 * on so the icon handles it like a press on itself. */
- (void)iconNameEditorMouseDown:(NSEvent *)event;

/* FSNRenameHost: the label of the selected icon becomes the editor. */
- (NSTextField *)nameEditorForRenamingRep:(id)rep;

- (void)controlTextDidChange:(NSNotification *)aNotification;

- (void)controlTextDidEndEditing:(NSNotification *)aNotification;

@end
