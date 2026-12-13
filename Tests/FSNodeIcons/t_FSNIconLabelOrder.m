/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_FSNIconLabelOrder - icons put in order by label come in the order Arrange
 * By Label uses, and by name among those with the same label, so Clean Up By
 * Label lays them out the same way every time. */

#import "FSNIcon.h"
#import "FSNode.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

static FSNIcon *iconFor(NSString *dir, NSString *name, NSInteger label)
{
  NSString *path = [dir stringByAppendingPathComponent:name];
  FSNIcon *icon;

  [@"x" writeToFile:path atomically:NO];
  icon = [[[FSNIcon alloc] initForNode:[FSNode nodeWithPath:path]
                          nodeInfoType:FSNInfoNameType
                          extendedType:nil
                              iconSize:48
                          iconPosition:NSImageAbove
                             labelFont:[NSFont systemFontOfSize:12]
                             textColor:[NSColor blackColor]
                             gridIndex:0
                             dndSource:NO
                             acceptDnd:NO
                             slideBack:NO] autorelease];
  [icon setLabelIndex:label];
  return icon;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *dir = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString
                                         stringWithFormat:@"t_FSNLabelOrder_%d", (int)getpid()]];
  NSMutableArray *icons = [NSMutableArray array];
  NSMutableArray *names = [NSMutableArray array];
  NSUInteger i;

  [NSApplication sharedApplication];
  [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];

  [icons addObject:iconFor(dir, @"Zebra", 0)];
  [icons addObject:iconFor(dir, @"Mango", 2)];
  [icons addObject:iconFor(dir, @"Apple", 0)];
  [icons addObject:iconFor(dir, @"Kiwi", 2)];
  [icons addObject:iconFor(dir, @"Banana", 1)];
  [icons addObject:iconFor(dir, @"Cherry", 2)];

  PASS([[icons objectAtIndex:1] compareAccordingToLabel:[icons objectAtIndex:3]] ==
           NSOrderedDescending,
       "two icons with the same label go by name");

  [icons sortUsingSelector:@selector(compareAccordingToLabel:)];
  for (i = 0; i < [icons count]; i++) {
    [names addObject:[[[icons objectAtIndex:i] node] name]];
  }
  PASS([[names componentsJoinedByString:@","] isEqual:@"Apple,Zebra,Banana,Cherry,Kiwi,Mango"],
       "the unlabeled first, then by label, and by name within each");

  [fm removeItemAtPath:dir error:NULL];
  [arp release];
  return 0;
}
