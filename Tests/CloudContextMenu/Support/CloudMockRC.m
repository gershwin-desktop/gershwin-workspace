/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "CloudMockRC.h"

#include <arpa/inet.h>
#include <netinet/in.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>

@implementation CloudMockRC

- (instancetype)initWithUser:(NSString *)user password:(NSString *)password
{
  self = [super init];
  if (self != nil) {
    struct sockaddr_in addr;
    socklen_t length = sizeof(addr);
    NSString *pair = [NSString stringWithFormat:@"%@:%@", user, password];
    int on = 1;

    _lock = [NSLock new];
    _replies = [NSMutableDictionary new];
    _calls = [NSMutableArray new];
    _expectedAuthorization =
        [[@"Basic " stringByAppendingString:[[pair dataUsingEncoding:NSUTF8StringEncoding]
                                                base64EncodedStringWithOptions:0]] retain];

    _listener = socket(AF_INET, SOCK_STREAM, 0);
    setsockopt(_listener, SOL_SOCKET, SO_REUSEADDR, &on, sizeof(on));
    memset(&addr, 0, sizeof(addr));
    addr.sin_family = AF_INET;
    addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    addr.sin_port = 0;
    if (bind(_listener, (struct sockaddr *)&addr, sizeof(addr)) != 0 ||
        listen(_listener, 16) != 0 ||
        getsockname(_listener, (struct sockaddr *)&addr, &length) != 0) {
      [self release];
      return nil;
    }
    _port = ntohs(addr.sin_port);
    _running = YES;
    [NSThread detachNewThreadSelector:@selector(serve) toTarget:self withObject:nil];
  }
  return self;
}

- (void)dealloc
{
  [_lock release];
  [_replies release];
  [_calls release];
  [_expectedAuthorization release];
  [super dealloc];
}

- (NSURL *)url
{
  return [NSURL URLWithString:[NSString stringWithFormat:@"http://127.0.0.1:%u/", _port]];
}

- (void)replyTo:(NSString *)path status:(int)status json:(id)json
{
  NSDictionary *reply = [NSDictionary
      dictionaryWithObjectsAndKeys:[NSNumber numberWithInt:status], @"status", json, @"json", nil];

  [_lock lock];
  [_replies setObject:[NSMutableArray arrayWithObject:reply] forKey:path];
  [_lock unlock];
}

- (void)replyTo:(NSString *)path withSequence:(NSArray *)jsonReplies
{
  NSMutableArray *replies = [NSMutableArray array];
  NSEnumerator *e = [jsonReplies objectEnumerator];
  id json;

  while ((json = [e nextObject]) != nil) {
    [replies addObject:[NSDictionary dictionaryWithObjectsAndKeys:[NSNumber numberWithInt:200],
                                                                  @"status", json, @"json", nil]];
  }
  [_lock lock];
  [_replies setObject:replies forKey:path];
  [_lock unlock];
}

- (NSArray *)calls
{
  NSArray *calls;

  [_lock lock];
  calls = [[_calls copy] autorelease];
  [_lock unlock];
  return calls;
}

- (NSArray *)callsTo:(NSString *)path
{
  NSMutableArray *matching = [NSMutableArray array];
  NSEnumerator *e = [[self calls] objectEnumerator];
  NSDictionary *call;

  while ((call = [e nextObject]) != nil) {
    if ([[call objectForKey:@"path"] isEqual:path]) {
      [matching addObject:call];
    }
  }
  return matching;
}

- (void)forgetCalls
{
  [_lock lock];
  [_calls removeAllObjects];
  [_lock unlock];
}

- (void)stop
{
  _stopping = YES;
  shutdown(_listener, SHUT_RDWR);
  close(_listener);
  while (_running) {
    [NSThread sleepForTimeInterval:0.01];
  }
}

/* Reads one request: headers up to the blank line, then Content-Length
 * bytes of body. */
static NSData *ReadRequest(int fd, NSString **head)
{
  NSMutableData *data = [NSMutableData data];
  char buffer[4096];
  NSUInteger headerEnd = NSNotFound;
  NSUInteger bodyLength = 0;

  for (;;) {
    ssize_t n;

    if (headerEnd != NSNotFound && [data length] >= headerEnd + bodyLength) {
      break;
    }
    n = read(fd, buffer, sizeof(buffer));
    if (n <= 0) {
      return nil;
    }
    [data appendBytes:buffer length:n];
    if (headerEnd == NSNotFound) {
      NSRange end = [[[[NSString alloc] initWithData:data encoding:NSISOLatin1StringEncoding]
          autorelease] rangeOfString:@"\r\n\r\n"];

      if (end.location != NSNotFound) {
        NSString *headers =
            [[[NSString alloc] initWithData:[data subdataWithRange:NSMakeRange(0, end.location)]
                                   encoding:NSISOLatin1StringEncoding] autorelease];
        NSEnumerator *lines = [[headers componentsSeparatedByString:@"\r\n"] objectEnumerator];
        NSString *line;

        headerEnd = NSMaxRange(end);
        *head = headers;
        while ((line = [lines nextObject]) != nil) {
          if ([[line lowercaseString] hasPrefix:@"content-length:"]) {
            bodyLength = [[line substringFromIndex:15] intValue];
          }
        }
      }
    }
  }
  return [data subdataWithRange:NSMakeRange(headerEnd, bodyLength)];
}

static void WriteReply(int fd, int status, NSData *body)
{
  NSString *head = [NSString
      stringWithFormat:@"HTTP/1.1 %d %s\r\nContent-Type: application/json\r\n"
                       @"Content-Length: %lu\r\nConnection: close\r\n\r\n",
                       status, status == 200 ? "OK" : "Error", (unsigned long)[body length]];
  NSMutableData *reply =
      [NSMutableData dataWithData:[head dataUsingEncoding:NSASCIIStringEncoding]];

  [reply appendData:body];
  write(fd, [reply bytes], [reply length]);
}

- (void)answer:(int)fd
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *head = nil;
  NSData *body = ReadRequest(fd, &head);
  NSArray *lines = [head componentsSeparatedByString:@"\r\n"];
  NSArray *requestLine = [[lines objectAtIndex:0] componentsSeparatedByString:@" "];
  NSString *path = [[requestLine objectAtIndex:1] substringFromIndex:1];
  BOOL authorized = NO;
  NSEnumerator *e = [lines objectEnumerator];
  NSString *line;
  id params = nil;
  NSMutableArray *replies;
  NSDictionary *reply = nil;

  while ((line = [e nextObject]) != nil) {
    if ([[line lowercaseString] hasPrefix:@"authorization:"]) {
      authorized = [[[line substringFromIndex:14]
          stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]]
          isEqual:_expectedAuthorization];
    }
  }
  if ([body length] > 0) {
    params = [NSJSONSerialization JSONObjectWithData:body options:0 error:NULL];
  }

  [_lock lock];
  [_calls
      addObject:[NSDictionary
                    dictionaryWithObjectsAndKeys:path, @"path",
                                                 params != nil ? params : [NSDictionary dictionary],
                                                 @"params", [NSNumber numberWithBool:authorized],
                                                 @"authorized", nil]];
  replies = [_replies objectForKey:path];
  if ([replies count] > 0) {
    reply = [[[replies objectAtIndex:0] retain] autorelease];
    if ([replies count] > 1) {
      [replies removeObjectAtIndex:0];
    }
  }
  [_lock unlock];

  if (!authorized) {
    WriteReply(fd, 401, [@"Unauthorized" dataUsingEncoding:NSASCIIStringEncoding]);
  }
  else if (reply == nil) {
    WriteReply(fd, 404,
               [NSJSONSerialization
                   dataWithJSONObject:[NSDictionary
                                          dictionaryWithObjectsAndKeys:@"couldn't find method",
                                                                       @"error", path, @"path", nil]
                              options:0
                                error:NULL]);
  }
  else {
    WriteReply(fd, [[reply objectForKey:@"status"] intValue],
               [NSJSONSerialization dataWithJSONObject:[reply objectForKey:@"json"]
                                               options:0
                                                 error:NULL]);
  }
  close(fd);
  [pool release];
}

- (void)serve
{
  while (!_stopping) {
    int fd = accept(_listener, NULL, NULL);

    if (fd < 0) {
      continue;
    }
    [self answer:fd];
  }
  _running = NO;
}

@end
