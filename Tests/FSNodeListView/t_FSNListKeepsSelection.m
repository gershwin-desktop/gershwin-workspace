/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_FSNListKeepsSelection.m - items coming and going in the folder a list
 * shows leave the selection alone: what is selected and still there stays
 * selected. A view switch writes the folder's settings beside its items,
 * and the list then lost the item the user had chosen. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "FSNListView.h"
#import "FSNode.h"

static NSDictionary *event(NSString *path, NSString *name, NSString *file)
{
  return [NSDictionary dictionaryWithObjectsAndKeys:path, @"path", name, @"event",
                                                    [NSArray arrayWithObject:file], @"files", nil];
}

static NSArray *selectedNames(FSNListView *view)
{
  return [[[view selectedNodes] valueForKey:@"name"] sortedArrayUsingSelector:@selector(compare:)];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *dir = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"t_FSNListKeepsSelection_%d",
                                                                (int)getpid()]];
  NSScrollView *scroll;
  FSNListView *view;
  NSArray *both;

  [NSApplication sharedApplication];
  [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
  [@"a" writeToFile:[dir stringByAppendingPathComponent:@"a.txt"] atomically:NO];
  [@"b" writeToFile:[dir stringByAppendingPathComponent:@"b.txt"] atomically:NO];
  [@"c" writeToFile:[dir stringByAppendingPathComponent:@"c.txt"] atomically:NO];

  scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 600, 300)];
  view = [[FSNListView alloc] initWithFrame:[[scroll contentView] bounds]
                            dataSourceClass:[FSNListViewDataSource class]];
  [scroll setDocumentView:view];
  [view showContentsOfNode:[FSNode nodeWithPath:dir]];
  [view selectRepsOfSubnodes:[NSArray arrayWithObjects:
                                          [FSNode nodeWithPath:[dir stringByAppendingPathComponent:
                                                                        @"b.txt"]],
                                          [FSNode nodeWithPath:[dir stringByAppendingPathComponent:
                                                                        @"c.txt"]],
                                          nil]];
  both = [NSArray arrayWithObjects:@"b.txt", @"c.txt", nil];
  PASS_EQUAL(selectedNames(view), both, "two items are selected");

  [@"0" writeToFile:[dir stringByAppendingPathComponent:@"0.txt"] atomically:NO];
  [view watchedPathChanged:event(dir, @"GWFileCreatedInWatchedDirectory", @"0.txt")];
  PASS_EQUAL(selectedNames(view), both, "they stay selected when an item comes in before them");

  [fm removeItemAtPath:[dir stringByAppendingPathComponent:@"a.txt"] error:NULL];
  [view watchedPathChanged:event(dir, @"GWFileDeletedInWatchedDirectory", @"a.txt")];
  PASS_EQUAL(selectedNames(view), both, "and when one before them goes");

  [fm removeItemAtPath:[dir stringByAppendingPathComponent:@"b.txt"] error:NULL];
  [view watchedPathChanged:event(dir, @"GWFileDeletedInWatchedDirectory", @"b.txt")];
  PASS_EQUAL(selectedNames(view), [NSArray arrayWithObject:@"c.txt"],
             "a selected item that goes leaves the rest selected");

  [fm removeItemAtPath:[dir stringByAppendingPathComponent:@"c.txt"] error:NULL];
  [view watchedPathChanged:event(dir, @"GWFileDeletedInWatchedDirectory", @"c.txt")];
  PASS([[view selectedPaths] count] == 0, "when the only selected item goes nothing is selected");

  [view release];
  [scroll release];
  [fm removeItemAtPath:dir error:NULL];
  [arp release];
  return 0;
}
