/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* With NSLanguages (German) the strings of each part resolve to German:
 * the kinds of GWCore, the reasons of GWPlatform, the menus, alerts and
 * operations of the application (S-SHELL-400, S-SHELL-402).  The
 * application's own strings are read from the built bundle, as this tool is
 * not the application. */

#import "Testing.h"
#import <Foundation/Foundation.h>
#import <GWCore/GWCore.h>

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *here = [[NSFileManager defaultManager] currentDirectoryPath];
  NSBundle *app = [NSBundle
      bundleWithPath:[[here stringByAppendingPathComponent:@"../../Workspace/WorkspaceNext.app"]
                         stringByStandardizingPath]];
  NSString *folder = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString
                                         stringWithFormat:@"t_GermanStrings-%d", (int)getpid()]];

  /* The language is read once, from the defaults the process starts
   * with, so the test runs itself again with German on its command line,
   * as a user who chose German starts the application. */
  if (![[[NSUserDefaults userLanguages] firstObject] isEqual:@"German"]) {
    NSTask *again = [NSTask
        launchedTaskWithLaunchPath:[[NSBundle mainBundle] executablePath]
                         arguments:[NSArray arrayWithObjects:@"-NSLanguages", @"(German)", nil]];
    int status;
    [again waitUntilExit];
    status = [again terminationStatus];
    [pool release];
    return status;
  }

  START_SET("the strings resolve to German")
  PASS([[[NSUserDefaults userLanguages] objectAtIndex:0] isEqual:@"German"],
       "German is the first language (%s)",
       [[[NSUserDefaults userLanguages] description] UTF8String]);

  [[NSFileManager defaultManager] createDirectoryAtPath:folder
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  PASS_EQUAL([[GWItem itemAtPath:folder] kindDescription], @"Ordner",
             "GWCore: a folder is a Ordner");
  [[NSFileManager defaultManager] removeItemAtPath:folder error:NULL];

  PASS(app != nil, "the built application bundle is found");
  PASS_EQUAL([app localizedStringForKey:@"Move to Trash" value:@"" table:nil],
             @"In den Papierkorb legen", "the application: File > Move to Trash");
  PASS_EQUAL([app localizedStringForKey:@"Get Info" value:@"" table:nil], @"Informationen",
             "the application: File > Get Info");
  PASS_EQUAL([app localizedStringForKey:@"File" value:@"" table:nil], @"Ablage",
             "the application: the File menu");
  END_SET("the strings resolve to German")

  [pool release];
  return 0;
}
