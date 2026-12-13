/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_FSNRenameKeepsName - once a name has been edited in an icon view,
 * every icon selected after it still shows its name on the selection
 * plate. */

#import "FSNIcon.h"
#import "FSNIconsView.h"
#import "FSNRenameController.h"
#import "FSNode.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

/* The view's name field standing in for the label of the one selected
 * icon: shown, holding the icon's name, and drawing its plate. */
static NSTextField *plateOfSelection(FSNIconsView *view, NSString *name)
{
  FSNIcon *icon = [[view selectedReps] lastObject];
  NSView *sub;

  for (sub in [view subviews]) {
    if ([sub isKindOfClass:[NSTextField class]] && [sub isHidden] == NO &&
        [[(NSTextField *)sub stringValue] isEqual:name] &&
        NSIntersectsRect([sub frame], [view convertRect:[icon labelRect] fromView:icon])) {
      return (NSTextField *)sub;
    }
  }
  return nil;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  FSNRenameController *renamer;
  NSString *dir, *path;
  NSWindow *win;
  NSScrollView *scroll;
  FSNIconsView *view;

  if (getenv("DISPLAY") == NULL) {
    printf("no DISPLAY, skipping\n");
    [arp release];
    return 0;
  }
  [NSApplication sharedApplication];
  dir = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"t_FSNRename_%d", (int)getpid()]];
  [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
  path = [dir stringByAppendingPathComponent:@"Budget"];
  [@"x" writeToFile:path atomically:NO];
  [@"x" writeToFile:[dir stringByAppendingPathComponent:@"Letter"] atomically:NO];

  win = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 600, 300)
                                    styleMask:NSTitledWindowMask
                                      backing:NSBackingStoreBuffered
                                        defer:NO];
  view = [[FSNIconsView alloc] init];
  [view setFrame:NSMakeRect(0, 0, 600, 300)];
  scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 600, 300)];
  [scroll setDocumentView:view];
  [[win contentView] addSubview:scroll];
  [view showContentsOfNode:[FSNode nodeWithPath:dir]];

  [view selectRepsOfPaths:[NSArray arrayWithObject:path]];
  PASS([plateOfSelection(view, @"Budget") drawsBackground], "a selected name sits on its plate");

  renamer = [FSNRenameController sharedController];
  PASS([renamer beginRenameOfRep:[[view selectedReps] lastObject] inHost:view],
       "renaming the selected icon begins");
  /* A folder watcher reporting the item just created lays the view out
   * again a moment after its name was opened for typing. */
  [view tile];
  PASS([renamer isEditingInHost:view], "laying the view out again leaves the name open for typing");
  [renamer commitActiveEditing];

  [view selectRepsOfPaths:[NSArray arrayWithObject:[dir stringByAppendingPathComponent:@"Letter"]]];
  PASS([plateOfSelection(view, @"Letter") drawsBackground],
       "after renaming, the next selected name still sits on its plate");

  [scroll release];
  [view release];
  [win release];
  [fm removeItemAtPath:dir error:NULL];
  [arp release];
  return 0;
}
