/* t_FSNIconBadgeRelay.m - a folder icon shows a new badge count when the
 * count for its folder arrives, and a window of thousands of icons closes
 * quickly: each icon used to watch for counts itself, and taking thousands
 * of watchers off the notification center one by one took seconds.
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */
#import <AppKit/AppKit.h>

#import "FSNCutMarker.h"
#import "FSNFunctions.h"
#import "FSNIcon.h"
#import "FSNIconsView.h"
#import "FSNode.h"
#import "FSNodeRep.h"
#import "Testing.h"

@interface CountingDelegate : NSObject <FSNodeRepDecorationDelegate> {
@public
  NSMutableDictionary *counts;
}
@end

@implementation CountingDelegate
- (NSImage *)badgeImageForNode:(FSNode *)node
{
  return nil;
}
- (NSInteger)badgeCountForNode:(FSNode *)node
{
  return [[counts objectForKey:[node path]] integerValue];
}
@end

/* Shows the count the icon keeps. */
@interface BadgeIcon : FSNIcon
- (NSInteger)badge;
@end

@implementation BadgeIcon
- (NSInteger)badge
{
  return gitBadgeCount;
}
@end

static BadgeIcon *iconFor(NSString *path)
{
  FSNode *node = [FSNode nodeWithPath:path];

  return AUTORELEASE([[BadgeIcon alloc] initForNode:node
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

static void countArrives(CountingDelegate *delegate, NSString *path, NSInteger count)
{
  [delegate->counts setObject:[NSNumber numberWithInteger:count] forKey:path];
  [[NSNotificationCenter defaultCenter] postNotificationName:FSNBadgeCountDidChangeNotification
                                                      object:path];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  CountingDelegate *delegate = [CountingDelegate new];
  NSString *base;
  NSString *one;
  NSString *two;
  BadgeIcon *first;
  BadgeIcon *again;
  BadgeIcon *other;
  NSTimeInterval start;
  NSUInteger i;

  if (getenv("DISPLAY") == NULL) {
    printf("no DISPLAY, skipping\n");
    [arp release];
    return 0;
  }
  [NSApplication sharedApplication];
  delegate->counts = [NSMutableDictionary new];
  [[FSNodeRep sharedInstance] setDecorationDelegate:delegate];

  base = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"t_FSNIconBadgeRelay_%d",
                                                                (int)getpid()]];
  one = [base stringByAppendingPathComponent:@"one"];
  two = [base stringByAppendingPathComponent:@"two"];
  [fm createDirectoryAtPath:one withIntermediateDirectories:YES attributes:nil error:NULL];
  [fm createDirectoryAtPath:two withIntermediateDirectories:YES attributes:nil error:NULL];

  first = [iconFor(one) retain];
  again = [iconFor(one) retain];
  other = [iconFor(two) retain];
  countArrives(delegate, one, 3);
  PASS([first badge] == 3 && [again badge] == 3,
       "every icon of a folder shows the count that arrives for it");
  PASS([other badge] == 0, "an icon of another folder keeps its own");

  [again release];
  countArrives(delegate, one, 5);
  PASS([first badge] == 5, "a count after another icon of the folder went away still arrives");

  [first setNode:[FSNode nodeWithPath:two]];
  countArrives(delegate, one, 7);
  PASS([first badge] == 0, "an icon moved to another folder no longer follows the old one");
  countArrives(delegate, two, 2);
  PASS([first badge] == 2 && [other badge] == 2, "it follows the folder it shows now");
  [first release];
  [other release];

  /* A Cut or its end redraws a whole icons view at once; no icon watches
   * for it, which would make closing a big window slow again. */
  {
    /* -init, as the folder windows and the Desktop make theirs. */
    FSNIconsView *view = AUTORELEASE([[FSNIconsView alloc] init]);

    [view setFrame:NSMakeRect(0, 0, 200, 200)];
    [view setNeedsDisplay:NO];
    [FSNCutMarker markPathsCut:[NSArray arrayWithObject:one]];
    PASS([view needsDisplay], "a Cut redraws the icons view");
    [view setNeedsDisplay:NO];
    [FSNCutMarker clear];
    PASS([view needsDisplay], "the end of a Cut redraws it again");
  }

  /* A window of ten thousand folders closing. */
  {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    NSMutableArray *icons = [NSMutableArray array];
    FSNode *node = [FSNode nodeWithPath:one];

    for (i = 0; i < 10000; i++) {
      [icons addObject:AUTORELEASE([[FSNIcon alloc] initForNode:node
                                                   nodeInfoType:FSNInfoNameType
                                                   extendedType:nil
                                                       iconSize:48
                                                   iconPosition:NSImageAbove
                                                      labelFont:[NSFont systemFontOfSize:12]
                                                      textColor:[NSColor blackColor]
                                                      gridIndex:i
                                                      dndSource:NO
                                                      acceptDnd:NO
                                                      slideBack:NO])];
    }
    start = [NSDate timeIntervalSinceReferenceDate];
    [pool release];
    PASS([NSDate timeIntervalSinceReferenceDate] - start < 1.0,
         "ten thousand folder icons go away in well under a second");
  }

  [fm removeItemAtPath:base error:NULL];
  [[FSNodeRep sharedInstance] setDecorationDelegate:nil];
  [arp release];
  return 0;
}
