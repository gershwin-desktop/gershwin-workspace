/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* A minimal extension written to the shipping application's documented
 * protocol (S-EXT-030), built with its documented out-of-tree recipe
 * (GNUmakefile): for a selection of items whose names start with
 * "legacy-" it adds the item "Legacy Sample Item", and choosing it
 * writes the selected paths to legacy-chosen.txt next to the first. */

#import "GWorkspaceExtension.h"
#import <FSNode/FSNode.h>

@interface LegacySample : NSObject <GWorkspaceExtension>
@end

@implementation LegacySample

- (BOOL)extensionCanHandleNodes:(NSArray *)nodes
{
  NSUInteger i;

  for (i = 0; i < [nodes count]; i++)
    {
      if (![[[nodes objectAtIndex: i] name] hasPrefix: @"legacy-"])
        {
          return NO;
        }
    }
  return [nodes count] > 0;
}

- (void)extensionAppendToContextMenu:(NSMenu *)menu forNodes:(NSArray *)nodes
{
  NSMenuItem *item = [[NSMenuItem alloc] initWithTitle: @"Legacy Sample Item"
                                                action: @selector(choose:)
                                         keyEquivalent: @""];
  NSMutableArray *paths = [NSMutableArray array];
  NSUInteger i;

  for (i = 0; i < [nodes count]; i++)
    {
      [paths addObject: [[nodes objectAtIndex: i] path]];
    }
  [item setTarget: self];
  [item setRepresentedObject: paths];
  [menu addItem: item];
  [item release];
}

- (void)choose:(id)sender
{
  NSArray *paths = [sender representedObject];
  NSString *folder = [[paths objectAtIndex: 0] stringByDeletingLastPathComponent];

  [[paths componentsJoinedByString: @"\n"]
    writeToFile: [folder stringByAppendingPathComponent: @"legacy-chosen.txt"]
     atomically: YES
       encoding: NSUTF8StringEncoding
          error: NULL];
}

- (NSImage *)badgeImageForNode:(FSNode *)node
{
  return nil;
}

@end
