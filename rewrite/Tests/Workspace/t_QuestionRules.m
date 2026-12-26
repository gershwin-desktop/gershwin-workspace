/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* S-OPS-004 to S-OPS-009, S-OPS-113: the questions and alerts of the
 * application are the toolkit's alert panel, the one Help > Workspace Help
 * shows.  The alert's answer becomes the index of the button pressed, the
 * fourth and later ones included, and anything else that ends it counts as
 * the cancel choice, never as the default. */

#import "GWAlert.h"
#import "Testing.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("S-OPS-009 the answer of an alert panel")
  PASS(GWAlertIndexForReturn(NSAlertFirstButtonReturn, 3, 1) == 0,
       "the first button is the default, index 0");
  PASS(GWAlertIndexForReturn(NSAlertSecondButtonReturn, 3, 1) == 1, "the second, 1");
  PASS(GWAlertIndexForReturn(NSAlertThirdButtonReturn, 3, 1) == 2, "the third, 2");
  PASS(GWAlertIndexForReturn(NSAlertThirdButtonReturn + 2, 5, 4) == 4,
       "the fifth of the conflict question (S-OPS-101), 4");
  PASS(GWAlertIndexForReturn(NSAlertThirdButtonReturn, 2, 1) == 1,
       "a button the question does not have is the cancel choice");
  PASS(GWAlertIndexForReturn(NSModalResponseAbort, 3, 1) == 1,
       "a session ended otherwise is the cancel choice");
  PASS(GWAlertIndexForReturn(NSModalResponseAbort, 3, -1) == 2,
       "the last button when the question names none");
  PASS(GWAlertIndexForReturn(NSAlertErrorReturn, 1, 0) == 0,
       "an alert with one button answers OK whatever ended it");
  END_SET("S-OPS-009 the answer of an alert panel")

  START_SET("S-OPS-009 the key that cancels")
  PASS(GWAlertCancelIndex(3, 1) == 1, "the button the question names");
  PASS(GWAlertCancelIndex(3, -1) == 2, "else the last one");
  PASS(GWAlertCancelIndex(2, 5) == 1, "a name out of range is the last one");
  END_SET("S-OPS-009 the key that cancels")

  [pool drain];
  return 0;
}
