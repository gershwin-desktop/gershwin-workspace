/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The four spellings of a server in the Add Storage dialog all split into
 * host, port and folder (Q-A-0011). */

#import "CloudRCClient.h"
#import "Testing.h"
#import <Foundation/Foundation.h>

static NSDictionary *Params(NSString *server)
{
  NSString *type = nil;

  return CloudRCRemoteParameters(CloudStorageSMB, server, @"u", @"pw", &type);
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("Q-A-0011 server string accepts host, host:port/folder, URL and UNC forms")
  NSDictionary *plain = Params(@"files.example");
  PASS_EQUAL([plain objectForKey:@"host"], @"files.example", "a bare host is the host");
  PASS([plain objectForKey:@"port"] == nil && [plain objectForKey:CloudRCFolderKey] == nil,
       "and has no port or folder");
  NSDictionary *full = Params(@"files.example:4455/team/docs");
  PASS_EQUAL([full objectForKey:@"host"], @"files.example", "host:port/folder splits the host");
  PASS_EQUAL([full objectForKey:@"port"], @"4455", "the port");
  PASS_EQUAL([full objectForKey:CloudRCFolderKey], @"team/docs", "and the folder");
  NSDictionary *url = Params(@"smb://files.example:4455/team/");
  PASS_EQUAL([url objectForKey:@"host"], @"files.example", "a URL gives the host");
  PASS_EQUAL([url objectForKey:@"port"], @"4455", "the port");
  PASS_EQUAL([url objectForKey:CloudRCFolderKey], @"team",
             "and the folder without a trailing slash");
  NSDictionary *unc = Params(@"\\\\files.example\\team\\docs");
  PASS_EQUAL([unc objectForKey:@"host"], @"files.example", "a UNC path gives the host");
  PASS([unc objectForKey:@"port"] == nil, "no port");
  PASS_EQUAL([unc objectForKey:CloudRCFolderKey], @"team/docs",
             "and the folder with backslashes made slashes");
  END_SET("Q-A-0011 server string accepts host, host:port/folder, URL and UNC forms")

  [pool release];
  return 0;
}
