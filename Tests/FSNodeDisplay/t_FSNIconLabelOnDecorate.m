/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* A folder of thousands of items makes thousands of icons at once, on the
 * main thread. Their labels are read from each file's metadata, so that
 * waits until an icon is decorated, as its image does: for the icons in
 * view first, the rest a few at a time. */

#import <AppKit/AppKit.h>

#import "FSNIcon.h"
#import "FSNMetadataProvider.h"
#import "FSNode.h"
#import "FSNodeRep.h"
#import "Testing.h"

@interface CountingProvider : NSObject <FSNMetadataProvider> {
@public
  NSUInteger asked;
}
@end

@implementation CountingProvider
- (NSColor *)labelColorForPath:(NSString *)path
{
  asked++;
  return [path hasSuffix:@"red"] ? [NSColor redColor] : nil;
}
- (NSInteger)labelIndexForPath:(NSString *)path
{
  asked++;
  return [path hasSuffix:@"red"] ? 6 : 0;
}
- (BOOL)isInvisibleAtPath:(NSString *)path
{
  return NO;
}
- (NSImage *)customIconForPath:(NSString *)path
{
  return nil;
}
- (NSPoint)iconPositionForPath:(NSString *)path
{
  return NSMakePoint(-1, -1);
}
- (void)invalidateCachesInDirectory:(NSString *)directory names:(NSArray *)names
{
}
@end

static FSNIcon *iconFor(NSString *path)
{
  return AUTORELEASE([[FSNIcon alloc] initForNode:[FSNode nodeWithPath:path]
                                     nodeInfoType:FSNInfoNameType
                                     extendedType:nil
                                         iconSize:48
                                     iconPosition:NSImageAbove
                                        labelFont:[NSFont systemFontOfSize:12]
                                        textColor:[NSColor blackColor]
                                        gridIndex:0
                                        dndSource:NO
                                        acceptDnd:NO
                                        slideBack:NO]);
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  CountingProvider *provider = AUTORELEASE([CountingProvider new]);
  NSString *dir = [NSTemporaryDirectory()
    stringByAppendingPathComponent:[NSString stringWithFormat:@"t_FSNIconLabel-%d", getpid()]];
  NSMutableArray *icons = [NSMutableArray array];
  FSNIcon *red;
  int i;

  [NSApplication sharedApplication];
  [[FSNodeRep sharedInstance] setMetadataProvider:provider];
  [[NSFileManager defaultManager] createDirectoryAtPath:dir
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  for (i = 0; i < 100; i++) {
    NSString *path = [dir stringByAppendingPathComponent:[NSString stringWithFormat:@"f%d", i]];

    [@"x" writeToFile:path atomically:NO];
    [icons addObject:iconFor(path)];
  }
  [@"x" writeToFile:[dir stringByAppendingPathComponent:@"red"] atomically:NO];
  red = iconFor([dir stringByAppendingPathComponent:@"red"]);

  PASS(provider->asked == 0, "making icons reads no labels");

  [red decorate];
  PASS([[red tagColor] isEqual:[NSColor redColor]] && [red labelIndex] == 6,
       "a decorated icon has its label");
  provider->asked = 0;
  [red decorate];
  [red display];
  PASS(provider->asked == 0, "and it is read once");

  [[icons objectAtIndex:0] setTagColor:[NSColor blueColor]];
  [[icons objectAtIndex:0] decorate];
  PASS([[[icons objectAtIndex:0] tagColor] isEqual:[NSColor blueColor]],
       "a label the folder's view settings gave stays");

  [[NSFileManager defaultManager] removeItemAtPath:dir error:NULL];
  [arp release];
  return 0;
}
