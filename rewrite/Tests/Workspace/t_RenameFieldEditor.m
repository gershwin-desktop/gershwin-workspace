/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The name field of a rename and the window's field editor (S-CORE-078).
 * The field editor names the field it edits for without keeping it, so a
 * name field that goes must never be left named by it: the next rename asks
 * the editor's delegate and would ask a freed object.  The controller is
 * driven through the stand-in layout of Support/ItemCollectionStubs.m, its
 * view put into a window. */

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

#import <objc/runtime.h>

static GWItemCollectionController *Driven;

/* The items' view: takes the keyboard and hands keys to the collection. */
@interface ItemsView : NSView
@end
@implementation ItemsView
- (BOOL)acceptsFirstResponder
{
  return YES;
}
- (void)keyDown:(NSEvent *)event
{
  if (![Driven handleKeyDown:event]) {
    [super keyDown:event];
  }
}
@end

/* A view that drops the selection as it gives up the keyboard, the way a
 * search that is left does. */
@interface DroppingView : NSView
@end
@implementation DroppingView
- (BOOL)acceptsFirstResponder
{
  return YES;
}
- (BOOL)resignFirstResponder
{
  [Driven selectItems:@[]];
  return YES;
}
@end

/* A window that may keep the keyboard from the field editor, so the name
 * field has it itself. */
@interface KeepingWindow : NSWindow
@property (nonatomic) BOOL keepsFromEditors;
@end
@implementation KeepingWindow
- (BOOL)makeFirstResponder:(NSResponder *)responder
{
  if (_keepsFromEditors && [responder isKindOfClass:[NSText class]]) {
    return NO;
  }
  return [super makeFirstResponder:responder];
}
@end

/* Tells when the object it is tied to is freed. */
static BOOL FieldFreed;
@interface FreeMark : NSObject
@end
@implementation FreeMark
- (void)dealloc
{
  FieldFreed = YES;
  [super dealloc];
}
@end

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  /* The name field needs the application, and so a display: a private one. */
  BOOL haveApplication = StartApplicationServer();
  NSString *folder = @"/tmp/gw-rename-field-editor-never-created";
  RecordingOwner *owner = [[[RecordingOwner alloc] init] autorelease];
  NSArray *items = MakeItems(folder, @[ @"a.txt", @"b.txt", @"c.txt" ]);
  GWFakeLayout *layout = nil;
  GWItemCollectionController *collection = Collection(items, &layout, owner);
  KeepingWindow *window = nil;
  ItemsView *view = nil;
  DroppingView *dropping = nil;
  Driven = collection;
  if (haveApplication) {
    window = [[[KeepingWindow alloc] initWithContentRect:NSMakeRect(0, 0, 1000, 200)
                                               styleMask:NSTitledWindowMask
                                                 backing:NSBackingStoreBuffered
                                                   defer:NO] autorelease];
    view = [[[ItemsView alloc] initWithFrame:NSMakeRect(0, 0, 1000, 100)] autorelease];
    dropping = [[[DroppingView alloc] initWithFrame:NSMakeRect(0, 100, 1000, 100)] autorelease];
    layout.view = view;
    [[window contentView] addSubview:view];
    [[window contentView] addSubview:dropping];
  }

  START_SET("S-CORE-078 the field editor names no name field that is gone")
  if (!haveApplication) {
    SKIP("no Xvfb could start")
  }
  [window makeFirstResponder:view];
  [collection selectItems:@[ [items objectAtIndex:1] ]];
  [collection beginRenameOfItem:[items objectAtIndex:1]];
  NSText *editor = [window fieldEditor:NO forObject:nil];
  PASS([collection isRenaming] && [window firstResponder] == editor &&
           [editor delegate] == (id)EditorOf(layout),
       "the field editor edits for the name field and has the keyboard");
  [collection selectItems:@[ [items objectAtIndex:2] ]];
  PASS(![collection isRenaming] && EditorOf(layout) == nil && [editor delegate] == nil,
       "a rename that ends gives the field editor back");

  /* The keyboard is not with the field editor when the name field goes. */
  window.keepsFromEditors = YES;
  [collection beginRenameOfItem:[items objectAtIndex:2]];
  PASS([collection isRenaming] && [window firstResponder] != editor &&
           [editor delegate] == (id)EditorOf(layout),
       "the field editor edits for a name field that has the keyboard itself");
  [collection selectItems:@[ [items objectAtIndex:1] ]];
  PASS(![collection isRenaming] && EditorOf(layout) == nil, "the rename ends with the selection");
  PASS([editor delegate] == nil, "and the field editor no longer names its field");
  window.keepsFromEditors = NO;
  [collection beginRenameOfItem:[items objectAtIndex:1]];
  PASS([collection isRenaming] && [editor delegate] == (id)EditorOf(layout) &&
           [window firstResponder] == editor,
       "the next rename starts");
  [collection endRename:NO];

  /* The view the name field sits in leaves the window with it. */
  window.keepsFromEditors = YES;
  [collection beginRenameOfItem:[items objectAtIndex:1]];
  [view retain];
  [view removeFromSuperview];
  PASS([editor delegate] == nil,
       "a name field taken out of the window with its view gives the field editor back");
  [[window contentView] addSubview:view];
  [view release];
  [collection endRename:NO];
  window.keepsFromEditors = NO;
  END_SET("S-CORE-078 the field editor names no name field that is gone")

  START_SET("S-CORE-052 a rename ended while its field takes the keyboard")
  if (!haveApplication) {
    SKIP("no Xvfb could start")
  }
  NSText *editor = [window fieldEditor:YES forObject:nil];
  [window makeFirstResponder:dropping];
  [collection selectItems:@[ [items objectAtIndex:1] ]];
  [collection beginRenameOfItem:[items objectAtIndex:1]];
  PASS(![collection isRenaming] && EditorOf(layout) == nil,
       "the selection dropped by what gave up the keyboard ends the rename");
  PASS([editor delegate] == nil, "the field editor names no field");
  PASS([window firstResponder] == view, "and the items have the keyboard, not the field that went");
  [collection selectItems:@[ [items objectAtIndex:1] ]];
  [collection beginRenameOfItem:[items objectAtIndex:1]];
  PASS([collection isRenaming] && [editor delegate] == (id)EditorOf(layout),
       "the next rename starts");
  [collection endRename:NO];
  END_SET("S-CORE-052 a rename ended while its field takes the keyboard")

  START_SET("S-CORE-078 the name field outlives the event that ends its editing")
  if (!haveApplication) {
    SKIP("no Xvfb could start")
  }
  /* The rename starts in one event and Return ends it in another: nothing
   * of the first still holds the field.  A freed field shows by what was
   * tied to it going, or under the test runner by its class, which the
   * runner changes instead of freeing. */
  NSAutoreleasePool *first = [NSAutoreleasePool new];
  [window makeFirstResponder:view];
  [collection selectItems:@[ [items objectAtIndex:1] ]];
  [collection beginRenameOfItem:[items objectAtIndex:1]];
  NSTextField *field = EditorOf(layout);
  Class fieldClass = object_getClass(field);
  objc_setAssociatedObject(field, &FieldFreed, [[[FreeMark alloc] init] autorelease],
                           OBJC_ASSOCIATION_RETAIN);
  [first release];
  FieldFreed = NO;
  NSAutoreleasePool *second = [NSAutoreleasePool new];
  [[window firstResponder] keyDown:KeyEvent(@"\r")];
  PASS(![collection isRenaming], "Return ends the rename");
  PASS(!FieldFreed && object_getClass(field) == fieldClass,
       "the field, which reported the end from its own method, is still there");
  [second release];
  END_SET("S-CORE-078 the name field outlives the event that ends its editing")

  [pool release];
  return 0;
}
