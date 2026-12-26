/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* File > Print (S-OPS-908): what a file prints as, the view laid out for
 * the page that the toolkit's print operation prints, and the alert for a
 * file that cannot be printed. */

#import "../Platform/ApplicationTestSupport.h"
#import "GWPrinting.h"
#import "Support/AlertRecorder.h"
#import "Testing.h"

static NSData *Text(NSString *string)
{
  return [string dataUsingEncoding:NSUTF8StringEncoding];
}

static NSData *PNG(NSInteger width, NSInteger height)
{
  NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                                                   pixelsWide:width
                                                                   pixelsHigh:height
                                                                bitsPerSample:8
                                                              samplesPerPixel:3
                                                                     hasAlpha:NO
                                                                     isPlanar:NO
                                                               colorSpaceName:NSDeviceRGBColorSpace
                                                                  bytesPerRow:0
                                                                 bitsPerPixel:0] autorelease];
  return [rep representationUsingType:NSPNGFileType properties:@{}];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  BOOL app = StartApplicationServer();
  RecordAlerts();
  const char zeros[8] = { 1, 2, 0, 0, 3, 4, 0, 5 };
  NSData *binary = [NSData dataWithBytes:zeros length:sizeof(zeros)];

  START_SET("what a file prints as")
  PASS(GWPrintContentOf(@"/x/a.txt", Text(@"hello")) == GWPrintContentText, "text prints as text");
  PASS(GWPrintContentOf(@"/x/README", Text(@"hello")) == GWPrintContentText,
       "text without an extension too");
  PASS(GWPrintContentOf(@"/x/a.bin", binary) == GWPrintContentNone,
       "a file with zero bytes does not print");
  PASS(GWPrintContentOf(@"/x/a.png", PNG(4, 4)) == GWPrintContentPicture, "a picture prints");
  PASS(GWPrintContentOf(@"/x/a.rtf", Text(@"{\\rtf1 hi}")) == GWPrintContentRichText,
       "rich text prints as such");
  END_SET("what a file prints as")

  START_SET("the view laid out for the page")
  if (!app) {
    SKIP("no Xvfb could start")
  }
  NSPrintInfo *info = [[[NSPrintInfo sharedPrintInfo] copy] autorelease];
  CGFloat width = [info paperSize].width - [info leftMargin] - [info rightMargin];
  CGFloat height = [info paperSize].height - [info topMargin] - [info bottomMargin];
  NSMutableString *lines = [NSMutableString string];
  for (int i = 0; i < 300; i++) {
    [lines appendFormat:@"line %d of a long document\n", i];
  }
  NSView *text = GWPrintViewFor(@"/x/long.txt", Text(lines), info);
  PASS([text isKindOfClass:[NSTextView class]], "a text prints from a text view");
  PASS([[(NSTextView *)text string] hasPrefix:@"line 0 of"], "holding the file's text");
  PASS(fabs(NSWidth([text frame]) - width) < 1, "as wide as the printable area (%g, %g)",
       NSWidth([text frame]), width);
  PASS(NSHeight([text frame]) > height, "as tall as its text, over several pages (%g)",
       NSHeight([text frame]));
  NSView *latin = GWPrintViewFor(@"/x/l.txt", [NSData dataWithBytes:"caf\xe9" length:4], info);
  PASS([[(NSTextView *)latin string] length] == 4, "text that is not UTF-8 still prints");
  NSView *rich = GWPrintViewFor(@"/x/r.rtf", Text(@"{\\rtf1\\ansi {\\b bold} plain}"), info);
  PASS([[(NSTextView *)rich string] rangeOfString:@"bold"].location != NSNotFound,
       "rich text prints its text");
  NSView *picture = GWPrintViewFor(@"/x/wide.png", PNG(3000, 300), info);
  PASS([picture isKindOfClass:[NSImageView class]], "a picture prints from an image view");
  PASS(NSWidth([picture frame]) <= width + 0.5 && NSWidth([picture frame]) > width - 2,
       "a wide picture is made smaller to fit the page (%g)", NSWidth([picture frame]));
  PASS(fabs(NSWidth([picture frame]) / NSHeight([picture frame]) - 10) < 0.2,
       "keeping its proportions");
  NSView *small = GWPrintViewFor(@"/x/small.png", PNG(40, 20), info);
  PASS(NSWidth([small frame]) == 40 && NSHeight([small frame]) == 20,
       "a small picture prints as large as it is");
  PASS(GWPrintViewFor(@"/x/a.bin", binary, info) == nil, "nothing for a file that cannot print");
  END_SET("the view laid out for the page")

  START_SET("a file that cannot be printed is told")
  if (!app) {
    SKIP("no Xvfb could start")
  }
  NSString *folder = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"t_Printing-%d", (int)getpid()]];
  [[NSFileManager defaultManager] createDirectoryAtPath:folder
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  NSString *path = [folder stringByAppendingPathComponent:@"tool.bin"];
  [binary writeToFile:path atomically:NO];
  [GWPrintJob printFiles:@[ path, [folder stringByAppendingPathComponent:@"gone.txt"] ] window:nil];
  NSDate *end = [NSDate dateWithTimeIntervalSinceNow:5];
  while ([RecordedAlerts count] < 2 && [end timeIntervalSinceNow] > 0) {
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
  }
  PASS([RecordedAlerts count] == 2, "each file is told with an alert (%lu)",
       (unsigned long)[RecordedAlerts count]);
  NSDictionary *first = [RecordedAlerts count] > 0 ? [RecordedAlerts objectAtIndex:0] : nil;
  NSDictionary *second = [RecordedAlerts count] > 1 ? [RecordedAlerts objectAtIndex:1] : nil;
  PASS([[first objectForKey:@"message"] rangeOfString:@"tool.bin"].location != NSNotFound &&
           [[first objectForKey:@"message"] hasSuffix:@"cannot be printed."],
       "a file that does not print is named (%s)", [[first description] UTF8String]);
  PASS_EQUAL([first objectForKey:@"information"],
             @"Only text documents and pictures can be printed.", "with what does print");
  PASS_EQUAL([second objectForKey:@"information"], @"It could not be read.",
             "a file that cannot be read is told so");
  PASS([RecordedWindows count] == 0, "and no window of its own comes up (%s)",
       [[RecordedWindows description] UTF8String]);
  [[NSFileManager defaultManager] removeItemAtPath:folder error:NULL];
  END_SET("a file that cannot be printed is told")

  [pool release];
  return 0;
}
