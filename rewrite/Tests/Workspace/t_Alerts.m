/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Every message and question of the application and its extensions is the
 * toolkit's alert (Operations.md, S-OPS-009): no source runs a message any
 * other way, the alert answers as the classic one does, and the messages
 * of the operations, the low disk notice included (S-DESK-049), the
 * conflict question with Apply to All (S-OPS-101), the offer of a trashed
 * application's data (S-OPS-408), the disk choice of Write Image to Disk
 * (S-ISO-101), and of the launcher, the crash alert included (S-SHELL-124),
 * are NSAlerts and no windows of their own. */

#import "../Platform/ApplicationTestSupport.h"
#import "GWAlert.h"
#import "GWImageWriteOperation.h"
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

/* A disk that is only its title, for the disk choice. */
@interface FakeDisk : GWDisk
@property (nonatomic, copy) NSString *fakeTitle;
@end

@implementation FakeDisk
- (NSString *)title
{
  return self.fakeTitle;
}
@end

static FakeDisk *Disk(NSString *title)
{
  FakeDisk *disk = [[[FakeDisk alloc] init] autorelease];
  disk.fakeTitle = title;
  return disk;
}

/* The controls of a kind in a view, top to bottom. */
static NSArray *Controls(NSView *view, Class kind)
{
  NSMutableArray *found = [NSMutableArray array];
  if ([view isKindOfClass:kind]) {
    [found addObject:view];
  }
  NSArray *subviews = [view subviews];
  for (NSUInteger i = 0; i < [subviews count]; i++) {
    [found addObjectsFromArray:Controls([subviews objectAtIndex:i], kind)];
  }
  [found sortUsingComparator:^NSComparisonResult(NSView *a, NSView *b) {
    CGFloat ya = NSMaxY([a convertRect:[a bounds] toView:nil]);
    CGFloat yb = NSMaxY([b convertRect:[b bounds] toView:nil]);
    return ya > yb ? NSOrderedAscending : ya < yb ? NSOrderedDescending : NSOrderedSame;
  }];
  return found;
}

/* The user unchecks the suppression checkbox. */
static void UncheckSuppression(NSAlert *alert)
{
  [[alert suppressionButton] setState:NSOffState];
}

/* The user checks the suppression checkbox. */
static void CheckSuppression(NSAlert *alert)
{
  [[alert suppressionButton] setState:NSOnState];
}

/* The user checks the first box of the list and unchecks the second. */
static void ToggleList(NSAlert *alert)
{
  NSArray *boxes = Controls([alert accessoryView], [NSButton class]);
  [[boxes objectAtIndex:0] setState:NSOnState];
  [[boxes objectAtIndex:1] setState:NSOffState];
}

/* The user picks the second disk and unchecks verifying. */
static void PickSecondDisk(NSAlert *alert)
{
  [[Controls([alert accessoryView], [NSPopUpButton class]) firstObject] selectItemAtIndex:1];
  [[alert suppressionButton] setState:NSOffState];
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

  START_SET("the alert holds an accessory view, a checkbox and more buttons")
  if (!app) {
    SKIP("no Xvfb could start")
  }
  [RecordedAlerts removeAllObjects];
  NSView *extra = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 200, 40)] autorelease];
  BOOL checked = YES;
  RecordedAnswer = NSAlertThirdButtonReturn + 2;
  RecordedAnswerHook = UncheckSuppression;
  NSUInteger index = GWRunAlertWithAccessory(@"Pick?", nil, @[ @"A", @"B", @"C", @"D", @"E" ], 4,
                                             nil, extra, @"Apply to All", &checked);
  RecordedAnswerHook = NULL;
  RecordedAnswer = NSAlertFirstButtonReturn;
  NSDictionary *alert = [RecordedAlerts lastObject];
  PASS(index == 4, "the fifth button answers its index");
  PASS_EQUAL([alert objectForKey:@"buttons"], (@[ @"A", @"B", @"C", @"D", @"E" ]),
             "all five buttons are on the alert");
  PASS_EQUAL([alert objectForKey:@"keys"], (@[ @"\r", @"", @"", @"", @"\e" ]),
             "Return presses the first, Escape the cancel choice");
  PASS([alert objectForKey:@"accessory"] == extra, "the accessory view is shown");
  PASS_EQUAL([alert objectForKey:@"suppression"], @"Apply to All",
             "the checkbox is the alert's suppression checkbox");
  PASS([[alert objectForKey:@"suppressed"] boolValue], "it starts in the state given");
  PASS(!checked, "and its state when the alert ended is answered");
  END_SET("the alert holds an accessory view, a checkbox and more buttons")

  START_SET("S-OPS-101 the conflict question is an alert")
  if (!app) {
    SKIP("no Xvfb could start")
  }
  [RecordedAlerts removeAllObjects];
  [RecordedWindows removeAllObjects];
  __block NSUInteger answered = 99;
  __block BOOL applyToAll = NO;
  RecordedAnswer = NSAlertSecondButtonReturn;
  RecordedAnswerHook = CheckSuppression;
  [GWOperationsQuestion askTitle:@"An item named \"a\" already exists in this location."
                            text:@"Keep Both keeps the existing item."
                         buttons:@[ @"Keep Both", @"Skip", @"Replace", @"Stop" ]
                     cancelIndex:3
                      checkboxes:@[ @"Apply to All" ]
                          states:nil
                           reply:^(NSUInteger i, NSArray *boxes) {
                             answered = i;
                             applyToAll = [[boxes firstObject] boolValue];
                           }];
  WaitForAlert(5);
  Spin(0.2);
  RecordedAnswerHook = NULL;
  RecordedAnswer = NSAlertFirstButtonReturn;
  NSDictionary *alert = [RecordedAlerts lastObject];
  PASS_EQUAL([alert objectForKey:@"buttons"], (@[ @"Keep Both", @"Skip", @"Replace", @"Stop" ]),
             "every choice is a button of the alert");
  PASS_EQUAL([alert objectForKey:@"suppression"], @"Apply to All",
             "Apply to All is its suppression checkbox");
  PASS(![[alert objectForKey:@"suppressed"] boolValue], "unchecked at first");
  PASS([[alert objectForKey:@"accessory"] isEqual:[NSNull null]], "with no accessory view");
  PASS(answered == 1 && applyToAll, "the choice and the checkbox are answered");
  PASS([RecordedWindows count] == 0, "no window of its own is shown (%s)",
       [[RecordedWindows description] UTF8String]);
  END_SET("S-OPS-101 the conflict question is an alert")

  START_SET("S-OPS-408 the offer of an application's data is an alert")
  if (!app) {
    SKIP("no Xvfb could start")
  }
  [RecordedAlerts removeAllObjects];
  [RecordedWindows removeAllObjects];
  __block NSArray *states = nil;
  __block NSUInteger answered = 99;
  RecordedAnswerHook = ToggleList;
  [GWOperationsQuestion askTitle:@"Do you also want to move the data of \"App\" to the Trash?"
                            text:@"These items belong to the application."
                         buttons:@[ @"Move to Trash", @"Cancel" ]
                     cancelIndex:1
                      checkboxes:@[ @"~/.App", @"~/GNUstep/Defaults/App.plist", @"~/.cache/App" ]
                          states:@[ @NO, @YES, @YES ]
                           reply:^(NSUInteger i, NSArray *boxes) {
                             answered = i;
                             states = [boxes copy];
                           }];
  WaitForAlert(5);
  Spin(0.2);
  RecordedAnswerHook = NULL;
  NSDictionary *alert = [RecordedAlerts lastObject];
  NSArray *boxes = Controls([alert objectForKey:@"accessory"], [NSButton class]);
  PASS([boxes count] == 3, "the alert's accessory view holds a checkbox per item (%lu)",
       (unsigned long)[boxes count]);
  PASS([boxes count] == 3 && [[[boxes objectAtIndex:0] title] isEqual:@"~/.App"] &&
           [[[boxes objectAtIndex:2] title] isEqual:@"~/.cache/App"],
       "in the order given, top to bottom");
  PASS_EQUAL([alert objectForKey:@"suppression"], @"", "and no suppression checkbox");
  PASS(answered == 0 && [states isEqual:(@[ @YES, @NO, @YES ])],
       "the states as the user left them are answered (%s)", [[states description] UTF8String]);
  PASS([RecordedWindows count] == 0, "no window of its own is shown (%s)",
       [[RecordedWindows description] UTF8String]);
  [states release];
  END_SET("S-OPS-408 the offer of an application's data is an alert")

  START_SET("S-ISO-101 the disk choice is an alert")
  if (!app) {
    SKIP("no Xvfb could start")
  }
  [RecordedAlerts removeAllObjects];
  [RecordedWindows removeAllObjects];
  NSArray *disks = @[ Disk(@"Stick (8 GB, /dev/sdb)"), Disk(@"Card (16 GB, /dev/sdc)") ];
  BOOL verify = YES;
  RecordedAnswerHook = PickSecondDisk;
  GWDisk *chosen = [GWImageWriter chooseDiskFrom:disks forImage:@"os.img" verify:&verify];
  RecordedAnswerHook = NULL;
  NSDictionary *alert = [RecordedAlerts lastObject];
  NSArray *menus = Controls([alert objectForKey:@"accessory"], [NSPopUpButton class]);
  PASS([menus count] == 1 &&
           [[[menus firstObject] itemTitles]
               isEqual:(@[ @"Stick (8 GB, /dev/sdb)", @"Card (16 GB, /dev/sdc)" ])],
       "the alert's accessory view is the menu of the disks");
  PASS_EQUAL([alert objectForKey:@"suppression"], @"Verify after writing",
             "Verify after writing is its suppression checkbox");
  PASS([[alert objectForKey:@"suppressed"] boolValue], "checked at first");
  PASS_EQUAL([alert objectForKey:@"buttons"], (@[ @"Continue", @"Cancel" ]),
             "Continue is the default, Cancel beside it");
  PASS(chosen == [disks objectAtIndex:1] && !verify, "the disk and verifying are answered");
  RecordedAnswer = NSAlertSecondButtonReturn;
  PASS([GWImageWriter chooseDiskFrom:disks forImage:@"os.img" verify:&verify] == nil,
       "Cancel chooses no disk");
  RecordedAnswer = NSAlertFirstButtonReturn;
  PASS([RecordedWindows count] == 0, "no window of its own is shown (%s)",
       [[RecordedWindows description] UTF8String]);
  END_SET("S-ISO-101 the disk choice is an alert")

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
  [[NSFileManager defaultManager] copyItemAtPath:([[NSFileManager defaultManager] fileExistsAtPath:@"/bin/false"]
                                                        ? @"/bin/false"
                                                        : @"/bin/test")
                                            toPath:bare error:NULL];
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
