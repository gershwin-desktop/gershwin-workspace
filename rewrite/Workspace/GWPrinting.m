/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWPrinting.h"
#import "GWAlert.h"

/* How much of a file decides whether it is text. */
static const NSUInteger GWPrintHeadLength = 4096;

GWPrintContent GWPrintContentOf(NSString *path, NSData *head)
{
  NSString *extension = [[path pathExtension] lowercaseString];
  if ([extension length] > 0 && [[NSImage imageFileTypes] containsObject:extension]) {
    return GWPrintContentPicture;
  }
  if ([extension isEqualToString:@"rtf"]) {
    return GWPrintContentRichText;
  }
  /* Text has no zero bytes; anything else would print as noise. */
  NSUInteger length = MIN([head length], GWPrintHeadLength);
  if (length > 0 && memchr([head bytes], 0, length) != NULL) {
    return GWPrintContentNone;
  }
  return GWPrintContentText;
}

/* The page's printable area in points. */
static NSSize PrintableSize(NSPrintInfo *info)
{
  NSSize paper = [info paperSize];
  return NSMakeSize(MAX(paper.width - [info leftMargin] - [info rightMargin], 72),
                    MAX(paper.height - [info topMargin] - [info bottomMargin], 72));
}

static NSView *TextView(NSAttributedString *text, NSSize page)
{
  NSTextView *view = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, page.width, page.height)];
  [view setHorizontallyResizable:NO];
  [view setVerticallyResizable:YES];
  [view setMinSize:NSMakeSize(page.width, 0)];
  [view setMaxSize:NSMakeSize(page.width, CGFLOAT_MAX)];
  [[view textContainer] setWidthTracksTextView:YES];
  [view setEditable:NO];
  [[view textStorage] setAttributedString:text];
  [view sizeToFit];
  return view;
}

NSView *GWPrintViewFor(NSString *path, NSData *data, NSPrintInfo *printInfo)
{
  NSSize page = PrintableSize(printInfo);
  switch (GWPrintContentOf(path, data)) {
    case GWPrintContentPicture: {
      NSImage *image = [[NSImage alloc] initWithData:data];
      NSSize size = [image size];
      if (image == nil || size.width <= 0 || size.height <= 0) {
        return nil;
      }
      /* As large as it is, made smaller to fit one page, never larger. */
      CGFloat scale = MIN(1.0, MIN(page.width / size.width, page.height / size.height));
      NSImageView *view = [[NSImageView alloc]
          initWithFrame:NSMakeRect(0, 0, floor(size.width * scale), floor(size.height * scale))];
      [view setImageScaling:NSImageScaleProportionallyUpOrDown];
      [view setImageFrameStyle:NSImageFrameNone];
      [view setImage:image];
      return view;
    }
    case GWPrintContentRichText: {
      NSAttributedString *text = [[NSAttributedString alloc] initWithRTF:data
                                                      documentAttributes:NULL];
      return text != nil ? TextView(text, page) : nil;
    }
    case GWPrintContentText: {
      NSString *string = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding]
                             ?: [[NSString alloc] initWithData:data
                                                      encoding:NSISOLatin1StringEncoding];
      if (string == nil) {
        return nil;
      }
      NSFont *font = [NSFont userFixedPitchFontOfSize:10] ?: [NSFont systemFontOfSize:10];
      NSDictionary *attributes = font != nil ? @{ NSFontAttributeName : font } : @{};
      return TextView([[NSAttributedString alloc] initWithString:string attributes:attributes],
                      page);
    }
    default:
      return nil;
  }
}

/* Jobs in flight, kept until their last file is done. */
static NSMutableSet *GWPrintJobs;

@implementation GWPrintJob {
  NSMutableArray *_files; /* @[path, data or NSNull] still to print */
  NSWindow *_window;
  NSString *_current; /* the name of the file in the Print panel */
  NSPrintOperation *_operation;
}

+ (void)printFiles:(NSArray *)paths window:(NSWindow *)window
{
  if ([paths count] == 0) {
    return;
  }
  GWPrintJob *job = [[self alloc] init];
  job->_window = window;
  if (GWPrintJobs == nil) {
    GWPrintJobs = [NSMutableSet set];
  }
  [GWPrintJobs addObject:job];
  [NSThread detachNewThreadSelector:@selector(readFiles:) toTarget:job withObject:[paths copy]];
}

/* On a worker: the files may sit on a slow disk or a share. */
- (void)readFiles:(NSArray *)paths
{
  @autoreleasepool {
    NSMutableArray *files = [NSMutableArray array];
    for (NSString *path in paths) {
      NSData *data = [NSData dataWithContentsOfFile:path];
      [files addObject:@[ path, data ?: [NSNull null] ]];
    }
    [self performSelectorOnMainThread:@selector(filesRead:) withObject:files waitUntilDone:NO];
  }
}

- (void)filesRead:(NSArray *)files
{
  _files = [files mutableCopy];
  [self printNext];
}

- (void)finish
{
  /* An operation that never ran is still the thread's current one, and
   * the next could not be made. */
  [_operation cleanUpOperation];
  _operation = nil;
  _files = nil;
  [GWPrintJobs removeObject:self];
}

- (void)printNext
{
  if ([_files count] == 0) {
    [self finish];
    return;
  }
  NSArray *file = [_files objectAtIndex:0];
  [_files removeObjectAtIndex:0];
  NSString *path = [file objectAtIndex:0];
  NSData *data = [file objectAtIndex:1];
  NSString *name = [[NSFileManager defaultManager] displayNameAtPath:path];
  NSPrintInfo *info = [[NSPrintInfo sharedPrintInfo] copy];
  NSView *view = [data isKindOfClass:[NSData class]] ? GWPrintViewFor(path, data, info) : nil;
  if (view == nil) {
    NSString *message =
        [NSString stringWithFormat:GWLocalized(@"The document %C%@%C cannot be printed.", @"alert"),
                                   (unichar)0x201C, name, (unichar)0x201D];
    GWShowAlert(message,
                [data isKindOfClass:[NSData class]]
                    ? GWLocalized(@"Only text documents and pictures can be printed.", @"alert")
                    : GWLocalized(@"It could not be read.", @"alert"));
    [self printNext];
    return;
  }
  _current = name;
  _operation = [NSPrintOperation printOperationWithView:view printInfo:info];
  /* The panel is run here, not by the operation, so its answer is known:
   * Cancel ends the job and is no failure. */
  NSPrintPanel *panel = [_operation printPanel];
  info = [_operation printInfo];
  if (_window != nil && [_window isVisible]) {
    [panel beginSheetWithPrintInfo:info
                    modalForWindow:_window
                          delegate:self
                    didEndSelector:@selector(printPanelDidEnd:returnCode:contextInfo:)
                       contextInfo:NULL];
  }
  else {
    [self printPanelDidEnd:panel returnCode:[panel runModalWithPrintInfo:info] contextInfo:NULL];
  }
}

- (void)printPanelDidEnd:(NSPrintPanel *)panel
              returnCode:(NSInteger)returnCode
             contextInfo:(void *)contextInfo
{
  [panel orderOut:self];
  /* Once the sheet has gone, so a preview or a failure comes up on its own;
   * the job is let go of only then, out of the toolkit's hands. */
  [self performSelector:returnCode == NSOKButton ? @selector(printChosen) : @selector(finish)
             withObject:nil
             afterDelay:0];
}

- (void)printChosen
{
  [_operation setShowsPrintPanel:NO];
  if (![_operation runOperation]) {
    GWShowAlert([NSString stringWithFormat:GWLocalized(@"The document %C%@%C could not be printed.",
                                                       @"alert"),
                                           (unichar)0x201C, _current, (unichar)0x201D],
                GWLocalized(@"The printing system did not take the job.", @"alert"));
  }
  _operation = nil;
  [self printNext];
}

@end
