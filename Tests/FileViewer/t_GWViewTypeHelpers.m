/*
 * t_GWViewTypeHelpers.m - view type names, as folders keep them.
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "Testing.h"

#include "../../Workspace/FileViewer/GWViewTypeHelpers.m"

int
main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSObject *o = [[NSObject new] autorelease];

  PASS([o GWViewTypeFromName: [o GWViewTypeName: GWViewTypeList]] == GWViewTypeList
       && [o GWViewTypeFromName: [o GWViewTypeName: GWViewTypeIcon]] == GWViewTypeIcon
       && [o GWViewTypeFromName: [o GWViewTypeName: GWViewTypeBrowser]] == GWViewTypeBrowser,
       "the names of the view types read back as the same types");
  PASS([o GWViewTypeFromName: @"Gallery"] == 0, "an unknown name is no view type");

#if HAVE_ITEMFLOW
  PASS([o GWViewTypeFromName: @"ItemFlow"] == GWViewTypeItemFlow,
       "a folder kept in Item Flow opens in Item Flow");
#else
  PASS([o GWViewTypeName: GWViewTypeItemFlow] == nil,
       "a build without Item Flow has no name for it, so nothing offers it");
  PASS([o GWViewTypeFromName: @"ItemFlow"] == GWViewTypeList,
       "a folder kept in Item Flow opens as the list Item Flow has under its carousel");
#endif

  RELEASE(arp);
  return 0;
}
