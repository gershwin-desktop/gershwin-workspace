/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_GWWindowBirthRequest - the rect a folder window grows from is taken
 * once, by the window of the open that set it, and never by a later one. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "GWWindowBirthRequest.h"

int
main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  GWWindowBirthRequest request = {GWWindowBirthEmpty, {{0, 0}, {0, 0}}};
  NSRect taken = NSZeroRect;

  PASS(GWWindowBirthTake(&request, &taken) == NO, "nothing armed: nothing to take");

  GWWindowBirthArm(&request, NSZeroRect);
  PASS(request.state == GWWindowBirthEmpty, "no icon found arms nothing");

  GWWindowBirthArm(&request, NSMakeRect(10, 20, 48, 48));
  PASS(request.state == GWWindowBirthArmed, "an icon rect arms the request");

  GWWindowBirthArm(&request, NSMakeRect(30, 40, 32, 32));
  PASS(GWWindowBirthTake(&request, &taken) && NSEqualRects(taken, NSMakeRect(30, 40, 32, 32)),
       "the newer icon wins");
  PASS(GWWindowBirthTake(&request, &taken) == NO, "a taken rect is not taken twice");

  GWWindowBirthArm(&request, NSMakeRect(5, 6, 200, 0));
  PASS(GWWindowBirthTake(&request, &taken) && NSEqualRects(taken, NSMakeRect(5, 6, 200, 16)),
       "a flat list row is grown to the smallest side the window manager draws from");

  GWWindowBirthArm(&request, NSMakeRect(1, 2, 48, 48));
  GWWindowBirthDrop(&request);
  PASS(request.state == GWWindowBirthEmpty && GWWindowBirthTake(&request, &taken) == NO,
       "an open whose window already existed drops its rect");

  [pool release];
  return 0;
}
