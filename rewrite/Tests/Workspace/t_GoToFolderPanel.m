/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* What the Go to Folder dialog shows (S-DESK-048a): its words, its buttons and its size. */

#import "../Platform/ApplicationTestSupport.h"
#import "GWGoToFolderPanel.h"
#import "Testing.h"
#import <objc/runtime.h>

@interface GWGoToFolderPanel (Test)
- (instancetype)initWithBase:(NSString *)base;
@end

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("S-DESK-048a the Go to Folder dialog")
  if (!StartApplicationServer()) {
    SKIP("no X server to draw on")
  }
  GWGoToFolderPanel *dialog = [[GWGoToFolderPanel alloc] initWithBase:nil];
  NSPanel *panel = object_getIvar(dialog, class_getInstanceVariable([dialog class], "_panel"));
  NSMutableArray *buttons = [NSMutableArray array];
  NSMutableArray *labels = [NSMutableArray array];
  NSButton *defaultButton = nil;
  for (NSView *view in [[panel contentView] subviews]) {
    if ([view isKindOfClass:[NSButton class]]) {
      [buttons addObject:[(NSButton *)view title]];
      if ([[(NSButton *)view keyEquivalent] isEqual:@"\r"]) {
        defaultButton = (NSButton *)view;
      }
    }
    else if ([view isKindOfClass:[NSTextField class]] && ![(NSTextField *)view isEditable]) {
      [labels addObject:[(NSTextField *)view stringValue]];
    }
  }
  PASS_EQUAL([panel title], @"", "the title bar carries no text");
  PASS_EQUAL(labels, (@[ @"Go to Folder:" ]), "the question");
  PASS_EQUAL(buttons, (@[ @"OK", @"Cancel" ]), "the buttons");
  PASS_EQUAL([defaultButton title], @"OK", "OK is the default");
  NSSize size = [[panel contentView] frame].size;
  PASS(size.width == 500 && size.height == 120, "500 by 120 (%g by %g)", size.width, size.height);
  END_SET("S-DESK-048a the Go to Folder dialog")

  [pool release];
  return 0;
}
