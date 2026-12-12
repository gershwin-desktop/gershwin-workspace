/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_FSNLabelMenuItems - every menu that sets a label lists the same
 * labels, in the order of their numbers, each with a dot of its color in
 * front of its name, None with an empty space there. */

#import "FSNFunctions.h"
#import "GSFileMetadata.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

/* Whether the middle of the image has the label's color. */
static BOOL middleHasColor(NSImage *image, NSColor *color)
{
  NSSize size = [image size];
  NSBitmapImageRep *rep;
  NSColor *seen;
  NSColor *want = [color colorUsingColorSpaceName:NSCalibratedRGBColorSpace];

  [image lockFocus];
  rep = [[[NSBitmapImageRep alloc]
      initWithFocusedViewRect:NSMakeRect(0, 0, size.width, size.height)] autorelease];
  [image unlockFocus];
  seen = [[rep colorAtX:(NSInteger)(size.width / 2) y:(NSInteger)(size.height / 2)]
      colorUsingColorSpaceName:NSCalibratedRGBColorSpace];
  return fabs([seen redComponent] - [want redComponent]) < 0.1 &&
         fabs([seen greenComponent] - [want greenComponent]) < 0.1 &&
         fabs([seen blueComponent] - [want blueComponent]) < 0.1;
}

/* Whether nothing is drawn in the middle of the image. */
static BOOL middleIsClear(NSImage *image)
{
  NSSize size = [image size];
  NSBitmapImageRep *rep;

  [image lockFocus];
  rep = [[[NSBitmapImageRep alloc]
      initWithFocusedViewRect:NSMakeRect(0, 0, size.width, size.height)] autorelease];
  [image unlockFocus];
  return [[rep colorAtX:(NSInteger)(size.width / 2)
                      y:(NSInteger)(size.height / 2)] alphaComponent] < 0.1;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSArray *items;
  NSUInteger i;
  BOOL tagsInOrder = YES;
  BOOL dotsColored = YES;
  BOOL actionsSet = YES;

  if (getenv("DISPLAY") == NULL) {
    printf("no DISPLAY, skipping\n");
    [arp release];
    return 0;
  }
  [NSApplication sharedApplication];
  items = FSNLabelMenuItems(@selector(setLabelForNodes:), NSApp);

  PASS([items count] == 8, "None and the seven colors");
  PASS([[[items objectAtIndex:0] title] isEqual:@"None"], "None comes first");
  PASS([[items objectAtIndex:0] image] != nil &&
           NSEqualSizes([[[items objectAtIndex:0] image] size],
                        [[[items objectAtIndex:1] image] size]) &&
           middleIsClear([[items objectAtIndex:0] image]),
       "with an empty space where a dot would be, so the names line up");
  for (i = 0; i < [items count]; i++) {
    NSMenuItem *item = [items objectAtIndex:i];

    tagsInOrder = tagsInOrder && [item tag] == (NSInteger)i;
    actionsSet = actionsSet && sel_isEqual([item action], @selector(setLabelForNodes:)) &&
                 [item target] == NSApp;
    if (i > 0) {
      dotsColored = dotsColored && [item image] != nil &&
                    middleHasColor([item image], [GSFileMetadata colorForLabel:(GSFileLabel)i]);
    }
  }
  PASS(tagsInOrder, "each item's tag is its label number");
  PASS(dotsColored, "each color shows a dot of that color");
  PASS(actionsSet, "and every item sends the action given to the target given");
  PASS([[[items objectAtIndex:1] title] isEqual:@"Red"], "the names are the labels' names");

  [arp release];
  return 0;
}
