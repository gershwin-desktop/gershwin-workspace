/* droptarget.m - two GNUstep windows that accept file drops.
 * Each drag callback queries the drag pasteboard the way a file manager
 * does (types, availableTypeFromArray:, propertyListForType:); every query
 * is a synchronous call to gpbs.
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */
#import <AppKit/AppKit.h>

@interface DropView : NSView
{
  NSColor *_color;
}
@end

@implementation DropView
- (id) initWithFrame: (NSRect)f color: (NSColor *)c
{
  if ((self = [super initWithFrame: f]) != nil)
    {
      _color = [c retain];
      [self registerForDraggedTypes:
              [NSArray arrayWithObject: NSFilenamesPboardType]];
    }
  return self;
}
- (void) dealloc
{
  [_color release];
  [super dealloc];
}
- (void) drawRect: (NSRect)r
{
  [_color set];
  NSRectFill([self bounds]);
}
- (NSDragOperation) inspect: (id<NSDraggingInfo>)info what: (NSString *)what
{
  NSPasteboard *pb = [info draggingPasteboard];
  NSArray *types = [pb types];
  NSString *t = [pb availableTypeFromArray:
                      [NSArray arrayWithObject: NSFilenamesPboardType]];
  id files = (t != nil) ? [pb propertyListForType: t] : nil;

  NSLog(@"target %@ %@: pb=%p types=%lu files=%@", [[self window] title], what,
        pb, (unsigned long)[types count], files);
  return (files != nil) ? NSDragOperationCopy : NSDragOperationNone;
}
- (NSDragOperation) draggingEntered: (id<NSDraggingInfo>)info
{
  return [self inspect: info what: @"entered"];
}
- (NSDragOperation) draggingUpdated: (id<NSDraggingInfo>)info
{
  return [self inspect: info what: @"updated"];
}
- (void) draggingExited: (id<NSDraggingInfo>)info
{
  NSLog(@"target %@ exited", [[self window] title]);
}
- (BOOL) performDragOperation: (id<NSDraggingInfo>)info
{
  NSLog(@"target %@ DROP %@", [[self window] title],
        [[info draggingPasteboard] propertyListForType: NSFilenamesPboardType]);
  return YES;
}
@end

static void makeWindow(NSString *title, CGFloat x, NSColor *c)
{
  NSRect f = NSMakeRect(0, 0, 200, 200);
  NSWindow *w = [[NSWindow alloc] initWithContentRect: f
                                            styleMask: NSTitledWindowMask
                                              backing: NSBackingStoreBuffered
                                                defer: NO];
  [w setTitle: title];
  [w setContentView: [[[DropView alloc] initWithFrame: f color: c] autorelease]];
  [w setFrameTopLeftPoint: NSMakePoint(x, 768)];
  [w orderFrontRegardless];
}

int main(int argc, const char **argv)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  [NSApplication sharedApplication];
  makeWindow(@"Drop A", 300, [NSColor greenColor]);
  makeWindow(@"Drop B", 600, [NSColor cyanColor]);
  [NSApp run];
  [pool release];
  return 0;
}
