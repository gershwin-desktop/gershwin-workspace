/* dragsource.m - a GNUstep window that starts a file drag on mouse down.
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */
#import <AppKit/AppKit.h>

@interface SourceView : NSView
@end

@implementation SourceView
- (void) drawRect: (NSRect)r
{
  [[NSColor orangeColor] set];
  NSRectFill([self bounds]);
}
- (BOOL) acceptsFirstMouse: (NSEvent *)e
{
  return YES;
}
- (NSDragOperation) draggingSourceOperationMaskForLocal: (BOOL)isLocal
{
  return NSDragOperationCopy | NSDragOperationGeneric;
}
- (void) mouseDown: (NSEvent *)e
{
  NSPasteboard *pb = [NSPasteboard pasteboardWithName: NSDragPboard];
  NSImage *img = [[[NSImage alloc] initWithSize: NSMakeSize(32, 32)] autorelease];

  [img lockFocus];
  [[NSColor blueColor] set];
  NSRectFill(NSMakeRect(0, 0, 32, 32));
  [img unlockFocus];

  [pb declareTypes: [NSArray arrayWithObject: NSFilenamesPboardType] owner: nil];
  [pb setPropertyList: [NSArray arrayWithObject: @"/tmp"]
              forType: NSFilenamesPboardType];
  NSLog(@"source: starting drag");
  [self dragImage: img
               at: [self convertPoint: [e locationInWindow] fromView: nil]
           offset: NSZeroSize
            event: e
       pasteboard: pb
           source: self
        slideBack: NO];
  NSLog(@"source: drag finished");
}
@end

int main(int argc, const char **argv)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSWindow *w;

  [NSApplication sharedApplication];
  w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 200, 200)
                                  styleMask: NSTitledWindowMask
                                    backing: NSBackingStoreBuffered
                                      defer: NO];
  [w setTitle: @"Drag Source"];
  [w setContentView: [[[SourceView alloc] initWithFrame: NSMakeRect(0, 0, 200, 200)]
                        autorelease]];
  [w setFrameTopLeftPoint: NSMakePoint(0, 768)];
  [w orderFrontRegardless];
  [NSApp run];
  [pool release];
  return 0;
}
