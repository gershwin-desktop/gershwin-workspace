/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Option on a Go item or a sidebar place goes to the same place of the
 * other domain (S-VIEW-363, Q-B-0038, Q-B-0245). */

#import "GWPlaceCounterpart.h"
#import "Testing.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  START_SET("place counterparts")
  NSFileManager *files = [NSFileManager defaultManager];
  NSString *root = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString
                                         stringWithFormat:@"t_PlaceCounterpart-%d", (int)getpid()]];
  NSString *home = [root stringByAppendingPathComponent:@"home"];
  NSString *userApps = [home stringByAppendingPathComponent:@"Applications"];
  NSString *systemApps = [root stringByAppendingPathComponent:@"System/Applications"];
  [files createDirectoryAtPath:home withIntermediateDirectories:YES attributes:nil error:NULL];

  /* The pure mapping. */
  PASS([GWPlaceCounterpart(home, home, userApps, systemApps) isEqual:@"/"], "Home goes to Computer")
  PASS([GWPlaceCounterpart(@"/", home, userApps, systemApps) isEqual:home], "Computer goes to Home")
  PASS([GWPlaceCounterpart(systemApps, home, userApps, systemApps) isEqual:userApps],
       "the system Applications folder goes to the user one")
  PASS([GWPlaceCounterpart(userApps, home, userApps, systemApps) isEqual:systemApps],
       "the user Applications folder goes to the system one")
  PASS([GWPlaceCounterpart([home stringByAppendingString:@"/"], home, userApps, systemApps)
           isEqual:@"/"],
       "a trailing slash does not matter")
  PASS(GWPlaceCounterpart([home stringByAppendingPathComponent:@"Documents"], home, userApps,
                          systemApps) == nil,
       "a place with no counterpart has none")
  PASS(GWPlaceCounterpart(nil, home, userApps, systemApps) == nil, "no place, no counterpart")
  PASS(GWPlaceCounterpart(@"/", @"/", userApps, systemApps) == nil,
       "a home folder that is the root pairs with nothing")

  /* What opens. */
  PASS([GWPlaceAfterOption(home, NO, home, userApps, systemApps) isEqual:home],
       "without Option the place itself opens")
  PASS([GWPlaceAfterOption(home, YES, home, userApps, systemApps) isEqual:@"/"],
       "with Option Home opens Computer")
  PASS([GWPlaceAfterOption(systemApps, YES, home, userApps, systemApps) isEqual:systemApps],
       "with Option the system Applications folder stays when the user one is missing")
  [files createDirectoryAtPath:userApps withIntermediateDirectories:YES attributes:nil error:NULL];
  PASS([GWPlaceAfterOption(userApps, YES, home, userApps, systemApps) isEqual:userApps],
       "with Option the user Applications folder stays when the system one is missing")
  [files createDirectoryAtPath:systemApps
      withIntermediateDirectories:YES
                       attributes:nil
                            error:NULL];
  PASS([GWPlaceAfterOption(systemApps, YES, home, userApps, systemApps) isEqual:userApps],
       "with Option the system Applications folder opens the user one")
  PASS([GWPlaceAfterOption(userApps, YES, home, userApps, systemApps) isEqual:systemApps],
       "with Option the user Applications folder opens the system one")
  PASS([GWPlaceAfterOption(userApps, NO, home, userApps, systemApps) isEqual:userApps],
       "without Option the user Applications folder opens itself")
  PASS([GWPlaceAfterOption([home stringByAppendingPathComponent:@"Documents"], YES, home, userApps,
                           systemApps) isEqual:[home stringByAppendingPathComponent:@"Documents"]],
       "with Option a place with no counterpart opens itself")

  /* The real domains: the pair is symmetric. */
  NSString *user = GWUserApplicationsPath();
  NSString *system = GWSystemApplicationsPath();
  PASS(user != nil && system != nil && ![user isEqual:system], "the two domains name two folders")
  PASS([GWPlaceCounterpartOfPath(system) isEqual:user] &&
           [GWPlaceCounterpartOfPath(user) isEqual:system],
       "the real Applications folders are counterparts of each other")
  PASS([GWPlaceCounterpartOfPath(NSHomeDirectory()) isEqual:@"/"] &&
           [GWPlaceCounterpartOfPath(@"/") isEqual:NSHomeDirectory()],
       "the real Home and Computer are counterparts of each other")

  [files removeItemAtPath:root error:NULL];
  END_SET("place counterparts")
  [pool release];
  return 0;
}
