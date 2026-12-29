/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Q-C-0200, Q-C-0202 (S-LOOK-005): an open Look Inside panel follows the
 * selection of a folder window; an emptied selection (a click on empty
 * space) keeps the last preview instead of blanking it, and a closed panel
 * stays closed. */

#import "../Platform/ApplicationTestSupport.h"
#import "GWItemCollectionController.h"
#import "GWLookInsidePanel.h"
#import "ItemCollectionStubs.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

@interface SelectionOwner : NSObject <GWCollectionOwner>
@end

@implementation SelectionOwner
- (BOOL)collectionOpenItems:(NSArray *)items
{
  return YES;
}
- (void)collectionSelectionDidChange
{
}
- (NSMenu *)collectionMenuForItems:(NSArray *)items
{
  return nil;
}
- (NSString *)collectionFolderPath
{
  return @"/tmp";
}
- (void)collectionMoveItems:(NSArray *)items by:(NSSize)offset
{
}
- (void)collectionWillReceiveNames:(NSArray *)names atPoint:(NSPoint)point
{
}
@end

@interface GWLookInsidePanel (TestAccess)
- (void)open;
@end

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *root = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"gwlooksel-%@",
                                                                [[NSProcessInfo processInfo]
                                                                    globallyUniqueString]]];
  NSFileManager *files = [NSFileManager defaultManager];
  [files createDirectoryAtPath:root withIntermediateDirectories:YES attributes:nil error:NULL];
  root = [root stringByResolvingSymlinksInPath];

  START_SET("Q-C-0200 Q-C-0202 Q-C-0213 S-LOOK-005 the panel follows the selection")
  /* (S-SHELL-360) The File menu asks at the start of the application. */
  PASS(![GWLookInsidePanel canToggleFromMenuForCollection:nil] &&
           ![GWLookInsidePanel sharedPreviewPanelExists],
       "asking whether the menu item is on offer makes no panel");
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  NSMutableArray *items = [NSMutableArray array];
  for (NSString *name in @[ @"alpha.txt", @"beta.txt", @"gamma.txt" ]) {
    [@"text" writeToFile:[root stringByAppendingPathComponent:name]
              atomically:NO
                encoding:NSUTF8StringEncoding
                   error:NULL];
    [items addObject:[GWItem itemAtPath:[root stringByAppendingPathComponent:name]]];
  }
  SelectionOwner *owner = [[[SelectionOwner alloc] init] autorelease];
  GWItemCollectionController *collection = [[[GWItemCollectionController alloc] init] autorelease];
  GWFakeLayout *layout = [[[GWFakeLayout alloc] init] autorelease];
  layout.items = items;
  collection.layout = layout;
  collection.owner = owner;
  collection.items = items;
  GWLookInsidePanel *panel = [GWLookInsidePanel sharedPreviewPanel];
  [[panel window] close];

  [collection pressAt:[layout pointInItemAtIndex:0] clickCount:1 modifiers:0];
  [collection releaseAt:[layout pointInItemAtIndex:0]];
  PASS(![panel isOpen], "a selection alone does not open the panel");
  [panel toggleForCollection:collection];
  PASS([panel isOpen] && [[[panel window] title] isEqual:@"alpha.txt"],
       "the toggle opens it on the selected item");

  [collection pressAt:[layout pointInItemAtIndex:1] clickCount:1 modifiers:0];
  [collection releaseAt:[layout pointInItemAtIndex:1]];
  PASS_EQUAL([[panel window] title], @"beta.txt", "an open panel follows a new selection");

  [collection pressAt:NSMakePoint(950, 90) clickCount:1 modifiers:0];
  [collection releaseAt:NSMakePoint(950, 90)];
  PASS([[collection selectedItems] count] == 0, "a click on empty space empties the selection");
  PASS([panel isOpen] && [[[panel window] title] isEqual:@"beta.txt"],
       "and the panel keeps the last preview instead of blanking it");

  [[panel window] close];
  [collection pressAt:[layout pointInItemAtIndex:2] clickCount:1 modifiers:0];
  [collection releaseAt:[layout pointInItemAtIndex:2]];
  PASS(![panel isOpen], "a closed panel stays closed when the selection changes");

  /* Q-C-0213 S-LOOK-110: the preview is laid out again on every size change. */
  [collection pressAt:[layout pointInItemAtIndex:0] clickCount:1 modifiers:0];
  [collection releaseAt:[layout pointInItemAtIndex:0]];
  [panel toggleForCollection:collection];
  NSWindow *window = [panel window];
  /* The preview is read by a worker (S-LOOK-013). */
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:5];
  while ([panel valueForKey:@"_preview"] == nil && [limit timeIntervalSinceNow] > 0) {
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
  }
  /* Held, so the new preview cannot be allocated where the released one
   * was and compare equal to it. */
  NSView *before = [[panel valueForKey:@"_preview"] retain];
  PASS(before != nil, "the panel shows a preview of the selected text");
  NSSize content = [[window contentView] frame].size;
  [window setContentSize:NSMakeSize(content.width + 120, content.height + 80)];
  NSView *after = [panel valueForKey:@"_preview"];
  PASS(after != nil && after != before, "a size change builds the preview again");
  PASS(fabs(NSWidth([after frame]) - (NSWidth([[window contentView] frame]) - 24)) < 1.5,
       "and it fits the new size");
  [before release];
  [window close];
  END_SET("Q-C-0200 Q-C-0202 Q-C-0213 S-LOOK-005 the panel follows the selection")

  /* S-LOOK-011: the menu command, unlike Space, also works with nothing
   * selected, and then shows the folder itself, as the old application does. */
  START_SET("S-LOOK-011 File > Look Inside with nothing selected")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  SelectionOwner *emptyOwner = [[[SelectionOwner alloc] init] autorelease];
  GWItemCollectionController *empty = [[[GWItemCollectionController alloc] init] autorelease];
  GWFakeLayout *emptyLayout = [[[GWFakeLayout alloc] init] autorelease];
  empty.layout = emptyLayout;
  empty.owner = emptyOwner;
  GWLookInsidePanel *shown = [GWLookInsidePanel sharedPreviewPanel];
  [[shown window] close];
  [shown toggleForCollection:empty];
  PASS(![shown isOpen], "Space and the button do nothing with nothing selected");
  PASS([GWLookInsidePanel canToggleFromMenuForCollection:empty], "the menu item is on offer");
  [shown toggleFromMenuForCollection:empty];
  PASS([shown isOpen] && [[[shown window] title] isEqual:@"tmp"],
       "the menu command opens the panel on the folder itself");
  [shown toggleFromMenuForCollection:empty];
  PASS(![shown isOpen], "and closes it again");
  END_SET("S-LOOK-011 File > Look Inside with nothing selected")

  [files removeItemAtPath:root error:NULL];
  [pool release];
  return 0;
}
