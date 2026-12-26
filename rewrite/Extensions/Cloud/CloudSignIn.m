/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import <GWCoreServices/GWTaskLaunch.h>

#import "CloudSignIn.h"

NSString *const CloudSignInErrorDomain = @"CloudSignInErrorDomain";

static NSError *CloudSignInError(NSInteger code, NSString *message)
{
  NSDictionary *info = [NSDictionary dictionaryWithObject:message forKey:NSLocalizedDescriptionKey];
  return [NSError errorWithDomain:CloudSignInErrorDomain code:code userInfo:info];
}

/* rclone exchanges settings as JSON in base64 without padding. */
static NSString *CloudSignInEncode(NSDictionary *settings)
{
  NSData *json =
      [NSJSONSerialization dataWithJSONObject:settings != nil ? settings : [NSDictionary dictionary]
                                      options:0
                                        error:NULL];

  return [[json base64EncodedStringWithOptions:0] stringByReplacingOccurrencesOfString:@"="
                                                                            withString:@""];
}

static NSDictionary *CloudSignInDecode(NSString *encoded)
{
  NSMutableString *padded = [NSMutableString stringWithString:encoded];
  NSData *json;
  id settings;

  while ([padded length] % 4 != 0) {
    [padded appendString:@"="];
  }
  json = [[[NSData alloc] initWithBase64EncodedString:padded options:0] autorelease];
  settings = json != nil ? [NSJSONSerialization JSONObjectWithData:json options:0 error:NULL] : nil;
  return [settings isKindOfClass:[NSDictionary class]] ? settings : nil;
}

/* "2026/12/14 20:59:20 ERROR : reason" -> "reason". */
static NSString *CloudSignInMessage(NSString *line)
{
  NSCharacterSet *capitals = [NSCharacterSet uppercaseLetterCharacterSet];
  NSRange colon;
  NSString *level;

  if ([line length] > 20 && [line characterAtIndex:4] == '/' && [line characterAtIndex:13] == ':') {
    line = [line substringFromIndex:20];
  }
  colon = [line rangeOfString:@": "];
  if (colon.location != NSNotFound) {
    level = [[line substringToIndex:colon.location]
        stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    if ([level length] > 0 && [[level stringByTrimmingCharactersInSet:capitals] length] == 0) {
      line = [line substringFromIndex:NSMaxRange(colon)];
    }
  }
  return line;
}

/* The settings between rclone's "--->" and "<---End paste" lines. */
static NSDictionary *CloudSignInResult(NSString *output)
{
  NSRange start = [output rangeOfString:@"--->"];
  NSRange end = [output rangeOfString:@"<---End paste"];

  if (start.location == NSNotFound || end.location == NSNotFound ||
      end.location < NSMaxRange(start)) {
    return nil;
  }
  return CloudSignInDecode(
      [[output substringWithRange:NSMakeRange(NSMaxRange(start), end.location - NSMaxRange(start))]
          stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]]);
}

/* The first web address in a line of rclone's log. */
static NSURL *CloudSignInLink(NSString *line)
{
  NSRange start = [line rangeOfString:@"http://"];
  NSString *rest;
  NSRange end;

  if (start.location == NSNotFound) {
    start = [line rangeOfString:@"https://"];
  }
  if (start.location == NSNotFound) {
    return nil;
  }
  rest = [line substringFromIndex:start.location];
  end = [rest rangeOfCharacterFromSet:[NSCharacterSet whitespaceCharacterSet]];
  if (end.location != NSNotFound) {
    rest = [rest substringToIndex:end.location];
  }
  return [NSURL URLWithString:rest];
}

@implementation CloudSignIn

- (instancetype)initWithRclone:(NSString *)rclone
{
  self = [super init];
  if (self != nil) {
    _rclone = [rclone copy];
    _lock = [NSLock new];
  }
  return self;
}

- (void)dealloc
{
  [_rclone release];
  [_task release];
  [_lock release];
  [super dealloc];
}

- (NSDictionary *)settingsForBackend:(NSString *)backend
                              preset:(NSDictionary *)preset
                          linkTarget:(id)target
                            selector:(SEL)selector
                               error:(NSError **)error
{
  NSTask *task = [[NSTask new] autorelease];
  NSPipe *output = [NSPipe pipe];
  NSPipe *log = [NSPipe pipe];
  NSFileHandle *logHandle = [log fileHandleForReading];
  NSMutableString *pending = [NSMutableString string];
  NSString *lastLine = nil;
  NSURL *link = nil;
  NSData *chunk;
  NSString *printed;
  NSDictionary *settings;
  BOOL cancelled;

  /* With settings given, even none, rclone prints all it got rather than
   * the token alone: pCloud, for one, also names the server of the
   * account. */
  [task setLaunchPath:_rclone];
  [task setArguments:[NSArray arrayWithObjects:@"authorize", backend, CloudSignInEncode(preset),
                                               @"--auth-no-open-browser", nil]];
  [task setStandardInput:[NSFileHandle fileHandleWithNullDevice]];
  [task setStandardOutput:output];
  [task setStandardError:log];

  [_lock lock];
  cancelled = _cancelled;
  if (!cancelled) {
    NSString *reason = nil;
    /* This runs on a worker thread that may end first (S-OPS-708). */
    if (!GWLaunchTask(task, &reason)) {
      [_lock unlock];
      if (error != NULL) {
        *error = CloudSignInError(CloudSignInFailed, reason);
      }
      return nil;
    }
    ASSIGN(_task, task);
  }
  [_lock unlock];
  if (cancelled) {
    if (error != NULL) {
      *error = CloudSignInError(CloudSignInCancelled, @"The sign-in was stopped.");
    }
    return nil;
  }

  while ([(chunk = [logHandle availableData]) length] > 0) {
    NSString *text = [[[NSString alloc] initWithData:chunk
                                            encoding:NSUTF8StringEncoding] autorelease];
    NSRange newline;

    [pending appendString:text != nil ? text : @""];
    while ((newline = [pending rangeOfString:@"\n"]).location != NSNotFound) {
      NSString *line = [pending substringToIndex:newline.location];

      [pending deleteCharactersInRange:NSMakeRange(0, NSMaxRange(newline))];
      if ([line length] == 0) {
        continue;
      }
      lastLine = line;
      if (link == nil && (link = CloudSignInLink(line)) != nil) {
        [target performSelector:selector withObject:link];
      }
    }
  }
  printed = [[[NSString alloc] initWithData:[[output fileHandleForReading] readDataToEndOfFile]
                                   encoding:NSUTF8StringEncoding] autorelease];
  [task waitUntilExit];

  [_lock lock];
  cancelled = _cancelled;
  DESTROY(_task);
  [_lock unlock];

  if (cancelled) {
    if (error != NULL) {
      *error = CloudSignInError(CloudSignInCancelled, @"The sign-in was stopped.");
    }
    return nil;
  }
  if ([task terminationStatus] != 0) {
    if (error != NULL) {
      *error = CloudSignInError(CloudSignInFailed, lastLine != nil ? CloudSignInMessage(lastLine)
                                                                   : @"rclone could not sign in.");
    }
    return nil;
  }
  settings = CloudSignInResult(printed);
  if (settings == nil && error != NULL) {
    *error = CloudSignInError(CloudSignInFailed, @"rclone gave no result of the sign-in.");
  }
  return settings;
}

- (void)cancel
{
  [_lock lock];
  _cancelled = YES;
  if ([_task isRunning]) {
    [_task terminate];
  }
  [_lock unlock];
}

@end
