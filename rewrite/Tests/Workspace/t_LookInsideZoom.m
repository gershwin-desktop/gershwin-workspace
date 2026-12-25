/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* S-LOOK-012: the Look Inside window grows out of the icon of the item it
 * opens on and shrinks back into the icon of the item it shows when it
 * closes, both in the window it was opened from; with that icon out of
 * sight, deleted, or its window gone, hidden or minimized there is no
 * rectangle, and the window opens and closes the plain way. */

#import "../Platform/ApplicationTestSupport.h"
#import "GWItemCollectionController.h"
#import "GWLookInsidePanel.h"
#import "GWViewerWindowRules.h"
#import "ItemCollectionStubs.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

/* A folder window as the panel sees it: the owner of a collection that
 * shows some of its items, each icon at a rectangle of its own. */
@interface ZoomOwner : NSObject <GWCollectionOwner, GWCloseTargetSource> {
@public
  NSMutableArray *_items;
  NSMutableSet *_hidden;
  BOOL _shown;
}
@end

@implementation ZoomOwner
- (instancetype)init
{
  self = [super init];
  _items = [[NSMutableArray alloc] init];
  _hidden = [[NSMutableSet alloc] init];
  _shown = YES;
  return self;
}
- (void)dealloc
{
  [_items release];
  [_hidden release];
  [super dealloc];
}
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
- (BOOL)closeTargetWindowIsShown
{
  return _shown;
}
- (NSArray *)protocolItems
{
  return _items;
}
- (BOOL)itemIsVisible:(id)item
{
  return ![_hidden containsObject:[item path]];
}
- (NSRect)iconScreenRectOfItem:(id)item
{
  NSUInteger index = [_items indexOfObject:item];
  return NSMakeRect(100 + 80 * (CGFloat)index, 300, 48, 48);
}
@end

/* An owner that is no window, such as a search's results. */
@interface PlainOwner : NSObject <GWCollectionOwner>
@end

@implementation PlainOwner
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

@interface GWLookInsidePanel (TestAccess)
- (NSRect)zoomRect;
@end

static void Click(GWItemCollectionController *collection, GWFakeLayout *layout, NSUInteger index)
{
  [collection pressAt:[layout pointInItemAtIndex:index] clickCount:1 modifiers:0];
  [collection releaseAt:[layout pointInItemAtIndex:index]];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *root = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"gwlookzoom-%@",
                                                                [[NSProcessInfo processInfo]
                                                                    globallyUniqueString]]];
  NSFileManager *files = [NSFileManager defaultManager];
  [files createDirectoryAtPath:root withIntermediateDirectories:YES attributes:nil error:NULL];
  root = [root stringByResolvingSymlinksInPath];
  NSRect alpha = NSMakeRect(100, 300, 48, 48), beta = NSMakeRect(180, 300, 48, 48);

  START_SET("S-LOOK-012 the icon the Look Inside window grows from and shrinks into")
  ZoomOwner *window = [[[ZoomOwner alloc] init] autorelease];
  [window->_items addObject:[NSURL fileURLWithPath:@"/h/a.txt"]];
  PASS(NSEqualRects(GWLookInsideIconRect(@"/h/a.txt", window), alpha),
       "the item's icon in the window it is looked into from");
  PASS(NSEqualRects(GWLookInsideIconRect(@"/h/b.txt", window), NSZeroRect),
       "an item the window no longer lists (deleted) has none");
  [window->_hidden addObject:@"/h/a.txt"];
  PASS(NSEqualRects(GWLookInsideIconRect(@"/h/a.txt", window), NSZeroRect),
       "an icon scrolled out of sight has none");
  [window->_hidden removeAllObjects];
  window->_shown = NO;
  PASS(NSEqualRects(GWLookInsideIconRect(@"/h/a.txt", window), NSZeroRect),
       "a hidden or minimized window has none");
  PASS(NSEqualRects(GWLookInsideIconRect(@"/h/a.txt", nil), NSZeroRect),
       "a closed window has none");
  PASS(NSEqualRects(GWLookInsideIconRect(@"/h/a.txt", [[[PlainOwner alloc] init] autorelease]),
                    NSZeroRect),
       "nor has an owner that is no window");
  PASS(NSEqualRects(GWLookInsideIconRect(nil, window), NSZeroRect), "nor has no item");
  END_SET("S-LOOK-012 the icon the Look Inside window grows from and shrinks into")

  START_SET("S-LOOK-012 the panel zooms with the item it shows")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  NSMutableArray *items = [NSMutableArray array];
  for (NSString *name in @[ @"alpha.txt", @"beta.txt" ]) {
    [@"text" writeToFile:[root stringByAppendingPathComponent:name]
              atomically:NO
                encoding:NSUTF8StringEncoding
                   error:NULL];
    [items addObject:[GWItem itemAtPath:[root stringByAppendingPathComponent:name]]];
  }
  ZoomOwner *owner = [[ZoomOwner alloc] init];
  [owner->_items addObjectsFromArray:items];
  GWItemCollectionController *collection = [[[GWItemCollectionController alloc] init] autorelease];
  GWFakeLayout *layout = [[[GWFakeLayout alloc] init] autorelease];
  layout.items = items;
  collection.layout = layout;
  collection.owner = owner;
  collection.items = items;
  GWLookInsidePanel *panel = [GWLookInsidePanel sharedPreviewPanel];
  [[panel window] close];

  Click(collection, layout, 0);
  [panel toggleForCollection:collection];
  PASS([panel isOpen], "the panel opens on the selection");
  PASS(NSEqualRects([panel zoomRect], alpha), "it grows out of the selected item's icon");
  Click(collection, layout, 1);
  PASS_EQUAL([[panel window] title], @"beta.txt", "a new selection swaps the content");
  PASS(NSEqualRects([panel zoomRect], beta), "and it shrinks into the icon of the item it shows");
  [owner->_hidden addObject:[[items objectAtIndex:1] path]];
  PASS(NSEqualRects([panel zoomRect], NSZeroRect),
       "and closes plainly once that icon is out of sight");
  [owner->_hidden removeAllObjects];
  [owner->_items removeObjectAtIndex:1];
  PASS(NSEqualRects([panel zoomRect], NSZeroRect), "or once the item is gone");
  collection.owner = nil;
  [owner release];
  PASS(NSEqualRects([panel zoomRect], NSZeroRect), "or once its window has closed");
  [[panel window] close];
  PASS(![panel isOpen], "and it closes");
  END_SET("S-LOOK-012 the panel zooms with the item it shows")

  [files removeItemAtPath:root error:NULL];
  [pool release];
  return 0;
}
