/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The pure half of the services: URIs (RFC 8089, the freedesktop
 * FileManager1 interface) and the Distributed Objects names. */

#import "GWServices.h"

#import <AppKit/NSApplication.h> /* the modal run loop modes */

NSString *const GWFileManagerBusName = @"org.freedesktop.FileManager1";
NSString *const GWFileManagerObjectPath = @"/org/freedesktop/FileManager1";
NSString *const GWLauncherEntryInterface = @"com.canonical.Unity.LauncherEntry";

static int hexDigit(unsigned char c)
{
  if (c >= '0' && c <= '9') {
    return c - '0';
  }
  if (c >= 'a' && c <= 'f') {
    return c - 'a' + 10;
  }
  if (c >= 'A' && c <= 'F') {
    return c - 'A' + 10;
  }
  return -1;
}

/* Names need not be UTF-8, so the escapes become the exact bytes. */
static NSString *percentDecoded(NSString *text)
{
  NSData *raw = [text dataUsingEncoding:NSUTF8StringEncoding];
  const unsigned char *in = [raw bytes];
  NSUInteger length = [raw length], i;
  NSMutableData *out = [NSMutableData dataWithCapacity:length];
  NSString *decoded;

  for (i = 0; i < length; i++) {
    unsigned char c = in[i];
    if (c == '%' && i + 2 < length && hexDigit(in[i + 1]) >= 0 && hexDigit(in[i + 2]) >= 0) {
      c = (unsigned char)((hexDigit(in[i + 1]) * 16) + hexDigit(in[i + 2]));
      i += 2;
    }
    [out appendBytes:&c length:1];
  }
  decoded = [[NSString alloc] initWithData:out encoding:NSUTF8StringEncoding];
  if (decoded == nil) {
    decoded = [[NSString alloc] initWithData:out encoding:[NSString defaultCStringEncoding]];
  }
  /* A C encoding of UTF-8 or ASCII would drop the name; Latin-1 takes
   * every byte. */
  if (decoded == nil) {
    decoded = [[NSString alloc] initWithData:out encoding:NSISOLatin1StringEncoding];
  }
  return decoded;
}

NSString *GWPathFromFileURI(NSString *uri, NSString *hostName)
{
  NSString *rest;
  NSRange slash;
  NSString *host;

  if ([uri hasPrefix:@"/"]) {
    return [uri stringByStandardizingPath];
  }
  if ([[uri lowercaseString] hasPrefix:@"file://"]) {
    rest = [uri substringFromIndex:7];
    slash = [rest rangeOfString:@"/"];
    if (slash.location == NSNotFound) {
      return nil;
    }
    host = [rest substringToIndex:slash.location];
    if ([host length] > 0 && [host caseInsensitiveCompare:@"localhost"] != NSOrderedSame &&
        (hostName == nil || [host caseInsensitiveCompare:hostName] != NSOrderedSame)) {
      return nil; /* another machine's file */
    }
    rest = [rest substringFromIndex:slash.location];
  }
  else if ([[uri lowercaseString] hasPrefix:@"file:/"]) {
    rest = [uri substringFromIndex:5];
  }
  else {
    return nil;
  }
  rest = percentDecoded(rest);
  return [rest length] > 0 ? [rest stringByStandardizingPath] : nil;
}

NSArray *GWPathsFromServiceText(NSString *text, NSString *hostName)
{
  NSMutableArray *paths = [NSMutableArray array];
  NSCharacterSet *blanks = [NSCharacterSet whitespaceAndNewlineCharacterSet];

  for (NSString *line in
       [text componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]]) {
    NSString *entry = [line stringByTrimmingCharactersInSet:blanks];
    if ([entry hasPrefix:@"~"]) {
      entry = [entry stringByExpandingTildeInPath];
    }
    NSString *path = GWPathFromFileURI(entry, hostName);
    if (path != nil && ![paths containsObject:path]) {
      [paths addObject:path];
    }
  }
  return paths;
}

NSDictionary *GWItemsByParent(NSArray *paths)
{
  NSMutableDictionary *groups = [NSMutableDictionary dictionary];

  for (NSString *path in paths) {
    NSString *parent = [path stringByDeletingLastPathComponent];
    NSMutableArray *items = [groups objectForKey:parent];
    if (items == nil) {
      items = [NSMutableArray array];
      [groups setObject:items forKey:parent];
    }
    [items addObject:path];
  }
  return groups;
}

@implementation GWServices

+ (NSConnection *)vendObject:(id)object name:(NSString *)name
{
  NSConnection *connection = [[NSConnection alloc] init];

  [connection setRootObject:object];
  if (![connection registerName:name]) {
    [connection invalidate];
    return nil;
  }
  /* Served while a modal panel runs, or a caller would wait for it. */
  [connection addRunLoop:[NSRunLoop currentRunLoop]];
  [connection addRequestMode:NSModalPanelRunLoopMode];
  [connection addRequestMode:NSEventTrackingRunLoopMode];
  return connection;
}

+ (NSConnection *)vendTestObject:(id)object name:(NSString *)name arguments:(NSArray *)arguments
{
  if (![arguments containsObject:@"-d"]) {
    return nil;
  }
  return [self vendObject:object name:name];
}

@end
