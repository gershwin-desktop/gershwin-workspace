/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The selection, keyboard, name-lock and drop rules of the item collection
 * (S-CORE-056 to S-CORE-062, S-CORE-066 to S-CORE-070, S-CORE-079,
 * S-CORE-088), driven without a window through a stand-in layout. */

#import "GWItemCollectionController.h"
#import "ItemCollectionStubs.h"
#import "Testing.h"
#import <Foundation/Foundation.h>
#include <sys/stat.h>

@interface StubOwner : NSObject <GWCollectionOwner>
@property (nonatomic) NSUInteger menusBuilt;
@property (nonatomic) NSUInteger opened;
@property (nonatomic, copy) NSArray *lastMenuItems;
@end

@interface GWItemCollectionController (CommandKeys)
- (SEL)commandOfKey:(NSString *)characters modifiers:(NSUInteger)modifiers;
@end

@implementation StubOwner
- (BOOL)collectionOpenItems:(NSArray *)items
{
  _opened++;
  return YES;
}
- (void)collectionSelectionDidChange
{
}
- (NSMenu *)collectionMenuForItems:(NSArray *)items
{
  _menusBuilt++;
  self.lastMenuItems = items;
  /* A real menu needs the application object and a display. */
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

/* The little of a dragging session the controller reads: a drag of ours
 * offering move, copy and link, so no key is held. */
@interface FakeDrag : NSObject
@property (nonatomic, retain) NSPasteboard *board;
@end

@implementation FakeDrag
- (NSPasteboard *)draggingPasteboard
{
  return _board;
}
- (NSPoint)draggingLocation
{
  return NSZeroPoint;
}
- (NSInteger)draggingSequenceNumber
{
  return 1;
}
- (id)draggingSource
{
  return self;
}
- (NSDragOperation)draggingSourceOperationMask
{
  return NSDragOperationCopy | NSDragOperationMove | NSDragOperationLink;
}
@end

static void SpinBriefly(void)
{
  [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
}

static NSArray *MakeItems(NSString *folder, NSArray *names)
{
  NSMutableArray *items = [NSMutableArray array];
  for (NSUInteger i = 0; i < [names count]; i++) {
    GWItem *item = [[[GWItem alloc] initWithFolder:folder
                                              name:[names objectAtIndex:i]
                                              kind:GWItemKindFile
                                          identity:[GWItemIdentity identityWithDevice:1
                                                                                inode:10 + i]]
        autorelease];
    [items addObject:item];
  }
  return items;
}

static NSEvent *KeyEvent(NSString *characters, NSUInteger modifiers)
{
  return [NSEvent keyEventWithType:NSKeyDown
                          location:NSZeroPoint
                     modifierFlags:modifiers
                         timestamp:0
                      windowNumber:0
                           context:nil
                        characters:characters
       charactersIgnoringModifiers:characters
                         isARepeat:NO
                           keyCode:0];
}

static NSArray *Names(NSArray *items)
{
  return [items valueForKey:@"name"];
}

static GWItemCollectionController *Collection(NSArray *items, BOOL list, GWFakeLayout **layoutOut,
                                              StubOwner *owner)
{
  GWItemCollectionController *collection = [[[GWItemCollectionController alloc] init] autorelease];
  GWFakeLayout *layout = [[[GWFakeLayout alloc] init] autorelease];
  layout.items = items;
  layout.listLike = list;
  collection.layout = layout;
  collection.owner = owner;
  collection.items = items;
  *layoutOut = layout;
  return collection;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *root = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[@"gwcollection-"
                                         stringByAppendingString:[[NSProcessInfo processInfo]
                                                                     globallyUniqueString]]];
  [[NSFileManager defaultManager] createDirectoryAtPath:root
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  root = [root stringByResolvingSymlinksInPath];
  StubOwner *owner = [[StubOwner alloc] init];
  NSArray *items = MakeItems(root, @[ @"a.txt", @"b.txt", @"c.txt", @"d.txt", @"e.txt" ]);
  GWFakeLayout *layout = nil;
  GWItemCollectionController *collection = Collection(items, NO, &layout, owner);
  GWFakeLayout *listLayout = nil;
  GWItemCollectionController *list = Collection(items, YES, &listLayout, owner);
  GWItemIdentity *(^ident)(NSUInteger) = ^(NSUInteger i) {
    return [(GWItem *)[items objectAtIndex:i] identity];
  };

  START_SET("S-CORE-056 plain click and press on empty space")
  [collection pressAt:[layout pointInItemAtIndex:1] clickCount:1 modifiers:0];
  PASS_EQUAL(Names([collection selectedItems]), (@[ @"b.txt" ]), "a click selects only that item");
  PASS([collection.selection.anchor isEqual:ident(1)] &&
           [collection.selection.cursor isEqual:ident(1)],
       "and makes it anchor and cursor");
  [collection releaseAt:[layout pointInItemAtIndex:1]];
  [collection pressAt:NSMakePoint(950, 90) clickCount:1 modifiers:0];
  PASS([[collection selectedItems] count] == 0, "a press on empty space deselects everything");
  [collection releaseAt:NSMakePoint(950, 90)];
  [collection selectItems:@[ [items objectAtIndex:2] ]];
  [collection pressAt:NSMakePoint(950, 90) clickCount:1 modifiers:NSShiftKeyMask];
  [collection releaseAt:NSMakePoint(950, 90)];
  PASS([[collection selectedItems] count] == 1, "with Shift held the selection is left alone");
  [collection pressAt:NSMakePoint(950, 90) clickCount:1 modifiers:NSCommandKeyMask];
  [collection releaseAt:NSMakePoint(950, 90)];
  PASS([[collection selectedItems] count] == 1, "and so it is with Command held");
  END_SET("S-CORE-056 plain click and press on empty space")

  START_SET("selected items, limited")
  [collection
      selectItems:@[ [items objectAtIndex:1], [items objectAtIndex:3], [items objectAtIndex:4] ]];
  PASS_EQUAL(Names([collection selectedItemsUpTo:2]), (@[ @"b.txt", @"d.txt" ]),
             "a limit gives the first selected items in display order");
  PASS_EQUAL(Names([collection selectedItemsUpTo:NSUIntegerMax]), Names([collection selectedItems]),
             "no limit gives them all");
  PASS([[collection selectedItemsUpTo:0] count] == 0, "a limit of none gives none");
  PASS([collection hasSelectedItems], "a selection is found");
  [collection selectItems:@[]];
  PASS(![collection hasSelectedItems] && [[collection selectedItemsUpTo:3] count] == 0,
       "no selection is found as none");
  END_SET("selected items, limited")

  START_SET("first selected item passing a test")
  [collection selectItems:items];
  __block NSUInteger asked = 0;
  GWItem *first = [collection firstSelectedItemPassing:^BOOL(GWItem *item) {
    asked++;
    return YES;
  }];
  PASS(first == [items objectAtIndex:0] && asked == 1,
       "with everything selected the walk ends at the first item (a menu check costs the same "
       "for 5 as for 10 000)");
  asked = 0;
  first = [collection firstSelectedItemPassing:^BOOL(GWItem *item) {
    asked++;
    return [item.name isEqual:@"c.txt"];
  }];
  PASS(first == [items objectAtIndex:2] && asked == 3,
       "the walk ends at the first item that passes");
  PASS([collection firstSelectedItemPassing:^BOOL(GWItem *item) {
         return NO;
       }] == nil,
       "none passing gives nil");
  [collection selectItems:@[]];
  asked = 0;
  PASS([collection firstSelectedItemPassing:^BOOL(GWItem *item) {
         asked++;
         return YES;
       }] == nil &&
           asked == 0,
       "with nothing selected nothing is asked");
  END_SET("first selected item passing a test")

  START_SET("S-CORE-057 Command-click toggles and moves the anchor")
  [collection selectItems:@[ [items objectAtIndex:1], [items objectAtIndex:3] ]];
  [collection pressAt:[layout pointInItemAtIndex:3] clickCount:1 modifiers:NSCommandKeyMask];
  [collection releaseAt:[layout pointInItemAtIndex:3]];
  PASS_EQUAL(Names([collection selectedItems]), (@[ @"b.txt" ]), "a Command-click deselects");
  PASS([collection.selection.anchor isEqual:ident(3)],
       "even then the anchor moves to the clicked item");
  [collection pressAt:[layout pointInItemAtIndex:0] clickCount:1 modifiers:NSCommandKeyMask];
  [collection releaseAt:[layout pointInItemAtIndex:0]];
  PASS_EQUAL(Names([collection selectedItems]), (@[ @"a.txt", @"b.txt" ]),
             "a Command-click on an unselected item adds it");
  END_SET("S-CORE-057 Command-click toggles and moves the anchor")

  START_SET("S-CORE-058 Shift-click in a list and in an icon view")
  [list pressAt:[listLayout pointInItemAtIndex:1] clickCount:1 modifiers:0];
  [list releaseAt:[listLayout pointInItemAtIndex:1]];
  [list pressAt:[listLayout pointInItemAtIndex:3] clickCount:1 modifiers:NSShiftKeyMask];
  [list releaseAt:[listLayout pointInItemAtIndex:3]];
  PASS_EQUAL(Names([list selectedItems]), (@[ @"b.txt", @"c.txt", @"d.txt" ]),
             "a list extends the range from the anchor");
  [list pressAt:[listLayout pointInItemAtIndex:4] clickCount:1 modifiers:NSShiftKeyMask];
  [list releaseAt:[listLayout pointInItemAtIndex:4]];
  PASS_EQUAL(Names([list selectedItems]), (@[ @"b.txt", @"c.txt", @"d.txt", @"e.txt" ]),
             "a second Shift-click replaces the first range");
  [list pressAt:[listLayout pointInItemAtIndex:2] clickCount:1 modifiers:NSShiftKeyMask];
  [list releaseAt:[listLayout pointInItemAtIndex:2]];
  PASS_EQUAL(Names([list selectedItems]), (@[ @"b.txt", @"c.txt" ]),
             "going back shrinks the range to the new end");
  [collection selectItems:@[ [items objectAtIndex:0] ]];
  [collection pressAt:[layout pointInItemAtIndex:3] clickCount:1 modifiers:NSShiftKeyMask];
  [collection releaseAt:[layout pointInItemAtIndex:3]];
  PASS_EQUAL(Names([collection selectedItems]), (@[ @"a.txt", @"d.txt" ]),
             "an icon view toggles the clicked item");
  END_SET("S-CORE-058 Shift-click in a list and in an icon view")

  START_SET("S-CORE-056 a click on the one selected row makes it the anchor")
  [list pressAt:[listLayout pointInItemAtIndex:4] clickCount:1 modifiers:0];
  [list releaseAt:[listLayout pointInItemAtIndex:4]];
  [list pressAt:[listLayout pointInItemAtIndex:1] clickCount:1 modifiers:NSCommandKeyMask];
  [list releaseAt:[listLayout pointInItemAtIndex:1]];
  [list pressAt:[listLayout pointInItemAtIndex:4] clickCount:1 modifiers:NSCommandKeyMask];
  [list releaseAt:[listLayout pointInItemAtIndex:4]];
  PASS_EQUAL(Names([list selectedItems]), (@[ @"b.txt" ]), "Command-click took e.txt out");
  [list pressAt:[listLayout pointInItemAtIndex:1] clickCount:1 modifiers:0];
  [list releaseAt:[listLayout pointInItemAtIndex:1]];
  [list pressAt:[listLayout pointInItemAtIndex:3] clickCount:1 modifiers:NSShiftKeyMask];
  [list releaseAt:[listLayout pointInItemAtIndex:3]];
  PASS_EQUAL(Names([list selectedItems]), (@[ @"b.txt", @"c.txt", @"d.txt" ]),
             "the Shift range starts at the clicked row, not at the Command-click before");
  END_SET("S-CORE-056 a click on the one selected row makes it the anchor")

  START_SET("S-CORE-053 the selection follows the rows in the order they are shown")
  /* A list sorted by another column shows the items in an order of its
   * own; a range covers the rows between, not the items between in the
   * folder's order. */
  GWFakeLayout *sortedLayout = nil;
  GWItemCollectionController *sorted = Collection(items, YES, &sortedLayout, owner);
  NSArray *shown = @[ items[2], items[0], items[4], items[1], items[3] ];
  sortedLayout.items = shown;
  sortedLayout.shownRows = shown;
  sorted.items = items;
  [sorted pressAt:[sortedLayout pointInItemAtIndex:1] clickCount:1 modifiers:0];
  [sorted releaseAt:[sortedLayout pointInItemAtIndex:1]];
  [sorted pressAt:[sortedLayout pointInItemAtIndex:3] clickCount:1 modifiers:NSShiftKeyMask];
  [sorted releaseAt:[sortedLayout pointInItemAtIndex:3]];
  PASS_EQUAL(Names([sorted selectedItems]), (@[ @"a.txt", @"e.txt", @"b.txt" ]),
             "Shift-click selects the rows shown between, in their order");
  /* A folder shown in place adds rows; the items reported again keep the
   * selected rows of the folder and the anchor among them. */
  GWItem *inner =
      [[[GWItem alloc] initWithFolder:[root stringByAppendingPathComponent:@"c.txt"]
                                 name:@"inner.txt"
                                 kind:GWItemKindFile
                             identity:[GWItemIdentity identityWithDevice:1 inode:99]] autorelease];
  shown = @[ items[2], inner, items[0], items[4], items[1], items[3] ];
  sortedLayout.items = shown;
  sortedLayout.shownRows = shown;
  sorted.items = items;
  [sorted pressAt:[sortedLayout pointInItemAtIndex:1] clickCount:1 modifiers:0];
  [sorted releaseAt:[sortedLayout pointInItemAtIndex:1]];
  sorted.items = [[items copy] autorelease];
  PASS_EQUAL(Names([sorted selectedItems]), (@[ @"inner.txt" ]),
             "a row of an opened folder stays selected when the folder reports again");
  [sorted pressAt:[sortedLayout pointInItemAtIndex:3] clickCount:1 modifiers:NSShiftKeyMask];
  [sorted releaseAt:[sortedLayout pointInItemAtIndex:3]];
  PASS_EQUAL(Names([sorted selectedItems]), (@[ @"inner.txt", @"a.txt", @"e.txt" ]),
             "and the range still starts there");
  /* An item dropped into the folder is selected when it arrives, not a row
   * of the same name in an opened folder. */
  GWItem *twin =
      [[[GWItem alloc] initWithFolder:[root stringByAppendingPathComponent:@"c.txt"]
                                 name:@"new.txt"
                                 kind:GWItemKindFile
                             identity:[GWItemIdentity identityWithDevice:1 inode:98]] autorelease];
  GWItem *arrived =
      [[[GWItem alloc] initWithFolder:root
                                 name:@"new.txt"
                                 kind:GWItemKindFile
                             identity:[GWItemIdentity identityWithDevice:1 inode:97]] autorelease];
  [sorted dropPaths:@[ @"/tmp/elsewhere/new.txt" ]
      ontoDestination:root
            operation:NSDragOperationCopy
              atPoint:[NSValue valueWithPoint:NSMakePoint(10, 10)]
                error:NULL];
  shown = @[ items[2], twin, items[0], arrived ];
  sortedLayout.items = shown;
  sortedLayout.shownRows = shown;
  sorted.items = @[ items[0], arrived, items[2] ];
  PASS_EQUAL([[sorted selectedItems] valueForKey:@"path"], (@[ arrived.path ]),
             "a drop selects the item that arrived in the folder only");
  END_SET("S-CORE-053 the selection follows the rows in the order they are shown")

  START_SET("S-CORE-059 Control-click leaves the selection alone")
  [collection selectItems:@[ [items objectAtIndex:0], [items objectAtIndex:1] ]];
  [collection pressAt:[layout pointInItemAtIndex:3] clickCount:1 modifiers:NSControlKeyMask];
  [collection releaseAt:[layout pointInItemAtIndex:3]];
  PASS_EQUAL(Names([collection selectedItems]), (@[ @"a.txt", @"b.txt" ]),
             "Control-click on an unselected item does not select it");
  [collection pressAt:NSMakePoint(950, 90) clickCount:1 modifiers:NSControlKeyMask];
  [collection releaseAt:NSMakePoint(950, 90)];
  PASS([[collection selectedItems] count] == 2, "nor does Control on empty space clear it");
  END_SET("S-CORE-059 Control-click leaves the selection alone")

  START_SET("S-CORE-059 Option-click is a plain click")
  [collection selectItems:@[ [items objectAtIndex:0], [items objectAtIndex:1] ]];
  [collection pressAt:[layout pointInItemAtIndex:3] clickCount:1 modifiers:NSAlternateKeyMask];
  [collection releaseAt:[layout pointInItemAtIndex:3]];
  PASS_EQUAL(Names([collection selectedItems]), (@[ @"d.txt" ]),
             "Option-click selects only the clicked item");
  END_SET("S-CORE-059 Option-click is a plain click")

  START_SET("S-CORE-060 a press on a selected item keeps the selection")
  [collection selectItems:@[ [items objectAtIndex:0], [items objectAtIndex:1] ]];
  [collection pressAt:[layout pointInItemAtIndex:1] clickCount:1 modifiers:0];
  PASS([[collection selectedItems] count] == 2, "the whole selection stays for a drag");
  [collection releaseAt:[layout pointInItemAtIndex:1]];
  PASS([[collection selectedItems] count] == 2, "an icon view keeps it when the button comes up");
  [list selectItems:@[ [items objectAtIndex:0], [items objectAtIndex:1] ]];
  [list pressAt:[listLayout pointInItemAtIndex:1] clickCount:1 modifiers:0];
  [list releaseAt:[listLayout pointInItemAtIndex:1]];
  PASS_EQUAL(Names([list selectedItems]), (@[ @"b.txt" ]),
             "a list shrinks it to the item when the button comes up with no drag");
  END_SET("S-CORE-060 a press on a selected item keeps the selection")

  START_SET("S-CORE-061 the band")
  [collection selectItems:@[ [items objectAtIndex:4] ]];
  [collection pressAt:NSMakePoint(10, 95) clickCount:1 modifiers:0];
  [collection dragTo:NSMakePoint(190, 30)];
  PASS_EQUAL(Names([collection selectedItems]), (@[ @"a.txt", @"b.txt" ]),
             "a band without modifiers replaces the selection");
  PASS(NSEqualRects(layout.lastBand, NSMakeRect(10, 30, 180, 65)), "and is shown");
  /* The button comes up at a further point than the last motion. */
  [collection releaseAt:NSMakePoint(290, 30)];
  PASS_EQUAL(Names([collection selectedItems]), (@[ @"a.txt", @"b.txt", @"c.txt" ]),
             "the final position is applied even if no motion reported it");
  PASS(NSIsEmptyRect(layout.lastBand), "the band goes when the button comes up");
  [collection selectItems:@[ [items objectAtIndex:0], [items objectAtIndex:4] ]];
  [collection pressAt:NSMakePoint(10, 95) clickCount:1 modifiers:NSCommandKeyMask];
  [collection dragTo:NSMakePoint(190, 30)];
  PASS_EQUAL(Names([collection selectedItems]), (@[ @"b.txt", @"e.txt" ]),
             "in an icon view a modified band toggles what it covers");
  [collection releaseAt:NSMakePoint(190, 30)];
  [list selectItems:@[ [items objectAtIndex:0], [items objectAtIndex:4] ]];
  [list pressAt:NSMakePoint(110, 95) clickCount:1 modifiers:NSCommandKeyMask];
  [list dragTo:NSMakePoint(290, 30)];
  PASS_EQUAL(Names([list selectedItems]), (@[ @"a.txt", @"b.txt", @"c.txt", @"e.txt" ]),
             "in a list it adds");
  [list releaseAt:NSMakePoint(290, 30)];
  [collection selectItems:@[]];
  NSPoint inA = [layout pointInItemAtIndex:0];
  [collection pressAt:NSMakePoint(inA.x, 95) clickCount:1 modifiers:0];
  [collection dragTo:inA];
  PASS_EQUAL(Names([collection selectedItems]), (@[ @"a.txt" ]),
             "a band dragged straight down, with no width, still selects what it crosses");
  [collection releaseAt:inA];

  [collection sweepFrom:[items objectAtIndex:0] to:[items objectAtIndex:2]];
  PASS_EQUAL(Names([collection selectedItems]), (@[ @"a.txt", @"b.txt", @"c.txt" ]),
             "S-VIEW-117 a sweep across list rows selects the range");
  END_SET("S-CORE-061 the band")

  START_SET("S-CORE-062 the menu")
  [collection selectItems:@[ [items objectAtIndex:0] ]];
  owner.menusBuilt = 0;
  [collection contextMenuAt:[layout pointInItemAtIndex:2]];
  PASS_EQUAL(Names([collection selectedItems]), (@[ @"c.txt" ]),
             "a menu on an unselected item selects it first");
  PASS(owner.menusBuilt == 1 && [owner.lastMenuItems count] == 1, "and is about that item");
  [collection selectItems:@[ [items objectAtIndex:1], [items objectAtIndex:2] ]];
  [collection contextMenuAt:[layout pointInItemAtIndex:2]];
  PASS([[collection selectedItems] count] == 2 && [owner.lastMenuItems count] == 2,
       "on a selected item the menu covers the whole selection");
  [collection contextMenuAt:NSMakePoint(950, 90)];
  PASS([[collection selectedItems] count] == 0 && owner.lastMenuItems == nil,
       "on empty space it is the folder menu");
  END_SET("S-CORE-062 the menu")

  START_SET("S-CORE-066 arrows at the edge and with nothing selected")
  [collection selectItems:@[]];
  [collection handleKeyDown:KeyEvent([NSString stringWithFormat:@"%C", (unichar)NSRightArrowFunctionKey], 0)];
  PASS_EQUAL(Names([collection selectedItems]), (@[ @"a.txt" ]),
             "an icon view starts at the first item");
  [list selectItems:@[]];
  [list handleKeyDown:KeyEvent([NSString stringWithFormat:@"%C", (unichar)NSUpArrowFunctionKey], 0)];
  PASS_EQUAL(Names([list selectedItems]), (@[ @"e.txt" ]), "a list: Up selects the last row");
  [list selectItems:@[]];
  [list handleKeyDown:KeyEvent([NSString stringWithFormat:@"%C", (unichar)NSDownArrowFunctionKey], 0)];
  PASS_EQUAL(Names([list selectedItems]), (@[ @"a.txt" ]), "and Down the first");
  [collection selectItems:@[ [items objectAtIndex:3], [items objectAtIndex:4] ]];
  [collection handleKeyDown:KeyEvent([NSString stringWithFormat:@"%C", (unichar)NSRightArrowFunctionKey], 0)];
  PASS_EQUAL(Names([collection selectedItems]), (@[ @"e.txt" ]),
             "at the edge a multiple selection collapses onto the cursor");
  [collection handleKeyDown:KeyEvent([NSString stringWithFormat:@"%C", (unichar)NSRightArrowFunctionKey], 0)];
  PASS_EQUAL(Names([collection selectedItems]), (@[ @"e.txt" ]), "and then nothing happens");
  END_SET("S-CORE-066 arrows at the edge and with nothing selected")

  START_SET("S-CORE-067 Shift with an arrow")
  [collection selectItems:@[ [items objectAtIndex:1] ]];
  [collection handleKeyDown:KeyEvent([NSString stringWithFormat:@"%C", (unichar)NSRightArrowFunctionKey], NSShiftKeyMask)];
  PASS_EQUAL(Names([collection selectedItems]), (@[ @"b.txt", @"c.txt" ]),
             "an icon view adds the item moved to");
  NSString *left = [NSString stringWithFormat:@"%C", (unichar)NSLeftArrowFunctionKey];
  [collection handleKeyDown:KeyEvent(left, NSShiftKeyMask)];
  [collection handleKeyDown:KeyEvent(left, NSShiftKeyMask)];
  PASS_EQUAL(Names([collection selectedItems]), (@[ @"a.txt", @"b.txt", @"c.txt" ]),
             "onto a selected icon only the cursor moves, and on from there");
  [list pressAt:[listLayout pointInItemAtIndex:1] clickCount:1 modifiers:0];
  [list releaseAt:[listLayout pointInItemAtIndex:1]];
  [list handleKeyDown:KeyEvent([NSString stringWithFormat:@"%C", (unichar)NSRightArrowFunctionKey], NSShiftKeyMask)];
  [list handleKeyDown:KeyEvent([NSString stringWithFormat:@"%C", (unichar)NSRightArrowFunctionKey], NSShiftKeyMask)];
  PASS_EQUAL(Names([list selectedItems]), (@[ @"b.txt", @"c.txt", @"d.txt" ]),
             "a list moves the end of a range from the anchor");
  [list handleKeyDown:KeyEvent([NSString stringWithFormat:@"%C", (unichar)NSLeftArrowFunctionKey], NSShiftKeyMask)];
  PASS_EQUAL(Names([list selectedItems]), (@[ @"b.txt", @"c.txt" ]), "moving back gives rows up");
  END_SET("S-CORE-067 Shift with an arrow")

  START_SET("S-OPS-402, S-VIEW-373 command keys besides the menu's")
  NSString *del = [NSString stringWithFormat:@"%C", (unichar)NSDeleteFunctionKey];
  NSString *left = [NSString stringWithFormat:@"%C", (unichar)NSLeftArrowFunctionKey];
  NSString *right = [NSString stringWithFormat:@"%C", (unichar)NSRightArrowFunctionKey];
  PASS_EQUAL(NSStringFromSelector([collection commandOfKey:del modifiers:NSCommandKeyMask]),
             @"moveToTrash:", "Command with forward Delete trashes");
  PASS_EQUAL(NSStringFromSelector([collection commandOfKey:del
                                                 modifiers:NSCommandKeyMask | NSAlternateKeyMask]),
             @"deleteImmediately:", "with Option it deletes at once");
  PASS_EQUAL(NSStringFromSelector([collection commandOfKey:del
                                                 modifiers:NSCommandKeyMask | NSShiftKeyMask]),
             @"emptyTrash:", "with Shift it empties the Trash");
  PASS([collection commandOfKey:del modifiers:0] == NULL, "a bare Delete does nothing");
  PASS_EQUAL(NSStringFromSelector([collection commandOfKey:left modifiers:NSCommandKeyMask]),
             @"goBack:", "Command-Left goes back");
  PASS_EQUAL(NSStringFromSelector([collection commandOfKey:right modifiers:NSCommandKeyMask]),
             @"goForward:", "Command-Right goes forward");
  PASS([collection commandOfKey:left modifiers:NSCommandKeyMask | NSShiftKeyMask] == NULL &&
           [collection commandOfKey:right modifiers:0] == NULL,
       "other arrows stay with the items");
  END_SET("S-OPS-402, S-VIEW-373 command keys besides the menu's")

  START_SET("S-CORE-068 Tab")
  [collection selectItems:@[ [items objectAtIndex:1] ]];
  PASS([collection handleKeyDown:KeyEvent(@"\t", 0)], "Tab is taken by the items");
  PASS_EQUAL(Names([collection selectedItems]), (@[ @"c.txt" ]), "Tab selects the next item");
  [collection handleKeyDown:KeyEvent(@"\t", NSShiftKeyMask)];
  [collection handleKeyDown:KeyEvent(@"\t", NSShiftKeyMask)];
  PASS_EQUAL(Names([collection selectedItems]), (@[ @"a.txt" ]), "Shift-Tab the previous one");
  [collection handleKeyDown:KeyEvent(@"\t", NSShiftKeyMask)];
  PASS_EQUAL(Names([collection selectedItems]), (@[ @"a.txt" ]), "and stops at the start");
  [collection selectItems:@[ [items objectAtIndex:4] ]];
  [collection handleKeyDown:KeyEvent(@"\t", 0)];
  PASS_EQUAL(Names([collection selectedItems]), (@[ @"e.txt" ]), "and at the end");
  PASS(![collection handleKeyDown:KeyEvent(@"\t", NSControlKeyMask)] &&
           ![collection handleKeyDown:KeyEvent(@"\t", NSCommandKeyMask)],
       "Control or Command with Tab stay with the window");
  END_SET("S-CORE-068 Tab")

  START_SET("S-CORE-070 Return")
  [collection selectItems:@[ [items objectAtIndex:1] ]];
  PASS(![collection handleKeyDown:KeyEvent(@"\r", NSCommandKeyMask)] && ![collection isRenaming],
       "Command-Return is not a rename");
  [collection selectItems:@[ [items objectAtIndex:0], [items objectAtIndex:1] ]];
  PASS([collection handleKeyDown:KeyEvent(@"\r", 0)] && ![collection isRenaming],
       "Return on a multiple selection renames nothing");
  [collection selectItems:@[ [items objectAtIndex:1] ]];
  PASS([collection handleKeyDown:KeyEvent(@"\r", NSShiftKeyMask)] && ![collection isRenaming],
       "Shift-Return renames nothing");
  PASS([collection handleKeyDown:KeyEvent(@"\r", NSAlternateKeyMask)] && ![collection isRenaming],
       "and neither does Option-Return");
  PASS_EQUAL(NSStringFromSelector([collection commandOfKey:@"\r" modifiers:NSAlternateKeyMask]),
             @"openSelection:", "Option-Return opens the selection as File > Open does");
  PASS_EQUAL(NSStringFromSelector([collection commandOfKey:@"\r" modifiers:NSControlKeyMask]),
             @"openSelection:", "and so does Control-Return");
  PASS([collection commandOfKey:@"\r" modifiers:0] == NULL &&
           [collection commandOfKey:@"\r" modifiers:NSShiftKeyMask] == NULL &&
           [collection commandOfKey:@"\r" modifiers:NSShiftKeyMask | NSAlternateKeyMask] == NULL,
       "Return alone or with Shift opens nothing");
  END_SET("S-CORE-070 Return")

  START_SET("S-CORE-070 Command-Down opens")
  [collection selectItems:@[]];
  PASS(
      [collection
          handleKeyDown:KeyEvent([NSString stringWithFormat:@"%C", (unichar)NSDownArrowFunctionKey],
                                 NSCommandKeyMask)] &&
          owner.opened == 0,
      "with nothing selected Command-Down opens nothing");
  [collection selectItems:@[ [items objectAtIndex:1] ]];
  [collection
      handleKeyDown:KeyEvent([NSString stringWithFormat:@"%C", (unichar)NSDownArrowFunctionKey],
                             NSCommandKeyMask)];
  PASS(owner.opened == 1, "Command-Down opens the selection like a double click");
  END_SET("S-CORE-070 Command-Down opens")

  START_SET("S-PLAT-311 every open grows from the icon of the item opened")
  NSMutableArray *animations = GWStubOpenAnimations();
  NSValue * (^iconOf)(NSUInteger) = ^(NSUInteger i) {
    return [NSValue valueWithRect:[layout rectOfPart:GWItemPartIcon
                                             forItem:[items objectAtIndex:i]]];
  };
  [animations removeAllObjects];
  [collection pressAt:[layout pointInItemAtIndex:3] clickCount:1 modifiers:0];
  [collection releaseAt:[layout pointInItemAtIndex:3]];
  [collection pressAt:[layout pointInItemAtIndex:3] clickCount:2 modifiers:0];
  [collection releaseAt:[layout pointInItemAtIndex:3]];
  PASS_EQUAL(animations, (@[ iconOf(3) ]), "a double click grows the item from its own icon");
  [animations removeAllObjects];
  [collection selectItems:@[ [items objectAtIndex:1], [items objectAtIndex:4] ]];
  [collection pressAt:[layout pointInItemAtIndex:4] clickCount:1 modifiers:0];
  [collection releaseAt:[layout pointInItemAtIndex:4]];
  [collection pressAt:[layout pointInItemAtIndex:4] clickCount:2 modifiers:0];
  [collection releaseAt:[layout pointInItemAtIndex:4]];
  PASS([animations count] == 2 && [animations containsObject:iconOf(1)] &&
           [animations containsObject:iconOf(4)],
       "a double click on one of several selected items grows each from its own icon");
  [animations removeAllObjects];
  [collection selectItems:@[ [items objectAtIndex:2] ]];
  [collection
      handleKeyDown:KeyEvent([NSString stringWithFormat:@"%C", (unichar)NSDownArrowFunctionKey],
                             NSCommandKeyMask)];
  PASS_EQUAL(animations, (@[ iconOf(2) ]), "Command-Down grows the selected item from its icon");
  [animations removeAllObjects];
  [collection selectItems:@[ [items objectAtIndex:0] ]];
  [collection openItems:[collection selectedItems]];
  PASS_EQUAL(animations, (@[ iconOf(0) ]),
             "so does File > Open, which opens the selection the same way");
  {
    GWItem *folder = [[[GWItem alloc] initWithFolder:root
                                                name:@"plain"
                                                kind:GWItemKindFolder
                                            identity:[GWItemIdentity identityWithDevice:1 inode:70]]
        autorelease];
    GWItem *app = [[[GWItem alloc] initWithFolder:root
                                             name:@"Tool.app"
                                             kind:GWItemKindFolder
                                         identity:[GWItemIdentity identityWithDevice:1 inode:71]]
        autorelease];
    GWFakeLayout *mixedLayout = nil;
    GWItemCollectionController *mixed = Collection(@[ folder, app ], NO, &mixedLayout, owner);
    [animations removeAllObjects];
    [mixed openItems:@[ folder, app ]];
    PASS_EQUAL(animations,
               (@[ [NSValue valueWithRect:[mixedLayout rectOfPart:GWItemPartIcon forItem:app]] ]),
               "an application grows from its icon; a plain folder has its window's own birth");
  }
  [animations removeAllObjects];
  __block NSUInteger runs = 0;
  PASS(![collection openItems:@[ [items objectAtIndex:1] ]
                           by:^BOOL {
                             runs++;
                             return NO;
                           }] &&
           runs == 1 && [animations count] == 0,
       "an open of another kind that is not committed grows nothing");
  PASS(GWOpenAnimated(collection, @[ [[items objectAtIndex:2] path] ],
                      ^BOOL {
                        runs++;
                        return YES;
                      }) &&
           runs == 2,
       "Open With and Look Inside run their own open");
  PASS_EQUAL(animations, (@[ iconOf(2) ]), "and the item shown at the path grows from its icon");
  [animations removeAllObjects];
  PASS(GWOpenAnimated(nil, @[ [[items objectAtIndex:2] path] ],
                      ^BOOL {
                        runs++;
                        return YES;
                      }) &&
           runs == 3 && [animations count] == 0,
       "with no window showing it the open still runs");
  {
    /* S-CORE-088: documents dropped on an application's icon open in it. */
    NSString *viewer = [root stringByAppendingPathComponent:@"Viewer.app"];
    NSString *doc = [root stringByAppendingPathComponent:@"note.txt"];
    NSString *picture = [root stringByAppendingPathComponent:@"photo.wtpkind"];
    [[NSFileManager defaultManager]
              createDirectoryAtPath:[viewer stringByAppendingPathComponent:@"Resources"]
        withIntermediateDirectories:YES
                         attributes:nil
                              error:NULL];
    [@"{ NSExecutable = Viewer; NSTypes = ({ NSUnixExtensions = (txt); }); }"
        writeToFile:[viewer stringByAppendingPathComponent:@"Resources/Info-gnustep.plist"]
         atomically:NO
           encoding:NSUTF8StringEncoding
              error:NULL];
    [@"x" writeToFile:doc atomically:NO encoding:NSUTF8StringEncoding error:NULL];
    [@"x" writeToFile:picture atomically:NO encoding:NSUTF8StringEncoding error:NULL];
    GWItem *app = [[[GWItem alloc] initWithFolder:root
                                             name:@"Viewer.app"
                                             kind:GWItemKindFolder
                                         identity:[GWItemIdentity identityWithDevice:1 inode:72]]
        autorelease];
    GWFakeLayout *appLayout = nil;
    GWItemCollectionController *apps = Collection(@[ app ], NO, &appLayout, owner);
    FakeDrag *drag = [[[FakeDrag alloc] init] autorelease];
    drag.board = [NSPasteboard pasteboardWithUniqueName];
    [drag.board declareTypes:@[ NSFilenamesPboardType ] owner:nil];
    [drag.board setPropertyList:@[ picture ] forType:NSFilenamesPboardType];
    NSPoint onApp = [appLayout pointInItemAtIndex:0];
    PASS([apps operationForDrag:(id<NSDraggingInfo>)drag atPoint:onApp] == NSDragOperationNone,
         "S-CORE-088 an application refuses a document of a kind it does not open");
    [drag.board setPropertyList:@[ doc ] forType:NSFilenamesPboardType];
    PASS([apps operationForDrag:(id<NSDraggingInfo>)drag atPoint:onApp] == NSDragOperationCopy,
         "S-CORE-088 and takes one it opens");
    [GWStubOpenedWith() removeAllObjects];
    [animations removeAllObjects];
    PASS([apps performDrag:(id<NSDraggingInfo>)drag atPoint:onApp], "the drop is taken");
    SpinBriefly();
    PASS_EQUAL(GWStubOpenedWith(), (@[ @[ viewer, @[ doc ] ] ]),
               "S-CORE-088 the document opens in the application once the drag has ended");
    PASS_EQUAL(animations,
               (@[ [NSValue valueWithRect:[appLayout rectOfPart:GWItemPartIcon forItem:app]] ]),
               "S-PLAT-311 and the application's icon grows");
  }
  END_SET("S-PLAT-311 every open grows from the icon of the item opened")

  START_SET("S-CORE-066 Option with Up and Down")
  [list selectItems:@[ [items objectAtIndex:2] ]];
  [list handleKeyDown:KeyEvent([NSString stringWithFormat:@"%C", (unichar)NSUpArrowFunctionKey],
                               NSAlternateKeyMask)];
  PASS_EQUAL(Names([list selectedItems]), (@[ @"a.txt" ]),
             "a list: Option-Up selects the first row");
  [list handleKeyDown:KeyEvent([NSString stringWithFormat:@"%C", (unichar)NSDownArrowFunctionKey],
                               NSAlternateKeyMask | NSShiftKeyMask)];
  PASS_EQUAL(Names([list selectedItems]), (@[ @"e.txt" ]), "Option-Down the last, with Shift too");
  [collection selectItems:@[ [items objectAtIndex:2] ]];
  [collection
      handleKeyDown:KeyEvent([NSString stringWithFormat:@"%C", (unichar)NSDownArrowFunctionKey],
                             NSAlternateKeyMask)];
  PASS_EQUAL(Names([collection selectedItems]), (@[ @"c.txt" ]), "icons ignore Option here");
  END_SET("S-CORE-066 Option with Up and Down")

  START_SET("S-CORE-079 name-locked items")
  GWItem *locked = [items objectAtIndex:2];
  locked.nameLocked = YES;
  [collection beginRenameOfItem:locked];
  PASS(![collection isRenaming], "a name-locked item cannot be renamed in place");
  locked.nameLocked = NO;
  END_SET("S-CORE-079 name-locked items")

  START_SET("S-CORE-088 what a drop does")
  NSString *dest = [root stringByAppendingPathComponent:@"dest"];
  NSString *src = [root stringByAppendingPathComponent:@"src"];
  NSString *other2 = [root stringByAppendingPathComponent:@"other"];
  for (NSString *d in @[ dest, src, other2, [src stringByAppendingPathComponent:@"inner"] ]) {
    [[NSFileManager defaultManager] createDirectoryAtPath:d
                              withIntermediateDirectories:YES
                                               attributes:nil
                                                    error:NULL];
  }
  NSString *file = [src stringByAppendingPathComponent:@"f.txt"];
  [@"x" writeToFile:file atomically:NO encoding:NSUTF8StringEncoding error:NULL];
  NSDragOperation op = [collection operationForPaths:@[ file ]
                                     ontoDestination:dest
                                           modifiers:0
                                              mounts:@[]];
  PASS(op == NSDragOperationMove, "no key: the items are moved");
  PASS([collection operationForPaths:@[ file ]
                     ontoDestination:dest
                           modifiers:NSAlternateKeyMask
                              mounts:@[]] == NSDragOperationCopy,
       "Option copies");
  PASS([collection operationForPaths:@[ file ]
                     ontoDestination:dest
                           modifiers:NSCommandKeyMask
                              mounts:@[]] == NSDragOperationLink,
       "Command makes an alias");
  op = [collection operationForPaths:@[ file ]
                     ontoDestination:dest
                           modifiers:NSCommandKeyMask | NSAlternateKeyMask
                              mounts:@[]];
  PASS((op & NSDragOperationLink) != 0, "Command with Option makes an alias too");
  PASS([collection operationForPaths:@[] ontoDestination:dest modifiers:0
                              mounts:@[]] == NSDragOperationNone,
       "nothing dragged is refused");
  PASS([collection operationForPaths:@[ src ] ontoDestination:src modifiers:0
                              mounts:@[]] == NSDragOperationNone,
       "a folder into itself is refused");
  PASS([collection operationForPaths:@[ src ]
                     ontoDestination:[src stringByAppendingPathComponent:@"inner"]
                           modifiers:0
                              mounts:@[]] == NSDragOperationNone,
       "a folder into its own descendant is refused");
  PASS([collection operationForPaths:@[ file ] ontoDestination:src modifiers:0
                              mounts:@[]] == NSDragOperationNone,
       "items into the folder they are in are refused");
  PASS([collection operationForPaths:@[ file ]
                     ontoDestination:[root stringByAppendingPathComponent:@"missing"]
                           modifiers:0
                              mounts:@[]] == NSDragOperationNone,
       "a destination that is no folder is refused");
  /* The source folder is read-only: the items cannot leave, so no key means copy. */
  chmod([src fileSystemRepresentation], 0555);
  if (access([src fileSystemRepresentation], W_OK) != 0) {
    PASS([collection operationForPaths:@[ file ] ontoDestination:dest modifiers:0
                                mounts:@[]] == NSDragOperationCopy,
         "items that cannot leave their folder are copied");
    PASS([collection operationForPaths:@[ file ]
                       ontoDestination:dest
                             modifiers:NSCommandKeyMask
                                mounts:@[]] == NSDragOperationLink,
         "and Command still links");
  }
  chmod([src fileSystemRepresentation], 0755);
  END_SET("S-CORE-088 what a drop does")

  START_SET("S-CORE-079 the selected folder is known without reading the disk")
  GWItem *gone =
      [[[GWItem alloc] initWithFolder:root
                                 name:@"gone"
                                 kind:GWItemKindFolder
                             identity:[GWItemIdentity identityWithDevice:1 inode:99]] autorelease];
  GWFakeLayout *goneLayout = nil;
  GWItemCollectionController *goneCollection = Collection(@[ gone ], NO, &goneLayout, owner);
  [goneCollection selectItems:@[ gone ]];
  PASS_EQUAL([goneCollection pathOfOnlySelectedFolder], gone.path,
             "Open as Folder asks the item, on every event")
  END_SET("S-CORE-079 the selected folder is known without reading the disk")

  [[NSFileManager defaultManager] removeItemAtPath:root error:NULL];
  [pool drain];
  return 0;
}
