/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The Cloud extension follows the settings file that the system's Sharing
 * preferences write and remove (S-EXT-209): it watches for the file with
 * file events, reads the storages as soon as Cloud Storage is turned on
 * and forgets them when it is turned off, without a restart.  The settings
 * file is in a temporary folder whose folders do not exist yet, and reading
 * the storages is replaced by a counter, so no daemon and no network is
 * needed. */

#import "CloudRCClient.h"
#import "GWExtension.h"
#import "Testing.h"
#import <Foundation/Foundation.h>
#import <objc/runtime.h>

extern Class ShimCloudExtensionClass(void);

static NSString *SettingsPath;
static volatile int Reads;
static volatile int ReadsStartingDaemon;

static id GiveSettingsPath(id self, SEL _cmd)
{
  return SettingsPath;
}

static void CountRead(id self, SEL _cmd, BOOL startDaemon)
{
  Reads++;
  if (startDaemon) {
    ReadsStartingDaemon++;
  }
}

static void Spin(NSTimeInterval seconds)
{
  [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                           beforeDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

/* Runs the run loop until test holds or five seconds have passed. */
static BOOL SpinUntil(BOOL (^test)(void))
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow:5];
  while (!test() && [until timeIntervalSinceNow] > 0) {
    Spin(0.05);
  }
  return test();
}

static void WriteSettings(void)
{
  /* No user: the extension never starts a daemon with these. */
  [@{ @"URL" : @"http://127.0.0.1:1/", @"User" : @"", @"Password" : @"" } writeToFile:SettingsPath
                                                                           atomically:YES];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *top = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString
                                         stringWithFormat:@"t_CloudSettingsWatch-%d", getpid()]];
  NSString *folder = [top stringByAppendingPathComponent:@"config/rclone"];
  SettingsPath = [[folder stringByAppendingPathComponent:@"gershwin-rc.plist"] retain];
  [fm createDirectoryAtPath:top withIntermediateDirectories:YES attributes:nil error:NULL];

  START_SET("S-EXT-209 Cloud Storage follows the settings file")
  class_replaceMethod(object_getClass([CloudRCClient class]), @selector(defaultSettingsPath),
                      (IMP)GiveSettingsPath, "@@:");
  Class extensionClass = ShimCloudExtensionClass();
  /* With the method's own types, or the runtime adds a second method. */
  SEL read = NSSelectorFromString(@"readStoragesStartingDaemon:");
  Method original = class_getInstanceMethod(extensionClass, read);
  class_replaceMethod(extensionClass, read, (IMP)CountRead,
                      original != NULL ? method_getTypeEncoding(original) : "v@:C");
  id extension = [[extensionClass alloc] init];
  [extension extensionDidLoadWithHost:nil];
  Spin(0.3);

  /* Turned on: the folders and the file appear one after the other, as
   * the Sharing preferences make them. */
  int before = Reads;
  int startingBefore = ReadsStartingDaemon;
  [fm createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:NULL];
  WriteSettings();
  PASS(SpinUntil(^BOOL {
         return Reads > before;
       }),
       "the storages are read as soon as Cloud Storage is turned on, without a restart");
  PASS(ReadsStartingDaemon == startingBefore,
       "without starting a daemon at once: the Sharing preferences start their own");

  /* Turned off: the Sharing preferences remove the file. */
  [extension setValue:@[ @"Drive" ] forKey:@"remotes"];
  [extension setValue:@{ @"Drive" : @"/tmp/Drive" } forKey:@"mounts"];
  [fm removeItemAtPath:SettingsPath error:NULL];
  PASS(SpinUntil(^BOOL {
         return [[extension valueForKey:@"remotes"] count] == 0 &&
                [[extension valueForKey:@"mounts"] count] == 0;
       }),
       "turned off, the storages read last are forgotten");

  /* Turned on again, with the folder there all along. */
  before = Reads;
  WriteSettings();
  PASS(SpinUntil(^BOOL {
         return Reads > before;
       }),
       "turned on again, the storages are read again");

  /* Off with the whole folder gone, then on again: the watch follows. */
  [fm removeItemAtPath:[top stringByAppendingPathComponent:@"config"] error:NULL];
  Spin(0.5);
  before = Reads;
  [fm createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:NULL];
  WriteSettings();
  PASS(SpinUntil(^BOOL {
         return Reads > before;
       }),
       "the file is noticed also after its folders were removed and made again");
  END_SET("S-EXT-209 Cloud Storage follows the settings file")

  [fm removeItemAtPath:top error:NULL];
  [pool release];
  return 0;
}
