/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Stand-ins for the services the icon view reaches: the collection
 * controller (which only holds the items here), the pictures from other
 * sources and the operations layer, so that a test drives the layout's own
 * rules with no window and no file operation. */

#import "IconLayoutStubs.h"
#import "GWAliasCommands.h"
#import "GWAppImageIcons.h"
#import "GWCustomIcons.h"
#import "GWExtensionsManager.h"
#import "GWInteractionRules.h"
#import "GWItemCollectionController.h"
#import "GWLabelDot.h"
#import "GWLookInsidePreview.h"
#import "GWOperations.h"
#import "GWThumbnails.h"

#pragma clang diagnostic ignored "-Wincomplete-implementation"
#pragma clang diagnostic ignored "-Wprotocol"
#pragma clang diagnostic ignored "-Wobjc-protocol-property-synthesis"

@implementation GWItemCollectionController
@synthesize items = _items;
@synthesize owner = _owner;
@synthesize layout = _layout;
+ (NSArray *)dropTypes
{
  /* A view registers for drops with at least one type. */
  return @[ NSFilenamesPboardType ];
}
- (NSDragOperation)operationForMoveInside:(id<NSDraggingInfo>)info atPoint:(NSPoint)point
{
  return NSDragOperationMove;
}

- (BOOL)isSelected:(GWItem *)item
{
  return GWStubShownSelection != nil && [GWStubShownSelection containsObject:item];
}
- (NSArray *)selectedItems
{
  return GWStubSelectedItems ?: @[];
}
- (GWItem *)renamedItem
{
  return nil;
}
@end

@implementation GWExtensionsManager
+ (GWExtensionsManager *)sharedManager
{
  static GWExtensionsManager *manager = nil;
  if (manager == nil) {
    manager = [[GWExtensionsManager alloc] init];
  }
  return manager;
}
/* Records the icon rectangle each badge was drawn over, so a test sees which
 * views draw badges without the pictures being measured again here. */
- (void)drawBadgesForPath:(NSString *)path inIconRect:(NSRect)icon flipped:(BOOL)flipped
{
  [GWStubBadgeDraws() addObject:@[ path ?: @"", [NSValue valueWithRect:icon] ]];
}
@end

NSMutableArray *GWStubBadgeDraws(void)
{
  static NSMutableArray *draws = nil;
  if (draws == nil) {
    draws = [NSMutableArray array];
  }
  return draws;
}

NSString *const GWExtensionBadgesDidChangeNotification = @"GWStubBadgesDidChange";

/* The views tested here are dragged inside the folder they show; the rule
 * itself is tested in t_InteractionRules. */
BOOL GWDragStaysInFolder(NSArray *paths, NSString *folder)
{
  return YES;
}

NSUInteger GWStubThumbnailRequests = 0;
NSArray *GWStubSelectedItems = nil;
NSArray *GWStubShownSelection = nil;

NSImage *GWThumbnailForItem(GWItem *item, CGFloat size)
{
  GWStubThumbnailRequests++;
  return nil;
}

NSImage *GWCustomIconForItem(GWItem *item, CGFloat size)
{
  return nil;
}

NSImage *GWAppImageIconForItem(GWItem *item, CGFloat size)
{
  return nil;
}

NSImage *GWAliasIconForItem(GWItem *item, CGFloat size)
{
  return nil;
}

NSImage *GWImageWithLabel(NSImage *image, GWLabel label)
{
  return image;
}

NSMutableArray *GWStubLabelRequests(void)
{
  static NSMutableArray *requests;
  if (requests == nil) {
    requests = [[NSMutableArray alloc] init];
  }
  return requests;
}

@implementation GWOperations
+ (BOOL)isPackage:(NSString *)path
{
  return [[path pathExtension] isEqualToString:@"app"];
}
+ (BOOL)setLabel:(GWLabel)label ofPath:(NSString *)path
{
  [GWStubLabelRequests() addObject:@[ [path lastPathComponent], @(label) ]];
  return YES;
}
@end

/* The previews the column view asked for: {path, frame, style}. */
NSMutableArray *GWStubPreviewRequests(void)
{
  static NSMutableArray *requests;
  if (requests == nil) {
    requests = [[NSMutableArray alloc] init];
  }
  return requests;
}

@implementation GWLookInsidePreview
+ (NSSet *)imageExtensions
{
  return [NSSet setWithObject:@"png"];
}
+ (NSView *)viewForPath:(NSString *)path frame:(NSRect)frame style:(GWPreviewStyle)style
{
  [GWStubPreviewRequests() addObject:@[ path, [NSValue valueWithRect:frame], @(style) ]];
  return [[NSView alloc] initWithFrame:frame];
}
@end
