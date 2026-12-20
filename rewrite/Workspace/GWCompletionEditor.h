/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The field editor of a dialog's text field that offers a completion: the
 * rest of the likely text is drawn in grey after the caret, a short pause
 * after typing (Q-C-0008).  The typed text never holds it until Right
 * Arrow or Tab takes it over (Q-C-0006), and it is offered only while the
 * caret is at the end (Q-C-0007).  Shared by Go to Folder and Run. */

#import <AppKit/AppKit.h>

@interface GWCompletionEditor : NSTextView
/* The rest to show after the text; nil for none. */
@property (nonatomic, copy) NSString *suggestion;
/* Answers the rest of the typed text, or nil.  explicitTab is YES when
 * the user pressed Tab for it, which may justify a slower search. */
@property (nonatomic, copy) NSString * (^suggestionProvider)(NSString *typed, BOOL explicitTab);
/* Called on Escape. */
@property (nonatomic, copy) void (^cancelHandler)(void);
- (BOOL)caretAtEnd;
/* Drops a pending suggestion and the pause before it. */
- (void)stopSuggesting;
@end
