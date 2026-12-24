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

#include "GWQuestionRules.m"
#import "Testing.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("S-OPS-009 which questions are alert panels")
  PASS(GWQuestionFitsAlert(1, 0), "an alert with one OK button");
  PASS(GWQuestionFitsAlert(2, 0), "a question with two buttons");
  PASS(GWQuestionFitsAlert(3, 0), "a question with three buttons");
  PASS(!GWQuestionFitsAlert(4, 0), "not one with four buttons");
  PASS(!GWQuestionFitsAlert(5, 1), "not the conflict question (S-OPS-101)");
  PASS(!GWQuestionFitsAlert(2, 1), "not one with a checkbox");
  PASS(!GWQuestionFitsAlert(0, 0), "not one without buttons");
  END_SET("S-OPS-009 which questions are alert panels")

  START_SET("S-OPS-009 the answer of an alert panel")
  PASS(GWQuestionIndexForAlertReturn(NSAlertFirstButtonReturn, 3, 1) == 0,
       "the first button is the default, index 0");
  PASS(GWQuestionIndexForAlertReturn(NSAlertSecondButtonReturn, 3, 1) == 1, "the second, 1");
  PASS(GWQuestionIndexForAlertReturn(NSAlertThirdButtonReturn, 3, 1) == 2, "the third, 2");
  PASS(GWQuestionIndexForAlertReturn(NSAlertThirdButtonReturn, 2, 1) == 1,
       "a button the question does not have is the cancel choice");
  PASS(GWQuestionIndexForAlertReturn(NSModalResponseAbort, 3, 1) == 1,
       "a session ended otherwise is the cancel choice");
  PASS(GWQuestionIndexForAlertReturn(NSModalResponseAbort, 3, -1) == 2,
       "the last button when the question names none");
  PASS(GWQuestionIndexForAlertReturn(NSAlertErrorReturn, 1, 0) == 0,
       "an alert with one button answers OK whatever ended it");
  END_SET("S-OPS-009 the answer of an alert panel")

  START_SET("S-OPS-009 the key that cancels")
  PASS(GWQuestionCancelIndex(3, 1) == 1, "the button the question names");
  PASS(GWQuestionCancelIndex(3, -1) == 2, "else the last one");
  PASS(GWQuestionCancelIndex(2, 5) == 1, "a name out of range is the last one");
  END_SET("S-OPS-009 the key that cancels")

  [pool drain];
  return 0;
}
