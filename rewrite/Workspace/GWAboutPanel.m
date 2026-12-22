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
  /* The theme titles the panel by the process, which differs from the
   * product's name while both applications are installed (S-DESK-047). */
  NSString *name = [[[NSBundle mainBundle] infoDictionary] objectForKey:@"ApplicationName"];
  Class infoPanel = NSClassFromString(@"GSInfoPanel");
  for (NSWindow *window in [NSApp windows]) {
    if ([window isKindOfClass:infoPanel] && [name length] > 0) {
      [window setTitle:[NSString stringWithFormat:@"About %@", name]];
    }
  }
}

@end
