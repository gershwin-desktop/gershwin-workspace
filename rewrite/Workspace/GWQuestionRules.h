/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* How a question of GWOperationsQuestion maps onto the toolkit's alert
 * panel, the one Help > Workspace Help shows, as plain functions so the
 * unit tests can include this file. */

#import <AppKit/AppKit.h>

/* Whether the alert panel can hold a question: it has room for one to three
 * buttons and no checkbox, so the conflict question (S-OPS-101) has a
 * panel of its own. */
BOOL GWQuestionFitsAlert(NSUInteger buttonCount, NSUInteger checkboxCount);

/* The button Escape presses: cancelIndex when it names one, else the last. */
NSUInteger GWQuestionCancelIndex(NSUInteger buttonCount, NSInteger cancelIndex);

/* The index of the button pressed for what -[NSAlert runModal] returned.
 * A session ended by anything but a button of the question counts as the
 * cancel choice, never as the default. */
NSUInteger GWQuestionIndexForAlertReturn(NSInteger code, NSUInteger buttonCount,
                                         NSInteger cancelIndex);
