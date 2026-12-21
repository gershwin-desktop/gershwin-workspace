/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* While a dialog runs modally only the text commands stay enabled, and
 * only when the dialog's first responder can do them now (S-VIEW-364,
 * Q-B-0040). */

#import "../Platform/ApplicationTestSupport.h"
#import "GWModalEditMenu.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

int main(void)
{
  @autoreleasepool {
    /* A text view needs the application object. */
    if (!StartApplicationServer()) {
      printf("SKIP: no private X server\n");
      return 0;
    }
    START_SET("modal menu")
    NSTextView *text = [[[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 100, 20)] autorelease];
    [text setString:@"hello world"];
    [text setEditable:YES];
    [text setSelectedRange:NSMakeRange(0, 5)];

    PASS(GWModalMenuAllows(@selector(cut:), text), "Cut with a selection in an editable text");
    PASS(GWModalMenuAllows(@selector(copy:), text), "Copy with a selection");
    PASS(GWModalMenuAllows(@selector(paste:), text), "Paste into an editable text");
    PASS(GWModalMenuAllows(@selector(selectAll:), text), "Select All");

    [text setSelectedRange:NSMakeRange(3, 0)];
    PASS(!GWModalMenuAllows(@selector(cut:), text), "no Cut without a selection");
    PASS(!GWModalMenuAllows(@selector(copy:), text), "no Copy without a selection");
    PASS(GWModalMenuAllows(@selector(selectAll:), text), "Select All needs no selection first");

    [text setSelectedRange:NSMakeRange(0, 5)];
    [text setEditable:NO];
    PASS(GWModalMenuAllows(@selector(copy:), text), "a read-only text can be copied");
    PASS(!GWModalMenuAllows(@selector(cut:), text), "but not cut");
    PASS(!GWModalMenuAllows(@selector(paste:), text), "or pasted into");
    PASS(GWModalMenuAllows(@selector(selectAll:), text), "and its text selected");

    PASS(!GWModalMenuAllows(@selector(undo:), text), "no Undo with nothing to undo");
    PASS(!GWModalMenuAllows(@selector(redo:), text), "no Redo with nothing to redo");

    NSUndoManager *manager = [[[NSUndoManager alloc] init] autorelease];
    [manager registerUndoWithTarget:text selector:@selector(setString:) object:@"before"];
    PASS(GWModalMenuAllows(@selector(undo:), manager), "an undo manager with a step to undo");

    PASS(!GWModalMenuAllows(@selector(copy:), nil), "nothing in front: nothing to copy");
    PASS(!GWModalMenuAllows(@selector(copy:), [NSObject new]), "a responder that edits no text");
    PASS(!GWModalMenuAllows(@selector(newViewerWindow:), text), "a file command is never enabled");
    PASS(!GWModalMenuAllows(@selector(delete:), text),
         "nor a command that merely looks like editing");

    PASS(GWModalMenuIsEditAction(@selector(cut:)) && GWModalMenuIsEditAction(@selector(redo:)) &&
             !GWModalMenuIsEditAction(@selector(terminate:)),
         "the six editing actions are the whole list");
    END_SET("modal menu")
  }
  return 0;
}
