/* t_FSNSpringFlash.m - the flash before a folder springs open inverts the
 * look the target rests in, restores it on every visible step, and starts
 * from the target's look anew after each.
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */
#import <Foundation/Foundation.h>
#import "FSNSpringLoader.h"
#import "Testing.h"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  FSNSpringFlash flash = FSNSpringFlashIdle;

  PASS(FSNSpringFlashAdvance(&flash, NO, YES) == NO, "a lit target goes plain on a hidden step");
  PASS(flash == FSNSpringFlashFromLit, "and the flash remembers it rests lit");
  PASS(FSNSpringFlashAdvance(&flash, NO, NO) == NO,
       "the look it rests in holds while it flashes, whatever it shows");
  PASS(FSNSpringFlashAdvance(&flash, YES, NO) == YES, "a visible step restores the lit look");
  PASS(flash == FSNSpringFlashIdle, "and ends the flash");

  PASS(FSNSpringFlashAdvance(&flash, NO, NO) == YES, "a plain target lights up on a hidden step");
  PASS(flash == FSNSpringFlashFromPlain, "and the flash remembers it rests plain");
  PASS(FSNSpringFlashAdvance(&flash, YES, YES) == NO, "a visible step restores the plain look");
  PASS(flash == FSNSpringFlashIdle, "and ends the flash");

  [arp release];
  return 0;
}
