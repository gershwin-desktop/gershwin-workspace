/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The rename session and the neighbouring rules of the item collection that
 * need no window: a vanished item leaves the selection and ends its rename
 * (S-CORE-046), a second press is no rename (S-CORE-063), one session for
 * the whole application (S-CORE-076), how a session ends (S-CORE-078), the
 * extension display in the edited text (S-CORE-082), Escape and a pending
 * Cut (S-CORE-099) and a drop that only starts an operation (S-CORE-091).
 * The controller is driven through the stand-in layout and operations layer
 * of Support/ItemCollectionStubs.m. */

#import "../Platform/ApplicationTestSupport.h"
#import "GWItemCollectionController.h"
#import "ItemCollectionStubs.h"
#import "Testing.h"
#import <Foundation/Foundation.h>

@interface RecordingOwner : NSObject <GWCollectionOwner>
@property (nonatomic, strong) NSMutableArray *opened;
@property (nonatomic, copy) NSArray *receivedNames;
@property (nonatomic) NSPoint receivedPoint;
@property (nonatomic) NSUInteger receivedCount;
@end

@implementation RecordingOwner
- (instancetype)init
{
  self = [super init];
  if (self != nil) {
    _opened = [[NSMutableArray alloc] init];
  }
  return self;
}
- (void)dealloc
{
  [_opened release];
  [_receivedNames release];
  [super dealloc];
}
- (BOOL)collectionOpenItems:(NSArray *)items
{
  [_opened addObject:items];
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
  self.receivedNames = names;
  _receivedPoint = point;
  _receivedCount++;
}
@end

static NSArray *MakeItems(NSString *folder, NSArray *names)
{
  NSMutableArray *items = [NSMutableArray array];
  for (NSUInteger i = 0; i < [names count]; i++) {
    GWItem *item = [[[GWItem alloc]
        initWithFolder:folder
                  name:[names objectAtIndex:i]
                  kind:GWItemKindFile
              identity:[GWItemIdentity identityWithDevice:1 inode:10 + i]] autorelease];
    [items addObject:item];
  }
  return items;
}

static NSEvent *KeyEvent(NSString *characters)
{
  return [NSEvent keyEventWithType:NSKeyDown
                          location:NSZeroPoint
                     modifierFlags:0
                         timestamp:0
                      windowNumber:0
                           context:nil
                        characters:characters
       charactersIgnoringModifiers:characters
                         isARepeat:NO
                           keyCode:0];
}

static GWItemCollectionController *Collection(NSArray *items, GWFakeLayout **layoutOut,
                                              RecordingOwner *owner)
{
  GWItemCollectionController *collection = [[[GWItemCollectionController alloc] init] autorelease];
  GWFakeLayout *layout = [[[GWFakeLayout alloc] init] autorelease];
  layout.items = items;
  collection.layout = layout;
  collection.owner = owner;
  collection.items = items;
  *layoutOut = layout;
  return collection;
}

/* The name field the session put into the layout's document view. */
static NSTextField *EditorOf(GWFakeLayout *layout)
{
  for (NSView *view in [layout.view subviews]) {
    if ([view isKindOfClass:[NSTextField class]]) {
      return (NSTextField *)view;
    }
  }
  return nil;
}

/* A collection that records the refusal instead of running a panel. */
@interface RefusingCollection : GWItemCollectionController
@property (nonatomic, copy) NSString *told;
@end
@implementation RefusingCollection
- (void)reportRenameRefusal:(NSString *)text
{
  self.told = text;
}
@end

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  /* The name field needs the application, and so a display: a private one. */
  BOOL haveApplication = StartApplicationServer();
  NSString *folder = @"/tmp/gw-rename-session-never-created";
  RecordingOwner *owner = [[[RecordingOwner alloc] init] autorelease];
  NSArray *items = MakeItems(folder, @[ @"a.txt", @"b.txt", @"c.txt" ]);
  GWFakeLayout *layout = nil;
  GWItemCollectionController *collection = Collection(items, &layout, owner);
  NSMutableArray *requests = GWStubRenameRequests();

  START_SET("S-CORE-046 a vanished item leaves the selection and ends its rename")
  if (!haveApplication) {
    SKIP("no Xvfb could start")
  }
  [requests removeAllObjects];
  [collection selectItems:@[ [items objectAtIndex:1] ]];
  [collection beginRenameOfItem:[items objectAtIndex:1]];
  PASS([collection isRenaming], "the rename of the selected item is open");
  NSArray *without = @[ [items objectAtIndex:0], [items objectAtIndex:2] ];
  collection.items = without;
  PASS([[collection selectedItems] count] == 0,
       "an item that is gone is dropped from the selection");
  PASS(![collection isRenaming], "its pending rename is cancelled");
  PASS([requests count] == 0, "and nothing is renamed");
  collection.items = items;
  END_SET("S-CORE-046 a vanished item leaves the selection and ends its rename")

  START_SET("S-CORE-063 a second press is the second click of a double click")
  if (!haveApplication) {
    SKIP("no Xvfb could start")
  }
  [requests removeAllObjects];
  [owner.opened removeAllObjects];
  [collection selectItems:@[ [items objectAtIndex:1] ]];
  NSPoint label = [layout pointInLabelAtIndex:1];
  [collection pressAt:label clickCount:1 modifiers:0];
  [collection releaseAt:label];
  [collection pressAt:label clickCount:2 modifiers:0];
  [collection releaseAt:label];
  PASS([owner.opened count] == 1 &&
           [[[owner.opened lastObject] valueForKey:@"name"] isEqual:@[ @"b.txt" ]],
       "the item opens when the second press comes up where it went down");
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow:1.0];
  [[NSRunLoop currentRunLoop] runUntilDate:until];
  PASS(![collection isRenaming], "no rename follows a double click");
  [collection pressAt:label clickCount:1 modifiers:0];
  [collection releaseAt:label];
  PASS(![collection isRenaming], "a single click does not rename at once");
  until = [NSDate dateWithTimeIntervalSinceNow:1.0];
  [[NSRunLoop currentRunLoop] runUntilDate:until];
  PASS([collection isRenaming], "it renames once the interval passed without another press");
  [collection endRename:NO];
  END_SET("S-CORE-063 a second press is the second click of a double click")

  START_SET("S-CORE-076 one rename session in the application")
  if (!haveApplication) {
    SKIP("no Xvfb could start")
  }
  GWFakeLayout *otherLayout = nil;
  RecordingOwner *otherOwner = [[[RecordingOwner alloc] init] autorelease];
  NSArray *otherItems = MakeItems(folder, @[ @"x.txt", @"y.txt" ]);
  GWItemCollectionController *other = Collection(otherItems, &otherLayout, otherOwner);
  [collection beginRenameOfItem:[items objectAtIndex:0]];
  PASS([collection isRenaming] && EditorOf(layout) != nil,
       "the name is edited in a text field placed over it");
  [other beginRenameOfItem:[otherItems objectAtIndex:0]];
  PASS([other isRenaming] && ![collection isRenaming],
       "a session in another view ends the first one");
  PASS(EditorOf(layout) == nil, "the first view's field is gone");
  [other endRename:NO];
  END_SET("S-CORE-076 one rename session in the application")

  START_SET("S-CORE-079 an item in the Trash is not renamed")
  if (!haveApplication) {
    SKIP("no Xvfb could start")
  }
  RefusingCollection *trashed = [[[RefusingCollection alloc] init] autorelease];
  trashed.layout = layout;
  trashed.owner = owner;
  trashed.items = items;
  GWStubTrashedPrefix = folder;
  [trashed beginRenameOfItem:[items objectAtIndex:0]];
  PASS(![trashed isRenaming] && EditorOf(layout) == nil, "the name field never opens");
  PASS_EQUAL(trashed.told, @"An item in the Trash cannot be renamed.", "and the user is told");
  GWStubTrashedPrefix = nil;
  trashed.told = nil;
  [trashed beginRenameOfItem:[items objectAtIndex:0]];
  PASS([trashed isRenaming] && trashed.told == nil, "elsewhere it opens");
  [trashed endRename:NO];
  END_SET("S-CORE-079 an item in the Trash is not renamed")

  START_SET("S-CORE-078 how a session ends")
  if (!haveApplication) {
    SKIP("no Xvfb could start")
  }
  [requests removeAllObjects];
  [collection selectItems:@[ [items objectAtIndex:0] ]];
  [collection beginRenameOfItem:[items objectAtIndex:0]];
  [EditorOf(layout) setStringValue:@"typed.txt"];
  PASS([collection handleKeyDown:KeyEvent(@"\033")] && ![collection isRenaming],
       "Escape cancels the rename");
  PASS([requests count] == 0, "and keeps the old name");
  PASS_EQUAL([[collection selectedItems] valueForKey:@"name"], (@[ @"a.txt" ]),
             "the item stays selected");
  [collection beginRenameOfItem:[items objectAtIndex:0]];
  [EditorOf(layout) setStringValue:@"typed.txt"];
  BOOL taken = [(id)collection control:nil
                              textView:nil
                   doCommandBySelector:@selector(cancelOperation:)];
  PASS(taken && ![collection isRenaming] && [requests count] == 0,
       "a cancel command from the text field does the same");
  [collection beginRenameOfItem:[items objectAtIndex:0]];
  [EditorOf(layout) setStringValue:@"typed.txt"];
  [collection performSelector:@selector(controlTextDidEndEditing:) withObject:nil];
  PASS(![collection isRenaming] && [requests count] == 1 &&
           [[requests lastObject]
               isEqual:(@[ [folder stringByAppendingPathComponent:@"a.txt"], @"typed.txt" ])],
       "the end of the editing commits the new name");
  PASS_EQUAL([[collection selectedItems] valueForKey:@"name"], (@[ @"a.txt" ]),
             "the item stays selected");
  [requests removeAllObjects];
  [collection beginRenameOfItem:[items objectAtIndex:0]];
  [EditorOf(layout) setStringValue:@"clicked.txt"];
  [collection pressAt:NSMakePoint(950, 90) clickCount:1 modifiers:0];
  PASS(![collection isRenaming] && [requests count] == 1, "a click elsewhere commits");
  [collection releaseAt:NSMakePoint(950, 90)];
  [requests removeAllObjects];
  [collection selectItems:@[ [items objectAtIndex:0] ]];
  [collection beginRenameOfItem:[items objectAtIndex:0]];
  PASS(![collection handleKeyDown:KeyEvent(@"\t")] && [[collection selectedItems] count] == 1 &&
           [[[[collection selectedItems] firstObject] name] isEqual:@"a.txt"],
       "Tab while editing does not move the selection on");
  [collection endRename:NO];
  END_SET("S-CORE-078 how a session ends")

  START_SET("S-CORE-082 the edited text is the displayed name")
  if (!haveApplication) {
    SKIP("no Xvfb could start")
  }
  [requests removeAllObjects];
  GWItem *hidden = [items objectAtIndex:0];
  hidden.extensionHidden = YES;
  PASS_EQUAL(hidden.displayName, @"a", "the extension is hidden in the shown name");
  [collection selectItems:@[ hidden ]];
  [collection beginRenameOfItem:hidden];
  PASS_EQUAL([EditorOf(layout) stringValue], @"a", "the text edited is what is displayed");
  [EditorOf(layout) setStringValue:@"renamed"];
  [collection endRename:YES];
  PASS([requests count] == 1 && [[[requests lastObject] objectAtIndex:1] isEqual:@"renamed.txt"],
       "the name written back keeps the hidden extension");
  [requests removeAllObjects];
  [collection beginRenameOfItem:hidden];
  [EditorOf(layout) setStringValue:@"other.txt"];
  [collection endRename:YES];
  PASS([requests count] == 1 && [[[requests lastObject] objectAtIndex:1] isEqual:@"other.txt"],
       "a name typed with an extension is taken as it is");
  hidden.extensionHidden = NO;
  END_SET("S-CORE-082 the edited text is the displayed name")

  START_SET("S-CORE-099 Escape in an item view")
  if (!haveApplication) {
    SKIP("no Xvfb could start")
  }
  GWCutSet *cut = [GWCutSet sharedCutSet];
  [collection selectItems:@[ [items objectAtIndex:1] ]];
  cut.paths = [NSSet setWithObject:@"/tmp/gw-rename-session-never-created/b.txt"];
  PASS([collection handleKeyDown:KeyEvent(@"\033")], "Escape is taken by the items");
  PASS([cut.paths count] == 0, "it first ends a pending Cut");
  PASS([[collection selectedItems] count] == 1, "and deselects nothing");
  [collection handleKeyDown:KeyEvent(@"\033")];
  PASS([[collection selectedItems] count] == 0, "with no pending Cut it deselects everything");
  [collection selectItems:@[ [items objectAtIndex:1] ]];
  [collection beginRenameOfItem:[items objectAtIndex:1]];
  [collection handleKeyDown:KeyEvent(@"\033")];
  PASS(![collection isRenaming] && [[collection selectedItems] count] == 1,
       "while a rename is open, Escape cancels the rename instead");
  END_SET("S-CORE-099 Escape in an item view")

  START_SET("S-CORE-091 a drop does not create icons itself")
  NSUInteger before = [collection.items count];
  owner.receivedCount = 0;
  NSString *error = nil;
  BOOL started = [collection dropPaths:@[ @"/tmp/elsewhere/new.txt" ]
                       ontoDestination:@"/tmp"
                             operation:NSDragOperationCopy
                               atPoint:[NSValue valueWithPoint:NSMakePoint(120, 45)]
                                 error:&error];
  PASS(started, "the drop starts a file operation");
  PASS([collection.items count] == before && [layout.items count] == before,
       "and no icon appears by itself");
  PASS(owner.receivedCount == 1 && [owner.receivedNames isEqual:@[ @"new.txt" ]] &&
           NSEqualPoints(owner.receivedPoint, NSMakePoint(120, 45)),
       "the place is remembered with the name for when the model reports it");
  PASS(![collection dropPaths:@[ @"/tmp/elsewhere/new.txt" ]
              ontoDestination:@"/tmp"
                    operation:NSDragOperationNone
                      atPoint:nil
                        error:&error] &&
           error != nil,
       "a refused drop is told why and starts nothing");
  END_SET("S-CORE-091 a drop does not create icons itself")

  START_SET("S-VIEW-035 a renamed icon keeps its place")
  [requests removeAllObjects];
  owner.receivedCount = 0;
  GWItem *moved = [items objectAtIndex:1];
  NSRect icon = [layout rectOfPart:GWItemPartIcon forItem:moved];
  [collection renamePath:moved.path toName:@"new.txt"];
  PASS([requests count] == 1, "the rename is made");
  PASS(owner.receivedCount == 1 && [owner.receivedNames isEqual:@[ @"new.txt" ]] &&
           NSEqualPoints(owner.receivedPoint, NSMakePoint(NSMidX(icon), NSMidY(icon))),
       "the new name is expected at the middle of the old icon");
  END_SET("S-VIEW-035 a renamed icon keeps its place")

  [pool drain];
  return 0;
}
