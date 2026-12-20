/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Outside previewers (S-LOOK-302): the principal class of a bundle answers
 * the picture, and a previewer that fails or runs past the two second limit
 * leaves the generic preview.  The lookup of bundles by their
 * GWPreviewExtensions in Library/Previewers is not covered: the Library
 * domains of a test cannot be redirected, and a bundle needs compiled code. */

#import "../Platform/ApplicationTestSupport.h"
#import "GWLookInsidePreview.h"
#import "Testing.h"
#import <AppKit/AppKit.h>
#import <objc/runtime.h>

NSImage *GWIconForItem(GWItem *item, CGFloat size)
{
  return nil;
}

@interface PlugInGood : NSObject <GWPreviewPlugIn>
@end
@implementation PlugInGood
- (NSImage *)previewImageForPath:(NSString *)path maximumSize:(NSSize)size
{
  return [[[NSImage alloc] initWithSize:NSMakeSize(7, 5)] autorelease];
}
@end

@interface PlugInSlow : NSObject <GWPreviewPlugIn>
@end
@implementation PlugInSlow
- (NSImage *)previewImageForPath:(NSString *)path maximumSize:(NSSize)size
{
  [NSThread sleepForTimeInterval:2.4];
  return [[[NSImage alloc] initWithSize:NSMakeSize(7, 5)] autorelease];
}
@end

@interface PlugInBroken : NSObject <GWPreviewPlugIn>
@end
@implementation PlugInBroken
- (NSImage *)previewImageForPath:(NSString *)path maximumSize:(NSSize)size
{
  [NSException raise:@"BrokenPlugIn" format:@"cannot preview"];
  return nil;
}
@end

/* The previewer for an extension: the bundles of the real Library domains
 * cannot be redirected, so the lookup is replaced by this one. */
static NSDictionary *PlugIns;

static id PlugInForExtension(id self, SEL _cmd, NSString *extension)
{
  return [PlugIns objectForKey:extension];
}

static NSImage *PictureOf(NSView *view)
{
  return [view valueForKey:@"picture"];
}

static void Spin(NSTimeInterval seconds)
{
  [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  START_SET("S-LOOK-302 outside previewers: the picture, a failure and the limit")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  PlugIns = [[NSDictionary alloc]
      initWithObjectsAndKeys:[[[PlugInGood alloc] init] autorelease], @"gwgood",
                             [[[PlugInSlow alloc] init] autorelease], @"gwslow",
                             [[[PlugInBroken alloc] init] autorelease], @"gwbroken", nil];
  Method lookup = class_getClassMethod([GWLookInsidePreview class], @selector(plugInForExtension:));
  IMP original = method_setImplementation(lookup, (IMP)PlugInForExtension);
  NSRect frame = NSMakeRect(0, 0, 300, 200);
  /* Binary files, so that nothing but the extension decides. */
  NSString *root = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"gwplugin-%@",
                                                                [[NSProcessInfo processInfo]
                                                                    globallyUniqueString]]];
  [[NSFileManager defaultManager] createDirectoryAtPath:root
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  for (NSString *extension in @[ @"gwgood", @"gwbroken", @"gwslow", @"gwother" ]) {
    [[NSMutableData dataWithLength:64]
        writeToFile:[root
                        stringByAppendingPathComponent:[@"item." stringByAppendingString:extension]]
         atomically:NO];
  }

  NSView *good =
      [GWLookInsidePreview viewForPath:[root stringByAppendingPathComponent:@"item.gwgood"]
                                 frame:frame
                                 style:GWPreviewStyleFull];
  PASS(good != nil && PictureOf(good) == nil,
       "a file of a served type shows the generic preview at first");
  Spin(0.5);
  PASS(PictureOf(good) != nil && [PictureOf(good) size].width == 7,
       "the previewer's picture replaces it, asked off the main thread");

  NSView *broken =
      [GWLookInsidePreview viewForPath:[root stringByAppendingPathComponent:@"item.gwbroken"]
                                 frame:frame
                                 style:GWPreviewStyleFull];
  Spin(0.5);
  PASS(broken != nil && PictureOf(broken) == nil,
       "a previewer that raises is ignored for that file, the generic preview stays");

  NSView *slow =
      [GWLookInsidePreview viewForPath:[root stringByAppendingPathComponent:@"item.gwslow"]
                                 frame:frame
                                 style:GWPreviewStyleFull];
  Spin(3.2);
  PASS(slow != nil && PictureOf(slow) == nil,
       "an answer later than two seconds is ignored, the generic preview stays");

  NSView *plain =
      [GWLookInsidePreview viewForPath:[root stringByAppendingPathComponent:@"item.gwother"]
                                 frame:frame
                                 style:GWPreviewStyleFull];
  PASS(plain != nil && PictureOf(plain) == nil, "a type no previewer lists stays generic");
  method_setImplementation(lookup, original);
  [[NSFileManager defaultManager] removeItemAtPath:root error:NULL];
  END_SET("S-LOOK-302 outside previewers: the picture, a failure and the limit")
  [pool release];
  return 0;
}
