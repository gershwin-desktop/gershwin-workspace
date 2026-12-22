/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* What each kind of item shows in a preview (Search.md 2.2) and how the
 * registry of generators behaves (2.4): the views are built, not drawn. */

#import "../Platform/ApplicationTestSupport.h"
#import "GWExternalTool.h"
#import "GWLookInsidePreview.h"
#import "Testing.h"
#import <objc/runtime.h>

/* What the preview takes from the rest of the application; nothing is drawn here. */
NSImage *GWIconForItem(GWItem *item, CGFloat size)
{
  return nil;
}

static id FieldOf(id object, const char *name)
{
  Ivar ivar = class_getInstanceVariable([object class], name);
  return ivar != NULL ? object_getIvar(object, ivar) : nil;
}

/* A generator that fails the way a broken one would. */
@interface RaisingGenerator : NSObject <GWPreviewGenerator>
@end

@implementation RaisingGenerator
- (NSView *)viewForPath:(NSString *)path frame:(NSRect)frame style:(GWPreviewStyle)style
{
  [NSException raise:@"BrokenPreview" format:@"cannot build"];
  return nil;
}
@end

@interface NothingGenerator : NSObject <GWPreviewGenerator>
@end

@implementation NothingGenerator
- (NSView *)viewForPath:(NSString *)path frame:(NSRect)frame style:(GWPreviewStyle)style
{
  return nil;
}
@end

/* Answers a view of its own, so the test sees which generator was asked. */
@interface MarkerGenerator : NSObject <GWPreviewGenerator>
@property (nonatomic, copy) NSString *askedPath;
@end

@implementation MarkerGenerator
- (NSView *)viewForPath:(NSString *)path frame:(NSRect)frame style:(GWPreviewStyle)style
{
  self.askedPath = path;
  NSView *view = [[NSView alloc] initWithFrame:frame];
  [view setIdentifier:@"marker"];
  return [view autorelease];
}
@end

static NSData *SmallPNG(void)
{
  NSBitmapImageRep *rep =
      [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                              pixelsWide:8
                                              pixelsHigh:8
                                           bitsPerSample:8
                                         samplesPerPixel:4
                                                hasAlpha:YES
                                                isPlanar:NO
                                          colorSpaceName:NSCalibratedRGBColorSpace
                                             bytesPerRow:32
                                            bitsPerPixel:32];
  memset([rep bitmapData], 0x80, 8 * 32);
  NSData *png = [rep representationUsingType:NSPNGFileType properties:@{}];
  [rep release];
  return png;
}

static NSTextView *TextViewOf(NSView *view)
{
  if (![view isKindOfClass:[NSScrollView class]]) {
    return nil;
  }
  id document = [(NSScrollView *)view documentView];
  return [document isKindOfClass:[NSTextView class]] ? document : nil;
}

/* A PDF of count empty pages, written by hand; poppler repairs the missing
 * cross-reference table. */
static NSData *PagesPDF(NSUInteger count)
{
  NSMutableString *pdf =
      [NSMutableString stringWithString:@"%PDF-1.4\n1 0 obj<</Type/Catalog/Pages 2 0 R>>endobj\n"];
  NSMutableString *kids = [NSMutableString string];
  for (NSUInteger i = 0; i < count; i++) {
    [kids appendFormat:@"%lu 0 R ", (unsigned long)(3 + i)];
  }
  [pdf appendFormat:@"2 0 obj<</Type/Pages/Count %lu/Kids[%@]>>endobj\n", (unsigned long)count,
                    kids];
  for (NSUInteger i = 0; i < count; i++) {
    [pdf appendFormat:@"%lu 0 obj<</Type/Page/Parent 2 0 R/MediaBox[0 0 100 140]>>endobj\n",
                      (unsigned long)(3 + i)];
  }
  [pdf appendFormat:@"trailer<</Root 1 0 R/Size %lu>>\n%%%%EOF\n", (unsigned long)(3 + count)];
  return [pdf dataUsingEncoding:NSASCIIStringEncoding];
}

/* Runs the loop until done answers YES or seconds pass. */
static BOOL WaitFor(BOOL (^done)(void), NSTimeInterval seconds)
{
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:seconds];
  while (!done() && [limit timeIntervalSinceNow] > 0) {
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
  }
  return done();
}

static BOOL HasSubview(NSView *view, Class kind)
{
  for (NSView *sub in [view subviews]) {
    if ([sub isKindOfClass:kind]) {
      return YES;
    }
  }
  return NO;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  if (!StartApplicationServer()) {
    printf("SKIP: no private X server\n");
    return 0;
  }
  NSFileManager *files = [NSFileManager defaultManager];
  NSString *root = [[NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"gw-previews-%d-%lu", getpid(),
                                                                (unsigned long)random()]]
      stringByResolvingSymlinksInPath];
  [files createDirectoryAtPath:root withIntermediateDirectories:YES attributes:nil error:NULL];
  NSRect frame = NSMakeRect(0, 0, 400, 300);
  NSTextView *text = nil;
  NSView *facts = nil;
  NSString *bigPath = [root stringByAppendingPathComponent:@"big.txt"];
  NSString *cutPath = [root stringByAppendingPathComponent:@"cut.txt"];

  START_SET("S-LOOK-100 an image at its own size, scaled down only to fit")
  NSString *picture = [root stringByAppendingPathComponent:@"pic.png"];
  [SmallPNG() writeToFile:picture atomically:NO];
  NSView *view = [GWLookInsidePreview viewForPath:picture frame:frame style:GWPreviewStyleFull];
  PASS([view isKindOfClass:[NSImageView class]], "a picture is shown in an image view");
  NSImageView *imageView = (NSImageView *)view;
  PASS([imageView imageScaling] == NSImageScaleProportionallyDown,
       "it is scaled down only, never up");
  PASS(NSEqualSizes([[imageView image] size], NSMakeSize(8, 8)),
       "the picture keeps its own size, so a small one stays sharp");
  PASS(![imageView isEditable], "it is read-only");
  END_SET("S-LOOK-100 an image at its own size, scaled down only to fit")

  START_SET("S-LOOK-101 plain text")
  NSMutableData *big = [NSMutableData dataWithLength:600 * 1024];
  memset([big mutableBytes], 'a', [big length]);
  [big writeToFile:bigPath atomically:NO];
  text = TextViewOf([GWLookInsidePreview viewForPath:bigPath frame:frame style:GWPreviewStyleFull]);
  PASS(text != nil, "text is shown in a scrolling text view");
  PASS([[text string] length] == 512 * 1024, "the first 512 KiB are read");
  PASS(![text isEditable], "the text is read-only");

  /* A cut in the middle of a two byte character drops the stray byte. */
  NSMutableData *cut = [NSMutableData dataWithLength:512 * 1024 - 1];
  memset([cut mutableBytes], 'a', [cut length]);
  [cut appendBytes:"\xC3\xA9" length:2];
  [cut writeToFile:cutPath atomically:NO];
  text = TextViewOf([GWLookInsidePreview viewForPath:cutPath frame:frame style:GWPreviewStyleFull]);
  PASS([[text string] length] == 512 * 1024 - 1 &&
           [[text string] rangeOfString:@"\u00C3"].location == NSNotFound,
       "a read that ends inside a character drops the byte, it is not shown as Latin-1");

  NSString *latinPath = [root stringByAppendingPathComponent:@"latin.txt"];
  [[NSData dataWithBytes:"caf\xE9 au lait" length:12] writeToFile:latinPath atomically:NO];
  text = TextViewOf([GWLookInsidePreview viewForPath:latinPath
                                               frame:frame
                                               style:GWPreviewStyleFull]);
  PASS_EQUAL([text string], @"caf\u00E9 au lait", "text that is not valid UTF-8 shows as Latin-1");
  END_SET("S-LOOK-101 plain text")

  START_SET("S-LOOK-102 rich text")
  NSString *rtfPath = [root stringByAppendingPathComponent:@"note.rtf"];
  [@"{\\rtf1\\ansi Hello rich}" writeToFile:rtfPath
                                 atomically:NO
                                   encoding:NSASCIIStringEncoding
                                      error:NULL];
  text = TextViewOf([GWLookInsidePreview viewForPath:rtfPath frame:frame style:GWPreviewStyleFull]);
  PASS(text != nil && [[text string] rangeOfString:@"Hello rich"].location != NSNotFound,
       "an rtf file shows its text");
  PASS(text != nil && ![text isEditable] && [text isRichText], "rich text, read-only");
  END_SET("S-LOOK-102 rich text")

  START_SET("S-LOOK-109 a text view keeps a minimum height of its scroll area")
  text = TextViewOf([GWLookInsidePreview viewForPath:bigPath frame:frame style:GWPreviewStyleFull]);
  NSScrollView *scroll = [text enclosingScrollView];
  PASS(text != nil && [text minSize].height == [scroll contentSize].height &&
           [scroll contentSize].height > 0,
       "Q-C-0212 the minimum height equals the height of the scroll area");
  END_SET("S-LOOK-109 a text view keeps a minimum height of its scroll area")

  START_SET("S-LOOK-107 everything else gets icon and facts")
  PASS([GWLookInsidePreview viewForPath:[root stringByAppendingPathComponent:@"none"]
                                  frame:frame
                                  style:GWPreviewStyleFull] == nil,
       "a missing item has no preview");
  NSString *empty = [root stringByAppendingPathComponent:@"empty.dat"];
  [[NSData data] writeToFile:empty atomically:NO];
  facts = [GWLookInsidePreview viewForPath:empty frame:frame style:GWPreviewStyleFull];
  PASS([facts isKindOfClass:NSClassFromString(@"GWFactsView")],
       "an empty file shows the icon and facts view");
  NSString *blob = [root stringByAppendingPathComponent:@"blob.bin"];
  [[NSData dataWithBytes:"\0\1\2\3" length:4] writeToFile:blob atomically:NO];
  PASS([[GWLookInsidePreview viewForPath:blob frame:frame style:GWPreviewStyleFull]
           isKindOfClass:NSClassFromString(@"GWFactsView")],
       "a binary file shows the icon and facts view");
  END_SET("S-LOOK-107 everything else gets icon and facts")

  START_SET("S-LOOK-107 the panel names the facts and an icon is not drawn larger than it is")
  PASS_EQUAL(GWFactTitles(NO), (@[ @"Kind", @"Size", @"Modified" ]), "a file's facts are named");
  PASS_EQUAL(GWFactTitles(YES), (@[ @"Kind", @"Contents", @"Size", @"Modified" ]),
             "a folder has its contents too");
  NSImage *small = [[NSImage alloc] initWithSize:NSMakeSize(128, 128)];
  NSBitmapImageRep *bits =
      [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                              pixelsWide:128
                                              pixelsHigh:128
                                           bitsPerSample:8
                                         samplesPerPixel:4
                                                hasAlpha:YES
                                                isPlanar:NO
                                          colorSpaceName:NSCalibratedRGBColorSpace
                                             bytesPerRow:0
                                            bitsPerPixel:0];
  [small addRepresentation:bits];
  PASS(GWIconDrawSide(small, 256) == 128, "a 128 pixel icon is drawn at 128, not blurred up");
  PASS(GWIconDrawSide(small, 64) == 64, "and smaller when the room is");
  PASS(GWIconDrawSide(nil, 256) == 256, "an icon with no picture keeps the limit");
  END_SET("S-LOOK-107 the panel names the facts and an icon is not drawn larger than it is")

  START_SET("S-LOOK-108 the facts use the size text of the whole application")
  NSString *four = [root stringByAppendingPathComponent:@"four.bin"];
  [[NSData dataWithBytes:"\0\1\2\3" length:4] writeToFile:four atomically:NO];
  facts = [GWLookInsidePreview viewForPath:four frame:frame style:GWPreviewStyleFull];
  PASS_EQUAL(FieldOf(facts, "_size"), GWSizeText(4), "the size reads as it does everywhere");
  END_SET("S-LOOK-108 the facts use the size text of the whole application")

  START_SET("S-LOOK-111 S-LOOK-301 the registry and its failures")
  id<GWPreviewGenerator> original = [GWLookInsidePreview generatorForKind:GWPreviewKindText];
  [GWLookInsidePreview registerGenerator:[[[RaisingGenerator alloc] init] autorelease]
                                 forKind:GWPreviewKindText];
  NSView *survived = nil;
  BOOL escaped = NO;
  @try {
    survived = [GWLookInsidePreview viewForPath:cutPath frame:frame style:GWPreviewStyleFull];
  }
  @catch (NSException *e) {
    escaped = YES;
  }
  PASS(!escaped, "an error while building a preview does not escape");
  PASS([survived isKindOfClass:NSClassFromString(@"GWFactsView")],
       "and the generic preview is shown instead");
  [GWLookInsidePreview registerGenerator:[[[NothingGenerator alloc] init] autorelease]
                                 forKind:GWPreviewKindText];
  PASS([[GWLookInsidePreview viewForPath:cutPath frame:frame style:GWPreviewStyleFull]
           isKindOfClass:NSClassFromString(@"GWFactsView")],
       "a generator with no view also leaves the generic preview");

  MarkerGenerator *marker = [[[MarkerGenerator alloc] init] autorelease];
  [GWLookInsidePreview registerGenerator:marker forKind:GWPreviewKindText];
  NSView *made = [GWLookInsidePreview viewForPath:cutPath frame:frame style:GWPreviewStyleFull];
  PASS([[made identifier] isEqual:@"marker"] && [marker.askedPath isEqual:cutPath],
       "the generator registered for the kind of the path is the one asked");
  PASS([GWLookInsidePreview generatorForKind:GWPreviewKindFolder] ==
           [GWLookInsidePreview generatorForKind:GWPreviewKindGeneric],
       "a kind with no generator of its own falls back to the generic one");
  [GWLookInsidePreview registerGenerator:original forKind:GWPreviewKindText];
  END_SET("S-LOOK-111 S-LOOK-301 the registry and its failures")

  START_SET("S-LOOK-103 PDF pages from pdftoppm")
  NSString *pdfPath = [root stringByAppendingPathComponent:@"doc.pdf"];
  [PagesPDF(25) writeToFile:pdfPath atomically:NO];
  BOOL haveRaster = GWFindTool(@"pdftoppm") != nil;
  NSArray *pages = [GWLookInsidePreview pageImagesOfPDFAtPath:pdfPath];
  if (haveRaster) {
    PASS([pages count] == 20, "the first 20 pages are rendered");
    NSSize first = ((NSImage *)[pages firstObject]).size;
    PASS(first.width > 0 && first.height > 0, "each page is a picture");
  }
  else {
    PASS(pages == nil, "without pdftoppm there are no pages");
  }
  NSView *pdfView = [GWLookInsidePreview viewForPath:pdfPath frame:frame style:GWPreviewStyleFull];
  PASS(pdfView != nil && HasSubview(pdfView, NSClassFromString(@"GWFactsView")),
       "the icon and facts show until the pages are there");
  if (haveRaster) {
    PASS(WaitFor(
             ^BOOL {
               return HasSubview(pdfView, [NSScrollView class]);
             },
             10),
         "the pages replace them when rendered in the background");
  }
  END_SET("S-LOOK-103 PDF pages from pdftoppm")

  START_SET("S-LOOK-104 video poster frame from ffmpeg")
  NSString *videoPath = [root stringByAppendingPathComponent:@"clip.mp4"];
  NSString *ffmpeg = GWFindTool(@"ffmpeg");
  /* Black for 0.2 s, then red: a poster from the first frame would be black. */
  NSString *clip = @"color=black:s=64x64:r=10:d=0.2[a];color=red:s=64x64:r=10:d=2[b];"
                   @"[a][b]concat=n=2:v=1:a=0";
  BOOL madeVideo =
      ffmpeg != nil &&
      GWRunTool(
          ffmpeg,
          @[ @"-v", @"error", @"-y", @"-f", @"lavfi", @"-i", clip, @"-c:v", @"mpeg4", videoPath ],
          20);
  if (ffmpeg == nil) {
    [@"x" writeToFile:videoPath atomically:NO encoding:NSUTF8StringEncoding error:NULL];
    PASS([GWLookInsidePreview posterFrameOfVideoAtPath:videoPath] == nil,
         "without ffmpeg there is no poster frame");
  }
  else {
    PASS(madeVideo, "the fixture video is made");
    NSImage *poster = [GWLookInsidePreview posterFrameOfVideoAtPath:videoPath];
    PASS(poster != nil && [poster size].width == 64, "a poster frame is made");
    NSBitmapImageRep *rep = [NSBitmapImageRep imageRepWithData:[poster TIFFRepresentation]];
    NSColor *middle = [rep colorAtX:32 y:32];
    PASS([middle redComponent] > 0.5, "it is a representative frame, not the black first one");
  }
  NSView *videoView = [GWLookInsidePreview viewForPath:videoPath
                                                 frame:frame
                                                 style:GWPreviewStyleFull];
  PASS([videoView isKindOfClass:NSClassFromString(@"GWFactsView")],
       "the video preview is icon and facts, with the poster set when it arrives");
  if (madeVideo) {
    PASS(WaitFor(
             ^BOOL {
               return FieldOf(videoView, "_picture") != nil;
             },
             10),
         "the poster frame arrives in the background");
  }
  END_SET("S-LOOK-104 video poster frame from ffmpeg")

  [files removeItemAtPath:root error:NULL];
  [pool release];
  return 0;
}
