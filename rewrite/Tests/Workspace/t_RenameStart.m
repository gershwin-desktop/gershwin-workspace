/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* What the name field selects when a rename starts (S-CORE-077, Q-A-0198,
 * Q-A-0203) and how a rename ends (S-CORE-083, Q-A-0199 to Q-A-0201).  The
 * controller is driven through the stand-in layout and operations layer of
 * Support/ItemCollectionStubs.m. */

#import "../Platform/ApplicationTestSupport.h"
#import "GWItemCollectionController.h"
#import "ItemCollectionStubs.h"
#import "Testing.h"
#import <Foundation/Foundation.h>

@interface QuietOwner : NSObject <GWCollectionOwner>
@end

@implementation QuietOwner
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

static GWItem *MakeItem(NSString *name, GWItemKind kind, NSUInteger inode)
{
  return [[[GWItem alloc] initWithFolder:@"/tmp/gw-rename-start-never-created"
                                    name:name
                                    kind:kind
                                identity:[GWItemIdentity identityWithDevice:1
                                                                      inode:inode]] autorelease];
}

static NSTextField *EditorOf(GWFakeLayout *layout)
{
  for (NSView *view in [layout.view subviews]) {
    if ([view isKindOfClass:[NSTextField class]]) {
      return (NSTextField *)view;
    }
  }
  return nil;
}

/* The selected range of the text being edited in the name field. */
static NSRange SelectionIn(GWFakeLayout *layout)
{
  NSTextField *field = EditorOf(layout);
  NSText *text = [[field window] fieldEditor:YES forObject:field];
  return [text selectedRange];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  BOOL haveApplication = StartApplicationServer();
  QuietOwner *owner = [[[QuietOwner alloc] init] autorelease];
  NSArray *items = @[
    MakeItem(@"report.txt", GWItemKindFile, 10), MakeItem(@"notes", GWItemKindFile, 11),
    MakeItem(@"archive.tar.gz", GWItemKindFile, 12), MakeItem(@"plain.d", GWItemKindFolder, 13),
    MakeItem(@"Tool.app", GWItemKindFolder, 14), MakeItem(@".profile", GWItemKindFile, 15),
    MakeItem(@"hidden.txt", GWItemKindFile, 16)
  ];
  GWItemCollectionController *collection = [[[GWItemCollectionController alloc] init] autorelease];
  GWFakeLayout *layout = [[[GWFakeLayout alloc] init] autorelease];
  layout.items = items;
  collection.layout = layout;
  collection.owner = owner;
  collection.items = items;
  NSMutableArray *requests = GWStubRenameRequests();
  /* The name field's text editor belongs to a window. */
  NSWindow *window = nil;
  if (haveApplication) {
    window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 1000, 100)
                                         styleMask:NSTitledWindowMask
                                           backing:NSBackingStoreBuffered
                                             defer:NO];
    [[window contentView] addSubview:layout.view];
    [window orderFront:nil];
  }

  START_SET("S-CORE-077 Q-A-0203 the first selection is the base name")
  if (!haveApplication) {
    SKIP("no Xvfb could start")
  }
  [collection beginRenameOfItem:[items objectAtIndex:0]];
  PASS(NSEqualRanges(SelectionIn(layout), NSMakeRange(0, 6)),
       "a file selects its name without the extension and without its dot");
  [collection endRename:NO];
  [collection beginRenameOfItem:[items objectAtIndex:2]];
  PASS(NSEqualRanges(SelectionIn(layout), NSMakeRange(0, 11)),
       "only the last extension is left out");
  [collection endRename:NO];
  [collection beginRenameOfItem:[items objectAtIndex:1]];
  PASS(NSEqualRanges(SelectionIn(layout), NSMakeRange(0, 5)),
       "a name with no extension is all selected");
  [collection endRename:NO];
  [collection beginRenameOfItem:[items objectAtIndex:3]];
  PASS(NSEqualRanges(SelectionIn(layout),
                     NSMakeRange(0, [[[items objectAtIndex:3] displayName] length])),
       "a plain folder is all selected, whatever its name looks like");
  [collection endRename:NO];
  [collection beginRenameOfItem:[items objectAtIndex:5]];
  PASS(NSEqualRanges(SelectionIn(layout), NSMakeRange(0, 8)),
       "a name that only starts with a dot is all selected");
  [collection endRename:NO];
  GWItem *shownWithout = [items objectAtIndex:6];
  shownWithout.extensionHidden = YES;
  [collection beginRenameOfItem:shownWithout];
  PASS(NSEqualRanges(SelectionIn(layout), NSMakeRange(0, 6)),
       "when the extension is hidden the shown text differs from the name: all of it is selected");
  [collection endRename:NO];
  shownWithout.extensionHidden = NO;
  /* A package is no plain folder: its extension is part of what it is, so
   * the base name is what a user changes first. */
  [collection beginRenameOfItem:[items objectAtIndex:4]];
  PASS(NSEqualRanges(SelectionIn(layout), NSMakeRange(0, 4)),
       "a package selects its name without the extension");
  [collection endRename:NO];
  END_SET("S-CORE-077 Q-A-0203 the first selection is the base name")

  START_SET("S-CORE-083 Q-A-0201 the session ends before the editor goes")
  if (!haveApplication) {
    SKIP("no Xvfb could start")
  }
  [requests removeAllObjects];
  GWItem *item = [items objectAtIndex:0];
  [collection selectItems:@[ item ]];
  [collection beginRenameOfItem:item];
  [EditorOf(layout) setStringValue:@"renamed.txt"];
  [collection endRename:YES];
  PASS(![collection isRenaming] && EditorOf(layout) == nil, "the editor is gone");
  PASS([requests count] == 1 &&
           [[requests lastObject]
               isEqual:(@[ @"/tmp/gw-rename-start-never-created/report.txt", @"renamed.txt" ])],
       "removing the editor reports no second change, so the rename is asked for once");
  PASS_EQUAL([[collection selectedItems] valueForKey:@"name"], (@[ @"report.txt" ]),
             "the item stays selected until the model reports the new name");
  [requests removeAllObjects];
  [collection beginRenameOfItem:item];
  [collection endRename:YES];
  PASS([requests count] == 0, "an unchanged name asks for nothing");
  END_SET("S-CORE-083 Q-A-0201 the session ends before the editor goes")

  [pool drain];
  return 0;
}
