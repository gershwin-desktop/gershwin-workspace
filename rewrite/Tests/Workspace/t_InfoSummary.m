/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* What the summary window works out from its items: the label they share,
 * their kinds and whether they are locked (S-INSP-401), and what choosing
 * a label does to all of them (S-INSP-402, Q-A-0082). */

#import "Testing.h"
#import <AppKit/AppKit.h>
#import <GWCore/GWCore.h>
#include <unistd.h>

extern NSMutableArray *GWStubAsked(void);
extern id ShimSummary(NSArray *paths, NSArray *infos);
extern NSInteger ShimCommonLabel(id summary);
extern NSArray *ShimKindLines(id summary);
extern NSString *ShimLockText(id summary);
extern void ShimChooseLabel(id summary, NSInteger tag);
extern NSImage *GWSummaryPicture(NSArray *paths);

/* An item with the facts the summary reads, set by the test. */
@interface FakeInfo : GWItemInfo {
  GWLabel _fakeLabel;
  NSString *_fakeKind;
  BOOL _fakeSupported;
  BOOL _fakeLocked;
}
- (id)initWithLabel:(GWLabel)label
               kind:(NSString *)kind
          supported:(BOOL)supported
             locked:(BOOL)locked;
@end

@implementation FakeInfo
- (id)initWithLabel:(GWLabel)label
               kind:(NSString *)kind
          supported:(BOOL)supported
             locked:(BOOL)locked
{
  self = [super init];
  if (self != nil) {
    _fakeLabel = label;
    _fakeKind = [kind copy];
    _fakeSupported = supported;
    _fakeLocked = locked;
  }
  return self;
}
- (GWLabel)label
{
  return _fakeLabel;
}
- (NSString *)kindDescription
{
  return _fakeKind;
}
- (BOOL)isSymbolicLink
{
  return [_fakeKind isEqualToString:@"Alias"];
}
- (BOOL)lockingSupported
{
  return _fakeSupported;
}
- (BOOL)locked
{
  return _fakeLocked;
}
@end

static FakeInfo *Fake(GWLabel label, NSString *kind, BOOL supported, BOOL locked)
{
  return [[[FakeInfo alloc] initWithLabel:label kind:kind supported:supported
                                   locked:locked] autorelease];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *root = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"gwsummary%d", getpid()]];
  NSFileManager *fm = [NSFileManager defaultManager];

  START_SET("S-INSP-402 Q-A-0082 the label the items have in common")
  id same = ShimSummary(
      @[ @"/a", @"/b" ],
      @[ Fake(GWLabelRed, @"Document", NO, NO), Fake(GWLabelRed, @"Document", NO, NO) ]);
  PASS(ShimCommonLabel(same) == GWLabelRed, "the label they all have")
  id none = ShimSummary(
      @[ @"/a", @"/b" ],
      @[ Fake(GWLabelNone, @"Document", NO, NO), Fake(GWLabelNone, @"Document", NO, NO) ]);
  PASS(ShimCommonLabel(none) == GWLabelNone, "none, when none has one")
  id mixed = ShimSummary(
      @[ @"/a", @"/b" ],
      @[ Fake(GWLabelRed, @"Document", NO, NO), Fake(GWLabelBlue, @"Document", NO, NO) ]);
  PASS(ShimCommonLabel(mixed) == -1, "the mixed state when they differ")
  END_SET("S-INSP-402 Q-A-0082 the label the items have in common")

  START_SET("S-INSP-401 the multiple-selection icon")
  NSImage *picture = GWSummaryPicture(@[ @"/a", @"/b" ]);
  PASS(picture != nil && picture == [NSImage imageNamed:NSImageNameMultipleDocuments],
       "several items show the theme's multiple-selection picture, not one document (%s)",
       [[picture name] UTF8String]);
  END_SET("S-INSP-401 the multiple-selection icon")

  START_SET("S-INSP-401 the kinds, one line each with its count, sorted")
  id kinds = ShimSummary(@[ @"/a", @"/b", @"/c" ], @[
    Fake(GWLabelNone, @"Text", NO, NO), Fake(GWLabelNone, @"Folder", NO, NO),
    Fake(GWLabelNone, @"Text", NO, NO)
  ]);
  PASS_EQUAL(ShimKindLines(kinds), (@[ @"Folder: 1", @"Text: 2" ]), "sorted by kind")
  id links =
      ShimSummary(@[ @"/a", @"/b" ],
                  @[ Fake(GWLabelNone, @"Alias", NO, NO), Fake(GWLabelNone, @"Alias", NO, NO) ]);
  PASS_EQUAL(ShimKindLines(links), (@[ @"symbolic link: 2" ]), "links count as symbolic links");
  END_SET("S-INSP-401 the kinds, one line each with its count, sorted")

  START_SET("S-INSP-401 Locked: Yes, No, Mixed, and nothing where locking is not supported")
  id unsupported = ShimSummary(@[ @"/a" ], @[ Fake(GWLabelNone, @"Text", NO, NO) ]);
  PASS(ShimLockText(unsupported) == nil, "no row where locking is not supported")
  id allLocked =
      ShimSummary(@[ @"/a", @"/b" ],
                  @[ Fake(GWLabelNone, @"Text", YES, YES), Fake(GWLabelNone, @"Text", YES, YES) ]);
  PASS_EQUAL(ShimLockText(allLocked), @"Yes", "all locked")
  id noneLocked =
      ShimSummary(@[ @"/a", @"/b" ],
                  @[ Fake(GWLabelNone, @"Text", YES, NO), Fake(GWLabelNone, @"Text", YES, NO) ]);
  PASS_EQUAL(ShimLockText(noneLocked), @"No", "none locked")
  id someLocked =
      ShimSummary(@[ @"/a", @"/b" ],
                  @[ Fake(GWLabelNone, @"Text", YES, YES), Fake(GWLabelNone, @"Text", YES, NO) ]);
  PASS_EQUAL(ShimLockText(someLocked), @"Mixed", "some locked")
  END_SET("S-INSP-401 the Locked row")

  START_SET("S-INSP-402 Q-A-0082 failures are counted into one alert")
  [fm createDirectoryAtPath:root withIntermediateDirectories:YES attributes:nil error:NULL];
  NSString *one = [root stringByAppendingPathComponent:@"one.txt"];
  NSString *two = [root stringByAppendingPathComponent:@"two.txt"];
  [@"1" writeToFile:one atomically:NO encoding:NSUTF8StringEncoding error:NULL];
  [@"2" writeToFile:two atomically:NO encoding:NSUTF8StringEncoding error:NULL];
  NSString *ghost = [root stringByAppendingPathComponent:@"ghost.txt"];
  [GWStubAsked() removeAllObjects];
  id all = ShimSummary(@[ one, two ], @[]);
  ShimChooseLabel(all, GWLabelGreen);
  PASS([GWStubAsked() count] == 0, "no alert when every item took the label")
  PASS([GWItemInfo infoForPath:one].label == GWLabelGreen &&
           [GWItemInfo infoForPath:two].label == GWLabelGreen,
       "the one writer labelled every item")
  id some = ShimSummary(@[ one, ghost, two ], @[]);
  ShimChooseLabel(some, GWLabelRed);
  PASS([GWItemInfo infoForPath:one].label == GWLabelRed &&
           [GWItemInfo infoForPath:two].label == GWLabelRed,
       "a failure on one item does not stop the others")
  PASS([GWStubAsked() count] == 1, "one alert")
  PASS_EQUAL([[GWStubAsked() lastObject] objectForKey:@"text"],
             @"The label could not be set on 1 items.", "it counts the items that failed")
  END_SET("S-INSP-402 Q-A-0082 failures are counted into one alert")

  [fm removeItemAtPath:root error:NULL];
  [pool release];
  return 0;
}
