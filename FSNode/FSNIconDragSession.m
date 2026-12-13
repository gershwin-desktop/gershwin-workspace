/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-or-later
 */

#import <GNUstepGUI/GSDisplayServer.h>

#import "FSNIconDragSession.h"
#import "FSNSpringLoader.h"
#import "FSNIcon.h"
#import "FSNode.h"
#import "FSNFunctions.h"

/* The stacking order costs a round trip to the X server, and motion arrives
 * far faster than windows are raised or opened. */
static const NSTimeInterval FSNWindowOrderLifetime = 0.25;

static NSInteger FSNIconDragSequence = 0;



@interface FSNIconDragSession (Private)
- (void)showOverlayAtScreenPoint:(NSPoint)p;
- (void)hideOverlay;
- (void)setIconsHidden:(BOOL)hidden;
- (NSView *)dropViewInWindow:(NSWindow *)window atPoint:(NSPoint)point;
- (void)leaveTarget;
@end


/* The pointer with a badge at its foot saying what a drop there does:
 * a plus for a copy, a bent arrow for a link.  A move shows the bare
 * pointer.  The stock drag cursors are the badge alone, and the user loses
 * the tip of the pointer just when aiming at a target matters most. */
static NSCursor *FSNDragCursorNamed(NSString *name)
{
  NSBundle *bundle = [NSBundle bundleForClass: [FSNIconDragSession class]];
  NSImage *picture = AUTORELEASE ([[NSImage alloc]
    initWithContentsOfFile: [bundle pathForImageResource: name]]);

  /* The hot spot is the pointer's tip, counted from the top left.  The
   * cursor is returned retained: each is made once and kept. */
  return [[NSCursor alloc] initWithImage: picture hotSpot: NSMakePoint(1, 1)];
}

static NSCursor *FSNCursorForDragOperation(NSDragOperation operation)
{
  static NSCursor *copyCursor = nil;
  static NSCursor *linkCursor = nil;

  /* The checks run in the order a drop picks its operation: a view that
   * allows several does what the held keys ask for first. */
  if (operation & NSDragOperationMove)
    {
      return [NSCursor arrowCursor];
    }
  if (operation & NSDragOperationCopy)
    {
      if (copyCursor == nil)
        {
          copyCursor = FSNDragCursorNamed(@"DragCopyCursor");
        }
      return copyCursor;
    }
  if (operation & NSDragOperationLink)
    {
      if (linkCursor == nil)
        {
          linkCursor = FSNDragCursorNamed(@"DragLinkCursor");
        }
      return linkCursor;
    }
  return [NSCursor arrowCursor];
}

/* What FSNDrawIconsInPicture needs to draw the icons where they stand. */
typedef struct
{
  NSArray *icons;
  NSView *container;
  NSRect covered;
} FSNIconsPicture;

/* Draws the icons' drag look, in points, as they stand within the rect
 * they cover. */
static void FSNDrawIconsInPicture(void *info)
{
  FSNIconsPicture *p = info;
  NSUInteger i;

  for (i = 0; i < [p->icons count]; i++)
    {
      FSNIcon *icon = [p->icons objectAtIndex: i];
      NSRect r = [icon frame];
      CGFloat bottom = [p->container isFlipped]
        ? NSMaxY(p->covered) - NSMaxY(r) : r.origin.y - p->covered.origin.y;
      NSAffineTransform *move = [NSAffineTransform transform];

      [NSGraphicsContext saveGraphicsState];
      [move translateXBy: r.origin.x - p->covered.origin.x yBy: bottom];
      [move concat];
      [icon drawDragLook];
      [NSGraphicsContext restoreGraphicsState];
    }
}

NSImage *FSNDragImageOfIcons(NSArray *icons, NSRect *group)
{
  NSView *container = [[icons objectAtIndex: 0] superview];
  NSRect covered = NSZeroRect;
  NSImage *picture;
  NSUInteger i;

  /* In the icons' own view, whose units are points: window coordinates are
   * device pixels, which differ from points at a scale factor other than 1,
   * and the picture would come out that much too big. */
  for (i = 0; i < [icons count]; i++)
    {
      NSRect r = [[icons objectAtIndex: i] frame];

      covered = (i == 0) ? r : NSUnionRect(covered, r);
    }
  if (group != NULL)
    {
      *group = covered;
    }

  /* The overlay is not opaque: under a compositor it shows the icons' soft
   * edges as they are, drawn at the window's own pixel density; a picture
   * in points blown up to it would show its round edges as stairs. */
  if (FSNCompositingManagerRunning())
    {
      FSNIconsPicture p = { icons, container, covered };

      return FSNDeviceImage(covered.size, [[container window] userSpaceScaleFactor],
                            FSNDrawIconsInPicture, &p);
    }

  /* Without a compositor the window is cut to a shape. */
  picture = AUTORELEASE ([[NSImage alloc] initWithSize: covered.size]);
  [picture setBackgroundColor: [NSColor clearColor]];

  /* Each icon's own picture is transparent around it: caching the view
   * would bring the window background along. */
  [picture lockFocus];
  for (i = 0; i < [icons count]; i++)
    {
      FSNIcon *icon = [icons objectAtIndex: i];
      NSRect r = [icon frame];
      CGFloat bottom = [container isFlipped]
        ? NSMaxY(covered) - NSMaxY(r) : r.origin.y - covered.origin.y;

      [[icon dragLookImage] drawAtPoint: NSMakePoint(r.origin.x - covered.origin.x, bottom)
                               fromRect: NSZeroRect
                              operation: NSCompositeSourceOver
                               fraction: 1.0];
    }
  [picture unlockFocus];

  return FSNShapeableImage(picture, [[container window] userSpaceScaleFactor]);
}


@implementation FSNIconDragSession

- (id)initWithIcons:(NSArray *)draggedIcons
             source:(id)sourceIcon
           inWindow:(NSWindow *)window
          grabPoint:(NSPoint)grabPoint
{
  self = [super init];

  if (self)
    {
      NSMutableArray *p = [NSMutableArray arrayWithCapacity: [draggedIcons count]];
      NSRect group = NSZeroRect;
      NSUInteger i;

      /* Taken now, while the pointer and the icons are where the gesture
       * began: by the time the icons leave their view, the last position
       * they were drawn at can be a frame behind the pointer. */
      for (i = 0; i < [draggedIcons count]; i++)
        {
          NSView *icon = [draggedIcons objectAtIndex: i];
          NSRect r = [icon convertRect: [icon bounds] toView: nil];

          group = (i == 0) ? r : NSUnionRect(group, r);
        }
      grabOffset = NSMakePoint(grabPoint.x - group.origin.x,
                               grabPoint.y - group.origin.y);

      ASSIGN (icons, draggedIcons);
      ASSIGN (source, sourceIcon);
      ASSIGN (sourceWindow, window);

      for (i = 0; i < [draggedIcons count]; i++)
        [p addObject: [[[draggedIcons objectAtIndex: i] node] path]];
      ASSIGN (paths, p);

      sequence = ++FSNIconDragSequence;

      /* A press into a window behind others leaves the window there until
       * the release (see FSNIcon -shouldDelayWindowOrderingForEvent:).  Now
       * that the press is a drag, the window stays behind for good: raised,
       * it would cover the window in front the icons are dragged to.  The
       * drag that leaves the application goes through NSWindow's
       * -dragImage:..., which asks for this itself, but this one does not. */
      [NSApp preventWindowOrdering];
    }

  return self;
}

- (void)dealloc
{
  /* No dragging messages from here: the views would be handed an object
   * that is going away. */
  RELEASE (targetView);
  RELEASE (targetWindow);
  RELEASE (shownCursor);
  [overlay close];
  RELEASE (overlay);
  RELEASE (image);
  RELEASE (windowOrder);
  RELEASE (paths);
  RELEASE (icons);
  RELEASE (source);
  RELEASE (sourceWindow);
  RELEASE (pboard);
  [super dealloc];
}

- (NSArray *)paths
{
  return paths;
}

- (NSWindow *)windowAtScreenPoint:(NSPoint)p
{
  NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
  NSUInteger i;

  if (windowOrder == nil || (now - windowOrderTime) >= FSNWindowOrderLifetime)
    {
      ASSIGN (windowOrder, [NSApp orderedWindows]);
      windowOrderTime = now;
    }

  for (i = 0; i < [windowOrder count]; i++)
    {
      NSWindow *w = [windowOrder objectAtIndex: i];

      if (w == overlay || [w isVisible] == NO || [w isMiniaturized])
        continue;
      if (NSPointInRect(p, [w frame]))
        return w;
    }

  return nil;
}

- (BOOL)isAway
{
  return away;
}

- (void)followPointerAtScreenPoint:(NSPoint)p
{
  if (image == nil)
    ASSIGN (image, FSNDragImageOfIcons(icons, NULL));

  [self showOverlayAtScreenPoint: p];
}

- (void)dragAwayOverWindow:(NSWindow *)window atScreenPoint:(NSPoint)p
{
  NSView *view = nil;

  if (pboard == nil)
    {
      /* The views underneath read the dragged files from the drag
       * pasteboard, as they do for any drag. */
      ASSIGN (pboard, [NSPasteboard pasteboardWithName: NSDragPboard]);
      [pboard declareTypes: [NSArray arrayWithObject: NSFilenamesPboardType]
                     owner: nil];
      [pboard setPropertyList: paths forType: NSFilenamesPboardType];
    }
  away = YES;

  [self followPointerAtScreenPoint: p];

  if (window != targetWindow)
    {
      [self leaveTarget];
      ASSIGN (targetWindow, window);
    }

  if (targetWindow == nil)
    {
      [self showOperation: NSDragOperationNone];
      return;
    }

  location = [targetWindow convertScreenToBase: p];
  view = [self dropViewInWindow: targetWindow atPoint: location];

  if (view != targetView)
    {
      if (targetView != nil)
        [targetView draggingExited: self];
      ASSIGN (targetView, view);
      targetOperation = (view != nil) ? [view draggingEntered: self]
                                      : NSDragOperationNone;
    }
  else if (view != nil)
    {
      targetOperation = [view draggingUpdated: self];
    }
  [self showOperation: targetOperation];

  [[FSNSpringLoader sharedLoader] dragIsOverWindow: targetWindow];
}

- (void)dragAwayRests
{
  if (targetView != nil)
    targetOperation = [targetView draggingUpdated: self];
  [self showOperation: targetOperation];
  if (targetWindow != nil)
    [[FSNSpringLoader sharedLoader] dragIsOverWindow: targetWindow];
}

- (void)returnToSource
{
  if (away == NO)
    return;

  [self leaveTarget];
  away = NO;
}

- (void)finish
{
  [self leaveTarget];
  [self hideOverlay];
  [self showOperation: NSDragOperationMove];
  away = NO;
}

- (void)hideIcons
{
  carried = YES;
  [self setIconsHidden: YES];
}

- (void)showIcons
{
  carried = NO;
  [self setIconsHidden: NO];
}

- (void)showOperation:(NSDragOperation)operation
{
  NSCursor *cursor = FSNCursorForDragOperation(operation);

  if (cursor != shownCursor)
    {
      ASSIGN (shownCursor, cursor);
      [cursor set];
      if (carried)
        {
          [self setIconsHidden: (cursor == [NSCursor arrowCursor])];
        }
    }
}

- (BOOL)dropAtScreenPoint:(NSPoint)p
{
  BOOL accepted = NO;
  NSView *view = RETAIN (targetView);
  NSDragOperation op = targetOperation;

  /* The image goes before the views are told: the drop may run a
   * confirmation panel, and the image must not float over it. */
  [self hideOverlay];
  [self showOperation: NSDragOperationMove];

  if (targetWindow != nil)
    location = [targetWindow convertScreenToBase: p];

  /* A window the items are dropped into is where the user put them, and the
   * loader must know before a confirmation panel can run.  Letting go where
   * nothing takes the drop - a title bar, a window's edge - puts nothing
   * anywhere, so whatever sprang open closes as after any cancelled drag. */
  if (targetWindow != nil && view != nil && op != NSDragOperationNone)
    [[FSNSpringLoader sharedLoader] dragDroppedInWindow: targetWindow];
  else
    [[FSNSpringLoader sharedLoader] dragEnded];

  if (view != nil && op != NSDragOperationNone
      && [view prepareForDragOperation: self]
      && [view performDragOperation: self])
    {
      [view concludeDragOperation: self];
      accepted = YES;
    }
  else if (view != nil)
    {
      [view draggingExited: self];
    }

  RELEASE (view);
  DESTROY (targetView);
  DESTROY (targetWindow);
  away = NO;

  return accepted;
}


/* NSDraggingInfo */

- (NSWindow *)draggingDestinationWindow
{
  return targetWindow;
}

- (NSPoint)draggingLocation
{
  return location;
}

- (NSPasteboard *)draggingPasteboard
{
  return pboard;
}

- (NSInteger)draggingSequenceNumber
{
  return sequence;
}

- (id)draggingSource
{
  return source;
}

- (NSDragOperation)draggingSourceOperationMask
{
  return NSDragOperationEvery;
}

- (NSImage *)draggedImage
{
  return image;
}

- (NSPoint)draggedImageLocation
{
  if (targetWindow == nil || overlay == nil)
    return NSZeroPoint;

  return [targetWindow convertScreenToBase: [overlay frame].origin];
}

- (void)slideDraggedImageTo:(NSPoint)screenPoint
{
}

- (NSArray *)namesOfPromisedFilesDroppedAtDestination:(NSURL *)dropDestination
{
  return nil;
}

@end


@implementation FSNIconDragSession (Private)

- (void)showOverlayAtScreenPoint:(NSPoint)p
{
  NSPoint origin = NSMakePoint(p.x - grabOffset.x, p.y - grabOffset.y);

  if (overlay == nil)
    {
      NSImageView *view;
      NSRect frame = NSMakeRect(origin.x, origin.y,
                                [image size].width, [image size].height);

      /* Made the way GNUstep makes its own drag window: drawn straight to
       * the screen and shaped before it first shows.  Shown unshaped even
       * once, it went on showing, around the icons, whatever had been on
       * the screen when it appeared. */
      overlay = [[NSWindow alloc] initWithContentRect: frame
                                            styleMask: NSBorderlessWindowMask
                                              backing: NSBackingStoreNonretained
                                                defer: NO];
      [overlay setReleasedWhenClosed: NO];
      /* The level GNUstep's own drag image uses, above every window. */
      [overlay setLevel: NSPopUpMenuWindowLevel];
      [overlay setBackgroundColor: [NSColor clearColor]];
      /* Draws its own transparency, so under a compositor the window server
       * leaves it unshaped and its edges are blended (see
       * FSNDragImageOfIcons). */
      [overlay setOpaque: NO];
      /* Carried along under the pointer: whatever lies beneath is what the
       * pointer is over, also when another application's window is. */
      [overlay setIgnoresMouseEvents: YES];

      view = AUTORELEASE ([[NSImageView alloc] initWithFrame:
        NSMakeRect(0, 0, frame.size.width, frame.size.height)]);
      [view setImageFrameStyle: NSImageFrameNone];
      [view setImage: image];
      [overlay setContentView: view];

      [GSServerForWindow(overlay) restrictWindow: [overlay windowNumber]
                                         toImage: image];
      [overlay orderFront: nil];
    }
  else
    {
      [overlay setFrameOrigin: origin];
      if ([overlay isVisible] == NO)
        [overlay orderFront: nil];
    }
}

- (void)hideOverlay
{
  [overlay orderOut: nil];
}

- (void)setIconsHidden:(BOOL)hidden
{
  NSUInteger i;

  for (i = 0; i < [icons count]; i++)
    {
      NSView *icon = [icons objectAtIndex: i];

      [icon setHidden: hidden];
      [[icon superview] setNeedsDisplayInRect: [icon frame]];
    }
  [[[icons lastObject] superview] displayIfNeeded];
}

/* The same choice GNUstep makes: the deepest view under the point that
 * registered for a type the drag carries. */
- (NSView *)dropViewInWindow:(NSWindow *)window atPoint:(NSPoint)point
{
  NSArray *types = [pboard types];
  NSView *view = [[[window contentView] superview] hitTest: point];

  while (view != nil)
    {
      if ([[view registeredDraggedTypes] firstObjectCommonWithArray: types] != nil
          && [view respondsToSelector: @selector(draggingEntered:)])
        return view;
      view = [view superview];
    }

  return nil;
}

- (void)leaveTarget
{
  if (targetView != nil)
    [targetView draggingExited: self];

  DESTROY (targetView);
  DESTROY (targetWindow);
  targetOperation = NSDragOperationNone;
}

@end
