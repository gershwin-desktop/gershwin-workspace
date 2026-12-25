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
#import <GWPlatform/GWNetwork.h>

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *here = [[NSFileManager defaultManager] currentDirectoryPath];
  NSBundle *app = [NSBundle
      bundleWithPath:[[here stringByAppendingPathComponent:@"../../Workspace/WorkspaceNext.app"]
                         stringByStandardizingPath]];
  NSBundle *git = [NSBundle
      bundleWithPath:[[here stringByAppendingPathComponent:@"../../Extensions/Git/Git.gwext"]
                         stringByStandardizingPath]];
  NSBundle *cloud = [NSBundle
      bundleWithPath:[[here stringByAppendingPathComponent:@"../../Extensions/Cloud/Cloud.gwext"]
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
  PASS_EQUAL(GWCopyName(@"a.txt",
                        ^BOOL(NSString *candidate) {
                          return NO;
                        }),
             @"a Kopie.txt", "GWCore: the copy of a.txt is a Kopie.txt");
  PASS_EQUAL(GWSizeText(0), @"Null Byte", "GWCore: an empty file has Null Byte");
  PASS_EQUAL(GWItemCountText(3), @"3 Objekte", "GWCore: three items are 3 Objekte");
  PASS_EQUAL(GWAccessTitle(GWAccessReadOnly), @"Nur Lesen", "GWCore: read only access");
  PASS_EQUAL(GWCoreLocalizedString(@"Kind:"), @"Art:", "GWCore: a caption of the Info window");
  PASS_EQUAL(GWCoreLocalizedString(@"starts with"), @"beginnt mit", "GWCore: a search operator");
  PASS_EQUAL(GWCoreLocalizedString(GWMarkExecutableButton),
             @"Als ausf\u00fchrbar markieren und \u00f6ffnen",
             "GWCore: the button that marks a program executable");
  PASS_EQUAL(GWCoreLocalizedString(@"Sorting Order"), @"Sortierung",
             "GWCore: a pane of the Preferences");

  PASS_EQUAL([GWNetworkMounter questionForServer:@"box"
                                      algorithms:@{
                                        @"Ciphers" : @[ @"aes128-cbc" ]
                                      }],
             @"Der Server \u201ebox\u201c unterst\u00fctzt nur die \u00e4ltere, weniger sichere "
             @"Verschl\u00fcsselung aes128-cbc.  M\u00f6chten Sie die Verbindung damit herstellen?",
             "GWPlatform: the SFTP consent question");

  PASS(app != nil, "the built application bundle is found");
  PASS_EQUAL([app localizedStringForKey:@"Move to Trash" value:@"" table:nil],
             @"In den Papierkorb legen", "the application: File > Move to Trash");
  PASS_EQUAL([app localizedStringForKey:@"Get Info" value:@"" table:nil], @"Informationen",
             "the application: File > Get Info");
  PASS_EQUAL([app localizedStringForKey:@"File" value:@"" table:nil], @"Ablage",
             "the application: the File menu");
  PASS_EQUAL([app localizedStringForKey:@"Cancel" value:@"" table:nil], @"Abbrechen",
             "the application: the Cancel button of a question");
  PASS_EQUAL([app localizedStringForKey:@"Are you sure you want to delete %@?" value:@"" table:nil],
             @"M\u00f6chten Sie %@ wirklich l\u00f6schen?",
             "the application: the question of Delete");
  PASS_EQUAL([app localizedStringForKey:@"Connect to Server" value:@"" table:nil],
             @"Mit Server verbinden", "the application: the Connect to Server window");
  PASS_EQUAL([app localizedStringForKey:@"%lu of %lu selected" value:@"" table:nil],
             @"%lu von %lu ausgew\u00e4hlt", "the application: the status bar");
  PASS_EQUAL([app localizedStringForKey:@"%@ Info" value:@"" table:nil], @"Informationen zu %@",
             "the application: the title of the Info window");
  PASS_EQUAL([app localizedStringForKey:@"Workspace Preferences" value:@"" table:nil],
             @"Workspace-Einstellungen", "the application: the Preferences window");
  PASS_EQUAL([app localizedStringForKey:@"Keep in Dock" value:@"" table:nil], @"Im Dock behalten",
             "the application: a Dock menu item");
  PASS_EQUAL([app localizedStringForKey:@"Open with %@" value:@"" table:nil], @"Mit %@ \u00f6ffnen",
             "the application: Look Inside's open button");
  PASS_EQUAL([app localizedStringForKey:@"Write Image to Disk" value:@"" table:nil],
             @"Image auf Medium schreiben", "the application: writing an image");
  PASS_EQUAL([git localizedStringForKey:@"Switch to Branch..." value:@"" table:nil],
             @"Zu Branch wechseln ...", "the Git extension: a menu item");
  PASS_EQUAL([cloud localizedStringForKey:@"Add Storage..." value:@"" table:nil],
             @"Speicher hinzuf\u00fcgen ...", "the Cloud extension: a menu item");
  END_SET("the strings resolve to German")

  [pool release];
  return 0;
}
