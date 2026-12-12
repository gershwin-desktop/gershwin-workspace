/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* A file created or deleted in a folder the user has scrolled down in, or a
 * reload of it, leaves the scroll position where it was; only a folder shown
 * anew starts at the top. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "FSNIconsView.h"
#import "FSNode.h"

static const NSUInteger Count = 300;

/* Like the viewer's icon view: a browser view, top-down. */
@interface FlippedIconsView : FSNIconsView
@end

@implementation FlippedIconsView
- (BOOL)isFlipped
{
  return YES;
}
@end

static NSString *
nameAt(NSUInteger i)
{
  return [NSString stringWithFormat: @"f%04lu", (unsigned long)i];
}

static CGFloat
scrolledY(NSScrollView *scroll)
{
  return NSMinY([[scroll contentView] bounds]);
}

static void
userScrollsTo(NSScrollView *scroll, CGFloat y)
{
  NSClipView *clip = [scroll contentView];

  [clip scrollToPoint: [clip constrainScrollPoint: NSMakePoint(0, y)]];
  [scroll reflectScrolledClipView: clip];
}

static void
report(FSNIconsView *view, FSNode *dir, NSString *event, NSString *name)
{
  [view watchedPathChanged: [NSDictionary dictionaryWithObjectsAndKeys:
                               event, @"event",
                               [NSArray arrayWithObject: name], @"files",
                               [dir path], @"path", nil]];
}

int
main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:
                      [NSString stringWithFormat: @"fsnkeepsscroll-%d", getpid()]];
  NSString *other = [root stringByAppendingPathComponent: @"f0000"];
  NSString *created = [root stringByAppendingPathComponent: @"new file"];
  NSScrollView *scroll;
  FSNIconsView *view;
  FSNode *dir;
  CGFloat before;
  NSUInteger i;

  if (getenv("DISPLAY") == NULL)
    {
      printf("no DISPLAY, skipping\n");
      [arp release];
      return 0;
    }
  [NSApplication sharedApplication];

  [fm removeFileAtPath: root handler: nil];
  [fm createDirectoryAtPath: root attributes: nil];
  for (i = 0; i < Count; i++)
    {
      [@"" writeToFile: [root stringByAppendingPathComponent: nameAt(i)] atomically: NO];
    }
  [fm removeFileAtPath: other handler: nil];
  [fm createDirectoryAtPath: other attributes: nil];
  dir = [FSNode nodeWithPath: root];

  /* -init (not -initWithFrame:) assigns the fsnodeRep ivar. */
  view = [[FlippedIconsView alloc] init];
  scroll = [[[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 600, 400)] autorelease];
  [scroll setHasVerticalScroller: YES];
  [scroll setDocumentView: view];
  [view showContentsOfNode: dir];
  PASS(NSHeight([view frame]) > 2000, "the folder is several screens tall");
  PASS(scrolledY(scroll) == 0, "a folder shown anew starts at the top");

  userScrollsTo(scroll, 1000);
  before = scrolledY(scroll);
  PASS(before > 900, "the user scrolled down (to %.0f)", before);

  [@"" writeToFile: created atomically: NO];
  report(view, dir, @"GWFileCreatedInWatchedDirectory", @"new file");
  PASS([[view reps] count] == Count + 1, "the created file is shown");
  PASS(scrolledY(scroll) == before, "a created file keeps the scroll position (%.0f, was %.0f)",
       scrolledY(scroll), before);

  [fm removeFileAtPath: created handler: nil];
  report(view, dir, @"GWFileDeletedInWatchedDirectory", @"new file");
  PASS([[view reps] count] == Count, "the deleted file goes");
  PASS(scrolledY(scroll) == before, "a deleted file keeps the scroll position (%.0f, was %.0f)",
       scrolledY(scroll), before);

  [view reloadContents];
  PASS(scrolledY(scroll) == before, "a reload keeps the scroll position (%.0f, was %.0f)",
       scrolledY(scroll), before);

  [view showContentsOfNode: [FSNode nodeWithPath: other]];
  [view showContentsOfNode: dir];
  PASS(scrolledY(scroll) == 0, "showing the folder again starts at the top");

  [view release];
  [fm removeFileAtPath: root handler: nil];
  [arp release];
  return 0;
}
