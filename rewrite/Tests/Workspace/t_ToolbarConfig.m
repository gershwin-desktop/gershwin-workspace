/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Q-C-0128, Q-C-0129 (S-VIEW-309): the identifiers are stored in the user's
 * toolbar configuration and never change: the toolbar's own, the default set
 * and the items of the palette;
 * the controls in a window and the menu item are covered by Contract/Viewers/t_ToolbarCustomize.m,
 * as the tests of this directory run without a display. */

#import "GWViewerChrome.h"
#import "Testing.h"

/* What GWViewerChrome.m takes from the preview, the inspector and the icons;
 * the toolbar reaches none of them. */
@interface GWLookInsidePreview : NSObject
@end
@implementation GWLookInsidePreview
@end
@interface GWInspector : NSObject
@end
@implementation GWInspector
@end

NSImage *GWIconForItem(GWItem *item, CGFloat size)
{
  return nil;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSArray *defaults = GWToolbarDefaultIdentifiers();
  NSArray *allowed = GWToolbarAllowedIdentifiers();
  NSArray *named = @[
    @"GWToolbarBackForwardItem", @"GWToolbarPathItem", @"GWToolbarViewModeItem",
    @"GWToolbarActionItem", @"GWToolbarEjectItem", @"GWToolbarNewFolderItem",
    @"GWToolbarDeleteItem", @"GWToolbarConnectItem", @"GWToolbarGetInfoItem",
    @"GWToolbarSearchItem", @"GWToolbarLookInsideItem"
  ];
  BOOL complete = [allowed count] == [named count] + 4;
  BOOL inside = YES;

  START_SET("S-VIEW-311 the buttons that open a menu do it on the press")
  NSDictionary *specs = GWToolbarButtonSpecs();
  PASS(GWToolbarActionOpensOnPress([[specs objectForKey:@"GWToolbarActionItem"] objectAtIndex:3]),
       "Action opens its menu when the mouse goes down");
  PASS(GWToolbarActionOpensOnPress([[specs objectForKey:@"GWToolbarPathItem"] objectAtIndex:3]),
       "Path opens its menu when the mouse goes down, as in the old application");
  PASS(!GWToolbarActionOpensOnPress(
           [[specs objectForKey:@"GWToolbarNewFolderItem"] objectAtIndex:3]) &&
           !GWToolbarActionOpensOnPress(
               [[specs objectForKey:@"GWToolbarLookInsideItem"] objectAtIndex:3]),
       "the other buttons act on the release");
  END_SET("S-VIEW-311 the buttons that open a menu do it on the press")

  START_SET("Q-C-0128 Q-C-0129 S-VIEW-309 the identifiers of the toolbar")
  PASS([GWToolbarIdentifier isEqual:@"GWBrowsingViewerToolbar"],
       "one identifier for every browsing window, so they share one configuration");
  PASS(([defaults count] == 7 && [[defaults objectAtIndex:0] isEqual:@"GWToolbarBackForwardItem"] &&
        [[defaults objectAtIndex:2] isEqual:@"GWToolbarViewModeItem"] &&
        [[defaults objectAtIndex:3] isEqual:@"GWToolbarLookInsideItem"] &&
        [[defaults objectAtIndex:4] isEqual:@"GWToolbarActionItem"] &&
        [[defaults objectAtIndex:6] isEqual:@"GWToolbarSearchItem"] &&
        [[defaults objectAtIndex:1] isEqual:NSToolbarFlexibleSpaceItemIdentifier] &&
        [[defaults objectAtIndex:5] isEqual:NSToolbarFlexibleSpaceItemIdentifier]),
       "the default set: Back/Forward, space, view, Look Inside, Action, space, Search");
  for (NSString *identifier in named) {
    complete = complete && [allowed containsObject:identifier];
  }
  PASS(complete && [allowed containsObject:NSToolbarCustomizeToolbarItemIdentifier] &&
           [allowed containsObject:NSToolbarSeparatorItemIdentifier] &&
           [allowed containsObject:NSToolbarSpaceItemIdentifier] &&
           [allowed containsObject:NSToolbarFlexibleSpaceItemIdentifier],
       "the palette offers the stored identifiers and the toolkit's standard items");
  for (NSString *identifier in defaults) {
    inside = inside && [allowed containsObject:identifier];
  }
  PASS(inside, "every item of the default set is in the palette");
  END_SET("Q-C-0128 Q-C-0129 S-VIEW-309 the identifiers of the toolbar")

  /* The buttons as the window and the palette show them; the controls
   * themselves need a display, so the contract test measures them. */
  NSDictionary *specs = GWToolbarButtonSpecs();
  NSDictionary *pictures = @{
    @"GWToolbarPathItem" : @"GWToolbarPath",
    @"GWToolbarNewFolderItem" : @"GWToolbarNewFolder",
    @"GWToolbarDeleteItem" : @"GWToolbarDelete",
    @"GWToolbarConnectItem" : @"GWToolbarConnect",
    @"GWToolbarGetInfoItem" : @"GWToolbarGetInfo"
  };
  NSDictionary *widths = @{
    @"GWToolbarPathItem" : @44,
    @"GWToolbarNewFolderItem" : @58,
    @"GWToolbarDeleteItem" : @40,
    @"GWToolbarConnectItem" : @40,
    @"GWToolbarGetInfoItem" : @40
  };
  BOOL pictured = YES;
  BOOL sized = YES;

  START_SET("S-VIEW-309 the buttons of the toolbar")
  for (NSString *identifier in pictures) {
    NSArray *spec = [specs objectForKey:identifier];
    pictured = pictured && [[spec objectAtIndex:1] isEqual:[pictures objectForKey:identifier]];
    sized = sized && [[spec objectAtIndex:2] isEqual:[widths objectForKey:identifier]];
  }
  PASS(pictured, "Path, New Folder, Delete, Connect and Get Info have the old pictures");
  PASS(sized, "and its button widths");
  PASS(GWToolbarSearchMinWidth == 97 && GWToolbarSearchMaxWidth == 240,
       "Search is 97 points in the palette and grows to 240 in a wide window");
  PASS([GWToolbarBackForwardLabel isEqual:@"Back"],
       "the window says Back (a wider label widens the item), the palette Back/Forward");
  END_SET("S-VIEW-309 the buttons of the toolbar")

  [pool release];
  return 0;
}
