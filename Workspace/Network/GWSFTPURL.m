/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

#import "GWSFTPURL.h"

@implementation GWSFTPURL

+ (GWSFTPURL *)URLWithString:(NSString *)string
{
  NSString *prefix = @"sftp://";
  NSString *rest;
  NSString *authority;
  NSString *hostPort;
  NSString *thePath = nil;
  NSString *theUser = nil;
  NSString *theHost;
  NSInteger thePort = 0;
  NSRange r;
  GWSFTPURL *result;

  string = [string stringByTrimmingCharactersInSet:
    [NSCharacterSet whitespaceAndNewlineCharacterSet]];
  if ([string length] <= [prefix length]
    || [string compare: prefix
               options: NSCaseInsensitiveSearch
                 range: NSMakeRange (0, [prefix length])] != NSOrderedSame)
    {
      return nil;
    }
  rest = [string substringFromIndex: [prefix length]];

  r = [rest rangeOfString: @"/"];
  if (r.location != NSNotFound)
    {
      authority = [rest substringToIndex: r.location];
      thePath = [rest substringFromIndex: r.location];
      if ([thePath length] <= 1)
        {
          thePath = nil;
        }
    }
  else
    {
      authority = rest;
    }

  /* The last @ splits user from host: a user may contain one. */
  r = [authority rangeOfString: @"@" options: NSBackwardsSearch];
  if (r.location != NSNotFound)
    {
      NSString *userInfo = [authority substringToIndex: r.location];

      if ([userInfo rangeOfString: @":"].location != NSNotFound)
        {
          return nil;
        }
      if ([userInfo length] > 0)
        {
          theUser = [userInfo stringByReplacingPercentEscapesUsingEncoding:
            NSUTF8StringEncoding];
          if (theUser == nil)
            {
              theUser = userInfo;
            }
        }
      hostPort = [authority substringFromIndex: NSMaxRange (r)];
    }
  else
    {
      hostPort = authority;
    }

  if ([hostPort hasPrefix: @"["])
    {
      r = [hostPort rangeOfString: @"]"];
      if (r.location == NSNotFound || r.location < 2)
        {
          return nil;
        }
      theHost = [hostPort substringWithRange:
        NSMakeRange (1, r.location - 1)];
      hostPort = [hostPort substringFromIndex: NSMaxRange (r)];
      if ([hostPort length] > 0 && [hostPort hasPrefix: @":"] == NO)
        {
          return nil;
        }
    }
  else
    {
      r = [hostPort rangeOfString: @":"];
      if (r.location == NSNotFound)
        {
          theHost = hostPort;
          hostPort = @"";
        }
      else
        {
          theHost = [hostPort substringToIndex: r.location];
          hostPort = [hostPort substringFromIndex: r.location];
        }
    }
  if ([theHost length] == 0)
    {
      return nil;
    }

  if ([hostPort length] > 0)
    {
      NSString *digits = [hostPort substringFromIndex: 1];
      NSScanner *scanner = [NSScanner scannerWithString: digits];
      NSInteger value = 0;

      if ([digits length] > 0)
        {
          if ([scanner scanInteger: &value] == NO || [scanner isAtEnd] == NO
            || value < 1 || value > 65535)
            {
              return nil;
            }
          thePort = value;
        }
    }

  result = [[[GWSFTPURL alloc] init] autorelease];
  result->host = [theHost copy];
  result->user = [theUser copy];
  result->path = [thePath copy];
  result->port = thePort;
  return result;
}

- (void)dealloc
{
  [host release];
  [user release];
  [path release];
  [super dealloc];
}

- (NSString *)host
{
  return host;
}

- (NSString *)user
{
  return user;
}

- (NSInteger)port
{
  return port;
}

- (NSString *)path
{
  return path;
}

- (NSString *)dialogText
{
  NSMutableString *text = [NSMutableString stringWithString: @"sftp://"];
  BOOL v6 = [host rangeOfString: @":"].location != NSNotFound;

  if (user != nil)
    {
      [text appendFormat: @"%@@", user];
    }
  [text appendString: v6 ? [NSString stringWithFormat: @"[%@]", host] : host];
  if (port > 0)
    {
      [text appendFormat: @":%ld", (long)port];
    }
  if (path != nil)
    {
      [text appendString: path];
    }
  return text;
}

@end
