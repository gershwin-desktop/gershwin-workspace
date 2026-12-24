/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWQuestionRules.h"

/* The alert panel lays out a default, an alternate and an other button. */
static const NSUInteger AlertButtons = 3;

BOOL GWQuestionFitsAlert(NSUInteger buttonCount, NSUInteger checkboxCount)
{
  return buttonCount > 0 && buttonCount <= AlertButtons && checkboxCount == 0;
}

NSUInteger GWQuestionCancelIndex(NSUInteger buttonCount, NSInteger cancelIndex)
{
  if (cancelIndex >= 0 && (NSUInteger)cancelIndex < buttonCount) {
    return (NSUInteger)cancelIndex;
  }
  return buttonCount > 0 ? buttonCount - 1 : 0;
}

NSUInteger GWQuestionIndexForAlertReturn(NSInteger code, NSUInteger buttonCount,
                                         NSInteger cancelIndex)
{
  NSInteger index = code - NSAlertFirstButtonReturn;
  if (index >= 0 && (NSUInteger)index < buttonCount) {
    return (NSUInteger)index;
  }
  return GWQuestionCancelIndex(buttonCount, cancelIndex);
}
