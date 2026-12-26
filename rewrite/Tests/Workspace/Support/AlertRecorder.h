/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Stands in for the screen while a test raises the application's messages:
 * every -[NSAlert runModal] is recorded and answered at once, and every
 * other window put on screen is recorded and kept off it, so a test can
 * tell that a message is the toolkit's alert and not a window of its own
 * (Operations.md, S-OPS-009).  Builds with and without ARC. */

#import <AppKit/AppKit.h>
#include <objc/runtime.h>

/* message, information, buttons (titles), keys (key equivalents), caution
 * (whether it wears the system's caution sign), accessory (the view, or
 * NSNull), suppression (the suppression checkbox's title, empty when it is
 * not shown) and suppressed (its state as shown). */
static NSMutableArray *RecordedAlerts;
/* Class names of the windows other than alerts that were ordered in. */
static NSMutableArray *RecordedWindows;
/* What the next alerts answer. */
static NSInteger RecordedAnswer = NSAlertFirstButtonReturn;
/* Called with the alert before it answers, as the user would change its
 * checkbox or accessory view; none when NULL. */
static void (*RecordedAnswerHook)(NSAlert *alert);

static NSInteger RecordRunModal(id self, SEL _cmd)
{
  NSMutableArray *titles = [NSMutableArray array];
  NSMutableArray *keys = [NSMutableArray array];
  for (NSButton *button in [self buttons]) {
    [titles addObject:[button title]];
    [keys addObject:[button keyEquivalent]];
  }
  BOOL suppression = [self showsSuppressionButton];
  [RecordedAlerts addObject:@{
    @"message" : [self messageText] ?: @"",
    @"information" : [self informativeText] ?: @"",
    @"buttons" : titles,
    @"keys" : keys,
    @"caution" : @([self icon] != nil && [self icon] == [NSImage imageNamed:@"NSCaution"]),
    @"accessory" : [self accessoryView] ?: (id)[NSNull null],
    @"suppression" : suppression ? [[self suppressionButton] title] : @"",
    @"suppressed" : @(suppression && [[self suppressionButton] state] == NSOnState)
  }];
  if (RecordedAnswerHook != NULL) {
    RecordedAnswerHook(self);
  }
  return RecordedAnswer;
}

static void RecordOrderWindow(id self, SEL _cmd, NSWindowOrderingMode place, NSInteger other)
{
  if (place != NSWindowOut) {
    [RecordedWindows addObject:NSStringFromClass([self class])];
  }
}

static void RecordAlerts(void)
{
  RecordedAlerts = [[NSMutableArray alloc] init];
  RecordedWindows = [[NSMutableArray alloc] init];
  method_setImplementation(class_getInstanceMethod([NSAlert class], @selector(runModal)),
                           (IMP)RecordRunModal);
  method_setImplementation(class_getInstanceMethod([NSWindow class], @selector(orderWindow:
                                                                                relativeTo:)),
                           (IMP)RecordOrderWindow);
}
