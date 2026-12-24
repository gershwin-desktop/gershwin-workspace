/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Back and forward history (S-VIEW-321, Q-C-0054 to Q-C-0057): the limit,
 * folders that vanished and going back and forth between two folders. */

#import "GWNavigationHistory.h"
#import "Testing.h"

/* A folder that is gone. */
@interface GoneFolder : NSObject
@property (nonatomic, copy) NSString *name;
@end

@implementation GoneFolder
- (BOOL)isValid
{
  return NO;
}
- (BOOL)isEqual:(id)other
{
  return [other isKindOfClass:[GoneFolder class]] && [[other name] isEqual:_name];
}
- (NSUInteger)hash
{
  return [_name hash];
}
@end

static GoneFolder *Gone(NSString *name)
{
  GoneFolder *folder = [[[GoneFolder alloc] init] autorelease];
  folder.name = name;
  return folder;
}

int main(void)
{
  @autoreleasepool {
    GWNavigationHistory *history = nil;

    START_SET("S-VIEW-321 the history holds at most 20 items by default")
    PASS(GWNavigationHistoryLimitFromDefault(nil) == 20, "20 when nothing is stored");
    PASS(GWNavigationHistoryLimitFromDefault(@3) == 20, "a stored limit below 4 counts as not chosen");
    PASS(GWNavigationHistoryLimitFromDefault(@4) == 4, "4 is a limit");
    history = [[[GWNavigationHistory alloc] init] autorelease];
    NSInteger limit = GWNavigationHistoryLimitFromDefault(nil);
    for (NSUInteger i = 0; i < 40; i++) {
      [history addItem:[NSString stringWithFormat:@"/folder%lu", (unsigned long)i] maxCount:limit];
    }
    PASS([[history items] count] <= (NSUInteger)limit + 1 && [[history items] count] >= 20,
         "the oldest items go once the limit is reached");
    PASS_EQUAL([history currentItem], @"/folder39", "and the current one is the newest");
    PASS([[history items] indexOfObject:@"/folder0"] == NSNotFound, "the first one is gone");
    END_SET("S-VIEW-321 the history holds at most 20 items by default")

    START_SET("S-VIEW-321 items that no longer exist are dropped before any step")
    history = [[[GWNavigationHistory alloc] init] autorelease];
    [history addItem:@"/a" maxCount:20];
    [history addItem:Gone(@"/b") maxCount:20];
    [history addItem:@"/c" maxCount:20];
    PASS([history positionAfterStep:-1] == 0, "a step back skips the vanished folder");
    PASS_EQUAL([history items], (@[ @"/a", @"/c" ]), "and drops it");
    PASS_EQUAL([history currentItem], @"/c", "the current item stays current");

    history = [[[GWNavigationHistory alloc] init] autorelease];
    [history addItem:@"/a" maxCount:20];
    [history addItem:Gone(@"/b") maxCount:20];
    [history addItem:@"/c" maxCount:20];
    [history setPosition:1];
    [history compact];
    PASS_EQUAL([history currentItem], @"/c",
               "when the current folder has vanished the next item becomes current");
    PASS([history position] == 1, "and the position is clamped to the list");
    history = [[[GWNavigationHistory alloc] init] autorelease];
    [history addItem:@"/a" maxCount:20];
    [history addItem:Gone(@"/b") maxCount:20];
    [history setPosition:1];
    [history compact];
    PASS([history position] >= 0 && (NSUInteger)[history position] < [[history items] count] &&
             [[history items] count] == 1,
         "with nothing after it the position stays inside the list");
    END_SET("S-VIEW-321 items that no longer exist are dropped before any step")

    START_SET("S-VIEW-321 going back and forth between two folders collapses to one pair")
    history = [[[GWNavigationHistory alloc] init] autorelease];
    for (NSUInteger i = 0; i < 6; i++) {
      [history addItem:(i % 2 == 0 ? @"/a" : @"/b") maxCount:20];
    }
    PASS_EQUAL([history items], (@[ @"/a", @"/b" ]), "a b a b a b is a b");
    PASS([history canGoBack] && ![history canGoForward], "the current one is the last");
    END_SET("S-VIEW-321 going back and forth between two folders collapses to one pair")

    START_SET("S-PREF-109 a shorter limit drops the oldest folders at once")
    history = [[[GWNavigationHistory alloc] init] autorelease];
    NSArray *ten = @[ @"/a", @"/b", @"/c", @"/d", @"/e", @"/f", @"/g", @"/h", @"/i", @"/j" ];
    for (NSString *path in ten) {
      [history addItem:path maxCount:20];
    }
    [history limitTo:4];
    PASS_EQUAL([history items], (@[ @"/g", @"/h", @"/i", @"/j" ]), "the newest four stay");
    PASS_EQUAL([history currentItem], @"/j", "and the current folder stays current");
    history = [[[GWNavigationHistory alloc] init] autorelease];
    for (NSString *path in ten) {
      [history addItem:path maxCount:20];
    }
    [history setPosition:2];
    [history limitTo:2];
    PASS_EQUAL([history currentItem], @"/c", "the current folder is never dropped");
    PASS([[history items] count] == 8 && [[history items] containsObject:@"/j"],
         "nor a folder Forward still reaches");
    END_SET("S-PREF-109 a shorter limit drops the oldest folders at once")
  }
  return 0;
}
