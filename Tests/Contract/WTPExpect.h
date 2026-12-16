/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* WTPExpect.h - assertions for known bugs of the old application.
 *
 * A contract test states the correct behaviour, never the buggy one, so the
 * rewrite cannot inherit a bug by passing its tests.  Where the old
 * application is known to get it wrong, the test uses WTP_PASS_FIXED: against
 * the old app (WTP_APP=old, set by Tools/ab/run) a failure is reported as an
 * expected failure ("Dashed hope"); against any other app it is a hard
 * failure.  Each use names the quirk card and the bug in its message. */

#import <Foundation/Foundation.h>
#import "Testing.h"

static inline BOOL WTPTargetIsOldApp(void)
{
  NSString *app = [[[NSProcessInfo processInfo] environment] objectForKey:@"WTP_APP"];
  return [app isEqualToString:@"old"];
}

#define WTP_PASS_FIXED(expression, card, format, ...)                                            \
  do {                                                                                           \
    BOOL _wtpSavedHopeful = testHopeful;                                                         \
    if (WTPTargetIsOldApp()) {                                                                   \
      testHopeful = YES;                                                                         \
    }                                                                                            \
    PASS((expression), "%s [old-app bug] " format, card, ##__VA_ARGS__);                        \
    testHopeful = _wtpSavedHopeful;                                                              \
  } while (0)
