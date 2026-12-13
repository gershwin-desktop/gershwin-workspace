/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_FSNPathTrashName.m - wherever the Trash itself is shown, in a path bar
 * above all, it goes by the name its window has and with its own icon,
 * not as the hidden folder that holds it. */

#import <AppKit/AppKit.h>
#import "FSNode.h"
#import "FSNodeRep.h"
#import "Testing.h"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *dir = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"t_FSNPathTrashName_%d",
                                                                (int)getpid()]];
  NSString *trash = [dir stringByAppendingPathComponent:@".Trash"];
  NSString *other = [[dir stringByAppendingPathComponent:@"elsewhere"]
      stringByAppendingPathComponent:@".Trash"];
  NSBundle *bundle = [NSBundle bundleForClass:[FSNode class]];
  FSNodeRep *rep;
  FSNode *node;
  NSImage *icon;

  [NSApplication sharedApplication];
  [fm createDirectoryAtPath:trash withIntermediateDirectories:YES attributes:nil error:NULL];
  [fm createDirectoryAtPath:other withIntermediateDirectories:YES attributes:nil error:NULL];
  rep = [FSNodeRep sharedInstance];
  [rep setTrashPath:trash];

  node = [FSNode nodeWithPath:trash];
  PASS_EQUAL([node displayName], NSLocalizedStringFromTableInBundle(@"Trash", nil, bundle, @""),
             "the Trash is shown by its name");
  PASS_EQUAL([node name], @".Trash", "while its file name stays what it is");
  icon = [rep iconOfSize:32 forNode:node];
  PASS([[icon TIFFRepresentation] isEqual:[[rep trashIconOfSize:32] TIFFRepresentation]],
       "and with the icon of the empty Trash");
  [@"x" writeToFile:[trash stringByAppendingPathComponent:@"thrown away"] atomically:NO];
  icon = [rep iconOfSize:32 forNode:node];
  PASS([[icon TIFFRepresentation] isEqual:[[rep trashFullIconOfSize:32] TIFFRepresentation]],
       "or of the full one, with something in it");

  node = [FSNode nodeWithPath:other];
  PASS_EQUAL([node displayName], @".Trash", "a folder of that name elsewhere keeps its name");

  [fm removeItemAtPath:dir error:NULL];
  [arp release];
  return 0;
}
