/* t_GWSFTPURL.m - an sftp:// link split into host, port and user.
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */
#import "GWSFTPURL.h"
#import "Testing.h"
#import <Foundation/Foundation.h>

int
main (void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  GWSFTPURL *u;

  u = [GWSFTPURL URLWithString: @"sftp://Android.local:2222"];
  PASS_EQUAL ([u host], @"Android.local", "host read");
  PASS ([u port] == 2222, "port read");
  PASS ([u user] == nil, "no user");
  PASS ([u path] == nil, "no path");

  u = [GWSFTPURL URLWithString: @"sftp://simon@mini.local/Users/simon"];
  PASS_EQUAL ([u host], @"mini.local", "host with user");
  PASS_EQUAL ([u user], @"simon", "user read");
  PASS ([u port] == 0, "no port means 0");
  PASS_EQUAL ([u path], @"/Users/simon", "path read");
  PASS_EQUAL ([u dialogText], @"sftp://simon@mini.local/Users/simon",
    "dialog text round trip");

  u = [GWSFTPURL URLWithString: @"  SFTP://box.local:22/  "];
  PASS_EQUAL ([u host], @"box.local", "scheme case and spaces ignored");
  PASS ([u path] == nil, "bare slash is no path");

  u = [GWSFTPURL URLWithString: @"sftp://me%40corp@h.local"];
  PASS_EQUAL ([u user], @"me@corp", "escaped user decoded");

  u = [GWSFTPURL URLWithString: @"sftp://u@[fe80::1]:2200"];
  PASS_EQUAL ([u host], @"fe80::1", "IPv6 host");
  PASS ([u port] == 2200, "IPv6 port");
  PASS_EQUAL ([u dialogText], @"sftp://u@[fe80::1]:2200", "IPv6 text");

  PASS ([GWSFTPURL URLWithString: @"sftp://u:secret@h.local"] == nil,
    "password in the link refused");
  PASS ([GWSFTPURL URLWithString: @"sftp://"] == nil, "no host");
  PASS ([GWSFTPURL URLWithString: @"sftp://:22"] == nil, "empty host");
  PASS ([GWSFTPURL URLWithString: @"sftp://h:0"] == nil, "port 0");
  PASS ([GWSFTPURL URLWithString: @"sftp://h:70000"] == nil, "port too big");
  PASS ([GWSFTPURL URLWithString: @"sftp://h:ab"] == nil, "port not a number");
  PASS ([GWSFTPURL URLWithString: @"ssh://h"] == nil, "other scheme");
  PASS ([GWSFTPURL URLWithString: nil] == nil, "nil string");

  [pool release];
  return 0;
}
