/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWArrangeLogically.h"
#import "GWItemCollectionController.h"
#import "GWOperations.h"

/* The Clean Up animation (S-VIEW-064). */
static const NSTimeInterval MoveDuration = 0.35;
static const NSTimeInterval MoveStep = 1.0 / 60;
/* Smaller than this an icon view does nothing (S-VIEW-051). */
static const CGFloat SmallestView = 80;

GWLogicalArrangement *GWLogicalArrangementOfLayout(GWIconLayout *layout, NSString *folder,
                                                   NSSize visible, CGFloat width)
{
  NSArray *items = layout.collection.items;
  if ([items count] == 0 || visible.width < SmallestView || visible.height < SmallestView) {
    return nil;
  }
  NSMutableArray *names = [NSMutableArray arrayWithCapacity:[items count]];
  NSMutableSet *folders = [NSMutableSet set];
  for (GWItem *item in items) {
    [names addObject:item.name];
    BOOL directory = item.kind == GWItemKindFolder;
    /* A link to a folder is laid out as the folder it stands for. */
    if (item.kind == GWItemKindSymbolicLink) {
      [[NSFileManager defaultManager] fileExistsAtPath:item.path isDirectory:&directory];
    }
    if (directory) {
      [folders addObject:item.name];
    }
  }
  NSFont *font = [NSFont systemFontOfSize:layout.textSize];
  GWLogicalNameWidth measure = nil;
  if (font != nil) {
    NSDictionary *attributes = @{ NSFontAttributeName : font };
    measure = ^CGFloat(NSString *name) {
      return [name sizeWithAttributes:attributes].width;
    };
  }
  return [[GWLogicalArrangement alloc] initWithNames:names
                                             folders:folders
                                       inFolderNamed:[folder lastPathComponent]
                                            iconSize:layout.iconSize
                                               width:width >= SmallestView ? width : visible.width
                                           nameWidth:measure];
}

void GWApplyLogicalLabels(GWLogicalArrangement *arrangement, NSArray *items)
{
  for (GWItem *item in items) {
    GWLabel label = GWLabelNone;
    if ([item.name isEqualToString:arrangement.entryPoint]) {
      label = GWLabelGreen;
    }
    else if ([arrangement.buildMains containsObject:item.name]) {
      label = GWLabelBlue;
    }
    if (label != GWLabelNone && [GWOperations setLabel:label ofPath:item.path]) {
      item.label = label;
    }
  }
}

/* Walks the places of one icon view from where the icons were to where
 * they now belong. */
@interface GWIconMover : NSObject
@end

@implementation GWIconMover {
  GWIconLayout *_layout;
  NSDictionary *_from;
  NSDictionary *_to;
  NSDate *_start;
  NSTimer *_timer;
}

/* One mover per view: a second arrangement takes over from the first. */
static NSMutableArray *Movers;

- (instancetype)initWithLayout:(GWIconLayout *)layout from:(NSDictionary *)from
{
  self = [super init];
  if (self != nil) {
    _layout = layout;
    _from = [from copy];
    _to = [layout.storedPlaces copy];
  }
  return self;
}

- (void)start
{
  if (Movers == nil) {
    Movers = [NSMutableArray array];
  }
  for (GWIconMover *other in [Movers copy]) {
    if (other->_layout == _layout) {
      [other stop];
    }
  }
  [Movers addObject:self];
  _start = [NSDate date];
  _timer = [NSTimer scheduledTimerWithTimeInterval:MoveStep
                                            target:self
                                          selector:@selector(step:)
                                          userInfo:nil
                                           repeats:YES];
  [self showFraction:0];
}

- (void)stop
{
  [_timer invalidate];
  _timer = nil;
  _layout.storedPlaces = _to;
  [_layout reloadItems];
  [Movers removeObject:self];
}

- (void)showFraction:(double)fraction
{
  double eased = 0.5 - 0.5 * cos(M_PI * fraction);
  NSMutableDictionary *places = [_to mutableCopy];
  for (NSString *name in _to) {
    NSValue *from = [_from objectForKey:name];
    if (from == nil) {
      continue;
    }
    NSPoint a = [from pointValue];
    NSPoint b = [[_to objectForKey:name] pointValue];
    [places setObject:[NSValue valueWithPoint:NSMakePoint(a.x + (b.x - a.x) * eased,
                                                          a.y + (b.y - a.y) * eased)]
               forKey:name];
  }
  _layout.storedPlaces = places;
  [_layout reloadItems];
}

- (void)step:(NSTimer *)timer
{
  double fraction = -[_start timeIntervalSinceNow] / MoveDuration;
  if (fraction >= 1) {
    [self stop];
    return;
  }
  [self showFraction:fraction];
}

@end

void GWAnimateIconsFromPlaces(GWIconLayout *layout, NSDictionary *from)
{
  [[[GWIconMover alloc] initWithLayout:layout from:from] start];
}
