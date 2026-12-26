/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Every message and question of the application and its extensions is the
 * toolkit's alert (NSAlert), the one Help > Workspace Help shows, so they
 * all look and answer alike and the theme can show one as a sheet of the
 * window it belongs to.  Inline, as the extensions link nothing of the
 * application and the unit tests include no source for it. */

#import "GWLocalization.h"
#import <AppKit/AppKit.h>

/* Whether the alert can hold a question: it has room for one to three
 * buttons and no checkbox, so the conflict question (S-OPS-101) has a
 * panel of its own. */
static inline BOOL GWAlertHolds(NSUInteger buttonCount, NSUInteger checkboxCount)
{
  return buttonCount > 0 && buttonCount <= 3 && checkboxCount == 0;
}

/* The button Escape presses: cancelIndex when it names one, else the last. */
static inline NSUInteger GWAlertCancelIndex(NSUInteger buttonCount, NSInteger cancelIndex)
{
  if (cancelIndex >= 0 && (NSUInteger)cancelIndex < buttonCount) {
    return (NSUInteger)cancelIndex;
  }
  return buttonCount > 0 ? buttonCount - 1 : 0;
}

/* The index of the button pressed for what -[NSAlert runModal] returned.
 * A session ended by anything but a button counts as the cancel choice,
 * never as the default. */
static inline NSUInteger GWAlertIndexForReturn(NSInteger code, NSUInteger buttonCount,
                                               NSInteger cancelIndex)
{
  NSInteger index = code - NSAlertFirstButtonReturn;
  if (index >= 0 && (NSUInteger)index < buttonCount) {
    return (NSUInteger)index;
  }
  return GWAlertCancelIndex(buttonCount, cancelIndex);
}

/* Runs an alert with a bold message, the information below it and up to
 * three buttons (the toolkit's alert holds no more), the first the default
 * on Return and the one at cancelIndex on Escape, whatever it is called
 * (the last when cancelIndex is negative).  picture is shown beside the
 * text, the application's icon when nil.  Answers the index of the button
 * pressed. */
static inline NSUInteger GWRunAlertWithPicture(NSString *message, NSString *information,
                                               NSArray *buttons, NSInteger cancelIndex,
                                               NSImage *picture)
{
  NSAlert *alert = [[NSAlert alloc] init];
  NSUInteger count = [buttons count];
  NSUInteger cancel = GWAlertCancelIndex(count, cancelIndex);
  [alert setMessageText:message ?: @""];
  [alert setInformativeText:information ?: @""];
  /* The alert would otherwise wear the caution sign for every message. */
  [alert setIcon:picture ?: [NSApp applicationIconImage]];
  for (NSUInteger i = 0; i < count; i++) {
    NSButton *button = [alert addButtonWithTitle:[buttons objectAtIndex:i]];
    /* The toolkit gives Escape only to a button titled Cancel. */
    if (i == cancel && i > 0) {
      [button setKeyEquivalent:@"\e"];
      [button setKeyEquivalentModifierMask:0];
    }
  }
  return GWAlertIndexForReturn([alert runModal], count, cancelIndex);
}

static inline NSUInteger GWRunAlert(NSString *message, NSString *information, NSArray *buttons,
                                    NSInteger cancelIndex)
{
  return GWRunAlertWithPicture(message, information, buttons, cancelIndex, nil);
}

/* A message with one OK button. */
static inline void GWShowAlert(NSString *message, NSString *information)
{
  GWRunAlert(message, information, @[ GWLocalized(@"OK", @"button") ], 0);
}
