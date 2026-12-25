/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* What Look Inside shows first (S-LOOK-013, S-LOOK-204): an item whose type
 * has a preview shows that preview in the first frame the panel draws, read
 * by a worker, never its icon and facts first; what takes longer shows a
 * progress state, and the panel never shows one item's content under
 * another item's name.  Types without a preview keep the icon and facts. */

#import "../Platform/ApplicationTestSupport.h"
#import "GWExternalTool.h"
#import "GWLookInsidePanel.h"
#import "GWLookInsidePreview.h"
#import "Testing.h"
#import <AppKit/AppKit.h>
#import <objc/runtime.h>

@interface ListSource : NSObject <GWLookInsideDataSource>
@property (nonatomic, copy) NSArray *items;
@end

@implementation ListSource
- (NSInteger)numberOfPreviewItemsInPreviewPanel:(GWLookInsidePanel *)panel
{
  return (NSInteger)[_items count];
}
- (id)previewPanel:(GWLookInsidePanel *)panel previewItemAtIndex:(NSInteger)index
{
  return [_items objectAtIndex:(NSUInteger)index];
}
@end

@interface GWLookInsidePanel (TestAccess)
- (void)open;
@end

/* An outside previewer that takes its time, so loading is slow. */
@interface SlowPlugIn : NSObject <GWPreviewPlugIn>
@end

@implementation SlowPlugIn
- (NSImage *)previewImageForPath:(NSString *)path maximumSize:(NSSize)size
{
  [NSThread sleepForTimeInterval:1.0];
  return [[[NSImage alloc] initWithSize:NSMakeSize(9, 9)] autorelease];
}
@end

static SlowPlugIn *Slow;

static id<GWPreviewPlugIn> PlugInForExtension(id self, SEL _cmd, NSString *extension)
{
  return [extension isEqual:@"gwslow"] ? Slow : nil;
}

static NSData *Picture(int w, int h)
{
  NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                                                   pixelsWide:w
                                                                   pixelsHigh:h
                                                                bitsPerSample:8
                                                              samplesPerPixel:3
                                                                     hasAlpha:NO
                                                                     isPlanar:NO
                                                               colorSpaceName:NSDeviceRGBColorSpace
                                                                  bytesPerRow:w * 3
                                                                 bitsPerPixel:24] autorelease];
  memset([rep bitmapData], 200, (size_t)(w * h * 3));
  return [rep representationUsingType:NSPNGFileType properties:@{}];
}

/* A one-page PDF with its cross-reference table. */
static NSData *OnePagePDF(void)
{
  NSString *content = @"0.9 0.1 0.1 rg 20 20 572 752 re f\n";
  NSArray *objects = @[
    @"<</Type/Catalog/Pages 2 0 R>>", @"<</Type/Pages/Count 1/Kids[3 0 R]>>",
    @"<</Type/Page/Parent 2 0 R/MediaBox[0 0 612 792]/Contents 4 0 R/Resources<<>>>>",
    [NSString stringWithFormat:@"<</Length %lu>>\nstream\n%@endstream",
                               (unsigned long)[content length], content]
  ];
  NSMutableString *pdf = [NSMutableString stringWithString:@"%PDF-1.4\n"];
  NSMutableArray *offsets = [NSMutableArray array];
  for (NSUInteger i = 0; i < [objects count]; i++) {
    [offsets addObject:@([pdf length])];
    [pdf appendFormat:@"%lu 0 obj\n%@\nendobj\n", (unsigned long)i + 1, [objects objectAtIndex:i]];
  }
  NSUInteger xref = [pdf length];
  [pdf appendFormat:@"xref\n0 %lu\n0000000000 65535 f \n", (unsigned long)[objects count] + 1];
  for (NSNumber *offset in offsets) {
    [pdf appendFormat:@"%010lu 00000 n \n", [offset unsignedLongValue]];
  }
  [pdf appendFormat:@"trailer\n<</Size %lu/Root 1 0 R>>\nstartxref\n%lu\n%%%%EOF\n",
                    (unsigned long)[objects count] + 1, (unsigned long)xref];
  return [pdf dataUsingEncoding:NSASCIIStringEncoding];
}

static id Find(NSView *view, Class kind)
{
  if (view == nil || [view isKindOfClass:kind]) {
    return view;
  }
  for (NSView *sub in [view subviews]) {
    id found = Find(sub, kind);
    if (found != nil) {
      return found;
    }
  }
  return nil;
}

static BOOL IsFacts(NSView *view)
{
  return [NSStringFromClass([view class]) isEqual:@"GWFactsView"];
}

static NSView *Preview(GWLookInsidePanel *panel)
{
  return [panel valueForKey:@"preview"];
}

static void Spin(NSTimeInterval seconds)
{
  [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

/* Opens the panel on path and answers its preview at the first moment the
 * window shows, or nil when it never does. */
static NSView *FirstShown(GWLookInsidePanel *panel, ListSource *source, NSString *path,
                          NSString **title)
{
  source.items = @[ path ];
  panel.dataSource = source;
  panel.currentPreviewItemIndex = 0;
  [panel open];
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:5];
  while (![[panel window] isVisible] && [limit timeIntervalSinceNow] > 0) {
    Spin(0.005);
  }
  *title = [[panel window] title];
  return [[panel window] isVisible] ? Preview(panel) : nil;
}

static void Close(GWLookInsidePanel *panel)
{
  [[panel window] close];
  Spin(0.1);
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *root = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"gwlookopen-%@",
                                                                [[NSProcessInfo processInfo]
                                                                    globallyUniqueString]]];
  [[NSFileManager defaultManager] createDirectoryAtPath:root
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  NSString *png = [root stringByAppendingPathComponent:@"picture.png"];
  NSString *pdf = [root stringByAppendingPathComponent:@"paper.pdf"];
  NSString *text = [root stringByAppendingPathComponent:@"notes.txt"];
  NSString *blob = [root stringByAppendingPathComponent:@"blob.bin"];
  NSString *slow = [root stringByAppendingPathComponent:@"item.gwslow"];
  [Picture(32, 24) writeToFile:png atomically:NO];
  [OnePagePDF() writeToFile:pdf atomically:NO];
  [@"first line\nsecond line\n" writeToFile:text
                                 atomically:NO
                                   encoding:NSUTF8StringEncoding
                                      error:NULL];
  [[NSMutableData dataWithLength:64] writeToFile:blob atomically:NO];
  [[NSMutableData dataWithLength:64] writeToFile:slow atomically:NO];
  BOOL poppler = GWFindTool(@"pdftoppm") != nil;
  ListSource *source = [[[ListSource alloc] init] autorelease];

  START_SET("S-LOOK-013 the preview a worker prepares, by type")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  NSRect frame = NSMakeRect(0, 0, 400, 300);
  GWPreparedPreview *prepared = [GWLookInsidePreview preparePreviewOfPath:png];
  PASS(prepared.kind == GWPreviewKindImage && [prepared.content isKindOfClass:[NSImage class]] &&
           [prepared.content size].width == 32,
       "a picture is read and decoded ahead of the view");
  NSView *view = [GWLookInsidePreview viewForPreparedPreview:prepared
                                                       frame:frame
                                                       style:GWPreviewStyleFull];
  PASS([view isKindOfClass:[NSImageView class]] && [(NSImageView *)view image] == prepared.content,
       "its view shows the picture read, without reading again");

  prepared = [GWLookInsidePreview preparePreviewOfPath:text];
  view = [GWLookInsidePreview viewForPreparedPreview:prepared frame:frame style:GWPreviewStyleFull];
  NSTextView *textView = Find(view, [NSTextView class]);
  PASS(prepared.kind == GWPreviewKindText && [[textView string] hasPrefix:@"first line"],
       "a text is read ahead and shown in a text view");

  prepared = [GWLookInsidePreview preparePreviewOfPath:blob];
  view = [GWLookInsidePreview viewForPreparedPreview:prepared frame:frame style:GWPreviewStyleFull];
  PASS(prepared.kind == GWPreviewKindGeneric && prepared.content == nil && IsFacts(view),
       "a type without a preview keeps the icon and facts");

  if (poppler) {
    prepared = [GWLookInsidePreview preparePreviewOfPath:pdf];
    view = [GWLookInsidePreview viewForPreparedPreview:prepared
                                                 frame:frame
                                                 style:GWPreviewStyleFull];
    PASS(prepared.kind == GWPreviewKindPDF && [prepared.content count] == 1 &&
             [view isKindOfClass:[NSScrollView class]] &&
             Find(view, NSClassFromString(@"GWFactsView")) == nil,
         "a PDF has its first page rendered ahead, and shows the page, not icon and facts");
  }
  else {
    NSLog(@"pdftoppm is not installed: the PDF part is skipped");
  }
  END_SET("S-LOOK-013 the preview a worker prepares, by type")

  START_SET("S-LOOK-013 the first frame shows the preview")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  GWLookInsidePanel *panel = [GWLookInsidePanel sharedPreviewPanel];
  NSString *title = nil;
  NSView *first = FirstShown(panel, source, png, &title);
  PASS([first isKindOfClass:[NSImageView class]] && [title isEqual:@"picture.png"],
       "a picture is shown in the first frame (%s)", [NSStringFromClass([first class]) UTF8String]);
  Close(panel);
  first = FirstShown(panel, source, text, &title);
  PASS(Find(first, [NSTextView class]) != nil && [title isEqual:@"notes.txt"],
       "a text is shown in the first frame (%s)", [NSStringFromClass([first class]) UTF8String]);
  Close(panel);
  if (poppler) {
    first = FirstShown(panel, source, pdf, &title);
    PASS([first isKindOfClass:[NSScrollView class]] && !IsFacts(first) &&
             Find(first, NSClassFromString(@"GWFactsView")) == nil,
         "a PDF page is shown in the first frame, not icon and facts first (%s)",
         [NSStringFromClass([first class]) UTF8String]);
    Close(panel);
  }
  first = FirstShown(panel, source, blob, &title);
  PASS(IsFacts(first), "a type without a preview opens on its icon and facts");
  Close(panel);
  END_SET("S-LOOK-013 the first frame shows the preview")

  START_SET("S-LOOK-013 what takes long shows progress, never another item's content")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  Slow = [[SlowPlugIn alloc] init];
  Method lookup = class_getClassMethod([GWLookInsidePreview class], @selector(plugInForExtension:));
  IMP original = method_setImplementation(lookup, (IMP)PlugInForExtension);
  GWLookInsidePanel *panel = [GWLookInsidePanel sharedPreviewPanel];
  NSString *title = nil;
  NSView *first = FirstShown(panel, source, slow, &title);
  PASS(first != nil && Find(first, [NSProgressIndicator class]) != nil &&
           [title isEqual:@"item.gwslow"],
       "an item slow to load opens on a progress state under its own name (%s)",
       [NSStringFromClass([first class]) UTF8String]);
  Spin(1.5);
  PASS(IsFacts(Preview(panel)) && [Preview(panel) valueForKey:@"picture"] != nil,
       "then shows what was loaded");
  Close(panel);

  /* From a picture to the slow item and back: name and content agree at
   * every moment. */
  first = FirstShown(panel, source, png, &title);
  source.items = @[ slow ];
  [panel reloadData];
  BOOL agree = YES, sawProgress = NO;
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:2.0];
  while ([limit timeIntervalSinceNow] > 0) {
    NSString *now = [[panel window] title];
    NSView *shown = Preview(panel);
    if ([now isEqual:@"picture.png"]) {
      agree = agree && [shown isKindOfClass:[NSImageView class]];
    }
    else {
      agree = agree && [now isEqual:@"item.gwslow"] && ![shown isKindOfClass:[NSImageView class]];
      sawProgress = sawProgress || Find(shown, [NSProgressIndicator class]) != nil;
    }
    Spin(0.01);
  }
  PASS(agree, "the name shown and the content shown are always of the same item");
  PASS(sawProgress && [[[panel window] title] isEqual:@"item.gwslow"] && IsFacts(Preview(panel)),
       "the slow item shows progress, then its own preview");
  Close(panel);
  method_setImplementation(lookup, original);
  END_SET("S-LOOK-013 what takes long shows progress, never another item's content")

  [[NSFileManager defaultManager] removeItemAtPath:root error:NULL];
  [pool release];
  return 0;
}
