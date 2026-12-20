/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWViewerChrome.h"
#import "GWInspector.h"
#import "GWLayoutHost.h"
#import "GWLookInsidePreview.h"
#import <GNUstepGUI/GSTheme.h>
#import <GNUstepGUI/GSToolbarView.h>

static NSFont *ChromeFont(void)
{
  return [NSFont systemFontOfSize:11];
}

#pragma mark - Toolbar

/* Measured on the old application's toolbar (S-VIEW-347). */
static const CGFloat ToolbarControlHeight = 22;
static const CGFloat ToolbarControlTop = 9;
static const CGFloat ToolbarEdge = 10;
static const CGFloat ToolbarSearchEdge = 11;
static const CGFloat ToolbarGap = 20;
static const CGFloat SegmentWidth = 28;
static const CGFloat ButtonWidth = 57;
static const CGFloat SearchWidth = 240;

static NSImage *ToolbarImage(NSString *name)
{
  /* A copy: a named image is shared, and its size is everybody's. */
  NSImage *image = [[NSImage imageNamed:name] copy];
  [image setSize:NSMakeSize(16, 16)];
  return image;
}

@implementation GWToolbarView {
  /* Left to right: {label, control, action, segment (absent for a whole
   * control)}; the view control is one entry with an action per segment. */
  NSMutableArray *_entries;
  NSSegmentedControl *_history;
  NSSegmentedControl *_views;
  NSArray *_viewActions;
  NSButton *_lookInside;
  NSButton *_action;
  NSSearchField *_search;
}

- (instancetype)initWithFrame:(NSRect)frame
{
  self = [super initWithFrame:frame];
  if (self == nil) {
    return nil;
  }
  /* The default set (S-VIEW-309): Back and Forward, view mode, Look
   * Inside, Action, then Search at the right. */
  _history = [self segmentsWithImages:@[ @"GWToolbarBack", @"GWToolbarForward" ]];
  [[_history cell] setTrackingMode:NSSegmentSwitchTrackingMomentary];
  _viewActions = @[ @"viewAsIcons:", @"viewAsList:", @"viewAsColumns:", @"viewAsFlow:" ];
  _views = [self segmentsWithImages:@[
    @"GWToolbarIconView", @"GWToolbarListView", @"GWToolbarColumnView", @"GWToolbarItemFlowView"
  ]];
  _lookInside = [self buttonWithImage:@"GWToolbarLookInside" action:@selector(lookInside:)];
  _action = [self buttonWithImage:@"GWToolbarAction" action:@selector(showActionMenu:)];
  _search = [[NSSearchField alloc] initWithFrame:NSZeroRect];
  [[_search cell] setPlaceholderString:@"Search"];
  /* The cell sends its action on every key; the window pauses before
   * searching (Q-C-0171). */
  [_search setTarget:self];
  [_search setAction:@selector(searchFieldChanged:)];
  [self addSubview:_search];
  _entries = [NSMutableArray array];
  [_entries addObject:@{
    @"label" : @"Back",
    @"control" : _history,
    @"action" : @"goBack:",
    @"segment" : @0
  }];
  [_entries addObject:@{
    @"label" : @"Forward",
    @"control" : _history,
    @"action" : @"goForward:",
    @"segment" : @1
  }];
  [_entries addObject:@{ @"label" : @"View", @"control" : _views }];
  [_entries addObject:@{
    @"label" : @"Look Inside",
    @"control" : _lookInside,
    @"action" : @"lookInside:"
  }];
  [_entries
      addObject:@{ @"label" : @"Action", @"control" : _action, @"action" : @"showActionMenu:" }];
  [_entries addObject:@{ @"label" : @"Search", @"control" : _search }];
  [self layOutControls];
  return self;
}

- (NSSegmentedControl *)segmentsWithImages:(NSArray *)names
{
  NSSegmentedControl *control = [[NSSegmentedControl alloc]
      initWithFrame:NSMakeRect(0, 0, SegmentWidth * [names count], ToolbarControlHeight)];
  [control setSegmentCount:[names count]];
  for (NSUInteger i = 0; i < [names count]; i++) {
    [control setWidth:SegmentWidth forSegment:i];
    [control setLabel:@"" forSegment:i];
    [control setImage:ToolbarImage([names objectAtIndex:i]) forSegment:i];
  }
  [control setTarget:self];
  [control setAction:@selector(segmentClicked:)];
  [self addSubview:control];
  return control;
}

- (NSButton *)buttonWithImage:(NSString *)name action:(SEL)action
{
  NSButton *button =
      [[NSButton alloc] initWithFrame:NSMakeRect(0, 0, ButtonWidth, ToolbarControlHeight)];
  [button setBezelStyle:NSTexturedRoundedBezelStyle];
  [button setTitle:@""];
  [button setImage:ToolbarImage(name)];
  [button setImagePosition:NSImageOnly];
  [button setAction:action];
  [self addSubview:button];
  return button;
}

/* Back and Forward at the left, Search at the right, the rest centred
 * between them as two flexible spaces would leave it. */
- (void)layOutControls
{
  CGFloat y = NSHeight([self bounds]) - ToolbarControlTop - ToolbarControlHeight;
  [_history setFrameOrigin:NSMakePoint(ToolbarEdge, y)];
  CGFloat searchX = NSWidth([self bounds]) - ToolbarSearchEdge - SearchWidth;
  [_search setFrame:NSMakeRect(searchX, y, SearchWidth, ToolbarControlHeight)];
  NSArray *centre = @[ _views, _lookInside, _action ];
  CGFloat width = ToolbarGap * ([centre count] - 1);
  for (NSView *view in centre) {
    width += NSWidth([view frame]);
  }
  CGFloat x = floor((NSMaxX([_history frame]) + searchX - width) / 2);
  for (NSView *view in centre) {
    [view setFrameOrigin:NSMakePoint(x, y)];
    x += NSWidth([view frame]) + ToolbarGap;
  }
}

- (void)resizeSubviewsWithOldSize:(NSSize)oldSize
{
  [self layOutControls];
}

- (void)segmentClicked:(NSSegmentedControl *)sender
{
  NSInteger segment = [sender selectedSegment];
  NSString *action = nil;
  if (sender == _views) {
    action = [_viewActions objectAtIndex:(NSUInteger)segment];
  }
  else {
    action = segment == 0 ? @"goBack:" : @"goForward:";
  }
  [NSApp sendAction:NSSelectorFromString(action) to:_validator from:self];
}

- (void)setValidator:(id<GWToolbarValidator>)validator
{
  _validator = validator;
  [_lookInside setTarget:validator];
  [_action setTarget:validator];
}

- (void)selectViewAction:(SEL)action
{
  [_views setSelectedSegment:[_viewActions indexOfObject:NSStringFromSelector(action)]];
}

- (void)validateItems
{
  for (NSUInteger i = 0; i < [_viewActions count]; i++) {
    [_views setEnabled:[_validator validateToolbarAction:NSSelectorFromString(
                                                             [_viewActions objectAtIndex:i])]
            forSegment:i];
  }
  for (NSDictionary *entry in _entries) {
    NSString *action = [entry objectForKey:@"action"];
    if (action == nil) {
      continue;
    }
    BOOL enabled = [_validator validateToolbarAction:NSSelectorFromString(action)];
    NSNumber *segment = [entry objectForKey:@"segment"];
    if (segment != nil) {
      [_history setEnabled:enabled forSegment:[segment integerValue]];
    }
    else {
      [[entry objectForKey:@"control"] setEnabled:enabled];
    }
  }
}

- (NSArray *)itemDescriptions
{
  NSMutableArray *items = [NSMutableArray array];
  for (NSDictionary *entry in _entries) {
    NSControl *control = [entry objectForKey:@"control"];
    NSRect frame = [control frame];
    BOOL enabled = [control isEnabled];
    NSNumber *segment = [entry objectForKey:@"segment"];
    if (segment != nil) {
      NSInteger index = [segment integerValue];
      frame.origin.x += SegmentWidth * index;
      frame.size.width = SegmentWidth;
      enabled = [(NSSegmentedControl *)control isEnabledForSegment:index];
    }
    else if (control == _views) {
      enabled = NO;
      for (NSInteger i = 0; i < [_views segmentCount]; i++) {
        enabled = enabled || [_views isEnabledForSegment:i];
      }
    }
    [items addObject:@{
      @"label" : [entry objectForKey:@"label"],
      @"enabled" : @(enabled),
      @"frame" : [NSValue valueWithRect:frame]
    }];
  }
  return items;
}

- (NSTextField *)searchField
{
  return _search;
}

- (void)searchFieldChanged:(id)sender
{
  /* The text is read from the field itself (S-VIEW-311). */
  [_validator searchFieldChanged:[_search stringValue]];
}

- (void)drawRect:(NSRect)dirty
{
  [[GSTheme theme] drawToolbarRect:dirty frame:[self bounds] borderMask:GSToolbarViewBottomBorder];
}

@end

#pragma mark - Status bar

@implementation GWStatusBar

+ (NSString *)textForCount:(NSUInteger)count selected:(NSUInteger)selected folder:(NSString *)folder
{
  NSString *text = selected > 0
                       ? [NSString stringWithFormat:@"%lu of %lu selected", (unsigned long)selected,
                                                    (unsigned long)count]
                       : GWItemCountText(count);
  NSNumber *free = [[[NSFileManager defaultManager] attributesOfFileSystemForPath:folder error:NULL]
      objectForKey:NSFileSystemFreeSize];
  if (free != nil) {
    text =
        [text stringByAppendingFormat:@", %@ available", GWSizeText([free unsignedLongLongValue])];
  }
  return text;
}

- (void)setText:(NSString *)text
{
  if (![text isEqualToString:_text]) {
    _text = [text copy];
    [self setNeedsDisplay:YES];
  }
}

- (void)drawRect:(NSRect)dirty
{
  /* The toolbar's own gradient, as in the old application (S-VIEW-348). */
  [[GSTheme theme] drawToolbarRect:dirty frame:[self bounds] borderMask:GSToolbarViewTopBorder];
  NSMutableParagraphStyle *centred = [[NSMutableParagraphStyle alloc] init];
  [centred setAlignment:NSCenterTextAlignment];
  NSDictionary *attributes =
      @{ NSFontAttributeName : ChromeFont(), NSParagraphStyleAttributeName : centred };
  CGFloat height = [_text sizeWithAttributes:attributes].height;
  [_text drawInRect:NSMakeRect(0, floor((NSHeight([self bounds]) - 1 - height) / 2),
                               NSWidth([self bounds]), height)
      withAttributes:attributes];
}

@end

#pragma mark - Preview pane

@implementation GWPreviewPane {
  /* (T-035) The compact preview of Look Inside, built for one frame
   * (S-LOOK-200, S-LOOK-202), and the button to the Info window. */
  NSView *_preview;
  NSButton *_moreInfo;
  NSUInteger _count;
}

- (BOOL)isFlipped
{
  return YES;
}

- (void)setItem:(GWItem *)item
{
  [self setItems:item != nil ? @[ item ] : @[]];
}

- (void)setItems:(NSArray *)items
{
  GWItem *item = [items count] == 1 ? [items firstObject] : nil;
  BOOL same = _count == [items count] &&
              (item == nil ? _item == nil : [item.path isEqualToString:_item.path]);
  _item = item;
  _count = [items count];
  if (!same) {
    [self rebuild];
  }
}

- (void)setFrameSize:(NSSize)size
{
  BOOL changed = !NSEqualSizes(size, [self frame].size);
  [super setFrameSize:size];
  if (changed) {
    [self rebuild];
  }
}

- (void)setHidden:(BOOL)hidden
{
  BOOL showing = [self isHidden] && !hidden;
  [super setHidden:hidden];
  if (showing) {
    [self rebuild];
  }
}

- (void)rebuild
{
  [_preview removeFromSuperview];
  _preview = nil;
  if ([self isHidden]) {
    /* A hidden pane builds nothing; it is built when it shows. */
    return;
  }
  if (_moreInfo == nil) {
    _moreInfo = [[NSButton alloc] initWithFrame:NSZeroRect];
    [_moreInfo setTitle:@"More Info..."];
    [_moreInfo setFont:ChromeFont()];
    [_moreInfo setBezelStyle:NSRoundedBezelStyle];
    [_moreInfo setTarget:self];
    [_moreInfo setAction:@selector(moreInfo:)];
    [_moreInfo sizeToFit];
    [self addSubview:_moreInfo];
  }
  NSRect bounds = [self bounds];
  NSSize button = [_moreInfo frame].size;
  [_moreInfo setFrameOrigin:NSMakePoint(floor((NSWidth(bounds) - button.width) / 2),
                                        NSHeight(bounds) - button.height - 8)];
  [_moreInfo setHidden:_item == nil];
  if (_item != nil && NSHeight(bounds) > button.height + 40) {
    NSRect area = NSMakeRect(1, 0, NSWidth(bounds) - 1, NSHeight(bounds) - button.height - 16);
    _preview = [GWLookInsidePreview viewForPath:_item.path frame:area style:GWPreviewStyleCompact];
    if (_preview != nil) {
      [self addSubview:_preview];
    }
  }
  [self setNeedsDisplay:YES];
}

- (void)moreInfo:(id)sender
{
  if (_item != nil) {
    [[GWInspector sharedInspector] showInfoForPaths:@[ _item.path ]];
  }
}

- (void)drawRect:(NSRect)dirty
{
  [[NSColor colorWithCalibratedWhite:0.96 alpha:1] set];
  NSRectFill(dirty);
  [[NSColor grayColor] set];
  NSRectFill(NSMakeRect(0, 0, 1, NSHeight([self bounds])));
  if (_count < 2) {
    return;
  }
  /* Several items get no preview, only their count. */
  NSMutableParagraphStyle *centred = [[NSMutableParagraphStyle alloc] init];
  [centred setAlignment:NSCenterTextAlignment];
  NSString *text = [NSString stringWithFormat:@"%lu items", (unsigned long)_count];
  [text drawInRect:NSMakeRect(8, floor(NSHeight([self bounds]) / 2) - 8,
                              NSWidth([self bounds]) - 16, 18)
      withAttributes:@{
        NSFontAttributeName : ChromeFont(),
        NSParagraphStyleAttributeName : centred
      }];
}

@end

#pragma mark - Carousel

@implementation GWCarouselView

- (void)setFrontItem:(GWItem *)item
{
  _frontItem = item;
  [self setNeedsDisplay:YES];
}

- (void)setItems:(NSArray *)items
{
  _items = [items copy];
  [self setNeedsDisplay:YES];
}

- (void)drawRect:(NSRect)dirty
{
  [[NSColor blackColor] set];
  NSRectFill(dirty);
  if ([_items count] == 0) {
    return;
  }
  NSUInteger front =
      _frontItem != nil ? [[_items valueForKey:@"identity"] indexOfObject:_frontItem.identity] : 0;
  if (front == NSNotFound) {
    front = 0;
  }
  NSRect bounds = [self bounds];
  CGFloat big = MIN(128, NSHeight(bounds) - 24);
  CGFloat small = big * 0.6;
  CGFloat cx = NSMidX(bounds), cy = NSMidY(bounds) + 8;
  /* Neighbours first, the front item on top of them. */
  for (NSInteger offset = 4; offset >= 1; offset--) {
    for (NSInteger side = -1; side <= 1; side += 2) {
      NSInteger index = (NSInteger)front + side * offset;
      if (index < 0 || index >= (NSInteger)[_items count]) {
        continue;
      }
      CGFloat x = cx + side * (big / 2 + offset * small * 0.7) - small / 2;
      [GWIconForItem([_items objectAtIndex:(NSUInteger)index], small)
          drawInRect:NSMakeRect(x, cy - small / 2, small, small)
            fromRect:NSZeroRect
           operation:NSCompositeSourceOver
            fraction:0.7];
    }
  }
  GWItem *item = [_items objectAtIndex:front];
  [GWIconForItem(item, big) drawInRect:NSMakeRect(cx - big / 2, cy - big / 2, big, big)
                              fromRect:NSZeroRect
                             operation:NSCompositeSourceOver
                              fraction:1.0];
  NSMutableParagraphStyle *centred = [[NSMutableParagraphStyle alloc] init];
  [centred setAlignment:NSCenterTextAlignment];
  [item.displayName drawInRect:NSMakeRect(0, 4, NSWidth(bounds), 16)
                withAttributes:@{
                  NSFontAttributeName : ChromeFont(),
                  NSForegroundColorAttributeName : [NSColor whiteColor],
                  NSParagraphStyleAttributeName : centred
                }];
}

@end
