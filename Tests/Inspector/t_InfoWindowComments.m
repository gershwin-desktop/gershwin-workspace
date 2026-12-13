/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_InfoWindowComments - the Comments box of an Info window is a plain
 * field until its text outgrows it: no empty scroller stands beside a
 * short comment, and one comes when the text needs it. */

#import "InfoWindow.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

static BOOL scrollerShown(NSScrollView *scroll)
{
  NSScroller *scroller = [scroll verticalScroller];

  return [scroll hasVerticalScroller] && scroller != nil && [scroller superview] != nil &&
         [scroller isHidden] == NO;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSString *file = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"t_InfoComments_%d.txt",
                                                                (int)getpid()]];
  InfoWindow *info;
  NSTextView *comment;
  NSScrollView *scroll;
  NSMutableString *longText = [NSMutableString string];
  int i;

  if (getenv("DISPLAY") == NULL) {
    printf("no DISPLAY, skipping\n");
    [arp release];
    return 0;
  }
  [NSApplication sharedApplication];
  [[NSUserDefaults standardUserDefaults] setObject:[NSArray arrayWithObject:@"Comments"]
                                            forKey:@"InfoWindowOpenSections"];
  [@"words" writeToFile:file atomically:NO];

  info = [[InfoWindow alloc] initWithPath:file labelWriter:nil];
  [info refresh];
  comment = [info valueForKey:@"_commentView"];
  scroll = [comment enclosingScrollView];
  PASS(scroll != nil && scrollerShown(scroll) == NO, "a short comment has no scroller beside it");

  for (i = 0; i < 40; i++) {
    [longText appendString:@"A line of a long comment.\n"];
  }
  [comment setString:longText];
  /* Sized as the text view sizes itself when drawn. */
  [comment sizeToFit];
  [scroll tile];
  [scroll reflectScrolledClipView:[scroll contentView]];
  PASS(scrollerShown(scroll), "a long one can be scrolled");
  PASS(NSMaxX([comment frame]) <= NSWidth([[scroll contentView] bounds]) + 0.5,
       "and its text stays clear of the scroller");

  [info release];
  [[NSFileManager defaultManager] removeItemAtPath:file error:NULL];
  [arp release];
  return 0;
}
