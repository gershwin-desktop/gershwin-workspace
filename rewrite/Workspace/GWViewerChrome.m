/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWViewerChrome.h"
#import "GWInspector.h"
#import "GWLayoutHost.h"
#import "GWLookInsidePreview.h"

static NSFont *ChromeFont(void)
{
  return [NSFont systemFontOfSize:11];
}

#pragma mark - Toolbar

@interface GWToolbarView () <NSTextFieldDelegate>
@end

@implementation GWToolbarView {
  NSMutableArray *_entries; /* {label, views} */
  NSTextField *_search;
}

- (instancetype)initWithFrame:(NSRect)frame
{
  self = [super initWithFrame:frame];
  if (self == nil) {
    return nil;
  }
  _entries = [NSMutableArray array];
  /* The default set (S-VIEW-309): Back and Forward, view mode, Look
   * Inside, Action, then Search at the right. */
  CGFloat x = 8;
  x = [self addEntry:@"Back" buttons:@[ @[ @"<", @"goBack:" ] ] at:x];
  x = [self addEntry:@"Forward" buttons:@[ @[ @">", @"goForward:" ] ] at:x];
  x += 12;
  x = [self addEntry:@"View"
             buttons:@[
               @[ @"Icons", @"viewAsIcons:" ], @[ @"List", @"viewAsList:" ],
               @[ @"Columns", @"viewAsColumns:" ], @[ @"Flow", @"viewAsFlow:" ]
             ]
                  at:x];
  x += 12;
  x = [self addEntry:@"Look Inside" buttons:@[ @[ @"Look Inside", @"lookInside:" ] ] at:x];
  x = [self addEntry:@"Action" buttons:@[ @[ @"Action", @"showActionMenu:" ] ] at:x];
  _search = [[NSTextField alloc] initWithFrame:NSMakeRect(NSWidth(frame) - 158, 6, 150, 22)];
  [_search setAutoresizingMask:NSViewMinXMargin];
  [_search setDelegate:self];
  [_search setFont:ChromeFont()];
  [self addSubview:_search];
  [_entries addObject:@{ @"label" : @"Search", @"views" : @[ _search ] }];
  return self;
}

- (CGFloat)addEntry:(NSString *)label buttons:(NSArray *)buttons at:(CGFloat)x
{
  NSMutableArray *views = [NSMutableArray array];
  for (NSArray *spec in buttons) {
    NSString *title = [spec objectAtIndex:0];
    CGFloat width = MAX(
        26, ceil([title sizeWithAttributes:@{ NSFontAttributeName : ChromeFont() }].width) + 16);
    NSButton *button = [[NSButton alloc] initWithFrame:NSMakeRect(x, 6, width, 22)];
    [button setTitle:title];
    [button setFont:ChromeFont()];
    [button setBezelStyle:NSRoundedBezelStyle];
    [button setAction:NSSelectorFromString([spec objectAtIndex:1])];
    [self addSubview:button];
    [views addObject:button];
    x += width + 2;
  }
  [_entries addObject:@{ @"label" : label, @"views" : views }];
  return x + 4;
}

- (void)setValidator:(id<GWToolbarValidator>)validator
{
  _validator = validator;
  for (NSDictionary *entry in _entries) {
    for (NSControl *view in [entry objectForKey:@"views"]) {
      if ([view isKindOfClass:[NSButton class]]) {
        [view setTarget:validator];
      }
    }
  }
}

- (void)validateItems
{
  for (NSDictionary *entry in _entries) {
    for (NSControl *view in [entry objectForKey:@"views"]) {
      if ([view isKindOfClass:[NSButton class]]) {
        [view setEnabled:[_validator validateToolbarAction:[view action]]];
      }
    }
  }
}

- (NSArray *)itemDescriptions
{
  NSMutableArray *items = [NSMutableArray array];
  for (NSDictionary *entry in _entries) {
    NSRect frame = NSZeroRect;
    BOOL enabled = NO;
    for (NSControl *view in [entry objectForKey:@"views"]) {
      frame = NSIsEmptyRect(frame) ? [view frame] : NSUnionRect(frame, [view frame]);
      enabled = enabled || [view isEnabled];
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

- (void)controlTextDidChange:(NSNotification *)note
{
  /* The text is read from the field itself (S-VIEW-311). */
  [_validator searchFieldChanged:[_search stringValue]];
}

- (void)drawRect:(NSRect)dirty
{
  [[NSColor controlColor] set];
  NSRectFill(dirty);
  [[NSColor grayColor] set];
  NSRectFill(NSMakeRect(0, 0, NSWidth([self bounds]), 1));
}

@end

#pragma mark - Path bar

@implementation GWPathBar

- (void)setPath:(NSString *)path
{
  /* Rebuilt only for another folder, so an open menu stays (S-VIEW-311). */
  if ([path isEqualToString:_path]) {
    return;
  }
  _path = [path copy];
  for (NSView *view in [[self subviews] copy]) {
    [view removeFromSuperview];
  }
  NSMutableArray *chain = [NSMutableArray array];
  for (NSString *p = path;[p length] > 0;) {
    [chain insertObject:p atIndex:0];
    if ([p isEqualToString:@"/"]) {
      break;
    }
    p = [p stringByDeletingLastPathComponent];
  }
  CGFloat x = 4;
  for (NSString *p in chain) {
    NSString *title = [p isEqualToString:@"/"] ? @"Computer" : [p lastPathComponent];
    CGFloat width =
        ceil([title sizeWithAttributes:@{ NSFontAttributeName : ChromeFont() }].width) + 24;
    NSButton *button =
        [[NSButton alloc] initWithFrame:NSMakeRect(x, 1, width, NSHeight([self bounds]) - 2)];
    [button setTitle:title];
    [button setFont:ChromeFont()];
    [button setBordered:NO];
    [button setImage:GWIconForItem([GWItem itemAtPath:p], 14)];
    [button setImagePosition:NSImageLeft];
    [button setToolTip:p];
    [button setTarget:self];
    [button setAction:@selector(componentClicked:)];
    [self addSubview:button];
    x += width + 6;
  }
}

- (void)componentClicked:(NSButton *)sender
{
  [_target showFolderFromChrome:[sender toolTip]];
}

- (void)drawRect:(NSRect)dirty
{
  [[NSColor controlColor] set];
  NSRectFill(dirty);
  [[NSColor grayColor] set];
  NSRectFill(NSMakeRect(0, NSHeight([self bounds]) - 1, NSWidth([self bounds]), 1));
}

@end

#pragma mark - Sidebar

@implementation GWSidebar {
  NSArray *_places;
}

- (instancetype)initWithFrame:(NSRect)frame
{
  self = [super initWithFrame:frame];
  if (self != nil) {
    [self rebuild];
  }
  return self;
}

- (BOOL)isFlipped
{
  return YES;
}

- (void)rebuild
{
  NSString *home = NSHomeDirectory();
  NSFileManager *fm = [NSFileManager defaultManager];
  NSMutableArray *places = [NSMutableArray array];
  /* Desktop, the home folder (always), then the standard folders that
   * exist; then the disks. */
  NSArray *names =
      @[ @"Desktop", @"", @"Documents", @"Downloads", @"Music", @"Pictures", @"Videos" ];
  for (NSString *name in names) {
    NSString *path = [name length] > 0 ? [home stringByAppendingPathComponent:name] : home;
    BOOL folder = NO;
    if ([name length] == 0 || ([fm fileExistsAtPath:path isDirectory:&folder] && folder)) {
      [places addObject:path];
    }
  }
  [places addObject:@"/"];
  _places = places;
  for (NSView *view in [[self subviews] copy]) {
    [view removeFromSuperview];
  }
  CGFloat y = 8;
  for (NSString *path in _places) {
    NSString *title = [path isEqualToString:@"/"] ? @"Computer" : [path lastPathComponent];
    NSButton *button =
        [[NSButton alloc] initWithFrame:NSMakeRect(6, y, NSWidth([self bounds]) - 12, 20)];
    [button setTitle:title];
    [button setFont:ChromeFont()];
    [button setBordered:NO];
    [button setAlignment:NSLeftTextAlignment];
    [button setImage:GWIconForItem([GWItem itemAtPath:path], 16)];
    [button setImagePosition:NSImageLeft];
    [button setToolTip:path];
    [button setTarget:self];
    [button setAction:@selector(placeClicked:)];
    [button setAutoresizingMask:NSViewWidthSizable];
    [self addSubview:button];
    y += 22;
  }
}

- (void)setHighlightedPath:(NSString *)path
{
  _highlightedPath = [path copy];
  [self setNeedsDisplay:YES];
}

- (void)placeClicked:(NSButton *)sender
{
  [_target showFolderFromChrome:[sender toolTip]];
}

- (void)drawRect:(NSRect)dirty
{
  [[NSColor colorWithCalibratedRed:0.9 green:0.92 blue:0.95 alpha:1] set];
  NSRectFill(dirty);
  for (NSButton *button in [self subviews]) {
    if ([[button toolTip] isEqualToString:_highlightedPath]) {
      [[NSColor colorWithCalibratedRed:0.75 green:0.8 blue:0.9 alpha:1] set];
      NSRectFill(NSInsetRect([button frame], -4, 0));
    }
  }
  [[NSColor grayColor] set];
  NSRectFill(NSMakeRect(NSWidth([self bounds]) - 1, 0, 1, NSHeight([self bounds])));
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
  [[NSColor controlColor] set];
  NSRectFill(dirty);
  [[NSColor grayColor] set];
  NSRectFill(NSMakeRect(0, NSHeight([self bounds]) - 1, NSWidth([self bounds]), 1));
  NSMutableParagraphStyle *centred = [[NSMutableParagraphStyle alloc] init];
  [centred setAlignment:NSCenterTextAlignment];
  [_text drawInRect:NSMakeRect(0, 3, NSWidth([self bounds]), NSHeight([self bounds]) - 5)
      withAttributes:@{
        NSFontAttributeName : ChromeFont(),
        NSParagraphStyleAttributeName : centred
      }];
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
