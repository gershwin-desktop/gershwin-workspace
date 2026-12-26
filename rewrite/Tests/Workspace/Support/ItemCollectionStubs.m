/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Stand-ins for the services that GWItemCollectionController reaches: the
 * operations layer, spring-loading, the drag picture and the open
 * animation.  They let a test drive the controller's own rules with no
 * window and no file operation.  The operations stand-in only records
 * what it was asked to rename. */

#import "ItemCollectionStubs.h"
#import "GWDragPicture.h"
#import "GWImageWriteOperation.h"
#import "GWOpenAnimation.h"
#import "GWOpenWith.h"
#import "GWOperations.h"
#import "GWSpringLoader.h"

NSString *GWStubTrashedPrefix;

NSMutableArray *GWStubRenameRequests(void)
{
  static NSMutableArray *requests;
  if (requests == nil) {
    requests = [[NSMutableArray alloc] init];
  }
  return requests;
}

@implementation GWOperations
@synthesize queue = _queue;
@synthesize host = _host;

+ (instancetype)sharedOperations
{
  static GWOperations *shared;
  if (shared == nil) {
    shared = [[self alloc] init];
  }
  return shared;
}

- (void)watchStartupDisk
{
}
- (BOOL)transferPaths:(NSArray *)paths
             toFolder:(NSString *)folder
            operation:(NSDragOperation)operation
                error:(NSString **)error
{
  return YES;
}
- (void)duplicatePaths:(NSArray *)paths
{
}
- (void)trashPaths:(NSArray *)paths
{
}
- (void)putBackPaths:(NSArray *)paths
{
}
- (BOOL)canPutBackPaths:(NSArray *)paths
{
  return NO;
}
- (BOOL)isInTrash:(NSString *)path
{
  return NO;
}
- (void)deletePaths:(NSArray *)paths
{
}
- (void)emptyTrash
{
}
- (BOOL)trashHasItems
{
  return NO;
}
+ (NSString *)freeNewFolderNameIn:(NSString *)folder
{
  return @"New Folder";
}
- (void)newFolderIn:(NSString *)folder completion:(void (^)(NSString *path))done
{
}
- (NSString *)renameRefusalForPath:(NSString *)path
{
  return GWStubTrashedPrefix != nil && [path hasPrefix:GWStubTrashedPrefix]
             ? @"An item in the Trash cannot be renamed."
             : nil;
}
- (BOOL)renamePath:(NSString *)path toName:(NSString *)name error:(NSString **)error
{
  [GWStubRenameRequests() addObject:@[ path, name ]];
  return YES;
}
- (NSString *)undoTitle
{
  return @"Undo";
}
- (NSString *)redoTitle
{
  return @"Redo";
}
- (BOOL)canUndo
{
  return NO;
}
- (BOOL)canRedo
{
  return NO;
}
- (void)undo
{
}
- (void)redo
{
}
- (oneway void)trashExternalPaths:(NSArray *)paths alreadyConfirmed:(BOOL)confirmed
{
}
- (void)startRequestService
{
}
- (void)afterOperation:(GWOperation *)operation perform:(void (^)(void))block
{
}
- (NSArray *)protocolDescriptions
{
  return @[];
}
- (BOOL)isIdle
{
  return YES;
}
+ (BOOL)isPackage:(NSString *)path
{
  return [[path pathExtension] isEqualToString:@"app"];
}
+ (BOOL)hasPasteContent
{
  return NO;
}
+ (BOOL)setLabel:(GWLabel)label ofPath:(NSString *)path
{
  return YES;
}
+ (BOOL)compressPaths:(NSArray *)paths
{
  return YES;
}
+ (void)extractPaths:(NSArray *)paths
{
}
@end

@implementation GWSpringLoader
+ (GWSpringLoader *)sharedLoader
{
  static GWSpringLoader *shared;
  if (shared == nil) {
    shared = [[self alloc] init];
  }
  return shared;
}
- (void)dragOverCollection:(GWItemCollectionController *)collection
                      item:(GWItem *)item
                     paths:(NSArray *)paths
{
}
- (void)dragOverCollection:(GWItemCollectionController *)collection
                     place:(GWItem *)item
                     paths:(NSArray *)paths
                      view:(NSView *)view
                      rect:(NSRect)rect
{
}
- (void)dragBegan
{
}
- (void)dragEnded
{
}
- (void)dropInCollection:(GWItemCollectionController *)collection
{
}
@end

@implementation GWImageWriter
+ (BOOL)canWritePaths:(NSArray *)paths
{
  return NO;
}
+ (void)writeImageAtPath:(NSString *)path
{
}
+ (BOOL)writeDroppedPaths:(NSArray *)paths ontoVolume:(NSString *)mountPoint
{
  return NO;
}
@end

NSMutableArray *GWStubOpenedWith(void)
{
  static NSMutableArray *opened;
  if (opened == nil) {
    opened = [NSMutableArray array];
  }
  return opened;
}

/* Open With records what it was asked to open; the real one starts
 * applications. */
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wincomplete-implementation"
@implementation GWOpenWith
+ (BOOL)openPaths:(NSArray *)paths withApplication:(NSString *)application
{
  [GWStubOpenedWith() addObject:@[ application, paths ]];
  return YES;
}
@end
#pragma clang diagnostic pop

NSMutableArray *GWStubOpenAnimations(void)
{
  static NSMutableArray *animations;
  if (animations == nil) {
    animations = [NSMutableArray array];
  }
  return animations;
}

void GWAnimateOpening(NSImage *icon, NSRect rect, NSView *view)
{
  if (icon != nil) {
    [GWStubOpenAnimations() addObject:[NSValue valueWithRect:rect]];
  }
}

BOOL GWOpenAnimationPlays(BOOL folder, BOOL committed)
{
  return committed && !folder;
}

BOOL GWReducedMotion(void)
{
  return YES;
}

NSImage *GWDragPictureOfItems(NSArray *items, id<GWLayoutView> layout, NSPoint *origin)
{
  return nil;
}

NSImage *GWIconForItem(GWItem *item, CGFloat size)
{
  return [[NSImage alloc] initWithSize:NSMakeSize(size, size)];
}

NSImage *GWIconForItemShowingPreview(GWItem *item, CGFloat size, BOOL preview)
{
  return nil;
}

@implementation GWFakeLayout
@synthesize collection;

- (instancetype)init
{
  self = [super init];
  if (self != nil) {
    _view = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 1000, 100)];
  }
  return self;
}

- (NSRect)wholeRectAtIndex:(NSUInteger)index
{
  return NSMakeRect(index * 100, 0, 80, 80);
}

- (NSPoint)pointInItemAtIndex:(NSUInteger)index
{
  return NSMakePoint(index * 100 + 40, 20);
}

- (NSPoint)pointInLabelAtIndex:(NSUInteger)index
{
  return NSMakePoint(index * 100 + 40, 70);
}

- (void)reloadItems
{
}
- (NSArray *)rowsShowingItems:(NSArray *)items
{
  return _shownRows ?: items;
}
- (void)refreshSelection
{
}
- (NSArray *)displayedItems
{
  return _items;
}
- (NSRect)rectOfPart:(GWItemPart)part forItem:(GWItem *)item
{
  NSUInteger index = [_items indexOfObject:item];
  if (index == NSNotFound) {
    return NSZeroRect;
  }
  NSRect whole = [self wholeRectAtIndex:index];
  if (part == GWItemPartLabel) {
    return NSMakeRect(NSMinX(whole), 60, 80, 20);
  }
  if (part == GWItemPartIcon) {
    return NSMakeRect(NSMinX(whole), 0, 80, 60);
  }
  return whole;
}
- (GWItem *)itemAtPoint:(NSPoint)point
{
  for (NSUInteger i = 0; i < [_items count]; i++) {
    if (NSPointInRect(point, [self wholeRectAtIndex:i])) {
      return [_items objectAtIndex:i];
    }
  }
  return nil;
}
- (NSArray *)itemsInRect:(NSRect)rect
{
  NSMutableArray *hit = [NSMutableArray array];
  for (NSUInteger i = 0; i < [_items count]; i++) {
    if (NSIntersectsRect(rect, [self wholeRectAtIndex:i])) {
      [hit addObject:[_items objectAtIndex:i]];
    }
  }
  return hit;
}
- (GWItem *)itemInDirection:(GWDirection)direction from:(GWItem *)item
{
  if (item == nil) {
    if (!_listLike) {
      return [_items firstObject];
    }
    return direction == GWDirectionDown   ? [_items firstObject]
           : direction == GWDirectionUp ? [_items lastObject]
                                        : nil;
  }
  NSInteger index = (NSInteger)[_items indexOfObject:item];
  if (direction == GWDirectionLeft) {
    index--;
  }
  else if (direction == GWDirectionRight) {
    index++;
  }
  else {
    return nil;
  }
  return index >= 0 && index < (NSInteger)[_items count] ? [_items objectAtIndex:(NSUInteger)index]
                                                         : nil;
}
- (void)scrollItemToVisible:(GWItem *)item
{
}
- (NSView *)documentView
{
  return _view;
}
- (BOOL)extendsRanges
{
  return _listLike;
}
- (void)setBandRect:(NSRect)band
{
  _lastBand = band;
}
- (void)decorationDidLoad
{
}
@end
