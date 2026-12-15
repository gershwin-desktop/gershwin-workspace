/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_CloudSignIn.m - storages such as Google Drive are signed in to in the
 * web browser: "rclone authorize" names the page to open and then prints
 * the settings the sign-in produced.  The sign-in hands on the page, reads
 * the settings, passes on why it failed, and can be stopped.  rclone is a
 * shell script here. */

#import "CloudFakeRclone.h"
#import "CloudSignIn.h"
#import "Testing.h"
#import <Foundation/Foundation.h>

@interface Recorder : NSObject {
@public
  NSMutableArray *links;
  NSDictionary *settings;
  NSError *error;
  BOOL done;
}
@end

@implementation Recorder
- (void)openLink:(NSURL *)link
{
  [links addObject:link];
}
@end

@interface Runner : NSObject {
@public
  CloudSignIn *signIn;
  Recorder *recorder;
  NSDictionary *preset;
}
- (void)run;
@end

@implementation Runner
- (void)run
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSError *error = nil;
  NSDictionary *settings = [signIn settingsForBackend:@"drive"
                                               preset:preset
                                           linkTarget:recorder
                                             selector:@selector(openLink:)
                                                error:&error];

  recorder->settings = [settings retain];
  recorder->error = [error retain];
  recorder->done = YES;
  [pool release];
}
@end

static NSString *Args(NSString *folder)
{
  return [[NSString stringWithContentsOfFile:[folder stringByAppendingPathComponent:@"args"]
                                    encoding:NSUTF8StringEncoding
                                       error:NULL]
      stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *dir = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"t_CloudSignIn-%d", getpid()]];
  NSDictionary *result =
      [NSDictionary dictionaryWithObjectsAndKeys:@"{\"access_token\":\"a\"}", @"token",
                                                 @"eapi.pcloud.com", @"hostname", nil];
  NSString *rclone;
  CloudSignIn *signIn;
  Recorder *recorder = [[Recorder new] autorelease];
  NSError *error = nil;
  NSDictionary *settings;

  [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
  rclone = CloudFakeRclone(dir, result);
  recorder->links = [NSMutableArray array];

  signIn = [[[CloudSignIn alloc] initWithRclone:rclone] autorelease];
  settings = [signIn settingsForBackend:@"drive"
                                 preset:nil
                             linkTarget:recorder
                               selector:@selector(openLink:)
                                  error:&error];
  PASS([settings isEqual:result], "the settings rclone printed after the sign-in are read");
  PASS(
      [recorder->links isEqual:[NSArray arrayWithObject:[NSURL URLWithString:CloudFakeRcloneLink]]],
      "the sign-in page is handed on to be opened");
  PASS([Args(dir) isEqual:@"authorize drive e30 --auth-no-open-browser"],
       "rclone neither opens a browser itself nor drops settings besides the token (%s)",
       [Args(dir) UTF8String]);

  settings = [signIn settingsForBackend:@"zoho"
                                 preset:[NSDictionary dictionaryWithObject:@"eu" forKey:@"region"]
                             linkTarget:recorder
                               selector:@selector(openLink:)
                                  error:&error];
  PASS(settings != nil && [Args(dir) isEqual:@"authorize zoho eyJyZWdpb24iOiJldSJ9 "
                                             @"--auth-no-open-browser"],
       "settings needed before the sign-in go to rclone (%s)", [Args(dir) UTF8String]);

  [@"" writeToFile:[dir stringByAppendingPathComponent:@"fail"] atomically:NO];
  settings = [signIn settingsForBackend:@"drive"
                                 preset:nil
                             linkTarget:recorder
                               selector:@selector(openLink:)
                                  error:&error];
  PASS(settings == nil &&
           [[error localizedDescription] isEqual:@"Failed to authorize: access denied"],
       "a failed sign-in passes on rclone's reason without the time stamp (%s)",
       [[error localizedDescription] UTF8String]);
  [fm removeItemAtPath:[dir stringByAppendingPathComponent:@"fail"] error:NULL];

  /* Stopping, while rclone waits for the browser. */
  {
    Runner *runner = [[Runner new] autorelease];
    Recorder *waiting = [[Recorder new] autorelease];
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:5.0];

    [@"" writeToFile:[dir stringByAppendingPathComponent:@"hang"] atomically:NO];
    waiting->links = [NSMutableArray array];
    runner->signIn = [[[CloudSignIn alloc] initWithRclone:rclone] autorelease];
    runner->recorder = waiting;
    [NSThread detachNewThreadSelector:@selector(run) toTarget:runner withObject:nil];
    while ([waiting->links count] == 0 && [limit timeIntervalSinceNow] > 0) {
      [NSThread sleepForTimeInterval:0.02];
    }
    [runner->signIn cancel];
    while (!waiting->done && [limit timeIntervalSinceNow] > 0) {
      [NSThread sleepForTimeInterval:0.02];
    }
    PASS(waiting->done && waiting->settings == nil && [waiting->error code] == CloudSignInCancelled,
         "stopping a sign-in ends it at once, as cancelled");
  }

  [fm removeItemAtPath:dir error:NULL];
  [arp release];
  return 0;
}
