/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWLookInsidePreview.h"
#import "GWLayoutHost.h"

/* A text preview shows this much of the file (S-LOOK-101). */
static const NSUInteger TextLimit = 512 * 1024;
/* Drawn larger an icon only blurs (S-LOOK-107). */
static const CGFloat LargestIcon = 256;

static NSFont *FactsFont(GWPreviewStyle style)
{
  return [NSFont systemFontOfSize:style == GWPreviewStyleFull ? 13 : 11];
}

#pragma mark - Icon and facts

/* Icon, name, kind, size and date (S-LOOK-107, S-LOOK-108); a folder also
 * gets its item count and, once a worker has added it up, its size. */
@interface GWFactsView : NSView
- (instancetype)initWithFrame:(NSRect)frame path:(NSString *)path style:(GWPreviewStyle)style;
@end

@implementation GWFactsView {
  GWItem *_item;
  GWPreviewStyle _style;
  NSString *_count;
  NSString *_size;
  /* Set when the view leaves its window: a late size result is dropped. */
  BOOL _cancelled;
}

- (instancetype)initWithFrame:(NSRect)frame path:(NSString *)path style:(GWPreviewStyle)style
{
  self = [super initWithFrame:frame];
  if (self == nil) {
    return nil;
  }
  _item = [GWItem itemAtPath:path];
  _style = style;
  if (_item.kind == GWItemKindFolder) {
    NSUInteger count = 0;
    for (NSString *name in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:path
                                                                               error:NULL]) {
      /* What a folder window shows: dot files are not counted (S-LOOK-106). */
      if (![name hasPrefix:@"."] && ![GWHiddenPolicy isAlwaysHiddenName:name]) {
        count++;
      }
    }
    _count =
        count == 1 ? @"1 item" : [NSString stringWithFormat:@"%lu items", (unsigned long)count];
    _size = @"--";
    [NSThread detachNewThreadSelector:@selector(addUpSize:) toTarget:self withObject:path];
  }
  else {
    _size = GWSizeText(_item.size);
  }
  return self;
}

- (BOOL)isFlipped
{
  return YES;
}

- (void)viewDidMoveToWindow
{
  [super viewDidMoveToWindow];
  if ([self window] == nil) {
    /* Closing stops the background work (S-LOOK-010). */
    _cancelled = YES;
  }
}

- (void)addUpSize:(NSString *)path
{
  @autoreleasepool {
    unsigned long long total = 0;
    NSDirectoryEnumerator *walk = [[NSFileManager defaultManager] enumeratorAtPath:path];
    NSString *name;
    while (!_cancelled && (name = [walk nextObject]) != nil) {
      @autoreleasepool {
        total += [[walk fileAttributes] fileSize];
      }
    }
    if (!_cancelled) {
      [self performSelectorOnMainThread:@selector(showSize:) withObject:@(total) waitUntilDone:NO];
    }
  }
}

- (void)showSize:(NSNumber *)total
{
  if (_cancelled) {
    return;
  }
  _size = GWSizeText([total unsignedLongLongValue]);
  [self setNeedsDisplay:YES];
}

- (void)drawRect:(NSRect)dirty
{
  NSRect bounds = [self bounds];
  NSFont *font = FactsFont(_style);
  CGFloat lineHeight = ceil([font defaultLineHeightForFont]) + 3;
  NSMutableArray *lines =
      [NSMutableArray arrayWithObjects:_item.displayName ?: @"", _item.kindDescription ?: @"", nil];
  if (_count != nil) {
    [lines addObject:_count];
  }
  [lines addObject:_size ?: @""];
  [lines addObject:GWDateText(_item.modificationDate, NO)];
  CGFloat text = lineHeight * [lines count] + 12;
  CGFloat side = floor(MIN(MIN(LargestIcon, NSWidth(bounds) - 24), NSHeight(bounds) - text - 24));
  side = MAX(side, 16);
  CGFloat top = MAX(12, floor((NSHeight(bounds) - side - text) / 2));
  NSImage *icon = GWIconForItem(_item, side);
  [icon drawInRect:NSMakeRect(floor((NSWidth(bounds) - side) / 2), top, side, side)
          fromRect:NSZeroRect
         operation:NSCompositeSourceOver
          fraction:1.0];
  NSMutableParagraphStyle *centred = [[NSMutableParagraphStyle alloc] init];
  [centred setAlignment:NSCenterTextAlignment];
  [centred setLineBreakMode:NSLineBreakByTruncatingMiddle];
  CGFloat y = top + side + 12;
  for (NSUInteger i = 0; i < [lines count]; i++) {
    NSFont *lineFont = i == 0 ? [NSFont boldSystemFontOfSize:[font pointSize]] : font;
    [[lines objectAtIndex:i] drawInRect:NSMakeRect(8, y, NSWidth(bounds) - 16, lineHeight)
                         withAttributes:@{
                           NSFontAttributeName : lineFont,
                           NSParagraphStyleAttributeName : centred
                         }];
    y += lineHeight;
  }
}

@end

#pragma mark - Generators

@interface GWGenericGenerator : NSObject <GWPreviewGenerator>
@end

@implementation GWGenericGenerator
- (NSView *)viewForPath:(NSString *)path frame:(NSRect)frame style:(GWPreviewStyle)style
{
  return [[GWFactsView alloc] initWithFrame:frame path:path style:style];
}
@end

@interface GWImageGenerator : NSObject <GWPreviewGenerator>
@end

@implementation GWImageGenerator
- (NSView *)viewForPath:(NSString *)path frame:(NSRect)frame style:(GWPreviewStyle)style
{
  NSImage *image = [[NSImage alloc] initWithContentsOfFile:path];
  if (image == nil) {
    return nil;
  }
  /* At its own size, scaled down only to fit, so a small picture stays
   * sharp (S-LOOK-100). */
  NSImageView *view = [[NSImageView alloc] initWithFrame:frame];
  [view setImageScaling:NSImageScaleProportionallyDown];
  [view setImageFrameStyle:NSImageFrameNone];
  [view setEditable:NO];
  [view setImage:image];
  return view;
}
@end

/* Text and rich text share the scrolling, read-only text view. */
static NSScrollView *TextScroller(NSRect frame, NSTextView **textView)
{
  NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:frame];
  [scroll setHasVerticalScroller:YES];
  [scroll setBorderType:NSNoBorder];
  NSSize size = [scroll contentSize];
  NSTextView *text = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, size.width, size.height)];
  /* At its defaults the text view grows to its container and paints
   * outside the clip view; its minimum height is the scroll area's
   * (S-LOOK-109, Q-C-0212, libs-gui). */
  [text setMinSize:NSMakeSize(0, size.height)];
  [text setMaxSize:NSMakeSize(FLT_MAX, FLT_MAX)];
  [text setVerticallyResizable:YES];
  [text setHorizontallyResizable:NO];
  [text setAutoresizingMask:NSViewWidthSizable];
  [[text textContainer] setWidthTracksTextView:YES];
  [text setEditable:NO];
  [text setSelectable:YES];
  [scroll setDocumentView:text];
  *textView = text;
  return scroll;
}

@interface GWTextGenerator : NSObject <GWPreviewGenerator>
@end

@implementation GWTextGenerator
- (NSView *)viewForPath:(NSString *)path frame:(NSRect)frame style:(GWPreviewStyle)style
{
  NSFileHandle *file = [NSFileHandle fileHandleForReadingAtPath:path];
  NSData *data = [file readDataOfLength:TextLimit];
  [file closeFile];
  NSString *string = nil;
  /* A read that ends inside a character drops up to three bytes. */
  for (NSUInteger drop = 0; drop <= 3 && string == nil && drop <= [data length]; drop++) {
    string = [[NSString alloc] initWithBytes:[data bytes]
                                      length:[data length] - drop
                                    encoding:NSUTF8StringEncoding];
  }
  if (string == nil) {
    string = [[NSString alloc] initWithData:data encoding:NSISOLatin1StringEncoding];
  }
  NSTextView *text;
  NSScrollView *scroll = TextScroller(frame, &text);
  [text setFont:[NSFont userFixedPitchFontOfSize:style == GWPreviewStyleFull ? 12 : 9]];
  [text setString:string ?: @""];
  return scroll;
}
@end

@interface GWRichTextGenerator : NSObject <GWPreviewGenerator>
@end

@implementation GWRichTextGenerator
- (NSView *)viewForPath:(NSString *)path frame:(NSRect)frame style:(GWPreviewStyle)style
{
  NSTextView *text;
  NSScrollView *scroll = TextScroller(frame, &text);
  if (![text readRTFDFromFile:path]) {
    return nil;
  }
  [text setEditable:NO];
  return scroll;
}
@end

#pragma mark - Registry

@implementation GWLookInsidePreview

static NSMutableDictionary *Generators;

+ (void)initialize
{
  if (self != [GWLookInsidePreview class]) {
    return;
  }
  Generators = [NSMutableDictionary dictionary];
  [Generators setObject:[[GWImageGenerator alloc] init] forKey:@(GWPreviewKindImage)];
  [Generators setObject:[[GWTextGenerator alloc] init] forKey:@(GWPreviewKindText)];
  [Generators setObject:[[GWRichTextGenerator alloc] init] forKey:@(GWPreviewKindRichText)];
  /* Folders, PDF, audio and video show icon and facts; page and poster
   * pictures need optional external tools (S-LOOK-103, S-LOOK-104). */
  [Generators setObject:[[GWGenericGenerator alloc] init] forKey:@(GWPreviewKindGeneric)];
}

+ (NSSet *)imageExtensions
{
  static NSSet *extensions;
  if (extensions == nil) {
    NSMutableSet *set = [NSMutableSet set];
    for (NSString *type in [NSImage imageFileTypes]) {
      [set addObject:[type lowercaseString]];
    }
    /* The image class reads no PDF in this toolkit (S-LOOK-103). */
    [set removeObject:@"pdf"];
    extensions = set;
  }
  return extensions;
}

+ (void)registerGenerator:(id<GWPreviewGenerator>)generator forKind:(GWPreviewKind)kind
{
  [Generators setObject:generator forKey:@(kind)];
}

+ (id<GWPreviewGenerator>)generatorForKind:(GWPreviewKind)kind
{
  return [Generators objectForKey:@(kind)] ?: [Generators objectForKey:@(GWPreviewKindGeneric)];
}

+ (NSView *)viewForPath:(NSString *)path frame:(NSRect)frame style:(GWPreviewStyle)style
{
  GWPreviewKind kind = GWPreviewKindOfPath(path, [self imageExtensions]);
  if (kind == GWPreviewKindNone) {
    return nil;
  }
  NSView *view = nil;
  @try {
    view = [[self generatorForKind:kind] viewForPath:path frame:frame style:style];
  }
  @catch (NSException *e) {
    /* A preview never breaks selection or opening (S-LOOK-111). */
    NSLog(@"preview of %@ failed: %@", path, [e reason]);
  }
  if (view == nil) {
    view = [[self generatorForKind:GWPreviewKindGeneric] viewForPath:path frame:frame style:style];
  }
  return view;
}

@end
