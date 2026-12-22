/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The `use_thumbnails` setting (Search.md 2.5, S-LOOK-400): on by default,
 * and with it off a picture file gets no thumbnail, so the type icon
 * shows. */

#import "GWThumbnails.h"
#import "Testing.h"
#include <sys/stat.h>
#include <unistd.h>

int main(void)
{
  /* The defaults of a real home folder must not decide the result. */
  char home[64];
  snprintf(home, sizeof(home), "/tmp/gw-thumbset-home-%d", getpid());
  mkdir(home, 0700);
  setenv("HOME", home, 1);
  setenv("GNUSTEP_USER_DEFAULTS_DIR", home, 1);
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];

  START_SET("S-LOOK-400 thumbnails follow the use_thumbnails setting")
  GWSettingDescription *setting = [GWPreferencesDescriptions descriptionForKey:@"use_thumbnails"];
  PASS([GWThumbnails enabled], "thumbnails are on by default");
  /* The defaults file is under the private home folder made above.  The
   * setting is changed as the Preferences window changes it. */
  [GWPreferencesDescriptions setValue:@NO of:setting in:defaults];
  PASS(![GWThumbnails enabled], "the setting off turns them off");
  NSString *folder = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"gw-thumbset-%d-%lu", getpid(),
                                                                (unsigned long)random()]];
  [[NSFileManager defaultManager] createDirectoryAtPath:folder
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  NSString *picture = [folder stringByAppendingPathComponent:@"pic.png"];
  [[NSData dataWithBytes:"x" length:1] writeToFile:picture atomically:NO];
  PASS(GWThumbnailForItem([GWItem itemAtPath:picture], 64) == nil,
       "with the setting off a picture file shows its type icon");
  [GWPreferencesDescriptions setValue:@YES of:setting in:defaults];
  PASS([GWThumbnails enabled], "and on again");
  /* Another program's change arrives as the defaults' own notice. */
  [defaults setObject:@NO forKey:@"use_thumbnails"];
  [[NSNotificationCenter defaultCenter] postNotificationName:NSUserDefaultsDidChangeNotification
                                                      object:defaults];
  PASS(![GWThumbnails enabled], "a change made by another program is followed");
  [GWPreferencesDescriptions setValue:@YES of:setting in:defaults];
  [[NSFileManager defaultManager] removeItemAtPath:folder error:NULL];
  END_SET("S-LOOK-400 thumbnails follow the use_thumbnails setting")

  [defaults synchronize];
  [[NSFileManager defaultManager] removeItemAtPath:[NSString stringWithUTF8String:home] error:NULL];
  [pool release];
  return 0;
}
