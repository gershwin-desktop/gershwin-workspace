/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* An SFTP mount sends a password, so it must know whom it sends it to: a
 * server seen before has to show the same host key, and only the
 * algorithms ssh itself deems safe are offered. */

#import <Foundation/Foundation.h>

#import "Testing.h"

#import "SFTPMount.h"
#import "NetworkServiceItem.h"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSString *config = [SFTPMount sshConfiguration];
  NSString *lower = [config lowercaseString];

  PASS([config rangeOfString:@"StrictHostKeyChecking accept-new"].location != NSNotFound,
       "a new server's key is remembered, and a changed one refused");
  PASS([lower rangeOfString:@"stricthostkeychecking no"].location == NSNotFound,
       "host keys are checked");
  PASS([lower rangeOfString:@"userknownhostsfile /dev/null"].location == NSNotFound,
       "the keys seen are kept");
  PASS([lower rangeOfString:@"ciphers"].location == NSNotFound &&
         [lower rangeOfString:@"kexalgorithms"].location == NSNotFound &&
         [lower rangeOfString:@"macs"].location == NSNotFound &&
         [lower rangeOfString:@"hostkeyalgorithms"].location == NSNotFound,
       "no algorithms are added to the ones ssh offers");
  PASS([lower rangeOfString:@"preferredauthentications"].location != NSNotFound,
       "password and keyboard-interactive logins still work");

  /* A service with no host fails before anything is written or started,
   * and the one-shot mounter goes away cleanly afterwards. */
  {
    SFTPMount *mounter = [[SFTPMount alloc] init];
    SFTPMountResult *result;

    result = [mounter mountService: AUTORELEASE([[NetworkServiceItem alloc] init])
                          username: @"user"
                          password: @"secret"
                         mountPath: @"/nonexistent/mount"];
    PASS([result success] == NO
         && [[result errorMessage] isEqual: @"No hostname available"],
         "a service without a host is refused");
    [mounter release];
  }

  [arp release];
  return 0;
}
