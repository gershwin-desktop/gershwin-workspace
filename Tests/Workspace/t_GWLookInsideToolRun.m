/* SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 *
 * t_GWLookInsideToolRun - the PDF pages and the video poster frame are
 * made by outside tools; what those write is read back, handed to the
 * preview and cleaned up, and a tool that fails hands nothing.  Stand-in
 * tools on the PATH copy a picture where the real ones would write.
 */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import "Testing.h"
#include "../../Workspace/LookInside/GWLookInsidePreviewView.m"
#include <stdlib.h>
#include <unistd.h>

@interface RenderTarget : NSObject
{
@public
  NSArray *pages;
  NSImage *poster;
}
@end

@implementation RenderTarget
- (void)pdfRenderer:(GWLookInsidePDFRenderer *)renderer didRenderPages:(NSArray *)p
{
  ASSIGN(pages, p);
}
- (void)videoPoster:(GWLookInsideVideoPoster *)p didRenderImage:(NSImage *)image
{
  ASSIGN(poster, image);
}
@end

static void writeTool(NSString *dir, NSString *name, NSString *body)
{
  NSString *path = [dir stringByAppendingPathComponent: name];

  [[NSString stringWithFormat: @"#!/bin/sh\neval last=\\${$#}\n%@\n", body]
    writeToFile: path atomically: NO encoding: NSUTF8StringEncoding error: NULL];
  [[NSFileManager defaultManager]
    setAttributes: [NSDictionary dictionaryWithObject: [NSNumber numberWithShort: 0755]
                                               forKey: NSFilePosixPermissions]
     ofItemAtPath: path error: NULL];
}

/* Runs the run loop until something is handed into slot, or for at most
   seconds. */
static void runUntilHanded(id *slot, NSTimeInterval seconds)
{
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow: seconds];

  while (*slot == nil && [limit timeIntervalSinceNow] > 0) {
    [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode
                             beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
  }
}

static BOOL tempLeftovers(void)
{
  NSEnumerator *e = [[[NSFileManager defaultManager]
                       directoryContentsAtPath: NSTemporaryDirectory()] objectEnumerator];
  NSString *prefix = [NSString stringWithFormat: @"GWLookInside-%d-", getpid()];
  NSString *name;

  while ((name = [e nextObject]) != nil) {
    if ([name hasPrefix: prefix]) {
      return YES;
    }
  }
  return NO;
}

int main(int argc, char **argv)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *bin = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"t_GWLookInsideToolRun-%d", getppid()]];
  NSString *picture = [bin stringByAppendingPathComponent: @"picture.png"];
  RenderTarget *target = [RenderTarget new];
  GWLookInsidePDFRenderer *pdf;
  GWLookInsideVideoPoster *video;
  NSBitmapImageRep *rep;

  /* The tools are looked for on the PATH the process started with. */
  if (getenv("T_LOOKINSIDE_TOOLS") == NULL) {
    [fm createDirectoryAtPath: bin withIntermediateDirectories: YES attributes: nil error: NULL];
    setenv("T_LOOKINSIDE_TOOLS", "1", 1);
    setenv("PATH", [[NSString stringWithFormat: @"%@:%s", bin, getenv("PATH")] UTF8String], 1);
    execv(argv[0], argv);
    return 1;
  }

  rep = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL pixelsWide: 4 pixelsHigh: 4
                                              bitsPerSample: 8 samplesPerPixel: 3 hasAlpha: NO
                                                   isPlanar: NO
                                             colorSpaceName: NSDeviceRGBColorSpace
                                                bytesPerRow: 0 bitsPerPixel: 0] autorelease];
  [[rep representationUsingType: NSPNGFileType properties: nil] writeToFile: picture atomically: NO];
  writeTool(bin, @"pdftoppm", [NSString stringWithFormat:
    @"cp '%@' \"$last-01.png\"; cp '%@' \"$last-02.png\"", picture, picture]);
  writeTool(bin, @"ffmpeg", [NSString stringWithFormat: @"cp '%@' \"$last\"", picture]);

  pdf = [[GWLookInsidePDFRenderer alloc] initWithTarget: target];
  PASS([pdf startWithPath: @"/some.pdf"], "the PDF tool starts");
  runUntilHanded(&target->pages, 10.0);
  PASS([target->pages count] == 2, "every page it made is handed over in order");
  PASS(tempLeftovers() == NO, "and what it wrote is cleaned up");
  [pdf release];

  video = [[GWLookInsideVideoPoster alloc] initWithTarget: target];
  PASS([video startWithPath: @"/some.mp4"], "the video tool starts");
  runUntilHanded(&target->poster, 10.0);
  PASS(target->poster != nil, "the poster frame is handed over");
  PASS(tempLeftovers() == NO, "and its file is cleaned up");
  [video release];

  writeTool(bin, @"ffmpeg", @"exit 1");
  DESTROY(target->poster);
  video = [[GWLookInsideVideoPoster alloc] initWithTarget: target];
  [video startWithPath: @"/some.mp4"];
  runUntilHanded(&target->poster, 1.0);
  PASS(target->poster == nil, "a tool that fails hands nothing over");
  [video cancel];
  [video release];

  [fm removeFileAtPath: bin handler: nil];
  [target release];
  [arp release];
  return 0;
}
