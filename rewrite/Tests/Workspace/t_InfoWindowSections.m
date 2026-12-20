/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The sections of an Info window and which of them are open (S-INSP-005,
 * Q-A-0085). */

#import "Testing.h"
#import <AppKit/AppKit.h>
#include <unistd.h>

extern NSString *const GWInfoWindowOpenSectionsKey;
extern NSArray *ShimSectionTitles(void);
extern BOOL ShimSectionIsOpen(NSUInteger index);

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  /* The memory of open sections is the user's preference: this test reads
   * and writes a private one. */
  NSString *root = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"gwinfosections%d", getpid()]];
  setenv("HOME", [root fileSystemRepresentation], 1);
  setenv("GNUSTEP_USER_DEFAULTS_DIR",
         [[root stringByAppendingPathComponent:@"Defaults"] fileSystemRepresentation], 1);
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  [defaults removeObjectForKey:GWInfoWindowOpenSectionsKey];
  NSArray *titles = ShimSectionTitles();

  START_SET("S-INSP-005 the sections in order")
  NSArray *expected = @[
    @"Comments", @"General", @"Name & Extension", @"Open with", @"Preview",
    @"Ownership & Permissions", @"Unix"
  ];
  PASS_EQUAL(titles, expected,
             "Comments, General, Name & Extension, Open with, Preview, "
             "Ownership & Permissions, Unix")
  END_SET("S-INSP-005 the sections in order")

  START_SET("S-INSP-005 Q-A-0085 the open sections are kept by English title")
  PASS_EQUAL(GWInfoWindowOpenSectionsKey, @"InfoWindowOpenSections", "the defaults key")
  NSUInteger general = [titles indexOfObject:@"General"];
  BOOL onlyGeneral = YES;
  for (NSUInteger i = 0; i < [titles count]; i++) {
    onlyGeneral = onlyGeneral && (ShimSectionIsOpen(i) == (i == general));
  }
  PASS(onlyGeneral, "the first time only General is open")
  [defaults setObject:@[ @"Comments", @"Unix" ] forKey:GWInfoWindowOpenSectionsKey];
  PASS(ShimSectionIsOpen([titles indexOfObject:@"Comments"]) &&
           ShimSectionIsOpen([titles indexOfObject:@"Unix"]) && !ShimSectionIsOpen(general),
       "a stored list of English titles decides, whatever the language shown")
  [defaults setObject:@[] forKey:GWInfoWindowOpenSectionsKey];
  PASS(!ShimSectionIsOpen(general),
       "an empty stored list means all closed, not the first-time default")
  [defaults removeObjectForKey:GWInfoWindowOpenSectionsKey];
  END_SET("S-INSP-005 Q-A-0085 the open sections are kept by English title")

  [[NSFileManager defaultManager] removeItemAtPath:root error:NULL];
  [pool release];
  return 0;
}
