/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The windows a drag opens and how they close (S-CORE-095 to S-CORE-097):
 * what lies beyond a window the drag came back to closes, a window the
 * pointer left closes last opened first, a drop keeps only the window it
 * lands in, a drag that ends without a drop closes all, silence ends a
 * drag from another program only once the pointer has moved and never one
 * of ours, a window the pointer has not reached yet stays, and Space
 * springs at once.  The loader is built as it is;
 * the collection and its layout are stand-ins, the windows are real. */

#import "../Platform/ApplicationTestSupport.h"
#import "GWInteractionRules.h"
#import "GWItemCollectionController.h"
#import "GWSpringLoader.h"
#import "Testing.h"
#import <Foundation/Foundation.h>

/* A window controller the loader counts as a folder window. */
@interface FolderWindowController : NSWindowController
- (NSArray *)selectedPaths;
@end

@implementation FolderWindowController
- (NSArray *)selectedPaths
{
  return @[];
}
@end

static NSMutableArray *ClosedOrder;
/* The stand-in key watch's switch (Support/SpringLoaderStubs.m). */
extern BOOL GWTestSpaceTapped;
static NSWindow *OpenedByOwner;

@interface DragOwner : NSObject <GWCollectionOwner>
@end

@implementation DragOwner
- (BOOL)collectionOpenItems:(NSArray *)items
{
  /* What opening a folder does: a window appears. */
  OpenedByOwner = [[NSWindow alloc] initWithContentRect:NSMakeRect(400, 400, 100, 100)
                                              styleMask:NSTitledWindowMask | NSClosableWindowMask
                                                backing:NSBackingStoreBuffered
                                                  defer:NO];
  [OpenedByOwner setReleasedWhenClosed:NO];
  FolderWindowController *controller =
      [[FolderWindowController alloc] initWithWindow:OpenedByOwner];
  [OpenedByOwner setWindowController:controller];
  [OpenedByOwner orderFront:nil];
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

/* A layout that is only a view in a window; it shows no rectangle, so no
 * flash is drawn. */
@interface ViewLayout : NSObject <GWLayoutView>
@property (nonatomic, strong) NSView *view;
@end

#pragma clang diagnostic ignored "-Wincomplete-implementation"
#pragma clang diagnostic ignored "-Wprotocol"
#pragma clang diagnostic ignored "-Wobjc-protocol-property-synthesis"
@implementation ViewLayout
@dynamic collection;
- (NSView *)documentView
{
  return _view;
}
- (NSRect)rectOfPart:(GWItemPart)part forItem:(GWItem *)item
{
  return NSZeroRect;
}
@end

/* The collection as far as the loader reaches it. */
@implementation GWItemCollectionController {
  id<GWCollectionOwner> __unsafe_unretained _owner;
  id<GWLayoutView> __unsafe_unretained _layout;
}
@synthesize owner = _owner;
@synthesize layout = _layout;
@end

static NSWindow *MakeWindow(void)
{
  NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 100, 100)
                                                 styleMask:NSTitledWindowMask | NSClosableWindowMask
                                                   backing:NSBackingStoreBuffered
                                                     defer:NO];
  [window setReleasedWhenClosed:NO];
  FolderWindowController *controller = [[FolderWindowController alloc] initWithWindow:window];
  [window setWindowController:controller];
  [[NSNotificationCenter defaultCenter] addObserverForName:NSWindowWillCloseNotification
                                                    object:window
                                                     queue:nil
                                                usingBlock:^(NSNotification *note) {
                                                  [ClosedOrder addObject:window];
                                                }];
  [window orderFront:nil];
  return window;
}

static GWItemCollectionController *CollectionIn(NSWindow *window, DragOwner *owner,
                                                ViewLayout **layoutOut)
{
  GWItemCollectionController *collection = [[GWItemCollectionController alloc] init];
  ViewLayout *layout = [[ViewLayout alloc] init];
  layout.view = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)];
  [[window contentView] addSubview:layout.view];
  collection.layout = layout;
  collection.owner = owner;
  *layoutOut = layout;
  return collection;
}

static void Sprung(GWSpringLoader *loader, NSArray *windows, NSTimeInterval seenAgo)
{
  NSMutableArray *list = [loader valueForKey:@"_sprung"];
  NSMapTable *seen = [loader valueForKey:@"_lastSeen"];
  [list removeAllObjects];
  [seen removeAllObjects];
  NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
  for (NSWindow *window in windows) {
    [list addObject:window];
    [seen setObject:@(now - seenAgo) forKey:window];
  }
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  BOOL haveApplication = StartApplicationServer();
  ClosedOrder = [NSMutableArray array];
  GWSpringLoader *loader = [GWSpringLoader sharedLoader];
  DragOwner *owner = [[DragOwner alloc] init];

  START_SET("S-CORE-096 a drop keeps the window it lands in")
  if (!haveApplication) {
    SKIP("no Xvfb could start")
  }
  NSWindow *w1 = MakeWindow();
  NSWindow *w2 = MakeWindow();
  NSWindow *w3 = MakeWindow();
  ViewLayout *layout = nil;
  GWItemCollectionController *inW2 = CollectionIn(w2, owner, &layout);
  Sprung(loader, @[ w1, w2, w3 ], 0);
  [loader dropInCollection:inW2];
  PASS([w2 isVisible], "the window the drop lands in stays open");
  PASS(![w1 isVisible] && ![w3 isVisible], "every other window opened for the drag closes");
  PASS([[loader valueForKey:@"_sprung"] count] == 0, "and none is left to close later");
  END_SET("S-CORE-096 a drop keeps the window it lands in")

  START_SET("S-CORE-096 a drag that ends without a drop closes all")
  if (!haveApplication) {
    SKIP("no Xvfb could start")
  }
  NSWindow *a = MakeWindow();
  NSWindow *b = MakeWindow();
  Sprung(loader, @[ a, b ], 0);
  /* Refused, dropped elsewhere or cancelled: the drag is over and nothing
   * lands here. */
  [loader performSelector:@selector(endDragKeeping:) withObject:nil];
  PASS(![a isVisible] && ![b isVisible], "all windows opened for the drag close");
  END_SET("S-CORE-096 a drag that ends without a drop closes all")

  START_SET("S-CORE-097 silence ends a drag only once the pointer has moved")
  if (!haveApplication) {
    SKIP("no Xvfb could start")
  }
  NSWindow *c = MakeWindow();
  NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
  Sprung(loader, @[ c ], 0);
  [loader setValue:@(now - 5) forKey:@"_lastUpdate"];
  [loader setValue:[NSValue valueWithPoint:[NSEvent mouseLocation]] forKey:@"_lastPointer"];
  [loader performSelector:@selector(tick:) withObject:nil];
  PASS([c isVisible], "a toolkit that goes quiet while the pointer rests does not end the drag");
  NSPoint here = [NSEvent mouseLocation];
  [loader setValue:[NSValue valueWithPoint:NSMakePoint(here.x + 40, here.y + 40)]
            forKey:@"_lastPointer"];
  [loader performSelector:@selector(tick:) withObject:nil];
  PASS(![c isVisible],
       "silence for 0.6 seconds after the pointer moved ends it and closes the windows");
  NSWindow *d = MakeWindow();
  Sprung(loader, @[ d ], 0);
  [loader setValue:@([NSDate timeIntervalSinceReferenceDate] - 0.3) forKey:@"_lastUpdate"];
  [loader setValue:[NSValue valueWithPoint:NSMakePoint(here.x + 40, here.y + 40)]
            forKey:@"_lastPointer"];
  [loader performSelector:@selector(tick:) withObject:nil];
  PASS([d isVisible], "a shorter silence is no end");
  [loader performSelector:@selector(endDragKeeping:) withObject:nil];
  END_SET("S-CORE-097 silence ends a drag only once the pointer has moved")

  START_SET("S-CORE-095 a window the pointer left closes, last opened first")
  if (!haveApplication) {
    SKIP("no Xvfb could start")
  }
  NSWindow *e = MakeWindow();
  NSWindow *f = MakeWindow();
  NSWindow *g = MakeWindow();
  [ClosedOrder removeAllObjects];
  Sprung(loader, @[ e, f, g ], 0.1);
  [loader setValue:@([NSDate timeIntervalSinceReferenceDate]) forKey:@"_lastUpdate"];
  [loader performSelector:@selector(tick:) withObject:nil];
  PASS([e isVisible] && [f isVisible] && [g isVisible],
       "a window the pointer left only 0.1 seconds ago stays");
  Sprung(loader, @[ e, f, g ], 0.5);
  [loader setValue:@([NSDate timeIntervalSinceReferenceDate]) forKey:@"_lastUpdate"];
  [loader performSelector:@selector(tick:) withObject:nil];
  PASS(![e isVisible] && ![f isVisible] && ![g isVisible],
       "windows the pointer left 0.5 seconds ago close");
  PASS([ClosedOrder count] == 3 && [ClosedOrder objectAtIndex:0] == g &&
           [ClosedOrder objectAtIndex:2] == e,
       "the last opened closes first");
  END_SET("S-CORE-095 a window the pointer left closes, last opened first")

  START_SET("S-CORE-095 springing from a window closes what was sprung beyond it")
  if (!haveApplication) {
    SKIP("no Xvfb could start")
  }
  NSWindow *first = MakeWindow();
  NSWindow *beyond = MakeWindow();
  ViewLayout *firstLayout = nil;
  GWItemCollectionController *inFirst = CollectionIn(first, owner, &firstLayout);
  GWItem *folder = [[GWItem alloc] initWithFolder:@"/tmp"
                                             name:@"."
                                             kind:GWItemKindFolder
                                         identity:[GWItemIdentity identityWithDevice:1 inode:2]];
  Sprung(loader, @[ first, beyond ], 0);
  [loader setValue:inFirst forKey:@"_collection"];
  [loader setValue:folder forKey:@"_candidate"];
  OpenedByOwner = nil;
  [loader performSelector:@selector(springOpen)];
  PASS(![beyond isVisible], "the window sprung beyond the one the drag is in closes");
  PASS([first isVisible], "the window the drag is in stays");
  NSArray *now2 = [loader valueForKey:@"_sprung"];
  PASS(OpenedByOwner != nil && [now2 containsObject:OpenedByOwner],
       "the window the new folder opened is the one opened for the drag");
  [loader performSelector:@selector(endDragKeeping:) withObject:nil];
  END_SET("S-CORE-095 springing from a window closes what was sprung beyond it")

  START_SET("S-CORE-097 silence never ends a drag of our own")
  if (!haveApplication) {
    SKIP("no Xvfb could start")
  }
  NSWindow *own = MakeWindow();
  NSPoint at = [NSEvent mouseLocation];
  [loader dragBegan];
  Sprung(loader, @[ own ], 0);
  [loader setValue:@([NSDate timeIntervalSinceReferenceDate] - 5) forKey:@"_lastUpdate"];
  [loader setValue:[NSValue valueWithPoint:NSMakePoint(at.x + 40, at.y + 40)]
            forKey:@"_lastPointer"];
  [loader setValue:own forKey:@"_updateWindow"];
  [loader performSelector:@selector(tick:) withObject:nil];
  PASS([own isVisible],
       "a drag of ours crossing what takes no drop for seconds keeps its windows open");
  [loader dragEnded];
  PASS(![own isVisible], "its end, when told, closes them");
  END_SET("S-CORE-097 silence never ends a drag of our own")

  START_SET("S-CORE-095 a sprung window stays until the pointer has reached it")
  if (!haveApplication) {
    SKIP("no Xvfb could start")
  }
  NSWindow *origin = MakeWindow();
  NSWindow *opened = MakeWindow();
  [loader dragBegan];
  Sprung(loader, @[ opened ], 0);
  /* Just sprung: the pointer is still on its way there from the origin. */
  [[loader valueForKey:@"_lastSeen"] removeObjectForKey:opened];
  [loader setValue:origin forKey:@"_updateWindow"];
  [loader setValue:@([NSDate timeIntervalSinceReferenceDate]) forKey:@"_lastUpdate"];
  [loader performSelector:@selector(tick:) withObject:nil];
  PASS([opened isVisible], "a window the pointer has not been over yet stays open");
  [[loader valueForKey:@"_lastSeen"] setObject:@([NSDate timeIntervalSinceReferenceDate] - 0.5)
                                        forKey:opened];
  [loader performSelector:@selector(tick:) withObject:nil];
  PASS(![opened isVisible], "once the pointer was over it and left it, it closes");
  [loader dragEnded];
  END_SET("S-CORE-095 a sprung window stays until the pointer has reached it")

  START_SET("S-CORE-093 Space springs the folder under the drag at once")
  if (!haveApplication) {
    SKIP("no Xvfb could start")
  }
  NSWindow *here = MakeWindow();
  ViewLayout *hereLayout = nil;
  GWItemCollectionController *inHere = CollectionIn(here, owner, &hereLayout);
  GWItem *rested = [[GWItem alloc] initWithFolder:@"/tmp"
                                             name:@"."
                                             kind:GWItemKindFolder
                                         identity:[GWItemIdentity identityWithDevice:1 inode:3]];
  [loader dragBegan];
  [loader dragOverCollection:inHere item:rested paths:@[]];
  PASS([[loader valueForKey:@"_qualifies"] boolValue], "the folder rested on qualifies");
  OpenedByOwner = nil;
  [loader performSelector:@selector(tick:) withObject:nil];
  PASS(OpenedByOwner == nil, "without Space the folder waits for the delay");
  GWTestSpaceTapped = YES;
  [loader performSelector:@selector(tick:) withObject:nil];
  PASS(OpenedByOwner != nil && [OpenedByOwner isVisible],
       "Space springs it open before the delay is over");
  [loader dragEnded];
  END_SET("S-CORE-093 Space springs the folder under the drag at once")

  [pool drain];
  return 0;
}
