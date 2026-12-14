/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* The picture of dragged icons has a clear border all around. A compositor
 * that finds a window's edges opaque draws a shadow around its whole
 * rectangle, and the picture of an icon filling its square was opaque right
 * up to the edges of its window. The picture travels with the pointer
 * where the icons were taken hold of, border or not. */

#import "FSNIcon.h"
#import "FSNIconDragSession.h"
#import "FSNIconsView.h"
#import "FSNode.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

/* The view tells its desktop application what is selected. */
@interface FakeDesktop : NSObject
+ (id)sharedFake;
- (void)selectionChanged:(NSArray *)newsel;
@end

@implementation FakeDesktop
+ (id)sharedFake
{
  static id shared;

  if (shared == nil) {
    shared = [self new];
  }
  return shared;
}
- (void)selectionChanged:(NSArray *)newsel
{
}
@end

/* How many pixels within margin pixels of the picture's edge show anything. */
static NSUInteger shownNearEdge(NSImage *picture, NSInteger margin)
{
  NSBitmapImageRep *rep = (NSBitmapImageRep *)[[picture representations] objectAtIndex:0];
  NSInteger w = [rep pixelsWide];
  NSInteger h = [rep pixelsHigh];
  NSUInteger shown = 0;
  NSInteger x;
  NSInteger y;

  for (y = 0; y < h; y++) {
    for (x = 0; x < w; x++) {
      if (x >= margin && x < w - margin && y >= margin && y < h - margin) {
        continue;
      }
      if ([[rep colorAtX:x y:y] alphaComponent] > 0.0) {
        shown++;
      }
    }
  }
  return shown;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *dir;
  NSString *file;
  NSWindow *window;
  FSNIconsView *view;
  FSNIcon *icon;
  NSArray *dragged;
  NSImage *picture;
  NSRect group;
  NSRect inWindow;
  NSPoint grab;
  NSPoint pointer = NSMakePoint(300, 250);
  FSNIconDragSession *session;
  NSWindow *overlay;

  if (getenv("DISPLAY") == NULL) {
    printf("no DISPLAY, skipping\n");
    [arp release];
    return 0;
  }
  [[NSUserDefaults standardUserDefaults] setObject:@"FakeDesktop" forKey:@"DesktopApplicationName"];
  [[NSUserDefaults standardUserDefaults] setObject:@"sharedFake"
                                            forKey:@"DesktopApplicationSelName"];
  [NSApplication sharedApplication];

  dir = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"t_FSNDragImageMargin_%d",
                                                                (int)getpid()]];
  file = [dir stringByAppendingPathComponent:@"a.txt"];
  [fm removeFileAtPath:dir handler:nil];
  [fm createDirectoryAtPath:dir attributes:nil];
  [[NSData data] writeToFile:file atomically:NO];

  window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 600, 400)
                                       styleMask:NSTitledWindowMask
                                         backing:NSBackingStoreBuffered
                                           defer:NO];
  /* -init (not -initWithFrame:) sets up the label font. */
  view = [[FSNIconsView alloc] init];
  [view setFrame:NSMakeRect(0, 0, 600, 400)];
  [window setContentView:view];
  [view showContentsOfNode:[FSNode nodeWithPath:dir]];
  icon = [[view icons] objectAtIndex:0];
  dragged = [NSArray arrayWithObject:icon];

  PASS(FSNDragImageMargin >= 4, "the border is at least 4 points wide (%.0f)", FSNDragImageMargin);

  picture = FSNDragImageOfIcons(dragged, &group);
  PASS(NSEqualRects(group, NSInsetRect([icon frame], -FSNDragImageMargin, -FSNDragImageMargin)),
       "the picture covers the icon and the border around it");
  PASS(NSEqualSizes([picture size], group.size), "and is as big as that");
  PASS(shownNearEdge(picture, (NSInteger)FSNDragImageMargin) == 0,
       "nothing shows within the border");

  /* Taken hold of in the middle of the icon. */
  inWindow = [icon convertRect:[icon bounds] toView:nil];
  grab = NSMakePoint(NSMidX(inWindow), NSMidY(inWindow));
  session = [[FSNIconDragSession alloc] initWithIcons:dragged
                                               source:icon
                                             inWindow:window
                                            grabPoint:grab];
  [session followPointerAtScreenPoint:pointer];
  overlay = [session valueForKey:@"overlay"];
  PASS(NSEqualPoints(NSMakePoint(NSMinX([overlay frame]) + FSNDragImageMargin,
                                 NSMinY([overlay frame]) + FSNDragImageMargin),
                     NSMakePoint(pointer.x - (grab.x - NSMinX(inWindow)),
                                 pointer.y - (grab.y - NSMinY(inWindow)))),
       "the icon in the picture stands where it was taken hold of, from the pointer");

  [session release];
  [window close];
  [fm removeFileAtPath:dir handler:nil];
  [arp release];
  return 0;
}
