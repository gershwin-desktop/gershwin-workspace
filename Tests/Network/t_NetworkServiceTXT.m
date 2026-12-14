/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* A discovered service announces its user and remote folder in its TXT
 * record; a value typed for the service takes their place. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "NetworkServiceItem.h"

int
main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSNetService *service = [[[NSNetService alloc] initWithDomain: @"local."
                                                            type: @"_sftp-ssh._tcp."
                                                            name: @"box"
                                                            port: 22] autorelease];
  NSDictionary *txt = [NSDictionary dictionaryWithObjectsAndKeys:
    [@"alice" dataUsingEncoding: NSUTF8StringEncoding], @"u",
    [@"/srv/share" dataUsingEncoding: NSUTF8StringEncoding], @"path",
    [NSData data], @"empty", nil];
  NetworkServiceItem *item;
  NetworkServiceItem *bare;

  [service setTXTRecordData: [NSNetService dataFromTXTRecordDictionary: txt]];
  item = [NetworkServiceItem itemWithNetService: service];
  bare = [[[NetworkServiceItem alloc] init] autorelease];

  PASS_EQUAL([item TXTRecordValueForKey: @"u"], @"alice", "the record's values are read");
  PASS([item TXTRecordValueForKey: @"empty"] == nil
       && [item TXTRecordValueForKey: @"missing"] == nil,
       "an empty or missing value is none");
  PASS([bare TXTRecordValueForKey: @"u"] == nil, "an item without a service has none");
  PASS_EQUAL([item username], @"alice", "the user comes from the record");
  PASS_EQUAL([item remotePath], @"/srv/share", "and so does the remote folder");

  [item setUsername: @"bob"];
  [item setRemotePath: @"/home/bob"];
  PASS_EQUAL([item username], @"bob", "a user typed for the service wins");
  PASS_EQUAL([item remotePath], @"/home/bob", "and so does a folder");

  [arp release];
  return 0;
}
