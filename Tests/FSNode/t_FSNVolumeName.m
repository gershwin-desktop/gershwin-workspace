/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* A disk goes by its file system label, which the application's volume
 * naming gives; the root without a label is the System Disk. */

#import <AppKit/AppKit.h>

#import "FSNode.h"
#import "FSNodeRep.h"
#import "Testing.h"

@interface FakeVolumeNaming : NSObject <FSNVolumeNaming> {
@public
  NSDictionary *_labels;
}
@end

@implementation FakeVolumeNaming
- (NSString *)nameOfVolumeAtPath:(NSString *)path
{
  return [_labels objectForKey:path];
}
- (NSString *)fileSystemTypeOfVolumeAtPath:(NSString *)path
{
  return nil;
}
@end

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  FakeVolumeNaming *naming = [FakeVolumeNaming new];
  FSNodeRep *rep = [FSNodeRep sharedInstance];
  NSString *dir = NSTemporaryDirectory();

  PASS_EQUAL([[FSNode nodeWithPath:@"/"] name], @"System Disk",
             "without volume naming the root is the System Disk");
  PASS_EQUAL([[FSNode nodeWithPath:dir] name], [dir lastPathComponent],
             "and a folder goes by its own name");

  naming->_labels = [[NSDictionary alloc] initWithObjectsAndKeys:@"Data.Disk", dir, nil];
  [rep setVolumeNaming:naming];

  PASS_EQUAL([[FSNode nodeWithPath:dir] name], @"Data.Disk", "a labeled disk goes by its label");
  PASS_EQUAL([[FSNode nodeWithPath:dir] displayName], @"Data.Disk",
             "with nothing of it taken for an extension to hide");
  PASS_EQUAL([[FSNode nodeWithPath:@"/"] name], @"System Disk",
             "the root without a label stays the System Disk");

  [naming->_labels release];
  naming->_labels = [[NSDictionary alloc] initWithObjectsAndKeys:@"Root", @"/", nil];
  PASS_EQUAL([[FSNode nodeWithPath:@"/"] name], @"Root", "a labeled root goes by its label");
  PASS_EQUAL([[FSNode nodeWithPath:@"/"] displayName], @"Root", "also where it is displayed");

  [rep setVolumeNaming:nil];
  [naming->_labels release];
  [naming release];
  [arp release];
  return 0;
}
