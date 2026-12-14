/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* Services that share a display name are shown in the Network folder as
 * name, name-2, name-3, with the protocol suffix kept at the end. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "NetworkServiceItem.h"

int
main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  START_SET("unique network names")
    {
      NSArray *names;

      names = NetworkUniqueDisplayNames([NSArray array]);
      PASS([names count] == 0, "no services give no names");

      names = NetworkUniqueDisplayNames([NSArray arrayWithObjects: @"a", @"b", nil]);
      PASS([names isEqual: ([NSArray arrayWithObjects: @"a", @"b", nil])],
           "distinct names stay as they are");

      names = NetworkUniqueDisplayNames(
        [NSArray arrayWithObjects: @"host (smb)", @"host (smb)", @"host (smb)", nil]);
      PASS([names isEqual: ([NSArray arrayWithObjects: @"host (smb)", @"host-2 (smb)",
                                                       @"host-3 (smb)", nil])],
           "the count goes before a protocol suffix");

      names = NetworkUniqueDisplayNames(
        [NSArray arrayWithObjects: @"box (sftp)", @"box (sftp)", @"box (afp)", @"box (afp)",
                                   nil]);
      PASS([names isEqual: ([NSArray arrayWithObjects: @"box (sftp)", @"box-2 (sftp)",
                                                       @"box (afp)", @"box-2 (afp)", nil])],
           "each name is counted on its own");

      names = NetworkUniqueDisplayNames(
        [NSArray arrayWithObjects: @"Printer (Office)", @"Printer (Office)", nil]);
      PASS([names isEqual: ([NSArray arrayWithObjects: @"Printer (Office)",
                                                       @"Printer (Office)-2", nil])],
           "other parentheses are part of the name");
    }
  END_SET("unique network names")

  [arp release];
  return 0;
}
