/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWAboutPanel.h"

@implementation GWAboutPanel

+ (void)show
{
  /* Every line comes from the bundle: the build stamps ApplicationRelease
   * with the date and NSBuildVersion with the commit, so nothing here can
   * go stale.  The toolkit builds the panel once and reuses it. */
  [NSApp orderFrontStandardInfoPanel:nil];
}

@end
