/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Icons dragged inside the desktop only change position, with no file
 * operation, and the feedback follows the pointer without snapping to the
 * grid (S-DESK-036, S-DESK-040, Q-A-0165). */

#import "../Platform/ApplicationTestSupport.h"
#import "GWDesktopLayout.h"
#import "GWItemCollectionController.h"
#import "IconLayoutStubs.h"
#import "Testing.h"

#pragma clang diagnostic ignored "-Wobjc-protocol-method-implementation"

static NSString *DesktopFolder = @"/gw-desktop";
static NSPoint LastOver;
static NSUInteger OverCount;

/* The stand-in collection answers what the layout asks of a drag: every
 * point of the background lies in the desktop's own folder. */
@implementation GWItemCollectionController (DragStandIn)
- (NSString *)destinationAtPoint:(NSPoint)point
{
  return DesktopFolder;
}
- (void)noteDragOver:(id<NSDraggingInfo>)info atPoint:(NSPoint)point
{
  LastOver = point;
  OverCount++;
}
- (NSDragOperation)operationForMoveInside:(id<NSDraggingInfo>)info atPoint:(NSPoint)point
{
  [self noteDragOver:info atPoint:point];
  return NSDragOperationMove;
}
@end

/* Records the move; a file operation would go through the collection's
 * performDrag, which the stand-in does not have. */
@interface MoveOwner : NSObject
@property (nonatomic) NSSize moved;
@property (nonatomic) NSUInteger moves;
@end

@implementation MoveOwner
- (NSString *)collectionFolderPath
{
  return DesktopFolder;
}
- (void)collectionMoveItems:(NSArray *)items by:(NSSize)offset
{
  self.moved = offset;
  self.moves++;
}
@end

@interface FakeInfo : NSObject
@property (nonatomic, assign) id source;
@property (nonatomic) NSPoint location;
@end

@implementation FakeInfo
- (id)draggingSource
{
  return self.source;
}
- (NSPoint)draggingLocation
{
  return self.location;
}
/* Only the paths of the drag are read from it; the stubbed rule takes the
 * drag for one inside the folder the view shows. */
- (NSPasteboard *)draggingPasteboard
{
  return nil;
}
@end

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("S-DESK-036 S-DESK-040 Q-A-0165 a drag inside the desktop moves icons, unsnapped")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  NSWindow *window = [[[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 1000, 700)
                                                  styleMask:NSBorderlessWindowMask
                                                    backing:NSBackingStoreBuffered
                                                      defer:NO] autorelease];
  GWDesktopLayout *layout =
      [[[GWDesktopLayout alloc] initWithFrame:NSMakeRect(0, 0, 1000, 700)] autorelease];
  [window setContentView:layout];
  GWItemCollectionController *collection = [[[GWItemCollectionController alloc] init] autorelease];
  MoveOwner *owner = [[[MoveOwner alloc] init] autorelease];
  collection.owner = (id)owner;
  layout.collection = collection;
  PASS(![layout snapToGrid], "the desktop does not snap a dragged icon to the grid");

  FakeInfo *info = [[[FakeInfo alloc] init] autorelease];
  info.source = layout;
  /* An odd place that is on no grid line. */
  info.location = NSMakePoint(337, 211);
  NSPoint expected = [layout convertPoint:info.location fromView:nil];
  NSDragOperation operation = [layout draggingUpdated:(id<NSDraggingInfo>)info];
  PASS(operation == NSDragOperationMove, "icons of the desktop over its own background move");
  PASS(OverCount == 1 && NSEqualPoints(LastOver, expected),
       "the feedback is given at the pointer, not at a grid cell");

  PASS([layout performDragOperation:(id<NSDraggingInfo>)info] && owner.moves == 1,
       "the drop moves the items through the desktop and runs no file operation");
  PASS(fabs(owner.moved.width - expected.x) < 0.01 && fabs(owner.moved.height - expected.y) < 0.01,
       "by the pointer's own offset, unsnapped");

  /* A drag that left the desktop and came back is still the desktop's own:
   * the source is the view, so the drop is put down where it was released. */
  info.location = NSMakePoint(512, 301);
  PASS([layout draggingEntered:(id<NSDraggingInfo>)info] == NSDragOperationMove,
       "coming back into the desktop is a move again");
  [layout performDragOperation:(id<NSDraggingInfo>)info];
  NSPoint again = [layout convertPoint:info.location fromView:nil];
  PASS(owner.moves == 2 && fabs(owner.moved.width - again.x) < 0.01 &&
           fabs(owner.moved.height - again.y) < 0.01,
       "and the icons land where they were released");
  END_SET("S-DESK-036 S-DESK-040 Q-A-0165 a drag inside the desktop moves icons, unsnapped")

  [pool drain];
  return 0;
}
