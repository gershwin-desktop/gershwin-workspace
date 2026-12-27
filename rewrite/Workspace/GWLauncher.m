/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWLauncher.h"
#import "GWAlert.h"
#import "GWAppIdentity.h"
#import "GWClassicOpen.h"
#import "GWLibraryOffer.h"
#import "GWLocalization.h"
#import "GWOpenQueue.h"
#import "GWStationery.h"
#import "GWTerminalChoice.h"
#import <AppKit/AppKit.h>
#import <GWCore/GWCore.h>
#import <GWPlatform/GWPlatform.h>
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>

/* How much of the stderr the alert shows; the log keeps all of it. */
static const NSUInteger TailLines = 20;
static const NSUInteger TailBytes = 4000;

NSString *const GWLauncherWillStartApplicationNotification =
    @"GWLauncherWillStartApplicationNotification";
NSString *const GWLauncherDidStartApplicationNotification =
    @"GWLauncherDidStartApplicationNotification";

static void (^AlertHandler)(NSString *, NSString *) = nil;
static void (^QueueLogHandler)(NSString *) = nil;
/* Runs the rounds of the open queue while files wait (S-SHELL-152). */
static NSTimer *QueueTimer = nil;
static BOOL (^QuestionHandler)(NSString *, NSString *, NSString *) = nil;
static NSDictionary *URLEnvironment = nil;

/* What the application delegate answers for a link (S-NET-206); declared
 * here so that the launcher does not link the network commands. */
@protocol GWLinkOpening <NSObject>
- (BOOL)application:(NSApplication *)application openURL:(NSURL *)url;
@end

/* One watched launch: the task, when it started and where its stderr goes. */
@interface GWLaunchWatch : NSObject
@property (nonatomic, strong) NSTask *task;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *logPath;
@property (nonatomic, strong) NSDate *started;
/* The size of the log when this launch began: older runs share the file. */
@property (nonatomic) unsigned long long logOffset;
@end

@implementation GWLaunchWatch
@synthesize task, name, logPath, started, logOffset;
@end

@interface GWLauncher ()
+ (NSMutableSet *)watches;
+ (NSMutableDictionary *)starting;
+ (GWOpenQueue *)openQueue;
+ (NSMutableDictionary *)launchIDs;
@end

@implementation GWLauncher

#pragma mark - State

+ (NSMutableSet *)watches
{
  static NSMutableSet *set;
  if (set == nil) {
    set = [[NSMutableSet alloc] init];
  }
  return set;
}

/* Application path -> the task that was started for it. */
+ (NSMutableDictionary *)starting
{
  static NSMutableDictionary *table;
  if (table == nil) {
    table = [[NSMutableDictionary alloc] init];
  }
  return table;
}

/* Process id to the launch ID it was started with. */
+ (NSMutableDictionary *)launchIDs
{
  static NSMutableDictionary *table;
  if (table == nil) {
    table = [[NSMutableDictionary alloc] init];
  }
  return table;
}

+ (NSString *)launchIDOfProcess:(int)pid
{
  return [[self launchIDs] objectForKey:@(pid)];
}

+ (GWOpenQueue *)openQueue
{
  static GWOpenQueue *queue;
  if (queue == nil) {
    queue = [[GWOpenQueue alloc] init];
  }
  return queue;
}

+ (void)setAlertHandler:(void (^)(NSString *, NSString *))handler
{
  AlertHandler = [handler copy];
}

+ (void)setQuestionHandler:(BOOL (^)(NSString *, NSString *, NSString *))handler
{
  QuestionHandler = [handler copy];
}

+ (void)setQueueLogHandler:(void (^)(NSString *))handler
{
  QueueLogHandler = [handler copy];
}

+ (NSArray *)toolkitTable
{
  static NSArray *table;
  static BOOL read;
  if (!read) {
    read = YES;
    NSString *path = [[NSBundle mainBundle] pathForResource:@"ToolkitEnvironment" ofType:@"plist"];
    table = [NSArray arrayWithContentsOfFile:path];
    /* Without it no started program shows its menus in Menu, which looks
     * like a fault of the program: an incomplete install says so here. */
    if (table == nil) {
      NSLog(@"Launch: the toolkit table %@ cannot be read; started programs get no menu "
            @"modules (S-SHELL-103)",
            path ?: @"ToolkitEnvironment.plist (not in the application's resources)");
    }
  }
  return table;
}

+ (NSString *)logPathForProgramNamed:(NSString *)name
{
  NSArray *folders = NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSUserDomainMask, YES);
  NSString *library = [folders firstObject] ?: NSTemporaryDirectory();
  NSString *folder = [[library stringByAppendingPathComponent:@"Logs"]
      stringByAppendingPathComponent:@"Workspace"];
  [[NSFileManager defaultManager] createDirectoryAtPath:folder
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  return [folder stringByAppendingPathComponent:[name stringByAppendingPathExtension:@"log"]];
}

#pragma mark - Alerts

/* The alert is scheduled from a timer in the default mode: a modal loop
 * started inside a performer would hold up the redraws queued with it
 * (Q-B-0067, S-SHELL-124). */
+ (void)scheduleAlertWithTitle:(NSString *)title message:(NSString *)message
{
  NSDictionary *info = @{ @"title" : title ?: @"", @"message" : message ?: @"" };
  [NSTimer scheduledTimerWithTimeInterval:0
                                   target:self
                                 selector:@selector(showAlert:)
                                 userInfo:info
                                  repeats:NO];
}

+ (void)showAlert:(NSTimer *)timer
{
  NSDictionary *info = [timer userInfo];
  if (AlertHandler != nil) {
    AlertHandler([info objectForKey:@"title"], [info objectForKey:@"message"]);
    return;
  }
  /* A failed launch warns, under the system's caution sign as the classic alert does. */
  GWRunAlertWithPicture([info objectForKey:@"title"], [info objectForKey:@"message"],
                        @[ GWLocalized(@"OK", @"button") ], 0, [NSImage imageNamed:@"NSCaution"]);
}

#pragma mark - Programs without their bit

/* The question of a program that is not marked as executable
 * (S-SHELL-117), from a timer like every alert of the launcher
 * (S-SHELL-124).  Nothing changes unless the user agrees. */
+ (void)scheduleMarkQuestionForProgram:(NSString *)path
{
  [NSTimer scheduledTimerWithTimeInterval:0
                                   target:self
                                 selector:@selector(askToMark:)
                                 userInfo:path
                                  repeats:NO];
}

+ (void)askToMark:(NSTimer *)timer
{
  NSString *path = [timer userInfo];
  NSString *name = [path lastPathComponent];
  NSString *title = GWLaunchFailureTitle(name);
  NSString *message =
      GWExecutableOpeningMessage(GWExecutableOpeningAskToMark, name, GWExecutableRoleProgram);
  BOOL agreed;
  if (QuestionHandler != nil) {
    agreed = QuestionHandler(title, message, GWCoreLocalizedString(GWMarkExecutableButton));
  }
  else {
    /* Cancel comes first, so it is the default: the safe answer is the
     * one Return gives. */
    agreed =
        GWRunAlert(
            title, message,
            @[ GWLocalized(@"Cancel", @"button"), GWCoreLocalizedString(GWMarkExecutableButton) ],
            0) == 1;
  }
  if (!agreed) {
    return;
  }
  /* The file is read again: it may have changed while the user decided,
   * and only a program of this system is marked (S-SHELL-111, S-SHELL-119). */
  if (GWExecutableRoleOfFile(path) != GWExecutableRoleProgram ||
      GWClassifyExecutableAtPath(path, NULL) == GWBinaryKindForeign) {
    return;
  }
  NSString *error = nil;
  if (!GWMarkOwnerExecutable(path, &error)) {
    [self scheduleAlertWithTitle:title message:GWMarkExecutableFailedMessage(name, error)];
    return;
  }
  [self runProgramFile:path];
}

/* What opening an ELF file that is not run as it is does (S-SHELL-117,
 * S-SHELL-118).  YES when it was handled here (asked, told, or opened in
 * the application that claims it); NO for a file that is no ELF file. */
+ (BOOL)openExecutableFile:(NSString *)path handled:(BOOL *)opened
{
  GWExecutableRole role =
      [self isRegularFile:path] ? GWExecutableRoleOfFile(path) : GWExecutableRoleNone;
  if (role == GWExecutableRoleNone) {
    return NO;
  }
  NSString *claimed = nil, *type = nil;
  [[NSWorkspace sharedWorkspace] getInfoForFile:path application:&claimed type:&type];
  GWExecutableFacts facts = GWExecutableFactsOfFile(path, role);
  facts.claimed = claimed != nil;
  NSString *what = nil;
  facts.foreign = GWClassifyExecutableAtPath(path, &what) == GWBinaryKindForeign;
  GWExecutableOpening opening = GWDecideExecutableOpening(facts);
  NSString *name = [path lastPathComponent];
  *opened = NO;
  switch (opening) {
    case GWExecutableOpeningAsDocument:
      return NO;
    case GWExecutableOpeningRun:
      *opened = [self runProgramFile:path] > 0;
      break;
    case GWExecutableOpeningInApplication:
      *opened = [self openFile:path withApplication:claimed];
      break;
    case GWExecutableOpeningRefuseForeign:
      [self scheduleAlertWithTitle:GWLaunchFailureTitle(name)
                           message:GWForeignBinaryMessage(name, what)];
      break;
    case GWExecutableOpeningAskToMark:
      [self scheduleMarkQuestionForProgram:path];
      break;
    case GWExecutableOpeningNotOwner:
    case GWExecutableOpeningReadOnly:
    case GWExecutableOpeningNotAllowed:
    case GWExecutableOpeningNotAProgram:
      [self scheduleAlertWithTitle:GWLaunchFailureTitle(name)
                           message:GWExecutableOpeningMessage(opening, name, role)];
      break;
  }
  return YES;
}

#pragma mark - Programs

/* The stderr goes to an append-mode file, not to a pipe: a child that
 * cannot drain a pipe stalls its own interface, and nothing here would
 * have to wait on a reader (S-SHELL-121).  nil when the file cannot be
 * opened; the child then inherits the stderr of Workspace. */
+ (NSFileHandle *)openLog:(NSString *)path
{
  int fd = open([path fileSystemRepresentation], O_WRONLY | O_CREAT | O_APPEND, 0600);
  if (fd < 0) {
    return nil;
  }
  return [[NSFileHandle alloc] initWithFileDescriptor:fd closeOnDealloc:YES];
}

+ (GWLaunchOutcome)startProgramAtPath:(NSString *)path
                                 name:(NSString *)name
                            arguments:(NSArray *)arguments
                            directory:(NSString *)directory
                                 task:(NSTask **)startedTask
{
  NSFileManager *files = [NSFileManager defaultManager];
  if (path == nil || ![files isExecutableFileAtPath:path]) {
    return GWLaunchFailed;
  }
  NSString *what = nil;
  if (GWClassifyExecutableAtPath(path, &what) == GWBinaryKindForeign) {
    /* A Linux program on a BSD, a program of another processor: it would
     * fail without a word, so the user is told what it is instead. */
    [self scheduleAlertWithTitle:GWLaunchFailureTitle(name)
                         message:GWForeignBinaryMessage(name, what)];
    return GWLaunchRefused;
  }

  NSTask *task = [[NSTask alloc] init];
  [task setLaunchPath:path];
  [task setArguments:arguments ?: @[]];
  if (directory != nil) {
    [task setCurrentDirectoryPath:directory];
  }
  /* Every launch gets an ID of its own that the processes a wrapper forks
   * inherit, so the Dock knows them as this launch's (S-DOCK-070). */
  static unsigned long launches;
  NSString *launchID =
      [NSString stringWithFormat:@"%d-%.0f-%lu", (int)getpid(),
                                 [NSDate timeIntervalSinceReferenceDate], ++launches];
  NSMutableDictionary *environment = [GWLaunchEnvironmentFor(
      [[NSProcessInfo processInfo] environment], [self toolkitTable],
      [[GWSettings sharedSettings] scaleFactor], GWProgramIsSetID(path), nil) mutableCopy];
  [environment setObject:launchID forKey:GWLaunchIDVariable];
  [task setEnvironment:environment];
  NSString *log = [self logPathForProgramNamed:name];
  NSFileHandle *handle = [self openLog:log];
  unsigned long long offset = [[[[NSFileManager defaultManager] attributesOfItemAtPath:log
                                                                                 error:NULL]
      objectForKey:NSFileSize] unsignedLongLongValue];
  if (handle != nil) {
    [task setStandardError:handle];
  }
  @try {
    [task launch];
  }
  @catch (NSException *exception) {
    NSLog(@"Launch: %@ did not start: %@", path, [exception reason]);
    return GWLaunchFailed;
  }
  /* NSTask gives no hook between fork and exec, so the child cannot lower
   * its own score before it runs.  Writing the file of the new process
   * right after the launch leaves it a few milliseconds with the score it
   * inherited, which is harmless: the kernel decides under memory pressure,
   * not at start (S-SHELL-130). */
  GWResetOOMScore([task processIdentifier]);
  [self noteLaunchID:launchID ofProcess:[task processIdentifier]];

  GWLaunchWatch *watch = [[GWLaunchWatch alloc] init];
  watch.task = task;
  watch.name = name;
  watch.logPath = handle != nil ? log : nil;
  watch.started = [NSDate date];
  watch.logOffset = offset;
  [[self watches] addObject:watch];
  [[NSNotificationCenter defaultCenter] addObserver:self
                                           selector:@selector(taskDidTerminate:)
                                               name:NSTaskDidTerminateNotification
                                             object:task];
  [self performSelector:@selector(watchExpired:)
             withObject:watch
             afterDelay:GWLaunchWatchSeconds + 0.5];
  if (startedTask != NULL) {
    *startedTask = task;
  }
  return GWLaunchStarted;
}

/* The table keeps the launches whose processes still run, once it grows. */
+ (void)noteLaunchID:(NSString *)launchID ofProcess:(int)pid
{
  NSMutableDictionary *table = [self launchIDs];
  if ([table count] >= 64) {
    for (NSNumber *known in [table allKeys]) {
      if (![GWProcessTree processIsRunning:[known intValue]]) {
        [table removeObjectForKey:known];
      }
    }
  }
  [table setObject:launchID forKey:@(pid)];
}

+ (GWLaunchWatch *)watchOfTask:(NSTask *)task
{
  for (GWLaunchWatch *watch in [self watches]) {
    if (watch.task == task) {
      return watch;
    }
  }
  return nil;
}

/* The task-termination notice detects the exit: no thread waits in the
 * process table (S-SHELL-120). */
+ (void)taskDidTerminate:(NSNotification *)note
{
  NSTask *task = [note object];
  GWLaunchWatch *watch = [self watchOfTask:task];
  if (watch == nil) {
    return;
  }
  NSTimeInterval elapsed = -[watch.started timeIntervalSinceNow];
  BOOL signalled = [task terminationReason] == NSTaskTerminationReasonUncaughtSignal;
  int status = [task terminationStatus];
  if (GWLaunchFailureWanted(elapsed, status, signalled)) {
    NSData *captured = [self logDataOfWatch:watch];
    NSString *tail = GWStderrTail(captured, TailLines, TailBytes);
    NSArray *libraries = signalled ? nil : GWMissingLibrariesInLoaderOutput(tail);
    if ([libraries count] > 0) {
      /* The program never ran, so this is no crash: the user is offered
       * what is missing instead (S-SHELL-126). */
      [GWLibraryOffer offerLibraries:libraries forProgram:watch.name atPath:[task launchPath]];
      [self endWatch:watch keepLog:YES];
      return;
    }
    [self scheduleAlertWithTitle:GWLocalized(@"Application Error", @"alert title")
                         message:GWLaunchFailureMessage(watch.name, status, signalled, tail)];
    [self endWatch:watch keepLog:YES];
    return;
  }
  [self endWatch:watch keepLog:NO];
}

/* What this launch wrote to the log, not what earlier runs left in it. */
+ (NSData *)logDataOfWatch:(GWLaunchWatch *)watch
{
  NSData *all = watch.logPath != nil ? [NSData dataWithContentsOfFile:watch.logPath] : nil;
  if ([all length] <= watch.logOffset) {
    return nil;
  }
  return [all subdataWithRange:NSMakeRange((NSUInteger)watch.logOffset,
                                           [all length] - (NSUInteger)watch.logOffset)];
}

+ (void)watchExpired:(GWLaunchWatch *)watch
{
  if ([[self watches] containsObject:watch]) {
    [self endWatch:watch keepLog:NO];
  }
}

/* A log that stayed empty is not worth a file. */
+ (void)endWatch:(GWLaunchWatch *)watch keepLog:(BOOL)keep
{
  [[NSNotificationCenter defaultCenter] removeObserver:self
                                                  name:NSTaskDidTerminateNotification
                                                object:watch.task];
  [NSObject cancelPreviousPerformRequestsWithTarget:self
                                           selector:@selector(watchExpired:)
                                             object:watch];
  if (!keep && watch.logPath != nil) {
    NSDictionary *attributes = [[NSFileManager defaultManager] attributesOfItemAtPath:watch.logPath
                                                                                error:NULL];
    if ([[attributes objectForKey:NSFileSize] unsignedLongLongValue] == 0) {
      [[NSFileManager defaultManager] removeItemAtPath:watch.logPath error:NULL];
    }
  }
  [[self watches] removeObject:watch];
}

+ (GWLaunchOutcome)launchProgramAtPath:(NSString *)path
                             arguments:(NSArray *)arguments
                             directory:(NSString *)directory
{
  return [self startProgramAtPath:path
                             name:[path lastPathComponent]
                        arguments:arguments
                        directory:directory
                             task:NULL];
}

#pragma mark - Program files

+ (GWDesktopEntry *)desktopEntryOfFile:(NSString *)path
{
  /* Only the executable bit makes a launcher of it (S-SHELL-140): a
   * downloaded file must not run under a name and picture of its choice. */
  return [[path pathExtension] isEqualToString:@"desktop"] &&
                 [[NSFileManager defaultManager] isExecutableFileAtPath:path]
             ? [GWDesktopEntry entryAtPath:path desktopID:nil]
             : nil;
}

/* The type is followed through links, and only a plain file is read. */
+ (BOOL)isRegularFile:(NSString *)path
{
  struct stat info;
  return stat([path fileSystemRepresentation], &info) == 0 && S_ISREG(info.st_mode);
}

+ (BOOL)isProgramFile:(NSString *)path
{
  if (![self isRegularFile:path]) {
    return NO;
  }
  GWDesktopEntry *entry = [self desktopEntryOfFile:path];
  if (entry != nil) {
    return GWDesktopLaunchCommand(entry, [[NSProcessInfo processInfo] environment]) != nil;
  }
  return [[NSFileManager defaultManager] isExecutableFileAtPath:path] &&
         GWExecutableRoleOfFile(path) == GWExecutableRoleProgram;
}

+ (BOOL)opensAsText:(NSString *)path
{
  if (![self isRegularFile:path]) {
    return NO;
  }
  if ([[path pathExtension] isEqualToString:@"desktop"]) {
    return YES;
  }
  NSFileHandle *file = [NSFileHandle fileHandleForReadingAtPath:path];
  NSData *head = [file readDataOfLength:2];
  [file closeFile];
  return [head length] == 2 && memcmp([head bytes], "#!", 2) == 0;
}

+ (int)runProgramFile:(NSString *)path
{
  NSString *name = [path lastPathComponent];
  NSString *program = path;
  NSArray *arguments = @[];
  NSString *directory = nil;
  GWDesktopEntry *entry = [self desktopEntryOfFile:path];
  if (entry != nil) {
    name = [name stringByDeletingPathExtension];
    NSArray *words = GWDesktopLaunchCommand(entry, [[NSProcessInfo processInfo] environment]);
    if (words == nil) {
      return 0;
    }
    BOOL folder = NO;
    if ([entry workingPath] != nil &&
        [[NSFileManager defaultManager] fileExistsAtPath:[entry workingPath] isDirectory:&folder] &&
        folder) {
      directory = [entry workingPath];
    }
    if ([entry terminal]) {
      NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
      NSString *preference = [defaults stringForKey:@"defxterm"];
      program = GWTerminalProgram(preference);
      if (program == nil) {
        [self scheduleAlertWithTitle:GWLaunchFailureTitle(name)
                             message:[NSString
                                         stringWithFormat:
                                             GWLocalized(@"The terminal program \"%@\" cannot be "
                                                         @"found.",
                                                         @"alert: program"),
                                             GWTerminalProgramName(preference)]];
        return 0;
      }
      NSArray *terminal = GWTerminalArguments([defaults stringForKey:@"defaultxtermargs"]);
      arguments = [[terminal arrayByAddingObject:@"-e"] arrayByAddingObjectsFromArray:words];
    }
    else {
      program = [words objectAtIndex:0];
      arguments = [words subarrayWithRange:NSMakeRange(1, [words count] - 1)];
    }
  }
  NSTask *task = nil;
  if ([self startProgramAtPath:program
                          name:name
                     arguments:arguments
                     directory:directory
                          task:&task] != GWLaunchStarted) {
    return 0;
  }
  return [task processIdentifier];
}

+ (void)decorateLauncher:(GWItem *)item
{
  GWDesktopEntry *entry = [self desktopEntryOfFile:item.path];
  item.launcherName = [entry name];
  item.launcherIcon = GWDesktopIconPath(
      [entry icon], GWXDGDataDirectories([[NSProcessInfo processInfo] environment]));
}

#pragma mark - Applications

+ (NSString *)bundlePathOfApplication:(NSString *)application
{
  NSString *path = [application isAbsolutePath]
                       ? application
                       : [[NSWorkspace sharedWorkspace] fullPathForApplication:application];
  return [path stringByStandardizingPath];
}

/* The bundles of the applications NSWorkspace lists as running.  Entries
 * that are no application descriptions are passed over, so a malformed
 * list cannot end a launch with an exception. */
static NSSet *LaunchedBundlePaths(void)
{
  NSMutableSet *paths = [NSMutableSet set];
  id list = [[NSWorkspace sharedWorkspace] launchedApplications];
  if (![list isKindOfClass:[NSArray class]]) {
    return paths;
  }
  for (id info in list) {
    id path =
        [info isKindOfClass:[NSDictionary class]] ? [info objectForKey:@"NSApplicationPath"] : nil;
    if ([path isKindOfClass:[NSString class]]) {
      [paths addObject:[path stringByStandardizingPath]];
    }
  }
  return paths;
}

+ (BOOL)isRunning:(NSString *)bundlePath
{
  return bundlePath != nil && [LaunchedBundlePaths() containsObject:bundlePath];
}

/* The process started here for this application while it runs, else nil.
 * It is kept for as long as it runs, not only while it starts: a program
 * that never announces itself, such as a plain X11 program in a bundle,
 * must not be started again each time it is opened (S-SHELL-150). */
+ (NSTask *)startedTaskOf:(NSString *)bundlePath
{
  NSTask *task = [[[self starting] objectForKey:bundlePath] objectForKey:@"task"];
  if (task != nil && ![task isRunning]) {
    [[self starting] removeObjectForKey:bundlePath];
    return nil;
  }
  return task;
}

/* YES while a process started here for this application runs and the
 * application is not listed as running. */
+ (BOOL)isStarting:(NSString *)bundlePath
{
  return [self startedTaskOf:bundlePath] != nil;
}

/* Its windows come forward at once, whether or not it can be asked yet:
 * the user sees that the request arrived, and a program that never
 * answers comes forward as it always did (S-SHELL-154). */
+ (void)bringForward:(NSString *)bundlePath
{
  NSTask *task = [self startedTaskOf:bundlePath];
  if (task != nil) {
    [[GWWindowServer sharedServer] activateApplicationWithPid:[task processIdentifier]
                                             startedProcesses:nil];
  }
}

/* A bundle whose program is missing or cannot run, a damaged or half-copied
 * application, says so as the old application does (S-SHELL-106). */
+ (void)alertApplicationFailed:(NSString *)bundle
{
  NSString *name = [[bundle lastPathComponent] stringByDeletingPathExtension];
  [self scheduleAlertWithTitle:GWLocalized(@"Application Failed to Launch", @"alert title")
                       message:[NSString stringWithFormat:GWLocalized(@"The application \"%@\" "
                                                                      @"could not be launched.",
                                                                      @"alert: application"),
                                                          name]];
}

/* Starts a new process of the application with the arguments the system's
 * own launch would pass, in directory when it is not nil. */
+ (BOOL)startApplication:(NSString *)application
               arguments:(NSArray *)arguments
               directory:(NSString *)directory
{
  NSWorkspace *workspace = [NSWorkspace sharedWorkspace];
  NSString *binary = [workspace locateApplicationBinary:application];
  NSString *bundle = [self bundlePathOfApplication:application];
  BOOL folder = NO;
  if (bundle == nil ||
      ![[NSFileManager defaultManager] fileExistsAtPath:bundle isDirectory:&folder] || !folder) {
    return NO;
  }
  if (binary == nil) {
    [self alertApplicationFailed:bundle];
    return NO;
  }
  NSString *name = [[bundle lastPathComponent] stringByDeletingPathExtension];
  NSDictionary *launch = @{ @"NSApplicationName" : name, @"NSApplicationPath" : bundle };
  NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
  [center postNotificationName:GWLauncherWillStartApplicationNotification
                        object:self
                      userInfo:launch];
  [[workspace notificationCenter] postNotificationName:NSWorkspaceWillLaunchApplicationNotification
                                                object:workspace
                                              userInfo:@{
                                                @"NSApplicationName" : name,
                                                @"NSApplicationPath" : bundle,
                                              }];
  NSTask *task = nil;
  GWLaunchOutcome outcome = [self startProgramAtPath:binary
                                                name:name
                                           arguments:arguments
                                           directory:directory
                                                task:&task];
  NSMutableDictionary *started = [launch mutableCopy];
  [started setObject:@(outcome == GWLaunchStarted ? [task processIdentifier] : 0)
              forKey:@"NSApplicationProcessIdentifier"];
  NSString *launchID = [self launchIDOfProcess:[task processIdentifier]];
  if (outcome == GWLaunchStarted && launchID != nil) {
    [started setObject:launchID forKey:@"GWLaunchID"];
  }
  [center postNotificationName:GWLauncherDidStartApplicationNotification
                        object:self
                      userInfo:started];
  if (outcome != GWLaunchStarted) {
    /* A refused program has told the user why already. */
    if (outcome == GWLaunchFailed) {
      [self alertApplicationFailed:bundle];
    }
    return NO;
  }
  [[self starting] setObject:@{ @"task" : task, @"since" : [NSDate date] } forKey:bundle];
  return YES;
}

+ (BOOL)launchApplication:(NSString *)application
{
  return [self launchApplication:application arguments:nil];
}

+ (BOOL)launchApplication:(NSString *)application arguments:(NSArray *)arguments
{
  if ([self isProgramFile:application]) {
    return [self runProgramFile:application] > 0;
  }
  NSString *bundle = [self bundlePathOfApplication:application];
  if (bundle == nil) {
    return NO;
  }
  if ([self isRunning:bundle]) {
    /* Its own route brings the copy that runs to the front (S-DOCK-014). */
    return [[NSWorkspace sharedWorkspace] launchApplication:application];
  }
  if ([self isStarting:bundle]) {
    [self bringForward:bundle];
    return YES;
  }
  return [self startApplication:application arguments:arguments directory:nil];
}

+ (BOOL)startApplication:(NSString *)application inDirectory:(NSString *)directory
{
  return [self bundlePathOfApplication:application] != nil && [self startApplication:application
                                                                           arguments:nil
                                                                           directory:directory];
}

+ (BOOL)openFile:(NSString *)path
{
  return [self openFile:path withApplication:nil];
}

+ (BOOL)openFile:(NSString *)path withApplication:(NSString *)application
{
  /* Every file open of the program ends here, so a stationery pad opens as
   * a fresh copy, never itself, whoever asks (S-VIEW-365).  nil: no copy
   * could be made, and the pad is not opened in its place. */
  path = GWStationeryOpenTarget(path);
  if (path == nil) {
    return NO;
  }
  NSWorkspace *workspace = [NSWorkspace sharedWorkspace];
  /* An application opened as a file starts like one, watched (S-SHELL-100). */
  BOOL folder = NO;
  if (application == nil && [[path pathExtension] isEqualToString:@"app"] &&
      [[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&folder] && folder) {
    return [self launchApplication:path];
  }
  if (application == nil) {
    /* A location file opens the link it holds (S-SHELL-141). */
    NSString *link = [GWLocationFile linkOfFileAtPath:path];
    NSURL *url = link != nil ? [NSURL URLWithString:link] : nil;
    if (url != nil) {
      return [self openURL:url];
    }
    /* Classic archives, fork files and applications. */
    if (GWOpenClassicPath(path)) {
      return YES;
    }
    if ([self isProgramFile:path]) {
      return [self runProgramFile:path] > 0;
    }
    BOOL opened = NO;
    if ([self openExecutableFile:path handled:&opened]) {
      return opened;
    }
    /* A classic application or document, or a classic disk image. */
    if (GWOpensInClassicEnvironment(path)) {
      return [self openFile:path withApplication:GWClassicApplication()];
    }
    NSString *claimed = nil, *type = nil;
    [workspace getInfoForFile:path application:&claimed type:&type];
    /* A script or a desktop file nobody claims is read, not run. */
    if (claimed == nil && [self opensAsText:path]) {
      claimed = [workspace getBestAppInRole:nil forExtension:@"txt"];
    }
    if (claimed == nil) {
      /* Nobody claims it: the system's own handling of such files. */
      return [workspace openFile:path];
    }
    application = claimed;
  }
  NSString *bundle = [self bundlePathOfApplication:application];
  if (bundle == nil) {
    return [workspace openFile:path withApplication:application];
  }
  return [self open:[GWQueuedOpen openOfKind:GWOpenKindFile target:path application:application]
      inApplication:bundle];
}

+ (BOOL)openTempFile:(NSString *)path
{
  return [self openTempFile:path withApplication:nil];
}

+ (BOOL)openTempFile:(NSString *)path withApplication:(NSString *)application
{
  NSWorkspace *workspace = [NSWorkspace sharedWorkspace];
  if (application == nil) {
    NSString *type = nil;
    [workspace getInfoForFile:path application:&application type:&type];
  }
  NSString *bundle = application != nil ? [self bundlePathOfApplication:application] : nil;
  if (bundle == nil) {
    /* Nobody claims it: the system's own handling of such files. */
    return [workspace openTempFile:path];
  }
  return [self open:[GWQueuedOpen openOfKind:GWOpenKindTempFile target:path application:application]
      inApplication:bundle];
}

#pragma mark - Handing over

/* The arguments the system's own launch passes for what is opened. */
+ (NSArray *)launchArgumentsOf:(GWQueuedOpen *)open
{
  switch (open.kind) {
    case GWOpenKindFile:
      return @[ @"-GSFilePath", open.target ];
    case GWOpenKindTempFile:
      return @[ @"-GSTempPath", open.target ];
    case GWOpenKindURL:
      return @[ @"-GSOpenURL", open.target ];
  }
  return nil;
}

/* The one way a file, temporary file or address reaches an application
 * that is a bundle (S-SHELL-150, S-SHELL-151).  Files that wait for it
 * come first, so a new one joins them, even when it could be asked by now.
 * An application that runs gets it at once; one whose process lives but
 * cannot be asked yet gets it once it can; else it is started with it. */
+ (BOOL)open:(GWQueuedOpen *)open inApplication:(NSString *)bundle
{
  if ([[self openQueue] isWaitingForApplication:bundle]) {
    [self queue:open forApplication:bundle];
    return YES;
  }
  if ([self isRunning:bundle]) {
    return [self deliver:open];
  }
  if ([self isStarting:bundle]) {
    [self queue:open forApplication:bundle];
    return YES;
  }
  return [self startApplication:open.application
                      arguments:[self launchArgumentsOf:open]
                      directory:nil];
}

+ (void)queue:(GWQueuedOpen *)open forApplication:(NSString *)bundle
{
  [[self openQueue] addOpen:open forApplication:bundle];
  [self bringForward:bundle];
  [self scheduleQueueRounds];
}

/* Hands over to an application that runs; NSWorkspace does the
 * distributed-object part. */
+ (BOOL)deliver:(GWQueuedOpen *)open
{
  NSWorkspace *workspace = [NSWorkspace sharedWorkspace];
  switch (open.kind) {
    case GWOpenKindFile:
      return [workspace openFile:open.target withApplication:open.application];
    case GWOpenKindTempFile:
      return [workspace openTempFile:open.target];
    case GWOpenKindURL:
      return [workspace openURL:[NSURL URLWithString:open.target]];
  }
  return NO;
}

/* The rounds run from a timer on the main run loop, also while a modal
 * panel is up; nothing waits for the application (S-SHELL-152). */
+ (void)scheduleQueueRounds
{
  if (QueueTimer != nil) {
    return;
  }
  QueueTimer = [NSTimer timerWithTimeInterval:GWOpenQueueInterval
                                       target:self
                                     selector:@selector(queueRound:)
                                     userInfo:nil
                                      repeats:YES];
  [[NSRunLoop mainRunLoop] addTimer:QueueTimer forMode:NSDefaultRunLoopMode];
  [[NSRunLoop mainRunLoop] addTimer:QueueTimer forMode:NSModalPanelRunLoopMode];
}

+ (void)queueRound:(NSTimer *)timer
{
  /* The list is read once a round, not once for each application. */
  NSSet *listed = LaunchedBundlePaths();
  BOOL waiting = [[self openQueue]
      serviceWithState:^GWOpenTargetState(NSString *bundle) {
        NSDictionary *entry = [[self starting] objectForKey:bundle];
        NSDate *since = [entry objectForKey:@"since"];
        return GWOpenTargetStateOf([listed containsObject:bundle], [self isStarting:bundle],
                                   since != nil ? -[since timeIntervalSinceNow] : 0);
      }
      deliver:^(GWQueuedOpen *open) {
        [self deliver:open];
      }
      giveUp:^(NSString *bundle, NSArray *opens, GWOpenTargetState why) {
        NSString *line = GWOpenQueueGiveUpMessage(bundle, opens, why);
        if (QueueLogHandler != nil) {
          QueueLogHandler(line);
        }
        else {
          NSLog(@"%@", line);
        }
      }];
  if (!waiting && timer == QueueTimer) {
    [QueueTimer invalidate];
    QueueTimer = nil;
  }
}

#pragma mark - Addresses

+ (void)setURLEnvironment:(NSDictionary *)environment
{
  URLEnvironment = [environment copy];
}

+ (BOOL)openURL:(NSURL *)url
{
  NSString *address = [url absoluteString];
  NSString *scheme = [[url scheme] lowercaseString];
  if ([url isFileURL]) {
    return [self openFile:[url path]];
  }
  if ([scheme length] == 0) {
    return NO;
  }
  /* sftp links are the application's own (S-NET-206): its delegate shows
   * the dialog, and the scheme it declares must never lead the lookup
   * below back to this process. */
  if ([scheme isEqual:@"sftp"]) {
    id<GWLinkOpening> delegate = (id<GWLinkOpening>)[NSApp delegate];
    return [delegate respondsToSelector:@selector(application:openURL:)] &&
           [delegate application:NSApp openURL:url];
  }
  /* A GNUstep application that declares the scheme in its bundle wins
   * (S-SHELL-302).  The workspace's list of them is its own cache; the
   * freedesktop files below are read again on every call. */
  NSWorkspace *workspace = [NSWorkspace sharedWorkspace];
  NSString *application = [workspace getBestAppInRole:nil forScheme:scheme];
  NSString *bundle = application != nil ? [self bundlePathOfApplication:application] : nil;
  if (bundle != nil) {
    return [self open:[GWQueuedOpen openOfKind:GWOpenKindURL target:address application:application]
        inApplication:bundle];
  }

  NSDictionary *environment = URLEnvironment ?: [[NSProcessInfo processInfo] environment];
  NSArray *words = nil;
  GWDesktopEntry *entry = GWURLHandlerForURL(address, environment, &words);
  if (entry == nil) {
    [self scheduleAlertWithTitle:GWNoURLHandlerTitle(scheme)
                         message:GWNoURLHandlerMessage(address)];
    return NO;
  }
  NSString *directory = [entry workingPath];
  BOOL isFolder = NO;
  if (directory != nil && !([[NSFileManager defaultManager] fileExistsAtPath:directory
                                                                 isDirectory:&isFolder] &&
                            isFolder)) {
    directory = nil;
  }
  /* The same start as any program: environment, foreign binary check and
   * the alert when it fails at once (S-SHELL-317). */
  return [self launchProgramAtPath:[words objectAtIndex:0]
                         arguments:[words subarrayWithRange:NSMakeRange(1, [words count] - 1)]
                         directory:directory] == GWLaunchStarted;
}

@end
