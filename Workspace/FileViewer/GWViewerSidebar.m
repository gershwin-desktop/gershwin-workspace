/* GWViewerSidebar.m
 *
 * Copyright (C) 2026 Free Software Foundation, Inc.
 *
 * This file is part of the GNUstep Workspace application
 *
 * This program is free software; you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation; either version 2 of the License, or
 * (at your option) any later version.
 */

#import <AppKit/AppKit.h>
#import "GWViewerSidebar.h"
#import "GWSidebarCell.h"
#import "GWSidebarChanges.h"
#import "GWSidebarPlaces.h"
#import "GWSidebarVolumes.h"
#import "GWViewer.h"
#import "GWViewersManager.h"
#import "FSNFunctions.h"
#import "FSNode.h"
#import "FSNodeRep.h"
#import "FSNSpringLoader.h"
#import "NetworkFSNode.h"
#import "NetworkServiceManager.h"
#import "NetworkServiceItem.h"
#import "NetworkVolumeManager.h"
#import "GWVolumeID.h"
#import "Workspace.h"
#import "GWSearchQuery.h"
#import "GWSmartFolders.h"
#import "GWMenuCommands.h"

#define ROW_HEIGHT 20.0
#define HEADER_HEIGHT 20.0
#define ICON_SIZE 16
/* The blank GNUstep leaves in place of a disclosure triangle on a row
 * that cannot be opened. */
#define BLANK_TRIANGLE_WIDTH 14.0
/* How much farther in than a section title's text a place's icon would
 * start to show: the cell's margin before the icon and the clear edge
 * around the picture inside a 16 point icon. */
#define ICON_VISIBLE_INSET 4.0

/* Sidebar item kinds */
typedef enum {
  GWSidebarItemHeader = 0,
  GWSidebarItemPath,
  GWSidebarItemNetwork,
  GWSidebarItemSearch
} GWSidebarItemKind;

#define EJECT_ICON_SIZE 12.0
#define EJECT_ICON_RIGHT_PADDING 6.0
#define EJECT_ICON_LEFT_PADDING 10.0
/* The disc of the eject button, around its glyph. */
#define EJECT_BUTTON_SIZE 18.0

static BOOL GWSidebarPathIsUnderVolumeRoot(NSString *path)
{
  if (path == nil) return NO;
  NSArray *roots = [Workspace volumeMountRoots];
  for (NSString *root in roots) {
    NSString *prefix = [root stringByAppendingString: @"/"];
    if ([path hasPrefix: prefix] && [path length] > [prefix length]) {
      return YES;
    }
  }
  return NO;
}

/* Outline view that forces a Snow-Leopard-style sidebar background.
   NSOutlineView/NSTableView's setBackgroundColor: isn't reliably honored
   in this GNUstep build, so we override the background paint directly. */
@interface GWSidebarOutlineView : NSOutlineView
{
  NSInteger dragHighlightRow;
  /* The row a drag rests on, which springs its folder open. */
  NSInteger springRow;
  FSNSpringFlash springFlash;
  /* The row whose eject button is under the pointer, or -1. */
  NSInteger ejectHoverRow;
  NSTrackingRectTag hoverTag;
  /* Paths of volumes being ejected right now; their eject glyph becomes a
   * spinner until the eject ends. */
  NSMutableSet *ejectingPaths;
  NSTimer *spinnerTimer;
  CGFloat spinnerAngle;
}
- (BOOL)isEjectingRow:(NSInteger)row;
- (void)drawSpinnerInRect:(NSRect)r;
- (void)ejectStateChanged:(NSNotification *)note;
- (void)spinnerTick:(NSTimer *)timer;
- (NSRect)ejectRectForRow:(NSInteger)row;
- (NSRect)ejectButtonRectForRow:(NSInteger)row;
- (BOOL)rowHasEjectButton:(NSInteger)row;
- (void)drawEjectGlyphInRect:(NSRect)r hovered:(BOOL)hovered;
- (void)setEjectHoverRow:(NSInteger)row;
@end

/* The sidebar items answer isVolume, but their class is declared further
 * down this file, so the call is declared here for the compiler. */
@interface NSObject (GWSidebarVolumeItem)
- (BOOL)isVolume;
@end

@implementation GWSidebarOutlineView

- (id)initWithFrame:(NSRect)frameRect
{
  self = [super initWithFrame: frameRect];
  if (self) {
    dragHighlightRow = -1;
    springRow = -1;
    ejectHoverRow = -1;
    ejectingPaths = [[NSMutableSet alloc] init];
    [[NSNotificationCenter defaultCenter]
      addObserver: self
         selector: @selector(ejectStateChanged:)
             name: GWVolumeEjectStateChangedNotification
           object: nil];
  }
  return self;
}

- (void)dealloc
{
  [[NSNotificationCenter defaultCenter] removeObserver: self];
  [spinnerTimer invalidate];
  RELEASE (ejectingPaths);
  [super dealloc];
}

/* The ejecting volume's path is taken from its row, the same way an eject
 * click finds it. */
- (BOOL)isEjectingRow:(NSInteger)row
{
  id item = [self itemAtRow: row];

  if (![item respondsToSelector: @selector(isVolume)] || ![item isVolume]) {
    return NO;
  }
  return [ejectingPaths containsObject: [item path]];
}

- (void)ejectStateChanged:(NSNotification *)note
{
  NSDictionary *info = [note userInfo];
  NSString *path = [info objectForKey: @"path"];

  if ([[info objectForKey: @"ejecting"] boolValue]) {
    [ejectingPaths addObject: path];
  } else {
    [ejectingPaths removeObject: path];
  }

  if ([ejectingPaths count] > 0 && spinnerTimer == nil) {
    spinnerTimer = [NSTimer scheduledTimerWithTimeInterval: 0.1
                                                    target: self
                                                  selector: @selector(spinnerTick:)
                                                  userInfo: nil
                                                   repeats: YES];
  } else if ([ejectingPaths count] == 0) {
    [spinnerTimer invalidate];
    spinnerTimer = nil;
  }
  [self setNeedsDisplay: YES];
}

- (void)spinnerTick:(NSTimer *)timer
{
  spinnerAngle += 30.0;
  if (spinnerAngle >= 360.0) {
    spinnerAngle -= 360.0;
  }
  [self setNeedsDisplay: YES];
}

- (void)drawSpinnerInRect:(NSRect)r
{
  NSRect box = NSInsetRect(r, 1.0, 1.0);
  NSPoint center = NSMakePoint(NSMidX(box), NSMidY(box));
  CGFloat radius = MIN(NSWidth(box), NSHeight(box)) / 2.0;
  NSBezierPath *arc = [NSBezierPath bezierPath];

  /* An open arc that turns, so it reads as work in progress. */
  [arc appendBezierPathWithArcWithCenter: center
                                  radius: radius
                              startAngle: spinnerAngle
                                endAngle: spinnerAngle + 270.0];
  [arc setLineWidth: 1.5];
  [[NSColor darkGrayColor] set];
  [arc stroke];
}

/* Viewer windows take no mouse moves; the sidebar asks for them while the
 * pointer is over it, to light up the eject button under it. */
- (void)resetHoverTracking
{
  if (hoverTag != 0) {
    [self removeTrackingRect: hoverTag];
    hoverTag = 0;
  }
  if ([self window] != nil) {
    hoverTag = [self addTrackingRect: [self bounds] owner: self userData: NULL
                        assumeInside: NO];
  }
}

- (void)viewWillMoveToWindow:(NSWindow *)newWindow
{
  if (hoverTag != 0) {
    [self removeTrackingRect: hoverTag];
    hoverTag = 0;
  }
  [super viewWillMoveToWindow: newWindow];
}

- (void)viewDidMoveToWindow
{
  [super viewDidMoveToWindow];
  [self resetHoverTracking];
}

- (void)setFrameSize:(NSSize)newSize
{
  [super setFrameSize: newSize];
  [self resetHoverTracking];
}

- (void)mouseEntered:(NSEvent *)event
{
  [[self window] setAcceptsMouseMovedEvents: YES];
}

- (void)mouseExited:(NSEvent *)event
{
  [[self window] setAcceptsMouseMovedEvents: NO];
  [self setEjectHoverRow: -1];
}

- (void)mouseMoved:(NSEvent *)event
{
  NSPoint p = [self convertPoint: [event locationInWindow] fromView: nil];
  NSInteger row = [self rowAtPoint: p];

  if (row >= 0 && [self rowHasEjectButton: row]
      && NSPointInRect(p, [self ejectButtonRectForRow: row])) {
    [self setEjectHoverRow: row];
  } else {
    [self setEjectHoverRow: -1];
  }
}

- (void)setEjectHoverRow:(NSInteger)row
{
  if (row == ejectHoverRow) {
    return;
  }
  if (ejectHoverRow >= 0 && ejectHoverRow < [self numberOfRows]) {
    [self setNeedsDisplayInRect: [self ejectButtonRectForRow: ejectHoverRow]];
  }
  ejectHoverRow = row;
  if (ejectHoverRow >= 0) {
    [self setNeedsDisplayInRect: [self ejectButtonRectForRow: ejectHoverRow]];
  }
}

- (BOOL)rowHasEjectButton:(NSInteger)row
{
  id ds = [self dataSource];

  if (![ds respondsToSelector: @selector(itemAtRowIsVolume:)]) {
    return NO;
  }
  return [[ds performSelector: @selector(itemAtRowIsVolume:)
                   withObject: [NSNumber numberWithInteger: row]] boolValue];
}

- (void)drawBackgroundInClipRect:(NSRect)clipRect
{
  [[NSColor windowBackgroundColor] set];
  NSRectFill(clipRect);
}

- (NSRect)frameOfOutlineCellAtRow:(NSInteger)row
{
  NSRect frame = [super frameOfOutlineCellAtRow: row];
  if (NSIsEmptyRect(frame) == NO) {
    // Shift the disclosure triangle down by 2px so it centers better
    // relative to the NSBrowserCell text positioning.
    frame.origin.y += 2.0;
  }
  return frame;
}

- (NSMenu *)menuForEvent:(NSEvent *)theEvent
{
  NSPoint p = [self convertPoint: [theEvent locationInWindow] fromView: nil];
  NSInteger row = [self rowAtPoint: p];
  if (row < 0) return nil;
  id item = [self itemAtRow: row];
  id ds = [self dataSource];
  if ([ds respondsToSelector: @selector(menuForSidebarItem:)]) {
    return [ds performSelector: @selector(menuForSidebarItem:) withObject: item];
  }
  return nil;
}

- (NSRect)ejectRectForRow:(NSInteger)row
{
  NSRect rowRect = [self rectOfRow: row];
  CGFloat x = NSMaxX(rowRect) - EJECT_ICON_RIGHT_PADDING - EJECT_ICON_SIZE;
  CGFloat y = NSMidY(rowRect) - (EJECT_ICON_SIZE / 2.0);
  return NSMakeRect(x, y, EJECT_ICON_SIZE, EJECT_ICON_SIZE);
}

/* The round button around the glyph, which takes the click and is shown
 * while the pointer is over it. */
- (NSRect)ejectButtonRectForRow:(NSInteger)row
{
  NSRect glyph = [self ejectRectForRow: row];
  CGFloat side = MIN (EJECT_BUTTON_SIZE, NSHeight([self rectOfRow: row]));

  return NSMakeRect(NSMidX(glyph) - side / 2, NSMidY(glyph) - side / 2, side, side);
}

- (void)drawEjectGlyphInRect:(NSRect)button hovered:(BOOL)hovered
{
  /* Clear of the edge of the disc it sits on while hovered. */
  NSRect r = NSInsetRect(button, 1.0, 1.0);
  CGFloat triH = r.size.height * 0.55;
  CGFloat barH = 1.5;
  CGFloat gap = 1.5;
  /* The bar below, the triangle pointing up from it; the sidebar is
   * flipped, its y growing downwards. */
  CGFloat up = [self isFlipped] ? -1.0 : 1.0;
  CGFloat margin = (r.size.height - barH - gap - triH) / 2.0;
  CGFloat barY = [self isFlipped] ? NSMaxY(r) - margin - barH : NSMinY(r) + margin;
  CGFloat triBaseY = [self isFlipped] ? barY - gap : barY + barH + gap;
  CGFloat triTipY = triBaseY + up * triH;
  CGFloat midX = NSMidX(r);
  CGFloat triHalfW = r.size.width / 2.0;

  /* Under the pointer the glyph turns light on a grey disc. */
  if (hovered) {
    CGFloat side = EJECT_BUTTON_SIZE;
    NSRect disc = NSMakeRect(NSMidX(button) - side / 2, NSMidY(button) - side / 2, side, side);

    [[NSColor colorWithCalibratedWhite: 0.45 alpha: 1.0] set];
    [[NSBezierPath bezierPathWithOvalInRect: disc] fill];
    [[NSColor whiteColor] set];
  } else {
    [[NSColor darkGrayColor] set];
  }

  NSBezierPath *tri = [NSBezierPath bezierPath];
  [tri moveToPoint: NSMakePoint(midX - triHalfW, triBaseY)];
  [tri lineToPoint: NSMakePoint(midX + triHalfW, triBaseY)];
  [tri lineToPoint: NSMakePoint(midX, triTipY)];
  [tri closePath];
  [tri fill];

  NSRect bar = NSMakeRect(NSMinX(r), barY, r.size.width, barH);
  NSRectFill(bar);
}

- (void)drawRect:(NSRect)rect
{
  [super drawRect: rect];

  /* Draw drag highlight for the row being hovered */
  if (dragHighlightRow >= 0) {
    NSRange visibleRows = [self rowsInRect: rect];
    if ((NSUInteger)dragHighlightRow >= visibleRows.location
        && (NSUInteger)dragHighlightRow < visibleRows.location + visibleRows.length) {
      NSRect rowRect = [self rectOfRow: dragHighlightRow];
      [[NSColor selectedControlColor] set];
      NSRectFill(rowRect);
      /* Re-draw the cell content on top so text/icons aren't obscured */
      [self drawRow: dragHighlightRow clipRect: rowRect];
    }
  }

  NSRange visible = [self rowsInRect: rect];
  NSUInteger end = visible.location + visible.length;
  NSUInteger i;
  for (i = visible.location; i < end; i++) {
    if ([self rowHasEjectButton: (NSInteger)i]) {
      if ([self isEjectingRow: (NSInteger)i]) {
        [self drawSpinnerInRect: [self ejectRectForRow: (NSInteger)i]];
      } else {
        [self drawEjectGlyphInRect: [self ejectRectForRow: (NSInteger)i]
                           hovered: ((NSInteger)i == ejectHoverRow)];
      }
    }
  }
}

- (void)mouseDown:(NSEvent *)event
{
  NSPoint p = [self convertPoint: [event locationInWindow] fromView: nil];
  NSInteger row = [self rowAtPoint: p];
  id ds = [self dataSource];

  if (row >= 0
      && [ds respondsToSelector: @selector(itemAtRowIsVolume:)]
      && [ds respondsToSelector: @selector(ejectVolumeAtRow:)]) {
    NSNumber *isVol = [ds performSelector: @selector(itemAtRowIsVolume:)
                              withObject: [NSNumber numberWithInteger: row]];
    if ([isVol boolValue]
        && NSPointInRect(p, [self ejectButtonRectForRow: row])) {
      /* A volume already being ejected is not ejected again. */
      if ([self isEjectingRow: row]) {
        return;
      }
      [ds performSelector: @selector(ejectVolumeAtRow:)
              withObject: [NSNumber numberWithInteger: row]];
      return;
    }
  }

  [super mouseDown: event];
}
@end

/* Forward category so the dragging destination methods below can call
   GWSidebarItem methods without compiler warnings. */
@interface NSObject (GWSidebarItemMethods)
- (BOOL)isHeader;
- (GWSidebarItemKind)itemKind;
- (NSString *)path;
- (NSString *)title;
- (NSImage *)icon;
- (BOOL)isVolume;
- (BOOL)isMountedNetworkService;
- (NSArray *)children;
- (id)userInfo;
- (void)setUserInfo:(id)obj;
@end


@interface GWSidebarOutlineView (DraggingDestination) <FSNSpringFlashing>
- (void)showDragHighlightRow:(NSInteger)row;
- (void)setDragHighlightRow:(NSInteger)row;
- (FSNode *)springNodeAtRow:(NSInteger)row;
- (void)leaveSpringRow;
@end

@implementation GWSidebarOutlineView (DraggingDestination)

- (void)showDragHighlightRow:(NSInteger)row
{
  if (dragHighlightRow != row) {
    NSInteger oldRow = dragHighlightRow;
    dragHighlightRow = row;
    if (oldRow >= 0) {
      [self setNeedsDisplayInRect: [self rectOfRow: oldRow]];
    }
    if (row >= 0) {
      [self setNeedsDisplayInRect: [self rectOfRow: row]];
    }
  }
}

- (void)setDragHighlightRow:(NSInteger)row
{
  /* While a row flashes before springing open, the flash owns the
   * highlight; the drag updates in between would undo each step. */
  if (springFlash != FSNSpringFlashIdle)
    return;

  [self showDragHighlightRow: row];
}

/* The folder a row stands for, whether or not the drag could be dropped
 * there: resting on the folder the items come from springs it open all the
 * same.  A network service only has a folder once it is mounted. */
- (FSNode *)springNodeAtRow:(NSInteger)row
{
  id item;
  NSString *path = nil;
  FSNode *node;

  if (row < 0)
    return nil;

  item = [self itemAtRow: row];
  if (item == nil || [item isHeader])
    return nil;

  if ([item itemKind] == GWSidebarItemNetwork) {
    id svc = [item userInfo];

    if (svc && [svc isKindOfClass: [NetworkServiceItem class]]) {
      path = [[NetworkVolumeManager sharedManager] mountPointForService: svc];
    }
  } else {
    path = [item path];
  }

  if ([path length] == 0)
    return nil;

  node = [FSNode nodeWithPath: path];
  return ([node isValid] && [node isDirectory]) ? node : nil;
}

- (void)setSpringHighlightVisible:(BOOL)visible
{
  BOOL lit;

  if (springRow < 0 || springRow >= [self numberOfRows])
    return;

  lit = FSNSpringFlashAdvance(&springFlash, visible, (dragHighlightRow == springRow));

  [self showDragHighlightRow: lit ? springRow : -1];
  [self displayIfNeeded];
}

- (NSDragOperation)draggingEntered:(id <NSDraggingInfo>)sender
{
  NSInteger row = [self rowAtPoint: [self convertPoint: [sender draggingLocation]
                                               fromView: nil]];
  if (row < 0) {
    [self setDragHighlightRow: -1];
    return NSDragOperationNone;
  }

  id item = [self itemAtRow: row];
  if (item == nil || [item isHeader]) {
    [self setDragHighlightRow: -1];
    return NSDragOperationNone;
  }

  NSString *targetPath = nil;
  if ([item itemKind] == GWSidebarItemNetwork) {
    /* Resolve network service to its mount point */
    id svc = [item userInfo];
    if (svc && [svc isKindOfClass: [NetworkServiceItem class]]) {
      targetPath = [[NetworkVolumeManager sharedManager] mountPointForService: svc];
    }
    if (targetPath == nil) {
      [self setDragHighlightRow: -1];
      return NSDragOperationNone;
    }
  } else {
    targetPath = [item path];
  }

  if (targetPath == nil || [targetPath length] == 0) {
    [self setDragHighlightRow: -1];
    return NSDragOperationNone;
  }

  FSNode *targetNode = [FSNode nodeWithPath: targetPath];
  if (targetNode == nil || [targetNode isValid] == NO
      || [targetNode isDirectory] == NO || [targetNode isPackage]) {
    [self setDragHighlightRow: -1];
    return NSDragOperationNone;
  }

  Workspace *gw = [Workspace gworkspace];
  if ([targetNode isSubnodeOfPath: [gw trashPath]]) {
    [self setDragHighlightRow: -1];
    return NSDragOperationNone;
  }

  NSPasteboard *pb = [sender draggingPasteboard];
  NSDragOperation sourceDragMask = [sender draggingSourceOperationMask];
  NSArray *sourcePaths = nil;

  if ([[pb types] containsObject: NSFilenamesPboardType]) {
    sourcePaths = [pb propertyListForType: NSFilenamesPboardType];
  } else if ([[pb types] containsObject: @"GWRemoteFilenamesPboardType"]) {
    if ([targetNode isWritable] == NO) {
      [self setDragHighlightRow: -1];
      return NSDragOperationNone;
    }
    [self setDragHighlightRow: row];
    return NSDragOperationCopy;
  }

  if (sourcePaths == nil || [sourcePaths count] == 0) {
    [self setDragHighlightRow: -1];
    return NSDragOperationNone;
  }

  NSString *fromPath = [[sourcePaths objectAtIndex: 0] stringByDeletingLastPathComponent];

  if ([targetPath isEqual: fromPath]) {
    [self setDragHighlightRow: -1];
    return NSDragOperationNone;
  }
  if ([sourcePaths containsObject: targetPath]) {
    [self setDragHighlightRow: -1];
    return NSDragOperationNone;
  }

  /* Check that target is not a subdirectory of a source path */
  NSString *prePath = targetPath;
  while (1) {
    if ([sourcePaths containsObject: prePath]) {
      [self setDragHighlightRow: -1];
      return NSDragOperationNone;
    }
    if ([prePath isEqual: @"/"]) {
      break;
    }
    prePath = [prePath stringByDeletingLastPathComponent];
  }

  NSDragOperation result = NSDragOperationNone;
  if (sourceDragMask & NSDragOperationMove) {
    if ([[NSFileManager defaultManager] isWritableFileAtPath: fromPath]) {
      result = NSDragOperationMove;
    } else {
      result = NSDragOperationCopy;
    }
  } else if (sourceDragMask & NSDragOperationCopy) {
    result = NSDragOperationCopy;
  } else if (sourceDragMask & NSDragOperationLink) {
    result = NSDragOperationLink;
  }

  if (result != NSDragOperationNone) {
    [self setDragHighlightRow: row];
  } else {
    [self setDragHighlightRow: -1];
  }
  return result;
}

- (NSDragOperation)draggingUpdated:(id <NSDraggingInfo>)sender
{
  NSDragOperation op = [self draggingEntered: sender];
  NSInteger row = [self rowAtPoint: [self convertPoint: [sender draggingLocation]
                                               fromView: nil]];
  FSNode *springNode = [self springNodeAtRow: row];

  if (op != NSDragOperationNone) {
    [self setDragHighlightRow: row];
  } else {
    [self setDragHighlightRow: -1];
  }

  if (springNode != nil) {
    if (row != springRow) {
      springRow = row;
      springFlash = FSNSpringFlashIdle;
    }
    [[FSNSpringLoader sharedLoader]
      pointerRestsOnNode: springNode
                  inView: self
                 flasher: self
            draggedPaths: [FSNSpringLoader draggedPathsOfDraggingInfo: sender]];
  } else {
    [self leaveSpringRow];
  }

  return op;
}

- (void)leaveSpringRow
{
  [[FSNSpringLoader sharedLoader] pointerLeftView: self];
  springRow = -1;
  springFlash = FSNSpringFlashIdle;
}

- (void)draggingExited:(id <NSDraggingInfo>)sender
{
  [self leaveSpringRow];
  [self setDragHighlightRow: -1];
}

- (BOOL)prepareForDragOperation:(id <NSDraggingInfo>)sender
{
  return YES;
}

- (BOOL)performDragOperation:(id <NSDraggingInfo>)sender
{
  return YES;
}

- (void)concludeDragOperation:(id <NSDraggingInfo>)sender
{
  [self leaveSpringRow];
  [self setDragHighlightRow: -1];

  NSInteger row = [self rowAtPoint: [self convertPoint: [sender draggingLocation]
                                               fromView: nil]];
  if (row < 0) {
    return;
  }

  id item = [self itemAtRow: row];
  if (item == nil || [item isHeader]) {
    return;
  }

  NSString *targetPath = nil;
  if ([item itemKind] == GWSidebarItemNetwork) {
    id svc = [item userInfo];
    if (svc && [svc isKindOfClass: [NetworkServiceItem class]]) {
      targetPath = [[NetworkVolumeManager sharedManager] mountPointForService: svc];
    }
    if (targetPath == nil) {
      return;
    }
  } else {
    targetPath = [item path];
  }

  if (targetPath == nil || [targetPath length] == 0) {
    return;
  }

  FSNode *targetNode = [FSNode nodeWithPath: targetPath];
  if (targetNode == nil || [targetNode isValid] == NO
      || [targetNode isDirectory] == NO) {
    return;
  }

  NSPasteboard *pb = [sender draggingPasteboard];
  NSDragOperation sourceDragMask = [sender draggingSourceOperationMask];
  Workspace *gw = [Workspace gworkspace];

  if (FSNConcludeRemoteDrop(gw, pb, targetPath)) {
    return;
  }

  NSArray *sourcePaths = [pb propertyListForType: NSFilenamesPboardType];
  if (sourcePaths == nil || [sourcePaths count] == 0) {
    return;
  }

  NSString *source = [[sourcePaths objectAtIndex: 0] stringByDeletingLastPathComponent];
  NSString *operation = nil;
  NSString *trashPath = [gw trashPath];

  if ([source isEqual: trashPath]) {
    operation = @"WorkspaceRecycleOutOperation";
  } else {
    if (sourceDragMask & NSDragOperationMove) {
      if ([[NSFileManager defaultManager] isWritableFileAtPath: source]) {
        operation = NSWorkspaceMoveOperation;
      } else {
        operation = NSWorkspaceCopyOperation;
      }
    } else if (sourceDragMask & NSDragOperationCopy) {
      operation = NSWorkspaceCopyOperation;
    } else if (sourceDragMask & NSDragOperationLink) {
      operation = FSNLinkDropOperation();
    }
  }

  if (operation == nil) {
    return;
  }

  [gw performFileOperation: FSNDropOperationInfo(operation, sourcePaths, targetPath)];
}

@end


@interface GWSidebarItem : NSObject
{
  NSString *title;
  NSString *path;
  NSImage *icon;
  GWSidebarItemKind kind;
  NSMutableArray *children;
  id userInfo;
  /* isMountedNetworkService's result cache: buildModel allocates a fresh
   * GWSidebarItem on every rebuild, so a per-instance cache is naturally
   * invalidated by the same notifications (volume/network changes) that
   * already trigger rebuildModelPreservingExpansion - no separate
   * invalidation path is needed. */
  BOOL mountedStateValid;
  BOOL mountedState;
}
- (id)initHeaderWithTitle:(NSString *)aTitle;
- (id)initPathItemWithTitle:(NSString *)aTitle path:(NSString *)aPath;
- (id)initNetworkItemWithTitle:(NSString *)aTitle;
- (id)initSearchItemWithTitle:(NSString *)aTitle path:(NSString *)aPath;
- (void)addChild:(GWSidebarItem *)child;
- (NSString *)title;
- (NSString *)path;
- (NSImage *)icon;
- (GWSidebarItemKind)itemKind;
- (NSArray *)children;
- (BOOL)isHeader;
- (id)userInfo;
- (void)setUserInfo:(id)obj;
@end

@implementation GWSidebarItem

- (id)initHeaderWithTitle:(NSString *)aTitle
{
  self = [super init];
  if (self) {
    title = [aTitle copy];
    kind = GWSidebarItemHeader;
    children = [[NSMutableArray alloc] init];
  }
  return self;
}

- (id)initPathItemWithTitle:(NSString *)aTitle path:(NSString *)aPath
{
  self = [super init];
  if (self) {
    title = [aTitle copy];
    path = [aPath copy];
    kind = GWSidebarItemPath;
    children = nil;
  }
  return self;
}

- (id)initNetworkItemWithTitle:(NSString *)aTitle
{
  self = [super init];
  if (self) {
    title = [aTitle copy];
    kind = GWSidebarItemNetwork;
    children = nil;
  }
  return self;
}

- (id)initSearchItemWithTitle:(NSString *)aTitle path:(NSString *)aPath
{
  self = [super init];
  if (self) {
    title = [aTitle copy];
    path = [aPath copy];
    kind = GWSidebarItemSearch;
    children = nil;
  }
  return self;
}

- (void)dealloc
{
  RELEASE (title);
  RELEASE (path);
  RELEASE (icon);
  RELEASE (children);
  RELEASE (userInfo);
  [super dealloc];
}

- (id)userInfo
{
  return userInfo;
}

- (void)setUserInfo:(id)obj
{
  ASSIGN (userInfo, obj);
}

- (void)addChild:(GWSidebarItem *)child
{
  if (children == nil) {
    children = [[NSMutableArray alloc] init];
  }
  [children addObject: child];
}

- (NSString *)title { return title; }
- (NSString *)path { return path; }
- (GWSidebarItemKind)itemKind { return kind; }
- (NSArray *)children { return children; }
- (BOOL)isHeader { return kind == GWSidebarItemHeader; }
- (BOOL)isVolume
{
  return (kind == GWSidebarItemPath)
      && GWSidebarPathIsUnderVolumeRoot(path);
}

- (BOOL)isMountedNetworkService
{
  if (kind != GWSidebarItemNetwork) return NO;
  if (userInfo == nil || ![userInfo isKindOfClass: [NetworkServiceItem class]]) return NO;

  /* itemAtRowIsVolume: calls this once per visible network row on every
   * sidebar draw; without a cache each of those redid a full mount-table
   * lookup.  A fresh GWSidebarItem is allocated on every rebuild, so
   * caching on the instance is automatically invalidated whenever the
   * model actually changes - see the ivar comment above. */
  if (mountedStateValid) {
    return mountedState;
  }

  mountedStateValid = YES;
  mountedState = NO;

  /* First check what NetworkVolumeManager says (its internal dictionary). */
  NetworkVolumeManager *nvm = [NetworkVolumeManager sharedManager];
  NSString *mountPoint = [nvm mountPointForService: userInfo];

  /* If NetworkVolumeManager doesn't know about this mount, the volume may
   * have been mounted externally (e.g. via the sshfs/mount CLI tools
   * directly).  -allMountedPaths already folds those in through the
   * platform's own mount table rather than us re-parsing it a second
   * time here (which was also Linux-only); match by hostname against
   * each candidate's recorded mount source via GWVolumeID, which reads
   * the mount table portably (mntent on Linux, getmntinfo on the BSDs). */
  if (mountPoint == nil) {
    NSString *hostname = [userInfo hostName];
    if (hostname && [hostname length] > 0) {
      for (NSString *candidate in [nvm allMountedPaths]) {
        NSString *source = [GWVolumeID mountSourceForPath: candidate];
        if (source && [source rangeOfString: hostname].location != NSNotFound) {
          mountPoint = candidate;
          break;
        }
      }
    }
  }

  if (mountPoint == nil) return NO;

  NSFileManager *fm = [NSFileManager defaultManager];
  BOOL isDir = NO;
  if (![fm fileExistsAtPath: mountPoint isDirectory: &isDir]) return NO;
  if (!isDir) return NO;

  mountedState = YES;
  return YES;
}

- (NSImage *)icon
{
  if (icon != nil) {
    return icon;
  }

  if (kind == GWSidebarItemPath && path != nil) {
    FSNode *node = [FSNode nodeWithPath: path];
    if (node && [node isValid]) {
      NSImage *ic = [[FSNodeRep sharedInstance] iconOfSize: ICON_SIZE
                                                   forNode: node];
      if (ic) {
        /* Copy the icon so we don't mutate the shared FSNodeRep cache,
         * which would affect desktop icons and other views. */
        ASSIGN (icon, [[ic copy] autorelease]);
        return icon;
      }
    }
    /* Fallback to a generic folder icon */
    NSImage *fallback = [NSImage imageNamed: @"Folder"];
    if (fallback) {
      NSImage *copy = [[fallback copy] autorelease];
      [copy setScalesWhenResized: YES];
      [copy setSize: NSMakeSize(ICON_SIZE, ICON_SIZE)];
      ASSIGN (icon, copy);
    }
    return icon;
  }

  if (kind == GWSidebarItemSearch) {
    NSImage *copy = [[[NSImage imageNamed:@"SmartFolder"] copy] autorelease];

    [copy setScalesWhenResized:YES];
    [copy setSize:NSMakeSize(ICON_SIZE, ICON_SIZE)];
    ASSIGN(icon, copy);
    return icon;
  }

  if (kind == GWSidebarItemNetwork) {
    NSImage *ic = [NSImage imageNamed: @"Network"];
    if (ic == nil) {
      ic = [NSImage imageNamed: @"Computer"];
    }
    if (ic) {
      NSImage *copy = [[ic copy] autorelease];
      [copy setScalesWhenResized: YES];
      [copy setSize: NSMakeSize(ICON_SIZE, ICON_SIZE)];
      ASSIGN (icon, copy);
    }
    return icon;
  }

  return nil;
}

@end


@implementation GWViewerSidebar

- (void)dealloc
{
  /* Volume mount roots are watched by GWDesktopManager's MPointWatcher
     for the desktop's lifetime; the sidebar just listens to the
     broadcast GWFileWatcherFileDidChangeNotification, so there is
     nothing to unregister with fswatcher here. */
  [[NSNotificationCenter defaultCenter] removeObserver: self];
  if (outlineView) {
    [outlineView setDataSource: nil];
    [outlineView setDelegate: nil];
  }
  RELEASE (rootItems);
  RELEASE (collapsedGroupTitles);
  RELEASE (shownPath);
  RELEASE (scrollView);
  [super dealloc];
}

- (void)viewerWillDeallocate
{
  [[NSNotificationCenter defaultCenter] removeObserver: self];
  [NSObject cancelPreviousPerformRequestsWithTarget: self];
  viewer = nil;
}

- (id)initWithFrame:(NSRect)frameRect
          forViewer:(id)vwr
{
  self = [super initWithFrame: frameRect];
  if (self) {
    NSTableColumn *col;

    viewer = vwr;
    rootItems = [[NSMutableArray alloc] init];
    collapsedGroupTitles = [[NSMutableSet alloc] init];

    [self buildModel];

    scrollView = [[NSScrollView alloc] initWithFrame: [self bounds]];
    [scrollView setHasVerticalScroller: NO];
    [scrollView setHasHorizontalScroller: NO];
    [scrollView setBorderType: NSNoBorder];
    [scrollView setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
    [scrollView setBackgroundColor: [NSColor windowBackgroundColor]];
    [scrollView setDrawsBackground: YES];

    outlineView = [[GWSidebarOutlineView alloc] initWithFrame: [[scrollView contentView] bounds]];
    [outlineView setBackgroundColor: [NSColor windowBackgroundColor]];
    [outlineView setHeaderView: nil];
    [outlineView setRowHeight: ROW_HEIGHT];
    /* A place has no triangle, and the blank GNUstep leaves in its stead
     * is wider than the triangle beside a section title: indented back by
     * the difference and the icon's own inset, what shows of the places'
     * icons lines up with the titles' text. */
    [outlineView setIndentationPerLevel:
        [[NSImage imageNamed: @"common_ArrowRightH"] size].width - BLANK_TRIANGLE_WIDTH
        - ICON_VISIBLE_INSET];
    [outlineView setIndentationMarkerFollowsCell: YES];
    [outlineView setAutoresizesOutlineColumn: NO];
    [outlineView setAllowsMultipleSelection: NO];
    [outlineView setAllowsEmptySelection: YES];
    [outlineView setAllowsColumnSelection: NO];
    [outlineView setUsesAlternatingRowBackgroundColors: YES];

    col = [[NSTableColumn alloc] initWithIdentifier: @"item"];
    [col setWidth: frameRect.size.width - 4];
    [col setEditable: NO];
    [outlineView addTableColumn: col];
    [outlineView setOutlineTableColumn: col];
    RELEASE (col);

    [outlineView setDataSource: self];
    [outlineView setDelegate: self];
    [outlineView setTarget: self];
    [outlineView setAction: @selector(itemClicked:)];
    [outlineView registerForDraggedTypes:
        [NSArray arrayWithObjects:
            NSFilenamesPboardType,
            @"GWRemoteFilenamesPboardType",
            nil]];

    [scrollView setDocumentView: outlineView];
    RELEASE (outlineView);

    [self addSubview: scrollView];

    [self expandGroupsRespectingCollapsedSet];

    [self applySidebarWidthIfNeeded];

    /* Volume mount roots are already watched by GWDesktopManager's
       MPointWatcher; just subscribe to the broadcast notification so
       the Volumes section refreshes on real mount/unmount events. */
    {
      [[NSNotificationCenter defaultCenter]
          addObserver: self
             selector: @selector(volumesWatcherNotification:)
                 name: @"GWFileWatcherFileDidChangeNotification"
               object: nil];
      [[NSNotificationCenter defaultCenter]
          addObserver: self
             selector: @selector(fileSystemDidChange:)
                 name: @"GWFileSystemDidChangeNotification"
               object: nil];
      [[NSNotificationCenter defaultCenter] addObserver:self
                                               selector:@selector(rebuildVolumesSection)
                                                   name:FSNVolumeNameDidChangeNotification
                                                 object:nil];
      [[NSNotificationCenter defaultCenter]
          addObserver: self
             selector: @selector(groupDidExpand:)
                 name: NSOutlineViewItemDidExpandNotification
               object: outlineView];
      [[NSNotificationCenter defaultCenter]
          addObserver: self
             selector: @selector(groupDidCollapse:)
                 name: NSOutlineViewItemDidCollapseNotification
               object: outlineView];
      [[NSNotificationCenter defaultCenter]
          addObserver: self
             selector: @selector(networkServicesDidChange:)
                 name: NetworkServicesDidChangeNotification
               object: nil];
      [[NSNotificationCenter defaultCenter] addObserver:self
                                               selector:@selector(smartFoldersDidChange:)
                                                   name:GWSmartFoldersSidebarDidChangeNotification
                                                 object:nil];
    }
  }

  return self;
}

- (void)buildModel
{
  GWSidebarItem *userDomain;
  GWSidebarItem *domain;
  GWSidebarItem *volumesGroup;
  NSString *home;
  NSFileManager *fm;

  [rootItems removeAllObjects];

  fm = [NSFileManager defaultManager];
  home = NSHomeDirectory();

  {
    NSString *headerTitle;
    if ([home hasPrefix: @"/Network/"] || [home isEqualToString: @"/Network"]) {
      headerTitle = NSLocalizedString(@"Network User", @"");
    } else {
      headerTitle = NSLocalizedString(@"Local User", @"");
    }
    userDomain = [[GWSidebarItem alloc] initHeaderWithTitle: headerTitle];
  }

  {
    NSEnumerator *e = [GWSidebarPlacePaths (home) objectEnumerator];
    NSString *path;

    while ((path = [e nextObject]) != nil) {
      /* The folder names are the keys of their localized titles. */
      NSString *title = [path isEqual: home]
                          ? NSUserName ()
                          : NSLocalizedString ([path lastPathComponent], @"");
      GWSidebarItem *it = [[GWSidebarItem alloc] initPathItemWithTitle: title
                                                                  path: path];

      [userDomain addChild: it];
      RELEASE (it);
    }
  }

  [rootItems addObject: userDomain];
  RELEASE (userDomain);

  domain = [[GWSidebarItem alloc] initHeaderWithTitle:
              NSLocalizedString(@"Domains", @"")];

  {
    BOOL isDir = NO;

    if ([fm fileExistsAtPath: @"/Local" isDirectory: &isDir] && isDir) {
      GWSidebarItem *local = [[GWSidebarItem alloc]
          initPathItemWithTitle: NSLocalizedString(@"Local", @"")
                           path: @"/Local"];
      [domain addChild: local];
      RELEASE (local);
    }

    if ([fm fileExistsAtPath: @"/Network" isDirectory: &isDir] && isDir) {
      GWSidebarItem *net = [[GWSidebarItem alloc]
          initPathItemWithTitle: NSLocalizedString(@"Network", @"")
                           path: @"/Network"];
      [domain addChild: net];
      RELEASE (net);
    }

    if ([fm fileExistsAtPath: @"/System" isDirectory: &isDir] && isDir) {
      GWSidebarItem *system = [[GWSidebarItem alloc]
          initPathItemWithTitle: NSLocalizedString(@"System", @"")
                           path: @"/System"];
      [domain addChild: system];
      RELEASE (system);
    }
  }

  /* Only add the Domains section if at least one domain directory exists */
  if ([[domain children] count] > 0) {
    [rootItems addObject: domain];
  }
  RELEASE (domain);

  volumesGroup = [[GWSidebarItem alloc] initHeaderWithTitle:
                    NSLocalizedString(@"Volumes", @"")];
  for (NSString *path in GWSidebarVolumePaths ([Workspace volumeMountRoots],
                                               [[NetworkVolumeManager sharedManager]
                                                 allMountedPaths])) {
    GWSidebarItem *it = [[GWSidebarItem alloc]
        initPathItemWithTitle: [[FSNode nodeWithPath: path] name]
                         path: path];
    [volumesGroup addChild: it];
    RELEASE (it);
  }
  [rootItems addObject: volumesGroup];
  RELEASE (volumesGroup);

  /* Network section: discovered services from mDNS */
  {
    GWSidebarItem *networkGroup = [[GWSidebarItem alloc]
        initHeaderWithTitle: NSLocalizedString(@"Network", @"")];

    /* Collect services from mDNS discovery.  Browsing is started
       automatically in the background by NetworkServiceManager
       (on its own thread with its own run loop) — the sidebar
       never blocks on network I/O.  As services are discovered
       or removed, NetworkServicesDidChangeNotification triggers
       a rebuild, so results appear incrementally.

       Wrap in @try/@catch to guard against any unexpected
       exceptions from NSNetServiceBrowser when the mDNS daemon
       (Avahi/mDNSResponder) is not running.
       See: https://github.com/gershwin-desktop/gershwin-workspace/issues/93 */
    @try {
      NetworkServiceManager *mgr = [NetworkServiceManager sharedManager];
      NSMutableArray *allServices = [NSMutableArray array];
      NSMutableSet *seenIdentifiers = [NSMutableSet set];

      for (NetworkServiceItem *svc in [mgr allServices]) {
        /* Skip services on the local machine itself */
        if ([svc isLocalMachine]) {
          continue;
        }
        NSString *ident = [svc identifier];
        if (![seenIdentifiers containsObject: ident]) {
          [seenIdentifiers addObject: ident];
          [allServices addObject: svc];
        }
      }

      /* Deduplicate display names */
      NSMutableDictionary *nameCounts = [NSMutableDictionary dictionaryWithCapacity:[allServices count]];
      for (NetworkServiceItem *svc in allServices) {
        NSString *baseName = [svc name];
        NSNumber *count = [nameCounts objectForKey: baseName];
        NSString *uniqueName = nil;
        if (!count) {
          [nameCounts setObject: @1 forKey: baseName];
          uniqueName = baseName;
        } else {
          NSUInteger newCount = [count unsignedIntegerValue] + 1;
          [nameCounts setObject: [NSNumber numberWithUnsignedInteger: newCount]
                         forKey: baseName];
          uniqueName = [NSString stringWithFormat: @"%@-%lu",
                                 baseName, (unsigned long)newCount];
        }

        GWSidebarItem *it = [[GWSidebarItem alloc]
            initNetworkItemWithTitle: uniqueName];
        [it setUserInfo: svc];
        [networkGroup addChild: it];
        RELEASE (it);
      }
    } @catch (NSException *exception) {
      NSWarnMLog(@"GWViewerSidebar: Failed to build network section: %@", exception);
    }
    [rootItems addObject: networkGroup];
    RELEASE (networkGroup);
  }

  [self addSearchSection];
}

/* The searches a person runs again and again: the built-in ones, then
   the smart folders they chose to keep here.  A built-in item has no
   path; its userInfo names which one it is. */
- (void)addSearchSection
{
  GWSidebarItem *group =
      [[GWSidebarItem alloc] initHeaderWithTitle:NSLocalizedString(@"Search For", @"")];
  int which;

  for (which = 0; which < GWSearchBuiltInCount; which++) {
    NSString *t = NSLocalizedString([GWSearchQuery titleOfBuiltIn:which], @"");
    GWSidebarItem *it = [[GWSidebarItem alloc] initSearchItemWithTitle:t path:nil];

    [it setUserInfo:[NSNumber numberWithInt:which]];
    [group addChild:it];
    RELEASE(it);
  }

#ifdef HAVE_MDKIT
  /* Without MDKit smart folders can be neither saved nor read. */
  for (NSString *p in [GWSmartFolders sidebarPaths]) {
    NSString *t = [[p lastPathComponent] stringByDeletingPathExtension];
    GWSidebarItem *it = [[GWSidebarItem alloc] initSearchItemWithTitle:t path:p];

    [group addChild:it];
    RELEASE(it);
  }
#endif

  [rootItems addObject:group];
  RELEASE(group);
}

- (void)smartFoldersDidChange:(NSNotification *)notif
{
  [self rebuildModelPreservingExpansion];
}

- (void)reloadData
{
  [outlineView reloadData];
  [self highlightShownPlace];
}

- (void)showFolderAtPath:(NSString *)path
{
  ASSIGN (shownPath, path);
  [self highlightShownPlace];
}

/* Saved searches are not folders: what they find is never the window's
   folder, so only places and disks are matched. */
- (void)highlightShownPlace
{
  NSInteger row;

  for (row = 0; row < [outlineView numberOfRows]; row++) {
    id item = [outlineView itemAtRow: row];

    if ([item isHeader] == NO && [item itemKind] != GWSidebarItemSearch
        && [[item path] isEqual: shownPath]) {
      [outlineView selectRowIndexes: [NSIndexSet indexSetWithIndex: row]
               byExtendingSelection: NO];
      return;
    }
  }
  [outlineView deselectAll: nil];
}

- (void)volumesWatcherNotification:(NSNotification *)notif
{
  NSDictionary *info = (NSDictionary *)[notif object];
  NSString *path = [info objectForKey: @"path"];
  if (path == nil) return;

  /* Rebuild the Volumes section whenever something changes inside
     any mount root directory (e.g. /media, /Volumes).  The file
     watcher reports the exact path that changed (e.g.
     /media/devuan/Asterisk), which is a *child* of the mount root,
     not the root itself.  We therefore check if the changed path
     has any mount root as a prefix. */
  NSArray *roots = [Workspace volumeMountRoots];
  for (NSString *root in roots) {
    NSString *rootSlash = [root stringByAppendingString: @"/"];
    if ([path isEqualToString: root] || [path hasPrefix: rootSlash]) {
      [self rebuildModelPreservingExpansion];
      return;
    }
  }
}

/* Every file operation is announced to every window; most of them copy,
   move or remove files the sidebar never lists. */
- (void)fileSystemDidChange:(NSNotification *)notif
{
  NSMutableArray *shown = [NSMutableArray array];
  NSUInteger i, j;

  for (i = 0; i < [rootItems count]; i++) {
    NSArray *items = [[rootItems objectAtIndex: i] children];

    for (j = 0; j < [items count]; j++) {
      NSString *path = [[items objectAtIndex: j] path];

      if (path != nil) {
        [shown addObject: path];
      }
    }
  }

  if (GWSidebarChangeAffects ([notif object], shown, [Workspace volumeMountRoots])) {
    [self rebuildModelPreservingExpansion];
  }
}

- (void)networkServicesDidChange:(NSNotification *)notif
{
  [self rebuildModelPreservingExpansion];
}

- (void)rebuildVolumesSection
{
  [self rebuildModelPreservingExpansion];
}

- (void)rebuildModelPreservingExpansion
{
  [self buildModel];
  [outlineView reloadData];
  [self expandGroupsRespectingCollapsedSet];
  [self applySidebarWidthIfNeeded];
  [self highlightShownPlace];
}

- (void)expandGroupsRespectingCollapsedSet
{
  NSUInteger i;
  for (i = 0; i < [rootItems count]; i++) {
    GWSidebarItem *group = [rootItems objectAtIndex: i];
    NSString *t = [group title];
    if (t && [collapsedGroupTitles containsObject: t]) {
      continue;
    }
    [outlineView expandItem: group];
  }
}

- (void)groupDidCollapse:(NSNotification *)notif
{
  id item = [[notif userInfo] objectForKey: @"NSObject"];
  if ([item respondsToSelector: @selector(isHeader)] && [item isHeader]) {
    NSString *t = [item title];
    if (t) [collapsedGroupTitles addObject: t];
  }
}

- (void)groupDidExpand:(NSNotification *)notif
{
  id item = [[notif userInfo] objectForKey: @"NSObject"];
  if ([item respondsToSelector: @selector(isHeader)] && [item isHeader]) {
    NSString *t = [item title];
    if (t) [collapsedGroupTitles removeObject: t];
  }
}

- (NSMenu *)menuForSidebarItem:(id)item
{
  if (item == nil) {
    return nil;
  }

  NSString *ejectPath = nil;

  if ([item respondsToSelector: @selector(isVolume)] && [item isVolume]) {
    ejectPath = [item path];
  } else if ([item respondsToSelector: @selector(isMountedNetworkService)]
             && [item isMountedNetworkService]) {
    id svc = [item userInfo];
    if (svc && [svc isKindOfClass: [NetworkServiceItem class]]) {
      ejectPath = [[NetworkVolumeManager sharedManager] mountPointForService: svc];
    }
  }

  if ([item itemKind] == GWSidebarItemSearch && [item path] != nil) {
    NSMenu *menu = [[[NSMenu alloc] initWithTitle:@""] autorelease];
    NSMenuItem *remove =
        [[[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"Remove from Sidebar", @"")
                                    action:@selector(removeSmartFolderMenuAction:)
                             keyEquivalent:@""] autorelease];

    [remove setTarget:self];
    [remove setRepresentedObject:[item path]];
    [menu addItem:remove];
    return menu;
  }

  if (ejectPath == nil) {
    return nil;
  }

  NSMenu *menu = [[[NSMenu alloc] initWithTitle: @""] autorelease];
  NSMenuItem *eject = [[[NSMenuItem alloc]
      initWithTitle: NSLocalizedString(@"Eject", @"")
             action: @selector(ejectVolumeMenuAction:)
      keyEquivalent: @""] autorelease];
  [eject setTarget: self];
  [eject setRepresentedObject: ejectPath];
  [menu addItem: eject];
  return menu;
}

- (void)removeSmartFolderMenuAction:(id)sender
{
  /* Only the sidebar entry goes; the file stays where it was saved. */
  [GWSmartFolders setPath:[sender representedObject] shownInSidebar:NO];
}

- (void)ejectVolumeMenuAction:(id)sender
{
  NSString *path = [sender representedObject];
  [self ejectPath: path];
}

- (NSNumber *)itemAtRowIsVolume:(NSNumber *)rowNum
{
  NSInteger row = [rowNum integerValue];
  if (row < 0) return [NSNumber numberWithBool: NO];
  id item = [outlineView itemAtRow: row];
  BOOL v = (item
            && [item respondsToSelector: @selector(isVolume)]
            && [item isVolume]);
  if (!v) {
    v = (item
         && [item respondsToSelector: @selector(isMountedNetworkService)]
         && [item isMountedNetworkService]);
  }
  return [NSNumber numberWithBool: v];
}

- (void)ejectVolumeAtRow:(NSNumber *)rowNum
{
  NSInteger row = [rowNum integerValue];
  if (row < 0) return;
  id item = [outlineView itemAtRow: row];
  if (item == nil) return;

  if ([item respondsToSelector: @selector(isVolume)] && [item isVolume]) {
    [self ejectPath: [item path]];
  } else if ([item respondsToSelector: @selector(isMountedNetworkService)]
             && [item isMountedNetworkService]) {
    id svc = [item userInfo];
    if (svc && [svc isKindOfClass: [NetworkServiceItem class]]) {
      [[NetworkVolumeManager sharedManager] unmountService: svc];
    }
  }
}

- (void)ejectPath:(NSString *)path
{
  if ([path length] == 0) return;

  /* Check if this is a network mount point */
  NSSet *netPaths = [[NetworkVolumeManager sharedManager] allMountedPaths];
  if ([netPaths containsObject: path]) {
    [[NetworkVolumeManager sharedManager] unmountPath: path];
    return;
  }

  /* Regular volume (disk image, USB, etc.) */
  Workspace *gw = [Workspace gworkspace];
  if (gw && [gw respondsToSelector: @selector(unmountVolumeAtPath:)]) {
    [gw unmountVolumeAtPath: path];
  }
}

- (CGFloat)requiredSidebarWidth
{
  CGFloat fixedOverhead = 19.0
      + ICON_SIZE
      + 5.0
      + EJECT_ICON_LEFT_PADDING
      + EJECT_ICON_SIZE
      + EJECT_ICON_RIGHT_PADDING
      + 8.0;
  CGFloat headerOverhead = 19.0 + 8.0;

  NSFont *itemFont = [NSFont systemFontOfSize: 11];
  NSFont *headerFont = [NSFont boldSystemFontOfSize: 11];
  NSDictionary *itemAttrs = [NSDictionary dictionaryWithObject: itemFont
                                                        forKey: NSFontAttributeName];
  NSDictionary *headerAttrs = [NSDictionary dictionaryWithObject: headerFont
                                                          forKey: NSFontAttributeName];

  CGFloat maxW = 0.0;
  NSUInteger gi, ci;
  for (gi = 0; gi < [rootItems count]; gi++) {
    GWSidebarItem *group = [rootItems objectAtIndex: gi];
    NSString *headerText = [[group title] uppercaseString];
    if (headerText) {
      CGFloat w = headerOverhead
          + ceil([headerText sizeWithAttributes: headerAttrs].width);
      if (w > maxW) maxW = w;
    }
    NSArray *kids = [group children];
    for (ci = 0; ci < [kids count]; ci++) {
      GWSidebarItem *child = [kids objectAtIndex: ci];
      NSString *t = [child title];
      if (t == nil) continue;
      CGFloat w = ceil([t sizeWithAttributes: itemAttrs].width);
      w += fixedOverhead;
      if (w > maxW) maxW = w;
    }
  }

  /* Add the scrollbar/bezel slack so content isn't clipped. */
  return maxW + 12.0;
}

- (void)applySidebarWidthIfNeeded
{
  if (viewer == nil
      || ![viewer respondsToSelector: @selector(setSidebarWidth:)]
      || ![viewer respondsToSelector: @selector(defaultSidebarWidth)]) {
    return;
  }
  CGFloat defaultW = [(id)viewer defaultSidebarWidth];
  CGFloat needed = [self requiredSidebarWidth];
  CGFloat target = (needed > defaultW) ? needed : defaultW;
  [(id)viewer setSidebarWidth: target];
}

- (void)itemClicked:(id)sender
{
  NSInteger row = [outlineView clickedRow];
  if (row < 0) {
    row = [outlineView selectedRow];
  }
  if (row < 0) {
    return;
  }

  id item = [outlineView itemAtRow: row];
  if (item == nil || [item isHeader]) {
    /* The table selects the row it was clicked on without asking the
       delegate, so the highlight goes back to the place shown. */
    [self highlightShownPlace];
    return;
  }

  [self openItem: item];
}

- (void)openItem:(GWSidebarItem *)item
{
  FSNode *target = nil;

  if ([item itemKind] == GWSidebarItemSearch) {
    [self openSearchItem:item];
    return;
  }

  if ([item itemKind] == GWSidebarItemNetwork) {
    id svc = [item userInfo];
    if (svc && [svc isKindOfClass: [NetworkServiceItem class]]) {
      NetworkFSNode *netNode = [NetworkFSNode nodeWithServiceItem: svc];
      NSString *mountPoint = [netNode openNetworkService];
      if (mountPoint) {
        target = [FSNode nodeWithPath: mountPoint];
        if (target == nil || [target isValid] == NO) {
          return;
        }
        /* Mount succeeded — navigate in-place.  Defer slightly so any
           mount-side notifications (GWFileSystemDidChangeNotification
           etc.) settle before the view is rebuilt, preventing the
           viewer window from closing. */
        if (viewer && [viewer respondsToSelector: @selector(openNodeInPlace:)]) {
          [self performSelector: @selector(performOpenNodeInPlace:)
                     withObject: target
                     afterDelay: 0.05];
        }
        return;
      } else {
        NSBeep ();
        return;
      }
    } else {
      target = [NetworkFSNode networkRootNode];
    }
  } else if ([item itemKind] == GWSidebarItemPath) {
    NSString *p = [item path];
    if (p == nil || [p length] == 0) {
      return;
    }

    /* Option on a place leads where Option on its Go menu item does. */
    if ([[NSApp currentEvent] modifierFlags] & NSAlternateKeyMask) {
      NSString *counterpart = GWCounterpartOfPath(p);
      if (counterpart != nil) {
        p = counterpart;
      }
    }

    NSFileManager *fm = [NSFileManager defaultManager];
    BOOL isDir = NO;
    if ([fm fileExistsAtPath: p isDirectory: &isDir] == NO || isDir == NO) {
      NSBeep ();
      return;
    }

    target = [FSNode nodeWithPath: p];
    if (target == nil || [target isValid] == NO) {
      return;
    }
  }

  if (target == nil) {
    return;
  }

  /* Navigate the current viewer in place rather than opening a new
     window. */
  if (viewer && [viewer respondsToSelector: @selector(openNodeInPlace:)]) {
    [(id)viewer openNodeInPlace: target];
    return;
  }

  /* Fallback: hand off to the viewers manager */
  GWViewersManager *manager = [GWViewersManager viewersManager];
  [manager viewerForNode: target
                showType: GWViewTypeBrowser
           showSelection: NO
                forceNew: NO
                 withKey: nil];
}

/* A search shows its results in this window, like a folder picked in
   the sidebar does. */
- (void)openSearchItem:(GWSidebarItem *)item
{
  if (viewer == nil || ![viewer isKindOfClass:[GWViewer class]]) {
    return;
  }
  if ([item path] == nil) {
    [(GWViewer *)viewer showBuiltInSearch:[[item userInfo] intValue]];
  }
  else {
    [(GWViewer *)viewer showSmartFolderAtPath:[item path]];
  }
}

/**
 * Deferred in-place navigation, called via performSelector:afterDelay:
 * so mount notifications settle before the view is rebuilt.
 * Checks that the viewer is still valid — mount-side handlers may have
 * invalidated it in the meantime.
 */
- (void)performOpenNodeInPlace:(FSNode *)target
{
  if (viewer == nil) return;
  if ([viewer respondsToSelector: @selector(invalidated)]
      && [viewer invalidated]) return;
  if ([viewer respondsToSelector: @selector(openNodeInPlace:)]) {
    [(id)viewer openNodeInPlace: target];
  }
}

/* ---------------- NSOutlineView data source ---------------- */

- (NSInteger)outlineView:(NSOutlineView *)ov
  numberOfChildrenOfItem:(id)item
{
  if (item == nil) {
    return [rootItems count];
  }
  return [[item children] count];
}

- (BOOL)outlineView:(NSOutlineView *)ov
   isItemExpandable:(id)item
{
  if (item == nil) {
    return YES;
  }
  return [item isHeader];
}

- (id)outlineView:(NSOutlineView *)ov
            child:(NSInteger)index
           ofItem:(id)item
{
  if (item == nil) {
    return [rootItems objectAtIndex: index];
  }
  return [[item children] objectAtIndex: index];
}

- (id)outlineView:(NSOutlineView *)ov
objectValueForTableColumn:(NSTableColumn *)tableColumn
           byItem:(id)item
{
  if (item == nil) {
    return @"";
  }
  return [item title];
}

/* ---------------- NSOutlineView delegate ---------------- */

- (BOOL)outlineView:(NSOutlineView *)ov
        shouldSelectItem:(id)item
{
  if (item == nil) {
    return NO;
  }
  return ([item isHeader] == NO);
}

- (NSCell *)outlineView:(NSOutlineView *)ov
 dataCellForTableColumn:(NSTableColumn *)tableColumn
                   item:(id)item
{
  return [[[GWSidebarCell alloc] initAsHeader: (item != nil && [item isHeader])] autorelease];
}

- (void)outlineView:(NSOutlineView *)ov
    willDisplayCell:(id)cell
     forTableColumn:(NSTableColumn *)tableColumn
               item:(id)item
{
  if (item == nil) {
    return;
  }

  [cell takeTextColorForHeader: [item isHeader]
                       selected: [ov isRowSelected: [ov rowForItem: item]]
                         inView: ov];
  if ([item isHeader]) {
    [cell setStringValue: [[item title] uppercaseString]];
    return;
  }
  [cell setStringValue: [item title]];
  [cell setImage: [item icon]];
}

- (CGFloat)outlineView:(NSOutlineView *)ov
   heightOfRowByItem:(id)item
{
  if (item != nil && [item isHeader]) {
    return HEADER_HEIGHT;
  }
  return ROW_HEIGHT;
}

@end
