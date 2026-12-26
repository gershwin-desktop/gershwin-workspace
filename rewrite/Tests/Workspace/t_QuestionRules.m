/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* S-OPS-004 to S-OPS-009, S-OPS-113: the questions and alerts of the
 * application are the toolkit's alert panel, the one Help > Workspace Help
 * shows; only a question the alert cannot hold (more than three buttons, a
 * checkbox) is a panel of its own.  The alert's answer becomes the index
 * of the button pressed, and anything else that ends it counts as the
 * cancel choice, never as the default. */

#import "GWAlert.h"
#import "Testing.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("S-OPS-009 which questions are alert panels")
  PASS(GWAlertHolds(1, 0), "an alert with one OK button");
  PASS(GWAlertHolds(2, 0), "a question with two buttons");
  PASS(GWAlertHolds(3, 0), "a question with three buttons");
  PASS(!GWAlertHolds(4, 0), "not one with four buttons");
  PASS(!GWAlertHolds(5, 1), "not the conflict question (S-OPS-101)");
  PASS(!GWAlertHolds(2, 1), "not one with a checkbox");
  PASS(!GWAlertHolds(0, 0), "not one without buttons");
  END_SET("S-OPS-009 which questions are alert panels")

  START_SET("S-OPS-009 the answer of an alert panel")
  PASS(GWAlertIndexForReturn(NSAlertFirstButtonReturn, 3, 1) == 0,
       "the first button is the default, index 0");
  PASS(GWAlertIndexForReturn(NSAlertSecondButtonReturn, 3, 1) == 1, "the second, 1");
  PASS(GWAlertIndexForReturn(NSAlertThirdButtonReturn, 3, 1) == 2, "the third, 2");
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
