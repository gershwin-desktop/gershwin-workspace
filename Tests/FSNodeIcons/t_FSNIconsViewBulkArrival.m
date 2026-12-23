/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_FSNIconsViewBulkArrival - files another program creates in a shown
 * folder come up with their icons in the same pass that places them.
 *
 * The icons of new files were left to the icon loader, each twice (once
 * for the view, once for the icon itself), and the loader did 128 a tick
 * and the view looked every one up among all its icons.  The window was
 * drawn again after every tick, so 2000 files on the desktop took seven
 * seconds to show their icons, redrawing all of them each time. */

#import "FSNIcon.h"
#import "FSNIconLoader.h"
#import "FSNIconsView.h"
#import "FSNode.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

static const NSUInteger Count = 300;

@interface FlippedIconsView : FSNIconsView
@end

@implementation FlippedIconsView
- (BOOL)isFlipped
{
  return YES;
}
@end

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  FSNIconLoader *loader;
  NSMutableArray *names = [NSMutableArray array];
  NSString *dir;
  NSWindow *window;
  NSScrollView *scroll;
  FlippedIconsView *view;
  NSArray *reps;
  NSRect visible;
  NSUInteger i, shown = 0, shownBare = 0, bare = 0;
  NSDate *limit;

  /* Views and scroll views need a display server before AppKit makes any. */
  if (getenv("DISPLAY") == NULL) {
    printf("no DISPLAY, skipping\n");
    [arp release];
    return 0;
  }
  [NSApplication sharedApplication];
  loader = [FSNIconLoader sharedLoader];

  dir = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"t_FSNIconsViewBulkArrival_%d",
                                                                (int)getpid()]];
  [fm removeFileAtPath:dir handler:nil];
  [fm createDirectoryAtPath:dir attributes:nil];

  window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 1000, 800)
                                       styleMask:NSBorderlessWindowMask
                                         backing:NSBackingStoreBuffered
                                           defer:YES];
  scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 600, 400)];
  [scroll setHasVerticalScroller:YES];
  [[window contentView] addSubview:scroll];
  view = [[FlippedIconsView alloc] init];
  [scroll setDocumentView:view];
  [view showContentsOfNode:[FSNode nodeWithPath:dir]];
  [view tile];
  [loader processNow];
  PASS([[view reps] count] == 0, "the folder starts empty");

  /* Another program makes the files; fswatcher reports them at once. */
  for (i = 0; i < Count; i++) {
    NSString *name = [NSString stringWithFormat:@"file%03lu.txt", (unsigned long)i];

    [[NSData data] writeToFile:[dir stringByAppendingPathComponent:name] atomically:NO];
    [names addObject:name];
  }
  [view watchedPathChanged:[NSDictionary
                               dictionaryWithObjectsAndKeys:dir, @"path",
                                                            @"GWFileCreatedInWatchedDirectory",
                                                            @"event", names, @"files", nil]];

  reps = [view reps];
  visible = [view visibleRect];
  for (i = 0; i < [reps count]; i++) {
    FSNIcon *icon = [reps objectAtIndex:i];

    if ([icon isDecorated] == NO) {
      bare++;
    }
    if (NSIntersectsRect([icon frame], visible)) {
      shown++;
      if ([icon isDecorated] == NO) {
        shownBare++;
      }
    }
  }
  PASS([reps count] == Count, "every new file has an icon (%lu)", (unsigned long)[reps count]);
  PASS(shown > 0 && shown < Count, "some of them are in sight (%lu)", (unsigned long)shown);
  PASS(shownBare == 0, "the ones in sight show their picture at once (%lu of %lu without)",
       (unsigned long)shownBare, (unsigned long)shown);
  PASS([loader pendingCount] <= [reps count],
       "the loader holds no more than one item for each icon (%lu for %lu)",
       (unsigned long)[loader pendingCount], (unsigned long)[reps count]);

  limit = [NSDate dateWithTimeIntervalSinceNow:5];
  while ([loader pendingCount] > 0 && [limit timeIntervalSinceNow] > 0) {
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
  }
  bare = 0;
  for (i = 0; i < [reps count]; i++) {
    if ([[reps objectAtIndex:i] isDecorated] == NO) {
      bare++;
    }
  }
  PASS(bare == 0, "the rest load after (%lu without)", (unsigned long)bare);

  [view release];
  [scroll release];
  [window release];
  [fm removeFileAtPath:dir handler:nil];
  [arp release];
  return 0;
}
