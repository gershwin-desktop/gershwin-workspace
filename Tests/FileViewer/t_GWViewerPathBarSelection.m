/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_GWViewerPathBarSelection - the path bar of a browsing window ends at
 * the one selected item, so its path can be read; with several selected it
 * ends at their folder, as there is no one path to show. */

#import "FSNIcon.h"
#import "FSNode.h"
#import "GWViewerIconsPath.h"
#import "Testing.h"
#import "Workspace.h"
#import <AppKit/AppKit.h>

/* GWViewerIconsPath.m talks to Workspace only from its context menu, which
 * this test never asks for; the stub lets the class link on its own. */
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wincomplete-implementation"
#pragma clang diagnostic ignored "-Wprotocol"
@implementation Workspace
+ (Workspace *)gworkspace
{
  return nil;
}
@end
#pragma clang diagnostic pop

#include "../../Workspace/FileViewer/GWViewerIconsPath.m"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *dir = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"t_PathBarSel_%d", (int)getpid()]];
  GWViewerIconsPath *bar;
  FSNode *folder;
  FSNode *first;
  FSNode *second;
  NSArray *components;
  NSArray *both;

  if (getenv("DISPLAY") == NULL) {
    printf("no DISPLAY, skipping\n");
    [arp release];
    return 0;
  }
  [NSApplication sharedApplication];
  [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
  [@"a" writeToFile:[dir stringByAppendingPathComponent:@"first.txt"] atomically:NO];
  [@"b" writeToFile:[dir stringByAppendingPathComponent:@"second.txt"] atomically:NO];
  folder = [FSNode nodeWithPath:dir];
  first = [FSNode nodeWithPath:[dir stringByAppendingPathComponent:@"first.txt"]];
  second = [FSNode nodeWithPath:[dir stringByAppendingPathComponent:@"second.txt"]];
  components = [FSNode nodeComponentsFromNode:[FSNode nodeWithPath:@"/"] toNode:folder];
  both = [NSArray arrayWithObjects:first, second, nil];

  bar = [[GWViewerIconsPath alloc] initWithFrame:NSMakeRect(0, 0, 600, 24)
                                    visibleIcons:8
                                       forViewer:nil
                                    ownsScroller:NO];

  START_SET("the end of the path bar")

  [bar showPathComponents:components selection:[NSArray arrayWithObject:first]];
  PASS([[[bar lastIcon] node] isEqual:first], "one selected item ends the path bar");

  [bar showPathComponents:components selection:both];
  PASS([[[bar lastIcon] node] isEqual:folder],
       "with two selected the path bar ends at their folder");
  PASS([[bar lastIcon] selection] == nil, "the folder is shown as itself, not as a selection");

  END_SET("the end of the path bar")

  [bar release];
  [fm removeItemAtPath:dir error:NULL];
  [arp release];
  return 0;
}
