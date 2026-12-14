/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* A volume mounted or unmounted is told to the viewers as a change of its
 * parent folder; an unmounted one is named, so what shows it closes. */

#import "FSNFunctions.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

@interface Listener : NSObject
{
@public
  NSDictionary *info;
}
- (void)changed:(NSNotification *)notif;
@end

@implementation Listener
- (void)changed:(NSNotification *)notif
{
  info = [[notif object] retain];
}
@end

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  Listener *listener = [Listener new];
  NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];

  [nc addObserver:listener
         selector:@selector(changed:)
             name:@"GWFileSystemDidChangeNotification"
           object:nil];

  FSNPostVolumeChange(@"GWFileSystemDidChangeNotification", @"UnmountOperation",
                      @"/media/disk", YES);
  PASS_EQUAL([listener->info objectForKey:@"operation"], @"UnmountOperation",
             "the operation is told");
  PASS_EQUAL([listener->info objectForKey:@"source"], @"/media", "as a change of the parent");
  PASS_EQUAL([listener->info objectForKey:@"destination"], @"/media",
             "in the parent it stays in");
  PASS_EQUAL([listener->info objectForKey:@"files"], [NSArray arrayWithObject:@"disk"],
             "of the volume's own name");
  PASS_EQUAL([listener->info objectForKey:@"unmounted"], @"/media/disk",
             "naming the unmounted volume");
  [listener->info release];

  FSNPostVolumeChange(@"GWFileSystemDidChangeNotification", @"MountOperation", @"/media/disk",
                      NO);
  PASS([listener->info objectForKey:@"unmounted"] == nil, "a mount names nothing unmounted");
  [listener->info release];

  [nc removeObserver:listener];
  [listener release];
  [arp release];
  return 0;
}
