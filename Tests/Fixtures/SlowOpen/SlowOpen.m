/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */
/* SlowOpen - an application that takes seconds to start: it registers its
 * connection, which happens once applicationWillFinishLaunching: returned,
 * only after SLOWOPEN_DELAY seconds (default 2.5).  Every file it is asked
 * to open is appended to ~/SlowOpen.log as "<how> <path>"; asked to open
 * a file named quit.slowopen, it quits instead. */
#import <AppKit/AppKit.h>

@interface SlowOpenDelegate : NSObject
@end

@implementation SlowOpenDelegate

static BOOL Note(NSString *how, NSString *path)
{
  if ([[path lastPathComponent] isEqual:@"quit.slowopen"]) {
    [NSApp performSelector:@selector(terminate:) withObject:nil afterDelay:0.1];
    return YES;
  }

  NSString *log = [NSHomeDirectory() stringByAppendingPathComponent:@"SlowOpen.log"];
  NSString *line = [NSString stringWithFormat:@"%@ %@\n", how, path];
  NSFileHandle *fh;

  if ([[NSFileManager defaultManager] fileExistsAtPath:log] == NO) {
    [[NSFileManager defaultManager] createFileAtPath:log contents:nil attributes:nil];
  }
  fh = [NSFileHandle fileHandleForWritingAtPath:log];
  [fh seekToEndOfFile];
  [fh writeData:[line dataUsingEncoding:NSUTF8StringEncoding]];
  [fh closeFile];
  return YES;
}

- (void)applicationWillFinishLaunching:(NSNotification *)notif
{
  NSString *delay = [[[NSProcessInfo processInfo] environment] objectForKey:@"SLOWOPEN_DELAY"];

  [NSThread sleepForTimeInterval:(delay ? [delay doubleValue] : 2.5)];
}

- (BOOL)application:(NSApplication *)app openFile:(NSString *)path
{
  return Note(@"open", path);
}

- (BOOL)application:(NSApplication *)app openFileWithoutUI:(NSString *)path
{
  return Note(@"openWithoutUI", path);
}

- (BOOL)application:(NSApplication *)app openTempFile:(NSString *)path
{
  return Note(@"openTemp", path);
}

@end

int main(int argc, const char **argv)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  [NSApplication sharedApplication];
  [NSApp setDelegate:[SlowOpenDelegate new]];
  [NSApp run];
  [pool release];
  return 0;
}
