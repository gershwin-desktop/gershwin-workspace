/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The operations the item views let a target choose from when their icons
 * are dragged (S-CORE-084): move, copy and link, inside the application
 * and outside it. */

#import "../Platform/ApplicationTestSupport.h"
#import "GWIconLayout.h"
#import "GWListLayout.h"
#import "IconLayoutStubs.h"
#import "Testing.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  START_SET("S-CORE-084 a drag permits move, copy and link")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  /* Generic is what the toolkit leaves of the offer while Command is held;
   * without it a Command drag is refused. */
  NSDragOperation all =
      NSDragOperationMove | NSDragOperationCopy | NSDragOperationLink | NSDragOperationGeneric;
  GWIconLayout *icons =
      [[[GWIconLayout alloc] initWithFrame:NSMakeRect(0, 0, 400, 400)] autorelease];
  GWListLayout *list =
      [[[GWListLayout alloc] initWithFrame:NSMakeRect(0, 0, 400, 400)] autorelease];
  PASS([icons draggingSourceOperationMaskForLocal:YES] == all &&
           [icons draggingSourceOperationMaskForLocal:NO] == all,
       "the icon view offers all three, in the application and outside");
  PASS([list draggingSourceOperationMaskForLocal:YES] == all &&
           [list draggingSourceOperationMaskForLocal:NO] == all,
       "the list view offers all three, in the application and outside");
  END_SET("S-CORE-084 a drag permits move, copy and link")
  [pool drain];
  return 0;
}
