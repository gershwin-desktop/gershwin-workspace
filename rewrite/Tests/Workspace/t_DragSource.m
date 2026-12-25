/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* What a drag from the item views carries (S-CORE-084, Q-A-0144): the
 * whole selection when the pressed item is part of it, the pressed item
 * alone otherwise.  The controller is driven through the stand-in layout
 * of Support/ItemCollectionStubs.m; the view is one that records what it
 * is asked to drag.  Every other drag source, a Dock stack among them,
 * goes through the same Escape watch (S-CORE-096).  The drag pasteboard is
 * held for the life of the application (S-CORE-117). */

#import "../Platform/ApplicationTestSupport.h"
#import "GWDragEscape.h"
#import "GWItemCollectionController.h"
#import "GWSpringLoader.h"
#import "ItemCollectionStubs.h"
#import "Testing.h"
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#include <sys/stat.h>

@interface RecordingView : NSView
@property (nonatomic, copy) NSArray *draggedPaths;
@property (nonatomic) NSUInteger drags;
/* Keys typed while the drag is held, each pressed and let go at once, and
 * whether the drag was then ended as by a release. */
@property (nonatomic, copy) NSString *typed;
@property (nonatomic) BOOL ended;
/* A collection asked, once the drag is ended, what it would do with offer
 * dropped on it, and its answer. */
@property (nonatomic, assign) GWItemCollectionController *target;
@property (nonatomic, assign) id offer;
@property (nonatomic) NSDragOperation answer;
@end

static NSEvent *Key(NSEventType type, NSString *characters)
{
  return [NSEvent keyEventWithType:type
                          location:NSZeroPoint
                     modifierFlags:0
                         timestamp:0
                      windowNumber:0
                           context:nil
                        characters:characters
       charactersIgnoringModifiers:characters
                         isARepeat:NO
                           keyCode:0];
}

@implementation RecordingView
- (void)dealloc
{
  [_draggedPaths release];
  [_typed release];
  [super dealloc];
}

/* As the toolkit's drag loop does: the keys stay queued, the tracking run
 * loop runs until the release. */
- (void)holdDrag
{
  for (NSUInteger i = 0; i < [_typed length]; i++) {
    NSString *c = [_typed substringWithRange:NSMakeRange(i, 1)];
    [NSApp postEvent:Key(NSKeyDown, c) atStart:NO];
    [NSApp postEvent:Key(NSKeyUp, c) atStart:NO];
  }
  /* The toolkit's periodic events wake its loop; short waits stand in. */
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow:0.5];
  _ended = NO;
  while (!_ended && [until timeIntervalSinceNow] > 0) {
    _ended = [NSApp nextEventMatchingMask:NSLeftMouseUpMask
                                untilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]
                                   inMode:NSEventTrackingRunLoopMode
                                  dequeue:YES] != nil;
  }
  if (_target != nil) {
    _answer = [_target operationForDrag:_offer atPoint:NSMakePoint(90, 90)];
  }
}
- (void)dragImage:(NSImage *)image
               at:(NSPoint)point
           offset:(NSSize)offset
            event:(NSEvent *)event
       pasteboard:(NSPasteboard *)pasteboard
           source:(id)source
        slideBack:(BOOL)slideBack
{
  self.draggedPaths = [pasteboard propertyListForType:NSFilenamesPboardType];
  _drags++;
  if (_typed != nil) {
    [self holdDrag];
  }
}
@end

@interface DragOwner : NSObject <GWCollectionOwner>
@end

@implementation DragOwner
- (BOOL)collectionOpenItems:(NSArray *)items
{
  return YES;
}
- (void)collectionSelectionDidChange
{
}
- (NSMenu *)collectionMenuForItems:(NSArray *)items
{
  return nil;
}
- (NSString *)collectionFolderPath
{
  return @"/tmp";
}
- (void)collectionMoveItems:(NSArray *)items by:(NSSize)offset
{
}
- (void)collectionWillReceiveNames:(NSArray *)names atPoint:(NSPoint)point
{
}
@end

/* The little of a dragging session the controller reads. */
@interface FakeDrag : NSObject
@property (nonatomic, strong) NSPasteboard *board;
@property (nonatomic, assign) id source;
@property (nonatomic) NSDragOperation mask;
@end

@implementation FakeDrag
- (NSPasteboard *)draggingPasteboard
{
  return _board;
}
- (NSPoint)draggingLocation
{
  return NSMakePoint(50, 50);
}
- (NSInteger)draggingSequenceNumber
{
  return 1;
}
- (id)draggingSource
{
  return _source;
}
- (NSDragOperation)draggingSourceOperationMask
{
  return _mask;
}
@end

@interface RefusingOwner : DragOwner
@end

@implementation RefusingOwner
- (BOOL)collectionRefusesDrops
{
  return YES;
}
@end

static NSMutableArray *LoaderCalls;

static void RecordedDragOver(id self, SEL command, id collection, GWItem *item, NSArray *paths)
{
  [LoaderCalls addObject:@{@"collection" : collection, @"paths" : paths ?: @[]}];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  BOOL haveApplication = StartApplicationServer();
  NSMutableArray *items = [NSMutableArray array];
  for (NSUInteger i = 0; i < 4; i++) {
    [items addObject:[[[GWItem alloc]
                         initWithFolder:@"/tmp/gw-drag-source-never-created"
                                   name:[NSString stringWithFormat:@"f%lu.txt", (unsigned long)i]
                                   kind:GWItemKindFile
                               identity:[GWItemIdentity identityWithDevice:1
                                                                     inode:20 + i]] autorelease]];
  }
  DragOwner *owner = [[[DragOwner alloc] init] autorelease];
  GWItemCollectionController *collection = [[[GWItemCollectionController alloc] init] autorelease];
  GWFakeLayout *layout = [[[GWFakeLayout alloc] init] autorelease];
  layout.items = items;
  collection.layout = layout;
  collection.owner = owner;
  collection.items = items;
  RecordingView *view =
      [[[RecordingView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)] autorelease];
  NSString *folder = @"/tmp/gw-drag-source-never-created/";

  START_SET("S-CORE-084 Q-A-0144 a drag from the selection drags all of it")
  if (!haveApplication) {
    SKIP("no Xvfb could start")
  }
  [collection selectItems:@[ [items objectAtIndex:0], [items objectAtIndex:2] ]];
  [collection pressAt:[layout pointInItemAtIndex:2] clickCount:1 modifiers:0];
  PASS([[collection selectedItems] count] == 2, "a press on a selected item keeps the selection");
  [collection beginDragFromView:view event:nil imageAt:NSZeroPoint];
  PASS(view.drags == 1 && [view.draggedPaths count] == 2 &&
           [view.draggedPaths containsObject:[folder stringByAppendingString:@"f0.txt"]] &&
           [view.draggedPaths containsObject:[folder stringByAppendingString:@"f2.txt"]],
       "the drag offers the paths of the whole selection");
  [collection releaseAt:[layout pointInItemAtIndex:2]];
  END_SET("S-CORE-084 Q-A-0144 a drag from the selection drags all of it")

  START_SET("S-CORE-084 Q-A-0144 a drag from an unselected item drags that item")
  if (!haveApplication) {
    SKIP("no Xvfb could start")
  }
  view.draggedPaths = nil;
  [collection pressAt:[layout pointInItemAtIndex:3] clickCount:1 modifiers:0];
  PASS_EQUAL([[collection selectedItems] valueForKey:@"name"], (@[ @"f3.txt" ]),
             "the pressed item becomes the selection");
  [collection beginDragFromView:view event:nil imageAt:NSZeroPoint];
  PASS_EQUAL(view.draggedPaths, (@[ [folder stringByAppendingString:@"f3.txt"] ]),
             "and is what the drag offers");
  [collection releaseAt:[layout pointInItemAtIndex:3]];
  NSUInteger drags = view.drags;
  [collection selectItems:@[]];
  [collection beginDragFromView:view event:nil imageAt:NSZeroPoint];
  PASS(view.drags == drags, "with nothing selected no drag starts");
  END_SET("S-CORE-084 Q-A-0144 a drag from an unselected item drags that item")

  START_SET("S-CORE-096 Escape typed during a drag cancels it")
  if (!haveApplication) {
    SKIP("no Xvfb could start")
  }
  [NSApp discardEventsMatchingMask:NSAnyEventMask beforeEvent:nil];
  [collection selectItems:@[ [items objectAtIndex:1] ]];
  view.typed = @"a";
  [collection beginDragFromView:view event:nil imageAt:NSZeroPoint];
  PASS(!view.ended, "other keys do not end a drag");
  NSEvent *kept = [NSApp nextEventMatchingMask:NSKeyDownMask
                                     untilDate:nil
                                        inMode:NSDefaultRunLoopMode
                                       dequeue:YES];
  PASS([[kept characters] isEqualToString:@"a"], "and are delivered after it");
  [NSApp discardEventsMatchingMask:NSAnyEventMask beforeEvent:nil];
  /* Pressed and let go before the next look at the keyboard could see it
   * held. */
  view.typed = @"b\033c";
  [collection beginDragFromView:view event:nil imageAt:NSZeroPoint];
  PASS(view.ended, "a tap of Escape ends the drag as a release would");
  PASS([NSApp nextEventMatchingMask:NSKeyDownMask | NSKeyUpMask
                          untilDate:nil
                             inMode:NSDefaultRunLoopMode
                            dequeue:YES] == nil,
       "and no key typed during it reaches the window afterwards");
  view.typed = nil;
  END_SET("S-CORE-096 Escape typed during a drag cancels it")

  START_SET("S-CORE-096 Escape cancels a drag from any source")
  if (!haveApplication) {
    SKIP("no Xvfb could start")
  }
  /* A drag that is not one of the item views', as a Dock stack starts it:
   * the view drags itself, with a file of its own on the pasteboard. */
  [NSApp discardEventsMatchingMask:NSAnyEventMask beforeEvent:nil];
  NSPasteboard *offered = [NSPasteboard pasteboardWithUniqueName];
  [offered declareTypes:@[ NSFilenamesPboardType ] owner:nil];
  [offered setPropertyList:@[ @"/tmp/gw-drag-source-never-created/stacked.txt" ]
                   forType:NSFilenamesPboardType];
  FakeDrag *stacked = [[[FakeDrag alloc] init] autorelease];
  stacked.board = offered;
  stacked.source = view;
  stacked.mask = NSDragOperationCopy | NSDragOperationMove | NSDragOperationLink;
  GWItemCollectionController *folderWindow =
      [[[GWItemCollectionController alloc] init] autorelease];
  GWFakeLayout *folderLayout = [[[GWFakeLayout alloc] init] autorelease];
  folderWindow.layout = folderLayout;
  DragOwner *folderOwner = [[[DragOwner alloc] init] autorelease];
  folderWindow.owner = folderOwner;
  view.target = folderWindow;
  view.offer = stacked;
  view.typed = @"d";
  BOOL cancelled = GWDragImage(view, nil, NSZeroPoint, nil, offered, view);
  PASS(!cancelled && !view.ended, "other keys do not end it");
  PASS(view.answer != NSDragOperationNone, "a folder window takes what it offers");
  NSEvent *after = [NSApp nextEventMatchingMask:NSKeyDownMask
                                      untilDate:nil
                                         inMode:NSDefaultRunLoopMode
                                        dequeue:YES];
  PASS([[after characters] isEqualToString:@"d"], "and the keys are delivered after it");
  [NSApp discardEventsMatchingMask:NSAnyEventMask beforeEvent:nil];
  view.typed = @"e\033f";
  cancelled = GWDragImage(view, nil, NSZeroPoint, nil, offered, view);
  PASS(cancelled && view.ended, "a tap of Escape ends it as a release would");
  PASS(view.answer == NSDragOperationNone, "and a folder window under it takes nothing");
  PASS([NSApp nextEventMatchingMask:NSKeyDownMask | NSKeyUpMask
                          untilDate:nil
                             inMode:NSDefaultRunLoopMode
                            dequeue:YES] == nil,
       "no key typed during it reaches the window afterwards");
  view.target = nil;
  view.typed = nil;
  NSDragOperation later = [folderWindow operationForDrag:(id<NSDraggingInfo>)stacked
                                                 atPoint:NSMakePoint(90, 90)];
  PASS(later != NSDragOperationNone, "the next drag is answered again");
  END_SET("S-CORE-096 Escape cancels a drag from any source")

  START_SET("S-CORE-089 Q-A-0145 every view behind a drag is told, whatever it answers")
  if (!haveApplication) {
    SKIP("no Xvfb could start")
  }
  /* The spring-loader stand-in records what the collection tells it. */
  Method method =
      class_getInstanceMethod([GWSpringLoader class], @selector(dragOverCollection:item:paths:));
  IMP original = method_getImplementation(method);
  method_setImplementation(method, (IMP)RecordedDragOver);
  LoaderCalls = [NSMutableArray array];
  NSString *root = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[@"gwdrag-"
                                         stringByAppendingString:[[NSProcessInfo processInfo]
                                                                     globallyUniqueString]]];
  NSString *dest = [root stringByAppendingPathComponent:@"dest"];
  NSString *src = [root stringByAppendingPathComponent:@"src"];
  for (NSString *d in @[ dest, src ]) {
    [[NSFileManager defaultManager] createDirectoryAtPath:d
                              withIntermediateDirectories:YES
                                               attributes:nil
                                                    error:NULL];
  }
  NSString *file = [src stringByAppendingPathComponent:@"f.txt"];
  [@"x" writeToFile:file atomically:NO encoding:NSUTF8StringEncoding error:NULL];
  NSPasteboard *board = [NSPasteboard pasteboardWithUniqueName];
  [board declareTypes:@[ NSFilenamesPboardType ] owner:nil];
  [board setPropertyList:@[ file ] forType:NSFilenamesPboardType];
  FakeDrag *drag = [[[FakeDrag alloc] init] autorelease];
  drag.board = board;
  GWItemCollectionController *entered = [[[GWItemCollectionController alloc] init] autorelease];
  GWFakeLayout *enteredLayout = [[[GWFakeLayout alloc] init] autorelease];
  enteredLayout.items = items;
  entered.layout = enteredLayout;
  RefusingOwner *refusing = [[[RefusingOwner alloc] init] autorelease];
  entered.owner = refusing;
  entered.items = items;
  NSDragOperation answer = [entered operationForDrag:(id<NSDraggingInfo>)drag
                                             atPoint:NSMakePoint(50, 50)];
  PASS(answer == NSDragOperationNone, "a view that takes no drops answers none");
  PASS([LoaderCalls count] == 1 && [[LoaderCalls lastObject][@"collection"] isEqual:entered] &&
           [[LoaderCalls lastObject][@"paths"] isEqual:@[ file ]],
       "and still tells spring-loading of the drag and what it carries");
  [entered noteDragOver:(id<NSDraggingInfo>)drag atPoint:NSMakePoint(50, 50)];
  PASS([LoaderCalls count] == 2, "a layout that answers the drag itself reports it the same way");
  method_setImplementation(method, original);
  /* S-CORE-088: the view answers something the narrowed offer shares, so
   * the toolkit does not refuse the drag (Option, Command, Control). */
  GWItemCollectionController *plain = [[[GWItemCollectionController alloc] init] autorelease];
  GWFakeLayout *plainLayout = [[[GWFakeLayout alloc] init] autorelease];
  plainLayout.items = items;
  plain.layout = plainLayout;
  DragOwner *elsewhere = [[[DragOwner alloc] init] autorelease];
  plain.owner = elsewhere;
  plain.items = items;
  drag.source = view;
  NSDragOperation masks[] = { NSDragOperationCopy, NSDragOperationGeneric, NSDragOperationLink };
  for (NSUInteger i = 0; i < 3; i++) {
    drag.mask = masks[i];
    PASS(([plain operationForDrag:(id<NSDraggingInfo>)drag atPoint:NSMakePoint(90, 90)] &
          masks[i]) != 0,
         "a drag narrowed to %lu is not refused", (unsigned long)masks[i]);
  }
  [[NSFileManager defaultManager] removeItemAtPath:root error:NULL];
  END_SET("S-CORE-089 Q-A-0145 every view behind a drag is told, whatever it answers")

  START_SET("S-CORE-117 the drag pasteboard outlives the toolkit's hold on it")
  if (!haveApplication) {
    SKIP("no Xvfb could start")
  }
  GWHoldDragPasteboard();
  NSPasteboard *board;
  /* The toolkit takes the pasteboard like this when a drag from another
   * program enters a window and lets go of it when the drag leaves; one
   * more reference must remain, or the next drag is handed a released
   * object. */
  @autoreleasepool {
    board = [[NSPasteboard pasteboardWithName:NSDragPboard] retain];
  }
  PASS([board retainCount] > 1, "the application holds the drag pasteboard too");
  [board release];
  PASS([NSPasteboard pasteboardWithName:NSDragPboard] == board,
       "every drag is handed that same pasteboard");
  END_SET("S-CORE-117 the drag pasteboard outlives the toolkit's hold on it")

  [pool drain];
  return 0;
}
