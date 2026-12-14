/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "CloudFakeRclone.h"

NSString *const CloudFakeRcloneLink = @"http://127.0.0.1:53682/auth?state=Tq3x";

NSString *CloudFakeRclone(NSString *folder, NSDictionary *settings)
{
  NSString *path = [folder stringByAppendingPathComponent:@"rclone"];
  NSData *json = [NSJSONSerialization dataWithJSONObject:settings options:0 error:NULL];
  /* rclone writes base64 without padding. */
  NSString *encoded =
      [[json base64EncodedStringWithOptions:0] stringByReplacingOccurrencesOfString:@"="
                                                                         withString:@""];
  NSString *script = [NSString
      stringWithFormat:@"#!/bin/sh\n"
                       @"echo \"$@\" > '%@/args'\n"
                       @"echo '2026/12/14 20:59:17 NOTICE: Please go to the following link: %@' "
                       @">&2\n"
                       @"echo '2026/12/14 20:59:17 NOTICE: Log in and authorize rclone for "
                       @"access' >&2\n"
                       @"if [ -f '%@/hang' ]; then exec sleep 30; fi\n"
                       @"if [ -f '%@/fail' ]; then\n"
                       @"  echo '2026/12/14 20:59:20 Failed to authorize: access denied' >&2\n"
                       @"  exit 1\n"
                       @"fi\n"
                       @"echo 'Paste the following into your remote machine --->'\n"
                       @"echo '%@'\n"
                       @"echo '<---End paste'\n",
                       folder, CloudFakeRcloneLink, folder, folder, encoded];

  [script writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:NULL];
  [[NSFileManager defaultManager]
      setAttributes:[NSDictionary dictionaryWithObject:[NSNumber numberWithShort:0755]
                                                forKey:NSFilePosixPermissions]
       ofItemAtPath:path
              error:NULL];
  return path;
}
