/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* Plain folders share one icon cache entry: opening a folder with many
 * subfolders keeps the icons already cached for other items. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "FSNode.h"
#import "FSNodeRep.h"

static const int FolderCount = 3 * FSNIconCacheCapacity;

int
main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *dir = [NSTemporaryDirectory()
    stringByAppendingPathComponent: @"t_FSNIconCacheFolders"];
  NSString *probe = [dir stringByAppendingPathComponent: @"probe"];
  NSImage *first = nil;
  BOOL shared = YES;
  FSNodeRep *rep;
  int i;

  [NSApplication sharedApplication];
  rep = [FSNodeRep sharedInstance];

  [fm removeFileAtPath: dir handler: nil];
  [fm createDirectoryAtPath: dir withIntermediateDirectories: YES attributes: nil error: NULL];
  for (i = 0; i < FolderCount; i++)
    {
      [fm createDirectoryAtPath: [dir stringByAppendingPathComponent:
                                        [NSString stringWithFormat: @"f%d", i]]
        withIntermediateDirectories: NO attributes: nil error: NULL];
    }

  [rep cachedIconOfSize: 48 forKey: probe
            addBaseIcon: [[NSWorkspace sharedWorkspace] iconForFile: dir]];

  for (i = 0; i < FolderCount; i++)
    {
      NSString *path = [dir stringByAppendingPathComponent:
                              [NSString stringWithFormat: @"f%d", i]];
      NSImage *icon = [rep iconOfSize: 48 forNode: [FSNode nodeWithPath: path]];

      if (first == nil)
        {
          first = [icon retain];
        }
      else if (icon != first)
        {
          shared = NO;
        }
    }

  PASS(shared, "%d plain folders are drawn with one icon", FolderCount);
  PASS([rep cachedBaseIconForKey: probe] != nil,
       "showing them keeps the icon cached for another item");

  [first release];
  [fm removeFileAtPath: dir handler: nil];
  [arp release];
  return 0;
}
