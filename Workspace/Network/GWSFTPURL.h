/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

#import <Foundation/Foundation.h>

/* An sftp:// link split into the parts the Connect to Server dialog shows.
 * Parsed by hand so an unescaped space or a bare host from a service
 * browser does not make it fail the way NSURL does. */
@interface GWSFTPURL : NSObject
{
  NSString *host;
  NSString *user;
  NSString *path;
  NSInteger port;
}

/* nil unless the string is sftp://[user@]host[:port][/path] with a host
 * and, when given, a port from 1 to 65535. A password in the string is
 * refused (nil): it must only be typed into Workspace's own dialog. */
+ (GWSFTPURL *)URLWithString:(NSString *)string;

- (NSString *)host;
- (NSString *)user;     /* nil when the link names none */
- (NSInteger)port;      /* 0 when the link names none */
- (NSString *)path;     /* nil when the link names none */

/* The link as the dialog's text field shows it, without a password. */
- (NSString *)dialogText;

@end
