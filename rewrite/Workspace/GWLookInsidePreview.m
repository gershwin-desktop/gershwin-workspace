/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWLookInsidePreview.h"
#import "GWExternalTool.h"
#import "GWLayoutHost.h"
#import <objc/runtime.h>

/* A text preview shows this much of the file (S-LOOK-101). */
static const NSUInteger TextLimit = 512 * 1024;
/* A PDF preview shows this many pages (S-LOOK-103). */
static const NSUInteger PDFPageLimit = 20;
/* A helper program gets this long for one file (S-LOOK-103, S-LOOK-104). */
static const NSTimeInterval HelperLimit = 20;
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
/* Drawn in place of the icon once known: cover art, an outside
 * previewer's picture (S-LOOK-105, S-LOOK-302). */
@property (nonatomic, strong) NSImage *picture;
/* Set when the view leaves its window: late results are dropped. */
@property (nonatomic, readonly) BOOL cancelled;
/* Room kept free under the facts, for a Play button. */
@property (nonatomic) CGFloat bottomRoom;
/* A sound being played stops when the view goes (S-LOOK-010). */
@property (nonatomic, strong) NSSound *sound;
@end

@implementation GWFactsView {
  GWItem *_item;
  GWPreviewStyle _style;
  NSString *_count;
  NSString *_size;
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

- (void)viewWillMoveToWindow:(NSWindow *)window
{
  [super viewWillMoveToWindow:window];
  /* Closing stops the background work (S-LOOK-010).  Being put into a view
   * that is not in a window yet is no close. */
  if (window == nil && [self window] != nil) {
    _cancelled = YES;
    [_sound stop];
    _sound = nil;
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

- (void)setPicture:(NSImage *)picture
{
  if (_cancelled) {
    return;
  }
  _picture = picture;
  [self setNeedsDisplay:YES];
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
  CGFloat text = lineHeight * [lines count] + 12 + _bottomRoom;
  CGFloat side = floor(MIN(MIN(LargestIcon, NSWidth(bounds) - 24), NSHeight(bounds) - text - 24));
  side = MAX(side, 16);
  CGFloat top = MAX(12, floor((NSHeight(bounds) - side - text) / 2));
  NSRect box = NSMakeRect(floor((NSWidth(bounds) - side) / 2), top, side, side);
  if (_picture != nil && [_picture size].width > 0 && [_picture size].height > 0) {
    /* The picture keeps its shape inside the icon's square. */
    NSSize size = [_picture size];
    CGFloat scale = MIN(side / size.width, side / size.height);
    NSRect fit = NSMakeRect(0, 0, floor(size.width * scale), floor(size.height * scale));
    fit.origin.x = NSMinX(box) + floor((side - NSWidth(fit)) / 2);
    fit.origin.y = NSMinY(box) + floor((side - NSHeight(fit)) / 2);
    [_picture drawInRect:fit
                fromRect:NSZeroRect
               operation:NSCompositeSourceOver
                fraction:1.0
          respectFlipped:YES
                   hints:nil];
  }
  else {
    GWDrawImageUpright(GWIconForItem(_item, side), box, 1.0);
  }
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

#pragma mark - Audio (S-LOOK-105)

/* Reads the cover art off the main thread and plays the sound. */
@interface GWAudioPreview : NSObject
@property (nonatomic, weak) GWFactsView *view;
@property (nonatomic, copy) NSString *path;
@end

@implementation GWAudioPreview

- (void)readCover:(id)unused
{
  @autoreleasepool {
    NSFileHandle *file = [NSFileHandle fileHandleForReadingAtPath:_path];
    NSData *head = [file readDataOfLength:GWCoverArtHeadLength];
    [file closeFile];
    NSData *art = GWEmbeddedCoverArt(head);
    NSImage *picture = art != nil ? [[NSImage alloc] initWithData:art] : nil;
    if (picture != nil) {
      [self performSelectorOnMainThread:@selector(showPicture:)
                             withObject:picture
                          waitUntilDone:NO];
    }
  }
}

- (void)showPicture:(NSImage *)picture
{
  GWFactsView *view = _view;
  if (!view.cancelled) {
    view.picture = picture;
  }
}

- (void)play:(NSButton *)button
{
  GWFactsView *view = _view;
  if (view.sound != nil && [view.sound isPlaying]) {
    [view.sound stop];
    [button setTitle:@"Play"];
    return;
  }
  view.sound = [[NSSound alloc] initWithContentsOfFile:_path byReference:YES];
  if ([view.sound play]) {
    [button setTitle:@"Stop"];
  }
}

@end

@interface GWAudioGenerator : NSObject <GWPreviewGenerator>
@end

@implementation GWAudioGenerator
- (NSView *)viewForPath:(NSString *)path frame:(NSRect)frame style:(GWPreviewStyle)style
{
  GWFactsView *view = [[GWFactsView alloc] initWithFrame:frame path:path style:style];
  GWAudioPreview *preview = [[GWAudioPreview alloc] init];
  preview.view = view;
  preview.path = path;
  [NSThread detachNewThreadSelector:@selector(readCover:) toTarget:preview withObject:nil];
  /* Play only where the system has a player for the format. */
  NSString *extension = [[path pathExtension] lowercaseString];
  BOOL playable = NO;
  for (NSString *type in [NSSound soundUnfilteredFileTypes]) {
    if ([[type lowercaseString] isEqualToString:extension]) {
      playable = YES;
    }
  }
  if (playable) {
    NSButton *play = [[NSButton alloc] initWithFrame:NSZeroRect];
    [play setTitle:@"Play"];
    [play setBezelStyle:NSRoundedBezelStyle];
    [play setFont:FactsFont(style)];
    [play sizeToFit];
    NSSize size = [play frame].size;
    size.width = MAX(size.width, 80);
    [play setFrame:NSMakeRect(floor((NSWidth(frame) - size.width) / 2),
                              NSHeight(frame) - size.height - 12, size.width, size.height)];
    [play setTarget:preview];
    [play setAction:@selector(play:)];
    [view addSubview:play];
    view.bottomRoom = size.height + 12;
    /* The button's target lives as long as the view. */
    objc_setAssociatedObject(view, @selector(play:), preview, OBJC_ASSOCIATION_RETAIN);
  }
  return view;
}
@end

#pragma mark - PDF pages and video posters (S-LOOK-103, S-LOOK-104)

/* The pictures a helper program wrote into a fresh folder, in name order;
 * the folder is removed.  nil when the program is absent or fails. */
static NSArray *HelperPictures(NSString *program, NSArray * (^arguments)(NSString *folder))
{
  NSString *tool = GWFindTool(program);
  if (tool == nil) {
    return nil;
  }
  NSFileManager *files = [NSFileManager defaultManager];
  NSString *folder = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[@"gwpreview-"
                                         stringByAppendingString:[[NSProcessInfo processInfo]
                                                                     globallyUniqueString]]];
  [files createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:NULL];
  NSMutableArray *pictures = nil;
  if (GWRunTool(tool, arguments(folder), HelperLimit)) {
    pictures = [NSMutableArray array];
    for (NSString *name in [[files contentsOfDirectoryAtPath:folder error:NULL]
             sortedArrayUsingSelector:@selector(compare:)]) {
      /* Read whole, so the pictures outlive the folder. */
      NSData *data = [NSData dataWithContentsOfFile:[folder stringByAppendingPathComponent:name]];
      NSImage *picture = data != nil ? [[NSImage alloc] initWithData:data] : nil;
      if (picture != nil) {
        [pictures addObject:picture];
      }
    }
  }
  [files removeItemAtPath:folder error:NULL];
  return [pictures count] > 0 ? pictures : nil;
}

/* The pages one below the other, centered, each scaled down only when wider
 * than the view; built for one width and never resized. */
@interface GWPageStackView : NSView
- (instancetype)initWithWidth:(CGFloat)width pages:(NSArray *)pages;
@end

@implementation GWPageStackView {
  NSArray *_pages;
  NSArray *_rects;
}

- (instancetype)initWithWidth:(CGFloat)width pages:(NSArray *)pages
{
  self = [super initWithFrame:NSZeroRect];
  if (self == nil) {
    return nil;
  }
  _pages = pages;
  NSMutableArray *rects = [NSMutableArray array];
  CGFloat y = 8;
  for (NSImage *page in pages) {
    NSSize size = [page size];
    CGFloat scale = MIN(1, (width - 16) / MAX(size.width, 1));
    NSSize fitted = NSMakeSize(floor(size.width * scale), floor(size.height * scale));
    [rects addObject:[NSValue valueWithRect:NSMakeRect(floor((width - fitted.width) / 2), y,
                                                       fitted.width, fitted.height)]];
    y += fitted.height + 8;
  }
  _rects = rects;
  [self setFrame:NSMakeRect(0, 0, width, y)];
  return self;
}

- (BOOL)isFlipped
{
  return YES;
}

- (void)drawRect:(NSRect)dirty
{
  [[NSColor colorWithCalibratedWhite:0.85 alpha:1] set];
  NSRectFill(dirty);
  for (NSUInteger i = 0; i < [_pages count]; i++) {
    NSRect rect = [[_rects objectAtIndex:i] rectValue];
    if (NSIntersectsRect(rect, dirty)) {
      NSImage *page = [_pages objectAtIndex:i];
      [page drawInRect:rect
                fromRect:NSZeroRect
               operation:NSCompositeSourceOver
                fraction:1.0
          respectFlipped:YES
                   hints:nil];
    }
  }
}

@end

/* The icon and facts, with the pages or poster set in when a worker has
 * made them (S-LOOK-204); a result for a view that is gone is dropped. */
@interface GWHelperPreview : NSObject
@property (nonatomic, weak) NSView *container;
@property (nonatomic, weak) GWFactsView *facts;
@property (nonatomic, copy) NSString *path;
@property (nonatomic) BOOL video;
@end

@implementation GWHelperPreview

- (void)run:(id)unused
{
  @autoreleasepool {
    id result = _video ? [GWLookInsidePreview posterFrameOfVideoAtPath:_path]
                       : [GWLookInsidePreview pageImagesOfPDFAtPath:_path];
    if (result != nil) {
      [self performSelectorOnMainThread:@selector(show:) withObject:result waitUntilDone:NO];
    }
  }
}

- (void)show:(id)result
{
  GWFactsView *facts = _facts;
  NSView *container = _container;
  if (facts == nil || facts.cancelled) {
    return;
  }
  if (_video) {
    facts.picture = result;
    return;
  }
  NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:[container bounds]];
  [scroll setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
  [scroll setHasVerticalScroller:YES];
  [scroll setBorderType:NSNoBorder];
  [scroll setDocumentView:[[GWPageStackView alloc] initWithWidth:[scroll contentSize].width
                                                           pages:result]];
  [container addSubview:scroll];
}

@end

/* Icon and facts now; the pages (PDF) or the poster (video) when ready. */
@interface GWHelperGenerator : NSObject <GWPreviewGenerator>
@property (nonatomic) BOOL video;
@end

@implementation GWHelperGenerator
- (NSView *)viewForPath:(NSString *)path frame:(NSRect)frame style:(GWPreviewStyle)style
{
  GWFactsView *facts = [[GWFactsView alloc] initWithFrame:frame path:path style:style];
  GWHelperPreview *job = [[GWHelperPreview alloc] init];
  job.facts = facts;
  job.path = path;
  job.video = _video;
  NSView *view = facts;
  if (!_video) {
    view = [[NSView alloc] initWithFrame:frame];
    [facts setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
    [view addSubview:facts];
  }
  job.container = view;
  [NSThread detachNewThreadSelector:@selector(run:) toTarget:job withObject:nil];
  /* The view holds its job; the job holds the view weakly. */
  objc_setAssociatedObject(facts, @selector(run:), job, OBJC_ASSOCIATION_RETAIN);
  return view;
}
@end

#pragma mark - Outside previewers (S-LOOK-302)

/* An outside generator is called off the main thread and has this long. */
static const NSTimeInterval PlugInLimit = 2.0;

@interface GWPlugInPreview : NSObject
@property (nonatomic, strong) id<GWPreviewPlugIn> plugIn;
@property (nonatomic, weak) GWFactsView *view;
@property (nonatomic, copy) NSString *path;
@property (nonatomic) NSSize size;
@property (nonatomic, strong) NSDate *started;
@end

@implementation GWPlugInPreview

- (void)run:(id)unused
{
  @autoreleasepool {
    NSImage *image = nil;
    @try {
      image = [_plugIn previewImageForPath:_path maximumSize:_size];
    }
    @catch (NSException *e) {
      NSLog(@"previewer for %@ failed: %@", _path, [e reason]);
      image = nil;
    }
    if ([image isKindOfClass:[NSImage class]]) {
      [self performSelectorOnMainThread:@selector(show:) withObject:image waitUntilDone:NO];
    }
  }
}

- (void)show:(NSImage *)image
{
  GWFactsView *view = _view;
  /* Past the limit the generic preview stays for this file. */
  if (-[_started timeIntervalSinceNow] <= PlugInLimit && !view.cancelled) {
    view.picture = image;
  }
}

@end

@interface GWPlugInGenerator : NSObject <GWPreviewGenerator>
@property (nonatomic, strong) id<GWPreviewPlugIn> plugIn;
@end

@implementation GWPlugInGenerator
- (NSView *)viewForPath:(NSString *)path frame:(NSRect)frame style:(GWPreviewStyle)style
{
  GWFactsView *view = [[GWFactsView alloc] initWithFrame:frame path:path style:style];
  GWPlugInPreview *job = [[GWPlugInPreview alloc] init];
  job.plugIn = _plugIn;
  job.view = view;
  job.path = path;
  job.size = NSMakeSize(MIN(NSWidth(frame), LargestIcon), MIN(NSHeight(frame), LargestIcon));
  job.started = [NSDate date];
  [NSThread detachNewThreadSelector:@selector(run:) toTarget:job withObject:nil];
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

/* The compact style: the first page of a document (S-LOOK-203), upright,
 * letter shaped, framed and shadowed.  The text is set at 9 points of a
 * letter page and drawn at twice the size into a picture shown at half,
 * because a text view drawn scaled down piles its glyphs. */
@interface GWTextPageView : NSView
- (instancetype)initWithFrame:(NSRect)frame text:(NSString *)text;
@end

@implementation GWTextPageView {
  NSString *_text;
  NSImage *_page;
}

- (instancetype)initWithFrame:(NSRect)frame text:(NSString *)text
{
  self = [super initWithFrame:frame];
  if (self != nil) {
    _text = [text copy];
  }
  return self;
}

- (BOOL)isFlipped
{
  return YES;
}

- (NSRect)pageRect
{
  NSRect area = NSInsetRect([self bounds], 12, 12);
  CGFloat ratio = 8.5 / 11.0;
  CGFloat height = MIN(NSHeight(area), NSWidth(area) / ratio);
  CGFloat width = floor(height * ratio);
  height = floor(height);
  return NSMakeRect(floor(NSMidX(area) - width / 2), floor(NSMidY(area) - height / 2), width,
                    height);
}

- (NSImage *)renderPage:(NSSize)size
{
  /* Twice the size shown; a letter page is 612 points wide. */
  NSSize big = NSMakeSize(size.width * 2, size.height * 2);
  CGFloat scale = big.width / 612.0;
  NSImage *image = [[NSImage alloc] initWithSize:big];
  [image lockFocus];
  [[NSColor whiteColor] set];
  NSRectFill(NSMakeRect(0, 0, big.width, big.height));
  CGFloat margin = 54 * scale;
  NSMutableParagraphStyle *style = [[NSMutableParagraphStyle alloc] init];
  [style setLineBreakMode:NSLineBreakByWordWrapping];
  [_text drawInRect:NSMakeRect(margin, margin, big.width - 2 * margin, big.height - 2 * margin)
      withAttributes:@{
        NSFontAttributeName : [NSFont userFixedPitchFontOfSize:9 * scale],
        NSParagraphStyleAttributeName : style,
        NSForegroundColorAttributeName : [NSColor blackColor]
      }];
  [image unlockFocus];
  return image;
}

- (void)drawRect:(NSRect)dirty
{
  NSRect page = [self pageRect];
  if (NSWidth(page) < 8 || NSHeight(page) < 8) {
    return;
  }
  if (_page == nil ||
      !NSEqualSizes([_page size], NSMakeSize(NSWidth(page) * 2, NSHeight(page) * 2))) {
    _page = [self renderPage:page.size];
  }
  [[NSColor colorWithCalibratedWhite:0 alpha:0.25] set];
  NSRectFillUsingOperation(NSOffsetRect(page, 3, 3), NSCompositeSourceOver);
  [_page drawInRect:page
            fromRect:NSZeroRect
           operation:NSCompositeSourceOver
            fraction:1.0
      respectFlipped:YES
               hints:nil];
  [[NSColor grayColor] set];
  NSFrameRect(page);
}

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
  if (style == GWPreviewStyleCompact) {
    /* A page holds far less than the read; the rest is not laid out. */
    NSString *page = [string length] > 6000 ? [string substringToIndex:6000] : string;
    return [[GWTextPageView alloc] initWithFrame:frame text:page ?: @""];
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
  [Generators setObject:[[GWAudioGenerator alloc] init] forKey:@(GWPreviewKindAudio)];
  GWHelperGenerator *pdf = [[GWHelperGenerator alloc] init];
  GWHelperGenerator *video = [[GWHelperGenerator alloc] init];
  video.video = YES;
  [Generators setObject:pdf forKey:@(GWPreviewKindPDF)];
  [Generators setObject:video forKey:@(GWPreviewKindVideo)];
  /* Folders show icon and facts. */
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

/* The bundles of Library/Previewers in every domain, by the extensions
 * their Info.plist lists under GWPreviewExtensions; a bundle's code is
 * loaded only when a file of its type is first shown (S-LOOK-302). */
+ (id<GWPreviewPlugIn>)plugInForExtension:(NSString *)extension
{
  static NSMutableDictionary *bundles; /* extension -> bundle path */
  static NSMutableDictionary *loaded;  /* bundle path -> plug-in or NSNull */
  if (bundles == nil) {
    bundles = [NSMutableDictionary dictionary];
    loaded = [NSMutableDictionary dictionary];
    NSArray *libraries =
        NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSAllDomainsMask, YES);
    /* The user's domain comes first and wins. */
    for (NSString *library in [libraries reverseObjectEnumerator]) {
      NSString *folder = [library stringByAppendingPathComponent:@"Previewers"];
      for (NSString *name in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:folder
                                                                                 error:NULL]) {
        NSString *bundlePath = [folder stringByAppendingPathComponent:name];
        NSDictionary *info = [[NSBundle bundleWithPath:bundlePath] infoDictionary];
        id types = [info objectForKey:@"GWPreviewExtensions"];
        if (![types isKindOfClass:[NSArray class]]) {
          continue;
        }
        for (NSString *type in types) {
          if ([type isKindOfClass:[NSString class]]) {
            [bundles setObject:bundlePath forKey:[type lowercaseString]];
          }
        }
      }
    }
  }
  NSString *bundlePath = [extension length] > 0 ? [bundles objectForKey:extension] : nil;
  if (bundlePath == nil) {
    return nil;
  }
  id plugIn = [loaded objectForKey:bundlePath];
  if (plugIn == nil) {
    Class principal = [[NSBundle bundleWithPath:bundlePath] principalClass];
    plugIn = [principal instancesRespondToSelector:@selector(previewImageForPath:maximumSize:)]
                 ? [[principal alloc] init]
                 : nil;
    [loaded setObject:plugIn ?: [NSNull null] forKey:bundlePath];
  }
  return plugIn == [NSNull null] ? nil : plugIn;
}

+ (NSArray *)pageImagesOfPDFAtPath:(NSString *)path
{
  return HelperPictures(@"pdftoppm", ^NSArray *(NSString *folder) {
    return @[
      @"-f", @"1", @"-l", [NSString stringWithFormat:@"%lu", (unsigned long)PDFPageLimit], @"-r",
      @"96", @"-png", path, [folder stringByAppendingPathComponent:@"page"]
    ];
  });
}

+ (NSImage *)posterFrameOfVideoAtPath:(NSString *)path
{
  /* The thumbnail filter picks a typical frame of the first ones, not the
   * often black first frame. */
  return [HelperPictures(@"ffmpeg", ^NSArray *(NSString *folder) {
    return @[
      @"-v", @"error", @"-i", path, @"-vf", @"thumbnail,scale='min(512,iw)':-2", @"-frames:v", @"1",
      [folder stringByAppendingPathComponent:@"poster.png"]
    ];
  }) firstObject];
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
  id<GWPreviewGenerator> generator = [self generatorForKind:kind];
  if (kind == GWPreviewKindGeneric) {
    /* Outside previewers may add types the built-in ones leave generic. */
    id<GWPreviewPlugIn> plugIn = [self plugInForExtension:[[path pathExtension] lowercaseString]];
    if (plugIn != nil) {
      GWPlugInGenerator *outside = [[GWPlugInGenerator alloc] init];
      outside.plugIn = plugIn;
      generator = outside;
    }
  }
  NSView *view = nil;
  @try {
    view = [generator viewForPath:path frame:frame style:style];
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
