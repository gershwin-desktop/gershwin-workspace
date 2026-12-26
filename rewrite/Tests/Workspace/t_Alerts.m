/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Every message and question of the application and its extensions is the
 * toolkit's alert (Operations.md, S-OPS-009): no source runs a message any
 * other way, the alert answers as the classic one does, and the messages
 * of the operations, the low disk notice included (S-DESK-049), and of the
 * launcher, the crash alert included (S-SHELL-124), are NSAlerts and no
 * windows of their own. */

#import "../Platform/ApplicationTestSupport.h"
#import "GWAlert.h"
#import "GWLauncher.h"
#import "GWOperationsQuestion.h"
#import "Support/AlertRecorder.h"
#import "Testing.h"
#include <sys/stat.h>
#include <unistd.h>

/* The rewrite's directory, from where the test runs. */
static NSString *SourceRoot(void)
{
  NSFileManager *fm = [NSFileManager defaultManager];
  for (NSString *up in @[ @"../..", @"../../..", @"../../../.." ]) {
    if ([fm fileExistsAtPath:[up stringByAppendingPathComponent:@"Workspace/GWAlert.h"]]) {
      return up;
    }
  }
  return nil;
}

/* The sources that run a message some other way than GWAlert.h. */
static NSArray *SourcesBypassingAlert(NSString *root)
{
  NSArray *ways = @[
    @"NSRunAlertPanel(", @"NSRunCriticalAlertPanel(", @"NSRunInformationalAlertPanel(",
    @"NSRunLocalizedAlertPanel(", @"NSBeginAlertSheet(", @"NSBeginCriticalAlertSheet(",
    @"NSBeginInformationalAlertSheet(", @"NSGetAlertPanel(", @"[[NSAlert alloc]",
    @"[NSAlert alertWith"
  ];
  NSMutableArray *found = [NSMutableArray array];
  for (NSString *area in @[ @"Workspace", @"Extensions", @"Platform", @"Core" ]) {
    NSString *dir = [root stringByAppendingPathComponent:area];
    NSDirectoryEnumerator *walk = [[NSFileManager defaultManager] enumeratorAtPath:dir];
    for (NSString *name in walk) {
      if (![[name pathExtension] isEqual:@"m"] && ![[name pathExtension] isEqual:@"h"]) {
        continue;
      }
      if ([[name lastPathComponent] isEqual:@"GWAlert.h"]) {
        continue;
      }
      NSString *text = [NSString stringWithContentsOfFile:[dir stringByAppendingPathComponent:name]
                                                 encoding:NSUTF8StringEncoding
                                                    error:NULL];
      for (NSString *way in ways) {
        if ([text rangeOfString:way].location != NSNotFound) {
          [found addObject:[NSString stringWithFormat:@"%@/%@ (%@)", area, name, way]];
        }
      }
    }
  }
  return found;
}

static void Spin(NSTimeInterval seconds)
{
  [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

static void WaitForAlert(NSTimeInterval limit)
{
  NSDate *end = [NSDate dateWithTimeIntervalSinceNow:limit];
  while ([RecordedAlerts count] == 0 && [end timeIntervalSinceNow] > 0) {
    Spin(0.05);
  }
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  BOOL app = StartApplicationServer();
  RecordAlerts();

  START_SET("every message goes through the toolkit's alert")
  NSString *root = SourceRoot();
  PASS(root != nil, "the sources are found");
  NSArray *bypassing = SourcesBypassingAlert(root);
  PASS([bypassing count] == 0, "no source runs a message any other way (%s)",
       [[bypassing description] UTF8String]);
  END_SET("every message goes through the toolkit's alert")

  START_SET("the alert answers as the classic one")
  if (!app) {
    SKIP("no Xvfb could start")
  }
  RecordedAnswer = NSAlertSecondButtonReturn;
  NSUInteger index = GWRunAlert(@"Remove?", @"It goes.", @[ @"Keep", @"Remove" ], 0);
  NSDictionary *alert = [RecordedAlerts lastObject];
  PASS(index == 1, "the index of the button pressed is answered");
  PASS_EQUAL([alert objectForKey:@"message"], @"Remove?", "the message is the bold text");
  PASS_EQUAL([alert objectForKey:@"information"], @"It goes.", "the information is below it");
  PASS_EQUAL([alert objectForKey:@"keys"], (@[ @"\r", @"" ]),
             "Return presses the first, which is the cancel choice here");
  GWRunAlert(@"Discard?", nil, @[ @"Discard", @"Keep" ], 1);
  PASS_EQUAL([[RecordedAlerts lastObject] objectForKey:@"keys"], (@[ @"\r", @"\e" ]),
             "Escape presses the cancel choice whatever it is called");
  RecordedAnswer = NSModalResponseAbort;
  PASS(GWRunAlert(@"Go?", nil, @[ @"Go", @"Stop", @"Later" ], 1) == 1,
       "an alert ended by no button is the cancel choice");
  PASS(GWRunAlert(@"Go?", nil, @[ @"Go", @"Stop", @"Later" ], -1) == 2,
       "the last button when the question names none");
  RecordedAnswer = NSAlertFirstButtonReturn;
  GWShowAlert(@"Done", @"All went well.");
  PASS_EQUAL([[RecordedAlerts lastObject] objectForKey:@"buttons"], @[ @"OK" ],
             "a message has one OK button");
  END_SET("the alert answers as the classic one")

  START_SET("the operations' messages are alerts (S-OPS-009, S-DESK-049)")
  if (!app) {
    SKIP("no Xvfb could start")
  }
  [RecordedAlerts removeAllObjects];
  [GWOperationsQuestion tellTitle:@"The item cannot be moved." text:@"It is locked."];
  [GWOperationsQuestion noteTitle:@"Low Disk Space" text:@"Only 2.3% (5881 MB) available."];
  Spin(0.5);
  PASS([RecordedAlerts count] == 2, "both are NSAlerts (%lu)",
       (unsigned long)[RecordedAlerts count]);
  PASS_EQUAL([[RecordedAlerts lastObject] objectForKey:@"message"], @"Low Disk Space",
             "the low disk notice among them");
  PASS([RecordedWindows count] == 0, "no window of its own is shown (%s)",
       [[RecordedWindows description] UTF8String]);
  END_SET("the operations' messages are alerts (S-OPS-009, S-DESK-049)")

  START_SET("the launcher's alerts are alerts (S-SHELL-124, S-SHELL-117)")
  if (!app) {
    SKIP("no Xvfb could start")
  }
  [RecordedAlerts removeAllObjects];
  [GWLauncher launchProgramAtPath:@"/bin/sh"
                        arguments:@[ @"-c", @"echo crashed here >&2; kill -SEGV $$" ]
                        directory:nil];
  WaitForAlert(5);
  NSDictionary *crash = [RecordedAlerts firstObject];
  PASS_EQUAL([crash objectForKey:@"message"], @"Application Error",
             "a crash is told by an NSAlert headed as the classic one");
  PASS([[crash objectForKey:@"information"] rangeOfString:@"was ended by signal 11"].location !=
               NSNotFound &&
           [[crash objectForKey:@"information"] rangeOfString:@"crashed here"].location !=
               NSNotFound,
       "saying how it ended and what it printed");
  PASS_EQUAL([crash objectForKey:@"buttons"], @[ @"OK" ], "with one OK button");
  PASS_EQUAL([crash objectForKey:@"keys"], @[ @"\r" ], "which Return presses");
  PASS([[crash objectForKey:@"caution"] boolValue], "under the caution sign, as a warning");
  [RecordedAlerts removeAllObjects];
  NSString *bare = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"t_Alerts-%d", (int)getpid()]];
  [[NSFileManager defaultManager] copyItemAtPath:@"/bin/false" toPath:bare error:NULL];
  chmod([bare fileSystemRepresentation], 0644);
  [GWLauncher openFile:bare];
  WaitForAlert(5);
  NSDictionary *mark = [RecordedAlerts firstObject];
  PASS_EQUAL([mark objectForKey:@"buttons"], (@[ @"Cancel", @"Mark as Executable and Open" ]),
             "the question of a program without its bit is an NSAlert");
  PASS_EQUAL([mark objectForKey:@"keys"], (@[ @"\r", @"" ]), "where Return cancels");
  PASS([RecordedWindows count] == 0, "no window of its own is shown for them (%s)",
       [[RecordedWindows description] UTF8String]);
  [[NSFileManager defaultManager] removeItemAtPath:bare error:NULL];
  END_SET("the launcher's alerts are alerts (S-SHELL-124, S-SHELL-117)")

  [pool release];
  return 0;
}
