/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The launcher starts real child processes: environment, refused foreign
 * binaries, the out-of-memory score, the alert for an early failure and
 * the arguments of an application started for a file (S-SHELL-100 to
 * S-SHELL-132). */

#import "GWLauncher.h"
#import "GWLibraryOffer.h"
#import "Testing.h"
#import <AppKit/AppKit.h>
#import <GWCore/GWCore.h>
#import <GWCoreServices/GWMissingProgram.h>
#include <sys/stat.h>
#include <unistd.h>

static NSMutableArray *Alerts;

/* Runs the loop until the condition holds or the limit passes. */
static BOOL WaitFor(BOOL (*condition)(void), NSTimeInterval limit)
{
  NSDate *end = [NSDate dateWithTimeIntervalSinceNow:limit];
  while (!condition() && [end timeIntervalSinceNow] > 0) {
    [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                             beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
  }
  return condition();
}

static BOOL Never(void)
{
  return NO;
}

static void Spin(NSTimeInterval seconds)
{
  WaitFor(Never, seconds);
}

static NSString *Slurp(NSString *path)
{
  NSString *text = [NSString stringWithContentsOfFile:path
                                             encoding:NSUTF8StringEncoding
                                                error:NULL];
  return [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

static void WriteExecutable(NSString *path, NSString *text)
{
  [text writeToFile:path atomically:NO encoding:NSUTF8StringEncoding error:NULL];
  chmod([path fileSystemRepresentation], 0755);
}

static GWLaunchOutcome RunSh(NSString *script)
{
  NSArray *arguments = @[ @"-c", script ];
  return [GWLauncher launchProgramAtPath:@"/bin/sh" arguments:arguments directory:nil];
}

static BOOL AlertSeen(void)
{
  return [Alerts count] > 0;
}

/* Waits until the file has text in it. */
static BOOL WaitForFile(NSString *path)
{
  NSDate *end = [NSDate dateWithTimeIntervalSinceNow:5];
  while ([Slurp(path) length] == 0 && [end timeIntervalSinceNow] > 0) {
    Spin(0.05);
  }
  return [Slurp(path) length] > 0;
}

static NSString *AlertMessage(void)
{
  return [[Alerts firstObject] objectAtIndex:1];
}

static BOOL Contains(NSString *text, NSString *part)
{
  return [text rangeOfString:part].location != NSNotFound;
}

int main(void)
{
  @autoreleasepool {
    Alerts = [NSMutableArray array];
    [GWLauncher setAlertHandler:^(NSString *title, NSString *message) {
      [Alerts addObject:@[ title, message ]];
    }];
    NSString *dir = [NSTemporaryDirectory()
        stringByAppendingPathComponent:[NSString stringWithFormat:@"t_Launcher-%d", (int)getpid()]];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir
                              withIntermediateDirectories:YES
                                               attributes:nil
                                                    error:NULL];

    START_SET("environment (S-SHELL-102)")
    NSString *out = [dir stringByAppendingPathComponent:@"env.txt"];
    NSString *script =
        [NSString stringWithFormat:@"echo \"$QT_SCALE_FACTOR/$GDK_SCALE/$DISPLAY\" > %@", out];
    PASS(RunSh(script) == GWLaunchStarted, "a program starts");
    PASS(WaitForFile(out), "and runs");
    NSString *display = [[[NSProcessInfo processInfo] environment] objectForKey:@"DISPLAY"] ?: @"";
    NSString *expected = [NSString stringWithFormat:@"1/1/%@", display];
    PASS([Slurp(out) isEqualToString:expected],
         "it has the scale variables and the caller's display");
    Spin(0.3);
    PASS([Alerts count] == 0, "a program that ends well raises no alert");
    /* S-DOCK-070: each launch has an ID of its own in the environment. */
    NSString *first = [dir stringByAppendingPathComponent:@"launch1.txt"];
    NSString *second = [dir stringByAppendingPathComponent:@"launch2.txt"];
    RunSh([NSString stringWithFormat:@"echo \"$GW_LAUNCH_ID\" > %@", first]);
    RunSh([NSString stringWithFormat:@"echo \"$GW_LAUNCH_ID\" > %@", second]);
    PASS(WaitForFile(first) && WaitForFile(second), "two programs start");
    PASS([Slurp(first) length] > 0 && ![Slurp(first) isEqualToString:Slurp(second)],
         "each launch gives its program a launch ID of its own (%s, %s)", [Slurp(first) UTF8String],
         [Slurp(second) UTF8String]);
    END_SET("environment (S-SHELL-102)")

    START_SET("early failure alert (S-SHELL-120 to S-SHELL-124)")
    [Alerts removeAllObjects];
    PASS(RunSh(@"echo first >&2; echo boom happened >&2; exit 3") == GWLaunchStarted,
         "a failing program starts");
    PASS(WaitFor(AlertSeen, 5), "its early failure raises an alert");
    PASS(Contains(AlertMessage(), @"boom happened"), "the message shows its stderr");
    PASS_EQUAL([[Alerts firstObject] objectAtIndex:0], @"Application Error",
               "with the classic title");
    PASS(Contains(AlertMessage(), @"The application \"sh\" exited with status 3."),
         "and the exit status");
    NSString *log = [GWLauncher logPathForProgramNamed:@"sh"];
    PASS([[NSFileManager defaultManager] fileExistsAtPath:log], "the stderr stays in a log");
    [Alerts removeAllObjects];
    RunSh(@"exit 9");
    WaitFor(AlertSeen, 5);
    PASS(Contains(AlertMessage(), @"no error message"), "an empty stderr gives the placeholder");
    [Alerts removeAllObjects];
    RunSh(@"kill -SEGV $$");
    WaitFor(AlertSeen, 5);
    PASS(Contains(AlertMessage(), @"signal"), "a crash names the signal");
    [Alerts removeAllObjects];
    RunSh(@"kill -KILL $$");
    Spin(1.0);
    PASS([Alerts count] == 0, "a program that is killed raises no alert");
    [[NSFileManager defaultManager] removeItemAtPath:log error:NULL];
    END_SET("early failure alert (S-SHELL-120 to S-SHELL-124)")

    START_SET("foreign binary (S-SHELL-111, S-SHELL-114)")
    [Alerts removeAllObjects];
    NSString *foreign = [dir stringByAppendingPathComponent:@"foreign"];
    NSMutableData *elf = [NSMutableData dataWithLength:128];
    unsigned char *b = [elf mutableBytes];
    memcpy(b,
           "\x7f"
           "ELF",
           4);
    b[4] = 2;
    b[5] = 1;
    b[6] = 1;
    b[18] = 0x0f; /* e_machine 9999 (0x270f), no processor has it */
    b[19] = 0x27;
    [elf writeToFile:foreign atomically:NO];
    chmod([foreign fileSystemRepresentation], 0755);
    PASS([GWLauncher launchProgramAtPath:foreign arguments:nil directory:nil] == GWLaunchRefused,
         "a foreign binary is refused");
    PASS(WaitFor(AlertSeen, 5), "with an alert");
    PASS(Contains(AlertMessage(), @"type 9999"), "that says what it is");
    GWLaunchOutcome missing = [GWLauncher launchProgramAtPath:@"/nonexistent-quokka"
                                                    arguments:nil
                                                    directory:nil];
    PASS(missing == GWLaunchFailed, "a missing program is a plain failure");
    END_SET("foreign binary (S-SHELL-111, S-SHELL-114)")

#if defined(__linux__)
    START_SET("out-of-memory score (S-SHELL-130)")
    NSString *score = [dir stringByAppendingPathComponent:@"score.txt"];
    /* Workspace itself runs lowered; the test makes itself so (a higher
     * value is always allowed) and the child must not inherit it. */
    BOOL raised = [@"100" writeToFile:@"/proc/self/oom_score_adj"
                           atomically:NO
                             encoding:NSUTF8StringEncoding
                                error:NULL];
    NSString *report =
        [NSString stringWithFormat:@"sleep 0.4; cat /proc/self/oom_score_adj > %@", score];
    RunSh(report);
    PASS(WaitForFile(score), "the child reports its score");
    PASS(raised && [Slurp(score) isEqualToString:@"0"],
         "a child of a process with score 100 has the default 0");
    [@"0" writeToFile:@"/proc/self/oom_score_adj"
           atomically:NO
             encoding:NSUTF8StringEncoding
                error:NULL];
    END_SET("out-of-memory score (S-SHELL-130)")
#endif

    START_SET("applications (S-SHELL-104, S-SHELL-105)")
    [Alerts removeAllObjects];
    NSString *app = [dir stringByAppendingPathComponent:@"Quokka.app"];
    [[NSFileManager defaultManager] createDirectoryAtPath:app
                              withIntermediateDirectories:YES
                                               attributes:nil
                                                    error:NULL];
    NSString *args = [dir stringByAppendingPathComponent:@"args.txt"];
    NSString *body = [NSString
        stringWithFormat:@"#!/bin/sh\necho \"$@|$QT_SCALE_FACTOR\" > %@\nsleep 1\n", args];
    WriteExecutable([app stringByAppendingPathComponent:@"Quokka"], body);
    /* S-DOCK-022: the Dock hears of the launch before the process exists
     * and again with its process. */
    NSMutableArray *notices = [NSMutableArray array];
    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
    id willObserver = [center addObserverForName:GWLauncherWillStartApplicationNotification
                                          object:nil
                                           queue:nil
                                      usingBlock:^(NSNotification *note) {
                                        [notices addObject:@[ @"will", [note userInfo] ]];
                                      }];
    id didObserver = [center addObserverForName:GWLauncherDidStartApplicationNotification
                                         object:nil
                                          queue:nil
                                     usingBlock:^(NSNotification *note) {
                                       [notices addObject:@[ @"did", [note userInfo] ]];
                                     }];
    PASS([GWLauncher openFile:@"/tmp/some file.txt" withApplication:app],
         "a file opens in an application that is not running");
    [center removeObserver:willObserver];
    [center removeObserver:didObserver];
    PASS([notices count] == 2 && [[[notices objectAtIndex:0] objectAtIndex:0] isEqual:@"will"] &&
             [[[[notices objectAtIndex:0] objectAtIndex:1] objectForKey:@"NSApplicationPath"]
                 isEqual:[app stringByStandardizingPath]],
         "the launcher announces the application it is about to start, before it starts");
    PASS([notices count] == 2 && [[[notices objectAtIndex:1] objectAtIndex:0] isEqual:@"did"] &&
             [[[[notices objectAtIndex:1] objectAtIndex:1]
                 objectForKey:@"NSApplicationProcessIdentifier"] intValue] > 0,
         "and then the process it started");
    PASS(WaitForFile(args), "which starts");
    PASS([Slurp(args) isEqualToString:@"-GSFilePath /tmp/some file.txt|1"],
         "with the file path argument of the system's own launch and the scale");
    PASS([GWLauncher launchApplication:app], "a second request while it starts is accepted");
    Spin(1.5);
    PASS([Alerts count] == 0, "and no alert was raised");
    PASS(![GWLauncher launchApplication:@"/nonexistent/Quokka.app"], "a missing application fails");
    NSString *walker = [dir stringByAppendingPathComponent:@"Wombat.app"];
    NSString *where = [dir stringByAppendingPathComponent:@"where.txt"];
    [[NSFileManager defaultManager] createDirectoryAtPath:walker
                              withIntermediateDirectories:YES
                                               attributes:nil
                                                    error:NULL];
    WriteExecutable([walker stringByAppendingPathComponent:@"Wombat"],
                    [NSString stringWithFormat:@"#!/bin/sh\npwd -P > %@\n", where]);
    PASS([GWLauncher startApplication:walker inDirectory:@"/usr"] && WaitForFile(where) &&
             [Slurp(where) isEqualToString:[@"/usr" stringByResolvingSymlinksInPath]],
         "S-PREF-402 an application started in a folder runs there");
    NSString *bad = [dir stringByAppendingPathComponent:@"Numbat.app"];
    [[NSFileManager defaultManager] createDirectoryAtPath:bad
                              withIntermediateDirectories:YES
                                               attributes:nil
                                                    error:NULL];
    WriteExecutable([bad stringByAppendingPathComponent:@"Numbat"], @"#!/bin/sh\nexit 4\n");
    PASS([GWLauncher openFile:bad], "opening the bundle itself starts it");
    PASS(WaitFor(AlertSeen, 5) && Contains(AlertMessage(), @"\"Numbat\" exited with status 4."),
         "with the launcher watching it");
    [Alerts removeAllObjects];
    NSString *broken = [dir stringByAppendingPathComponent:@"Broken.app"];
    [[NSFileManager defaultManager] createDirectoryAtPath:broken
                              withIntermediateDirectories:YES
                                               attributes:nil
                                                    error:NULL];
    PASS(![GWLauncher openFile:broken], "S-SHELL-106 a bundle with no program does not start");
    PASS(WaitFor(AlertSeen, 5) &&
             [[[Alerts firstObject] objectAtIndex:0] isEqual:@"Application Failed to Launch"] &&
             [AlertMessage() isEqual:@"The application \"Broken\" could not be launched."],
         "S-SHELL-106 and says it could not be launched");
    [Alerts removeAllObjects];
    [@"#!/bin/sh\n" writeToFile:[broken stringByAppendingPathComponent:@"Broken"]
                     atomically:NO
                       encoding:NSUTF8StringEncoding
                          error:NULL];
    PASS(![GWLauncher launchApplication:broken] && WaitFor(AlertSeen, 5) &&
             Contains(AlertMessage(), @"\"Broken\" could not be launched"),
         "S-SHELL-106 so does one whose program cannot be run");
    [Alerts removeAllObjects];
    END_SET("applications (S-SHELL-104, S-SHELL-105)")

    START_SET("S-VIEW-365 every file open of a stationery pad opens a copy")
    /* The rule sits in the launcher, where the viewer, the Dock stack, Look
     * Inside and the desktop all pass, so none of them opens the pad. */
    NSString *padArgs = [dir stringByAppendingPathComponent:@"pad-args.txt"];
    NSString *padApp = [dir stringByAppendingPathComponent:@"Pad.app"];
    [[NSFileManager defaultManager] createDirectoryAtPath:padApp
                              withIntermediateDirectories:YES
                                               attributes:nil
                                                    error:NULL];
    WriteExecutable([padApp stringByAppendingPathComponent:@"Pad"],
                    [NSString stringWithFormat:@"#!/bin/sh\necho \"$@\" > %@\nsleep 1\n", padArgs]);
    NSString *pad = [dir stringByAppendingPathComponent:@"Letter.txt"];
    [@"Dear" writeToFile:pad atomically:NO encoding:NSUTF8StringEncoding error:NULL];
    NSMutableData *info = [NSMutableData dataWithLength:32];
    ((unsigned char *)[info mutableBytes])[9] = GWFinderFlagStationery & 0xFF;
    ((unsigned char *)[info mutableBytes])[8] = (GWFinderFlagStationery >> 8) & 0xFF;
    GWWriteFinderInfo(pad, info);
    PASS([GWLauncher openFile:pad withApplication:padApp], "a pad is opened by the launcher");
    PASS(WaitForFile(padArgs), "the application starts");
    NSString *copy = [dir stringByAppendingPathComponent:@"Letter copy.txt"];
    PASS([Slurp(padArgs) isEqualToString:[@"-GSFilePath " stringByAppendingString:copy]],
         "and is given the copy, not the pad (%s)", [Slurp(padArgs) UTF8String]);
    PASS([[NSFileManager defaultManager] fileExistsAtPath:copy], "which exists beside the pad");
    END_SET("S-VIEW-365 every file open of a stationery pad opens a copy")

    START_SET("programs and desktop entries (S-SHELL-108, S-SHELL-109, S-SHELL-140)")
    NSString *mark = [dir stringByAppendingPathComponent:@"ran"];
    NSString *script = [dir stringByAppendingPathComponent:@"script.sh"];
    WriteExecutable(script, [NSString stringWithFormat:@"#!/bin/sh\necho x > %@\n", mark]);
    PASS(![GWLauncher isProgramFile:script] && [GWLauncher opensAsText:script],
         "a script is opened as text, not run");
    PASS(![GWLauncher opensAsText:@"/bin/sh"], "a binary program is no script");
    PASS([GWLauncher isProgramFile:@"/bin/sh"], "a program of this system runs");
    PASS(![GWLauncher isProgramFile:dir], "a folder is no program");
    NSString *entry = [dir stringByAppendingPathComponent:@"thing.desktop"];
    [[NSString stringWithFormat:@"[Desktop Entry]\nType=Application\nName=Thing\n"
                                @"Exec=%@ %%U\n",
                                script] writeToFile:entry
                                         atomically:NO
                                           encoding:NSUTF8StringEncoding
                                              error:NULL];
    PASS(![GWLauncher isProgramFile:entry] && [GWLauncher opensAsText:entry],
         "a desktop entry without the executable bit is only text");
    chmod([entry fileSystemRepresentation], 0755);
    PASS([GWLauncher isProgramFile:entry], "an executable desktop entry with a program is one");
    PASS([GWLauncher runProgramFile:entry] > 0, "running it starts its command");
    PASS(WaitForFile(mark), "which runs");
    NSString *missing = [dir stringByAppendingPathComponent:@"missing.desktop"];
    [@"[Desktop Entry]\nType=Application\nName=Gone\nTryExec=no-such-program-x1\nExec=true\n"
        writeToFile:missing
         atomically:NO
           encoding:NSUTF8StringEncoding
              error:NULL];
    chmod([missing fileSystemRepresentation], 0755);
    PASS(![GWLauncher isProgramFile:missing] && [GWLauncher opensAsText:missing],
         "an entry whose TryExec is missing is no program");
    END_SET("programs and desktop entries (S-SHELL-108, S-SHELL-109, S-SHELL-140)")

    START_SET("programs without the executable bit (S-SHELL-117 to S-SHELL-119)")
    NSMutableArray *questions = [NSMutableArray array];
    __block BOOL answer = NO;
    [GWLauncher setQuestionHandler:^BOOL(NSString *title, NSString *message, NSString *action) {
      [questions addObject:@[ title, message, action ]];
      return answer;
    }];
    struct stat info;
    NSString *unmarked = [dir stringByAppendingPathComponent:@"unmarked"];
    /* A program that fails at once: its early failure alert shows that it
     * ran, and only then. */
    [[NSFileManager defaultManager] copyItemAtPath:([[NSFileManager defaultManager] fileExistsAtPath:@"/bin/false"]
                                                        ? @"/bin/false"
                                                        : @"/bin/test")
                                            toPath:unmarked error:NULL];
    chmod([unmarked fileSystemRepresentation], 0644);
    [Alerts removeAllObjects];
    PASS(![GWLauncher isProgramFile:unmarked], "a program without its bit is not run as it is");
    PASS(![GWLauncher openFile:unmarked], "opening it does not open it at once");
    Spin(1.5);
    PASS([questions count] == 1, "the user is asked");
    PASS_EQUAL([[questions firstObject] objectAtIndex:0], @"unmarked could not be opened",
               "titled as a launch that failed");
    PASS(Contains([[questions firstObject] objectAtIndex:1], @"not marked as executable"),
         "saying why");
    PASS_EQUAL([[questions firstObject] objectAtIndex:2], @"Mark as Executable and Open",
               "offering to mark it and open it");
    stat([unmarked fileSystemRepresentation], &info);
    PASS((info.st_mode & 07777) == 0644 && [Alerts count] == 0,
         "declined, the file is left as it was and nothing runs");
    answer = YES;
    [questions removeAllObjects];
    [GWLauncher openFile:unmarked];
    PASS(WaitFor(AlertSeen, 8), "agreed, the program runs (it fails at once, as it should)");
    PASS_EQUAL([[Alerts firstObject] objectAtIndex:0], @"Application Error",
               "its own failure is what is told");
    stat([unmarked fileSystemRepresentation], &info);
    PASS((info.st_mode & 07777) == 0744, "only the owner's bit was added (mode %o)",
         (unsigned)(info.st_mode & 07777));
    [Alerts removeAllObjects];
    [questions removeAllObjects];
    [GWLauncher openFile:unmarked];
    PASS(WaitFor(AlertSeen, 8) && [questions count] == 0, "the next time it just runs");

    NSString *library = nil;
    for (NSString *candidate in
         @[ @"/lib/x86_64-linux-gnu/libm.so.6", @"/lib/libm.so.6", @"/usr/lib/libm.so" ]) {
      if ([[NSFileManager defaultManager] fileExistsAtPath:candidate]) {
        library = candidate;
        break;
      }
    }
    if (library != nil) {
      NSString *copy = [dir stringByAppendingPathComponent:@"libthing"];
      /* The file itself: the name is a link to it on some systems. */
      [[NSFileManager defaultManager] copyItemAtPath:[library stringByResolvingSymlinksInPath]
                                              toPath:copy
                                               error:NULL];
      chmod([copy fileSystemRepresentation], 0755);
      [Alerts removeAllObjects];
      [questions removeAllObjects];
      PASS(![GWLauncher isProgramFile:copy], "a library with the executable bit is no program");
      [GWLauncher openFile:copy];
      PASS(WaitFor(AlertSeen, 5) && [questions count] == 0, "opening it tells, and asks nothing");
      PASS_EQUAL(AlertMessage(),
                 @"\"libthing\" is a shared library, not a program, and cannot be opened.",
                 "that it is a library");
      Spin(1.0);
      PASS([Alerts count] == 1, "and it is not run");
      chmod([copy fileSystemRepresentation], 0644);
      [Alerts removeAllObjects];
      [GWLauncher openFile:copy];
      PASS(WaitFor(AlertSeen, 5) && [questions count] == 0,
           "nor is one without the bit offered a mark");
      stat([copy fileSystemRepresentation], &info);
      PASS((info.st_mode & 07777) == 0644, "and it is left as it was");
    }

    NSString *alien = [dir stringByAppendingPathComponent:@"alien"];
    NSMutableData *alienElf = [NSMutableData dataWithLength:128];
    unsigned char *a = [alienElf mutableBytes];
    memcpy(a,
           "\x7f"
           "ELF",
           4);
    a[4] = 2;
    a[5] = 1;
    a[6] = 1;
    a[16] = 2;    /* a fixed-address program */
    a[18] = 0x0f; /* for the processor 9999, which none is */
    a[19] = 0x27;
    [alienElf writeToFile:alien atomically:NO];
    chmod([alien fileSystemRepresentation], 0644);
    [Alerts removeAllObjects];
    [questions removeAllObjects];
    [GWLauncher openFile:alien];
    PASS(WaitFor(AlertSeen, 5) && [questions count] == 0,
         "a foreign program without its bit is refused, not offered a mark");
    PASS(Contains(AlertMessage(), @"cannot run on this system"), "as any foreign program is");
    stat([alien fileSystemRepresentation], &info);
    PASS((info.st_mode & 07777) == 0644, "and it is left as it was");
    [GWLauncher setQuestionHandler:nil];
    END_SET("programs without the executable bit (S-SHELL-117 to S-SHELL-119)")

    START_SET("missing libraries (S-SHELL-126 to S-SHELL-128)")
    NSMutableArray *offers = [NSMutableArray array];
    NSMutableArray *searched = [NSMutableArray array];
    NSMutableArray *handed = [NSMutableArray array];
    __block BOOL install = YES;
    __block NSArray *providers = @[ @"wtp-provider" ];
    [GWLibraryOffer
        setQuestionHandler:^BOOL(NSString *message, NSString *information, NSString *action) {
          [offers addObject:@[ message, information, action ?: @"" ]];
          return install;
        }];
    [GWLibraryOffer setResolver:^NSArray *(NSString *library) {
      [searched addObject:library];
      return providers;
    }];
    [GWLibraryOffer setHandOffHandler:^BOOL(NSString *request) {
      [handed addObject:request];
      return YES;
    }];
    NSString *glibc = @"echo 'sh: error while loading shared libraries: libwtpgone.so.1: cannot "
                      @"open shared object file: No such file or directory' >&2; exit 127";
    [Alerts removeAllObjects];
    PASS(RunSh(glibc) == GWLaunchStarted, "a program that misses a library starts");
    NSDate *until = [NSDate dateWithTimeIntervalSinceNow:5];
    while ([handed count] == 0 && [until timeIntervalSinceNow] > 0) {
      Spin(0.05);
    }
    PASS([offers count] == 1, "the user is offered the missing library");
    PASS([Alerts count] == 0, "instead of the crash alert");
    NSArray *offer = [offers firstObject];
    PASS(Contains([offer objectAtIndex:0], @"\"sh\" cannot be opened"),
         "the alert names the program");
    PASS(Contains([offer objectAtIndex:1], @"libwtpgone.so.1") &&
             Contains([offer objectAtIndex:1], @"wtp-provider"),
         "and the library and the package that provides it");
    PASS_EQUAL([offer objectAtIndex:2], @"Install", "it offers to install it");
    PASS_EQUAL(searched, @[ @"libwtpgone.so.1" ], "the system is searched for the library");
    NSString *request = [handed firstObject];
    PASS_EQUAL([request lastPathComponent], @"sh.plist", "PackageManager gets a request");
    PASS_EQUAL([[NSDictionary dictionaryWithContentsOfFile:request] objectForKey:@"packages"],
               @[ @"wtp-provider" ], "that lists the package");

    /* An application that declares its packages is taken at its word. */
    [offers removeAllObjects];
    [searched removeAllObjects];
    [handed removeAllObjects];
    NSString *bundle = [dir stringByAppendingPathComponent:@"WtpNeedy.app"];
    [[NSFileManager defaultManager]
              createDirectoryAtPath:[bundle stringByAppendingPathComponent:@"Resources"]
        withIntermediateDirectories:YES
                         attributes:nil
                              error:NULL];
    [@{
      @"packages" : @[ @"wtp-declared" ]
    } writeToFile:[bundle stringByAppendingPathComponent:@"Resources/Dependencies.plist"]
        atomically:NO];
    NSString *needy = [bundle stringByAppendingPathComponent:@"WtpNeedy"];
    WriteExecutable(needy, @"#!/bin/sh\necho 'Error loading shared library libwtpgone.so.1: No "
                           @"such file or directory (needed by WtpNeedy)' >&2\nexit 127\n");
    PASS([GWLauncher launchProgramAtPath:needy arguments:@[] directory:nil] == GWLaunchStarted,
         "an application that misses a library starts");
    until = [NSDate dateWithTimeIntervalSinceNow:5];
    while ([handed count] == 0 && [until timeIntervalSinceNow] > 0) {
      Spin(0.05);
    }
    PASS([searched count] == 0, "an application's Dependencies.plist needs no search");
    PASS_EQUAL([[handed firstObject] lastPathComponent], @"WtpNeedy.plist",
               "the request is named after the application");
    PASS_EQUAL(
        [[NSDictionary dictionaryWithContentsOfFile:[handed firstObject]] objectForKey:@"packages"],
        @[ @"wtp-declared" ], "and lists the packages it declares");

    /* Declined, nothing is handed over; with no package, nothing is offered. */
    [offers removeAllObjects];
    [handed removeAllObjects];
    install = NO;
    RunSh(glibc);
    until = [NSDate dateWithTimeIntervalSinceNow:5];
    while ([offers count] == 0 && [until timeIntervalSinceNow] > 0) {
      Spin(0.05);
    }
    Spin(0.3);
    PASS([offers count] == 1 && [handed count] == 0, "Cancel hands nothing to PackageManager");
    [offers removeAllObjects];
    install = YES;
    providers = @[];
    RunSh(glibc);
    until = [NSDate dateWithTimeIntervalSinceNow:5];
    while ([offers count] == 0 && [until timeIntervalSinceNow] > 0) {
      Spin(0.05);
    }
    Spin(0.3);
    PASS([offers count] == 1 && [[[offers firstObject] objectAtIndex:2] length] == 0,
         "a library no package is known for is only reported");
    PASS([handed count] == 0 && [Alerts count] == 0, "with nothing to install and no crash alert");
    [Alerts removeAllObjects];
    RunSh(@"echo './x: symbol lookup error: ./x: undefined symbol: f' >&2; exit 127");
    WaitFor(AlertSeen, 5);
    PASS_EQUAL([[Alerts firstObject] objectAtIndex:0], @"Application Error",
               "any other failure keeps the crash alert");
    /* S-SHELL-129: a helper program that is not installed gets the same offer. */
    [offers removeAllObjects];
    [searched removeAllObjects];
    [handed removeAllObjects];
    providers = @[ @"wtp-tool-package" ];
    NSString *said = GWMissingProgramMessage(@"wtptool", @"Mounting needs %@, which is missing.");
    PASS(![GWLibraryOffer offerTitle:@"Mount" text:@"The server did not answer."],
         "an ordinary failure is left to its own alert");
    NSString *failure = [NSString stringWithFormat:@"It failed: %@", said];
    PASS([GWLibraryOffer offerTitle:@"Mount" text:failure], "a missing helper program is offered");
    until = [NSDate dateWithTimeIntervalSinceNow:5];
    while ([handed count] == 0 && [until timeIntervalSinceNow] > 0) {
      Spin(0.05);
    }
    PASS_EQUAL(searched, @[ @"wtptool" ], "the system is searched for the program");
    PASS([offers count] == 1 && [[[offers firstObject] objectAtIndex:0] isEqual:@"Mount"] &&
             Contains([[offers firstObject] objectAtIndex:1], said) &&
             Contains([[offers firstObject] objectAtIndex:1], @"wtp-tool-package"),
         "the alert keeps its own words and names the package");
    PASS_EQUAL([[handed firstObject] lastPathComponent], @"wtptool.plist",
               "PackageManager gets a request named after the program");
    PASS_EQUAL(
        [[NSDictionary dictionaryWithContentsOfFile:[handed firstObject]] objectForKey:@"packages"],
        @[ @"wtp-tool-package" ], "that lists its package");
    [Alerts removeAllObjects];
    [GWLibraryOffer setQuestionHandler:nil];
    [GWLibraryOffer setResolver:nil];
    [GWLibraryOffer setHandOffHandler:nil];
    END_SET("missing libraries (S-SHELL-126 to S-SHELL-128)")

    START_SET("addresses (S-SHELL-317, S-SHELL-318)")
    [Alerts removeAllObjects];
    NSString *xdg = [dir stringByAppendingPathComponent:@"xdg"];
    NSString *apps = [xdg stringByAppendingPathComponent:@"share/applications"];
    [[NSFileManager defaultManager] createDirectoryAtPath:apps
                              withIntermediateDirectories:YES
                                               attributes:nil
                                                    error:NULL];
    NSString *seen = [dir stringByAppendingPathComponent:@"url.txt"];
    NSString *browser = [dir stringByAppendingPathComponent:@"browser"];
    WriteExecutable(
        browser,
        [NSString stringWithFormat:@"#!/bin/sh\necho \"$@|$QT_SCALE_FACTOR\" > %@\n", seen]);
    [[NSString
        stringWithFormat:@"[Desktop Entry]\nType=Application\nName=B\nExec=%@ --new %%u\n", browser]
        writeToFile:[apps stringByAppendingPathComponent:@"b.desktop"]
         atomically:NO
           encoding:NSUTF8StringEncoding
              error:NULL];
    [@"[Default Applications]\nx-scheme-handler/zzweb=b.desktop\n"
        writeToFile:[xdg stringByAppendingPathComponent:@"mimeapps.list"]
         atomically:NO
           encoding:NSUTF8StringEncoding
              error:NULL];
    [GWLauncher setURLEnvironment:@{
      @"HOME" : dir,
      @"XDG_CONFIG_HOME" : xdg,
      @"XDG_CONFIG_DIRS" : @"/nonexistent",
      @"XDG_DATA_HOME" : [xdg stringByAppendingPathComponent:@"share"],
      @"XDG_DATA_DIRS" : @"/nonexistent",
      @"PATH" : @"/bin:/usr/bin"
    }];
    PASS([GWLauncher openURL:[NSURL URLWithString:@"zzweb://host/p?a=1&b=2"]],
         "an address with a registered handler starts it");
    PASS(WaitForFile(seen), "which runs");
    PASS([Slurp(seen) isEqualToString:@"--new zzweb://host/p?a=1&b=2|1"],
         "with the address as one argument and the launch environment");
    Spin(0.3);
    PASS([Alerts count] == 0, "and no alert");
    [[NSFileManager defaultManager] removeItemAtPath:seen error:NULL];
    NSString *shortcut = [dir stringByAppendingPathComponent:@"Saved.url"];
    [@"[InternetShortcut]\r\nURL=zzweb://saved/link\r\n" writeToFile:shortcut
                                                          atomically:NO
                                                            encoding:NSUTF8StringEncoding
                                                               error:NULL];
    PASS([GWLauncher openFile:shortcut], "S-SHELL-141 opening a location file opens its link");
    PASS(WaitForFile(seen) && [Slurp(seen) isEqualToString:@"--new zzweb://saved/link|1"],
         "in the handler of the link, not as a document");
    PASS(![GWLauncher openURL:[NSURL URLWithString:@"zznone://x"]],
         "an address nobody handles fails");
    PASS(WaitFor(AlertSeen, 5) && Contains([[Alerts firstObject] objectAtIndex:0], @"zznone"),
         "and the user is told");
    [Alerts removeAllObjects];
    [GWLauncher setURLEnvironment:nil];
    END_SET("addresses (S-SHELL-317, S-SHELL-318)")

    [[NSFileManager defaultManager] removeItemAtPath:dir error:NULL];
  }
  return 0;
}
