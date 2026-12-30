/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* S-SRCH-001, S-SRCH-002: the toolbar's search field hands every change to
 * the window, which turns it into a search; Escape in the field and its
 * cancel button empty it, which leaves the search.  GNUstep's own cancel
 * button sees no click while the field editor is up, so the field answers
 * a press on it itself.  The window's side is covered by
 * Contract/Viewers/t_SearchField.m. */

#import "../Platform/ApplicationTestSupport.h"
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

@interface GWToolbar (Testing)
- (BOOL)control:(NSControl *)control
               textView:(NSTextView *)textView
    doCommandBySelector:(SEL)command;
@end

@interface FieldOwner : NSObject <GWToolbarValidator>
@property (nonatomic) NSUInteger cancels;
@property (nonatomic, copy) NSString *text;
@end

@implementation FieldOwner
- (BOOL)validateToolbarAction:(SEL)action
{
  return YES;
}
- (void)searchFieldChanged:(NSString *)text
{
  self.text = text;
}
- (void)searchFieldCancelled
{
  _cancels++;
}
/* The window shows its folder in these views. */
- (void)viewAsIcons:(id)sender
{
}
- (void)viewAsList:(id)sender
{
}
@end

static NSEvent *MouseAt(NSSearchField *field, NSPoint local, NSEventType type)
{
  return [NSEvent mouseEventWithType:type
                            location:[field convertPoint:local toView:nil]
                       modifierFlags:0
                           timestamp:0
                        windowNumber:[[field window] windowNumber]
                             context:nil
                         eventNumber:0
                          clickCount:1
                            pressure:1];
}

/* A press and, queued for the tracking the press may start, its release. */
static void ClickAt(NSSearchField *field, NSPoint local)
{
  [NSApp postEvent:MouseAt(field, local, NSLeftMouseUp) atStart:NO];
  [field mouseDown:MouseAt(field, local, NSLeftMouseDown)];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  if (!StartApplicationServer()) {
    printf("SKIP: no private X server\n");
    return 0;
  }
  GWToolbar *toolbar = [[GWToolbar alloc] init];
  FieldOwner *owner = [[FieldOwner alloc] init];
  toolbar.validator = owner;
  /* As the window shows it: the field of the item in the toolbar. */
  if ([toolbar searchField] == nil) {
    [[toolbar toolbar] insertItemWithItemIdentifier:@"GWToolbarSearchItem" atIndex:0];
  }
  NSSearchField *field = (NSSearchField *)[toolbar searchField];
  NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 300, 60)
                                                 styleMask:NSBorderlessWindowMask
                                                   backing:NSBackingStoreBuffered
                                                     defer:NO];
  [field setFrameOrigin:NSMakePoint(10, 20)];
  [[window contentView] addSubview:field];
  NSRect cancel = [[field cell] cancelButtonRectForBounds:[field bounds]];
  NSPoint onCancel = NSMakePoint(NSMidX(cancel), NSMidY(cancel));
  NSPoint inWindow = [[window contentView] convertPoint:onCancel fromView:field];

  START_SET("S-SRCH-002 Escape in the search field")
  PASS([field isKindOfClass:[NSSearchField class]] && [field delegate] == (id)toolbar,
       "the toolbar hears the field's commands");
  NSTextView *editor = (NSTextView *)[window fieldEditor:YES forObject:field];
  PASS([toolbar control:field textView:editor doCommandBySelector:@selector(cancelOperation:)] &&
           owner.cancels == 1,
       "Escape (cancelOperation:) empties the field");
  PASS([toolbar control:field textView:editor doCommandBySelector:@selector(complete:)] &&
           owner.cancels == 2,
       "Escape as GNUstep binds it (complete:) does the same");
  PASS(![toolbar control:field textView:editor doCommandBySelector:@selector(insertNewline:)] &&
           owner.cancels == 2,
       "other commands go to the field as usual");
  END_SET("S-SRCH-002 Escape in the search field")

  START_SET("S-SRCH-002 the cancel button of the search field")
  owner.cancels = 0;
  [field setStringValue:@"alpha"];
  [window makeFirstResponder:field];
  PASS([field currentEditor] != nil, "the field is being edited");
  PASS([[window contentView] hitTest:inWindow] == field,
       "a press on the cancel button reaches the field, not the editor over it");
  ClickAt(field, onCancel);
  PASS(owner.cancels == 1, "a press on the cancel button empties the field");
  ClickAt(field, NSMakePoint(NSMidX([field bounds]), NSMidY(cancel)));
  PASS(owner.cancels == 1, "a press on the text does not");
  [window makeFirstResponder:nil];
  [field setStringValue:@""];
  PASS([[window contentView] hitTest:inWindow] == field && owner.cancels == 1,
       "an empty field shows no cancel button to press");
  END_SET("S-SRCH-002 the cancel button of the search field")

  START_SET("S-SRCH-001 every change goes to the window")
  [field setStringValue:@"beta"];
  [NSApp sendAction:[field action] to:[field target] from:field];
  PASS([owner.text isEqual:@"beta"], "the window hears the text of the field (%s)",
       [owner.text UTF8String]);
  END_SET("S-SRCH-001 every change goes to the window")

  START_SET("S-VIEW-436 validating tells a control only what is new")
  /* Every control of the toolbar, shown and drawn once. */
  NSMutableArray *controls = [NSMutableArray array];
  CGFloat x = 0;
  for (NSToolbarItem *item in [[toolbar toolbar] items]) {
    NSView *view = [item view];
    if ([view isKindOfClass:[NSButton class]] || [view isKindOfClass:[NSSegmentedControl class]]) {
      [view setFrameOrigin:NSMakePoint(x, 0)];
      x += NSWidth([view frame]);
      [[window contentView] addSubview:view];
      [controls addObject:view];
    }
  }
  [toolbar validateItems];
  [toolbar selectViewAction:@selector(viewAsIcons:)];
  [window orderFront:nil];
  [window display];
  NSUInteger dirty = 0;
  for (NSView *view in controls) {
    dirty += [view needsDisplay] ? 1 : 0;
  }
  PASS([controls count] >= 3 && dirty == 0, "%lu controls are drawn",
       (unsigned long)[controls count]);
  [toolbar validateItems];
  [toolbar selectViewAction:@selector(viewAsIcons:)];
  dirty = 0;
  for (NSView *view in controls) {
    dirty += [view needsDisplay] ? 1 : 0;
  }
  PASS(dirty == 0, "validated again with nothing changed, none is drawn again (%lu)",
       (unsigned long)dirty);
  [toolbar selectViewAction:@selector(viewAsList:)];
  dirty = 0;
  for (NSView *view in controls) {
    dirty += [view needsDisplay] ? 1 : 0;
  }
  PASS(dirty == 1, "another view shows in the one control that names it (%lu)",
       (unsigned long)dirty);
  END_SET("S-VIEW-436 validating tells a control only what is new")

  [window close];
  [pool release];
  return 0;
}
