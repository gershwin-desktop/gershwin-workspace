/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWGitExtension.h"
#import "GWAlert.h"
#import "GWGitRules.h"
#import "GWLocalization.h"
#import <GWCoreServices/GWCoreServices.h>

/* Local commands end within this time or are stopped; pull and push talk
 * to a server and get longer (S-EXT-103). */
static const NSTimeInterval LocalTimeout = 60;
static const NSTimeInterval NetworkTimeout = 300;
/* A tree's count is read again at most this often, and only while its
 * icon is drawn (S-EXT-106). */
static const NSTimeInterval CountLifetime = 10;
static const NSUInteger MostCountRuns = 4;
/* Trees watched for changes made outside Workspace (S-EXT-107); the
 * least recently counted goes first. */
static const NSUInteger MostWatchedTrees = 16;
/* Beyond this many paths looked at, the ones whose answer is too old to be
 * used are forgotten: a session draws icons without end. */
static const NSUInteger MostTops = 4096;

#pragma mark - Threads of the extension

/* A thread that runs nothing but its run loop, for as long as the process
 * does.  git runs and tree watches are made on such threads: GNUstep hands
 * a task's end to the thread that launched it, so that thread must never
 * end (S-OPS-708). */
@interface GWGitThread : NSObject
/* The thread every tree is watched on.  A recursive watch visits each
 * folder of the tree as it is made, which takes seconds in a large tree;
 * made on the main thread, it held up every click meanwhile, the Dock's
 * too (S-EXT-107). */
+ (NSThread *)watchThread;
/* The thread git runs on: it is started, its output read and counted
 * there, so the main thread never waits for git or for a pipe (S-EXT-111).
 * Not the watch thread, which may be busy for seconds making a watch. */
+ (NSThread *)runThread;
@end

@implementation GWGitThread

/* Asked on the main thread only. */
+ (NSThread *)threadNamed:(NSString *)name
{
  static NSMutableDictionary *threads;
  if (threads == nil) {
    threads = [NSMutableDictionary dictionary];
  }
  NSThread *thread = [threads objectForKey:name];
  if (thread == nil) {
    thread = [[NSThread alloc] initWithTarget:self selector:@selector(run:) object:nil];
    [thread setName:name];
    [thread start];
    [threads setObject:thread forKey:name];
  }
  return thread;
}

+ (NSThread *)watchThread
{
  return [self threadNamed:@"GWGitWatch"];
}

+ (NSThread *)runThread
{
  return [self threadNamed:@"GWGitRun"];
}

- (void)keepWaiting:(NSTimer *)timer
{
}

+ (void)run:(id)unused
{
  /* A run loop with nothing to wait for returns at once; the timer keeps
   * it waiting while there is nothing to do. */
  NSTimer *timer = [NSTimer timerWithTimeInterval:1e6
                                           target:[[GWGitThread alloc] init]
                                         selector:@selector(keepWaiting:)
                                         userInfo:nil
                                          repeats:YES];
  [[NSRunLoop currentRunLoop] addTimer:timer forMode:NSDefaultRunLoopMode];
  while (YES) {
    @autoreleasepool {
      [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate distantFuture]];
    }
  }
}

@end

#pragma mark - One run of git

/* Runs git on the run thread with its output, both streams, read there as
 * it comes, so a large output never blocks git, and the application never
 * waits for git (S-EXT-111).  Only the end goes to the main thread. */
@interface GWGitRun : NSObject
/* Called on the main thread; started is NO when git could not be started. */
@property (nonatomic, copy) void (^completion)
    (BOOL started, int status, NSData *output, BOOL timedOut);
/* When set, the output is handed over in pieces as it comes, on the run
 * thread, and not kept; the handler returns YES to say it has seen enough,
 * and git is stopped (S-EXT-109).  The output given to the completion is
 * then empty. */
@property (nonatomic, copy) BOOL (^chunkHandler)(NSData *chunk);
- (void)runGit:(NSString *)git
     arguments:(NSArray *)arguments
        inTree:(NSString *)root
       timeout:(NSTimeInterval)timeout;
@end

@implementation GWGitRun {
  /* Set on the main thread before the run starts, then read only. */
  NSString *_git;
  NSArray *_arguments;
  NSString *_root;
  NSTimeInterval _timeout;
  /* The run thread's alone while git runs. */
  NSTask *_task;
  NSData *_output;
  NSTimer *_timer;
  BOOL _read;
  BOOL _ended;
  BOOL _timedOut;
  /* Kept alive until the run is over; nobody else holds a run. */
  GWGitRun *_keepAlive;
}

- (void)runGit:(NSString *)git
     arguments:(NSArray *)arguments
        inTree:(NSString *)root
       timeout:(NSTimeInterval)timeout
{
  _git = [git copy];
  _arguments = [arguments copy];
  _root = [root copy];
  _timeout = timeout;
  _keepAlive = self;
  [self performSelector:@selector(startOnRunThread)
               onThread:[GWGitThread runThread]
             withObject:nil
          waitUntilDone:NO];
}

- (void)startOnRunThread
{
  NSPipe *pipe = [NSPipe pipe];
  _task = [[NSTask alloc] init];
  [_task setLaunchPath:_git];
  [_task setArguments:_arguments];
  [_task setCurrentDirectoryPath:_root];
  [_task setEnvironment:GWGitEnvironment([[NSProcessInfo processInfo] environment])];
  [_task setStandardInput:[NSFileHandle fileHandleWithNullDevice]];
  [_task setStandardOutput:pipe];
  [_task setStandardError:pipe];
  NSFileHandle *reader = [pipe fileHandleForReading];
  NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
  BOOL streaming = _chunkHandler != nil;
  [center addObserver:self
             selector:streaming ? @selector(chunkRead:) : @selector(outputRead:)
                 name:streaming ? NSFileHandleReadCompletionNotification
                                : NSFileHandleReadToEndOfFileCompletionNotification
               object:reader];
  [center addObserver:self
             selector:@selector(taskEnded:)
                 name:NSTaskDidTerminateNotification
               object:_task];
  @try {
    [_task launch];
  }
  @catch (NSException *exception) {
    [center removeObserver:self];
    [self performSelectorOnMainThread:@selector(deliver:) withObject:nil waitUntilDone:NO];
    return;
  }
  if (streaming) {
    [reader readInBackgroundAndNotify];
  }
  else {
    [reader readToEndOfFileInBackgroundAndNotify];
  }
  _timer = [NSTimer scheduledTimerWithTimeInterval:_timeout
                                            target:self
                                          selector:@selector(timedOut:)
                                          userInfo:nil
                                           repeats:NO];
}

- (void)timedOut:(NSTimer *)timer
{
  _timer = nil;
  _timedOut = YES;
  if ([_task isRunning]) {
    [_task terminate];
  }
}

- (void)outputRead:(NSNotification *)note
{
  _output = [[note userInfo] objectForKey:NSFileHandleNotificationDataItem];
  _read = YES;
  [self finishIfDone];
}

- (void)chunkRead:(NSNotification *)note
{
  NSData *chunk = [[note userInfo] objectForKey:NSFileHandleNotificationDataItem];
  if ([chunk length] == 0) {
    _read = YES;
    [self finishIfDone];
    return;
  }
  if (_chunkHandler(chunk)) {
    /* Enough: git need not list the rest.  Nothing more is read; the run
     * is over when git has ended. */
    if ([_task isRunning]) {
      [_task terminate];
    }
    _read = YES;
    [self finishIfDone];
    return;
  }
  [[note object] readInBackgroundAndNotify];
}

- (void)taskEnded:(NSNotification *)note
{
  _ended = YES;
  [self finishIfDone];
}

- (void)finishIfDone
{
  if (!_read || !_ended) {
    return;
  }
  [_timer invalidate];
  _timer = nil;
  [[NSNotificationCenter defaultCenter] removeObserver:self];
  NSDictionary *end = @{
    @"status" : @([_task terminationStatus]),
    @"output" : _output ?: [NSData data],
    @"timedOut" : @(_timedOut)
  };
  [self performSelectorOnMainThread:@selector(deliver:) withObject:end waitUntilDone:NO];
}

/* On the main thread; end is nil when git could not be started. */
- (void)deliver:(NSDictionary *)end
{
  void (^completion)(BOOL, int, NSData *, BOOL) = _completion;
  _completion = nil;
  if (completion != nil) {
    completion(end != nil, [[end objectForKey:@"status"] intValue],
               [end objectForKey:@"output"] ?: [NSData data],
               [[end objectForKey:@"timedOut"] boolValue]);
  }
  _keepAlive = nil;
}

@end

#pragma mark - Watching a tree

@class GWGitExtension;
@class GWGitWatch;

@interface GWGitExtension ()
- (void)changeInTree:(NSString *)root folders:(NSArray *)folders;
- (void)watchFailed:(GWGitWatch *)watch;
@end

/* One event stream over one working tree (S-EXT-107), made, run and
 * stopped on the watch thread; what it sees is handed to the owner on the
 * main thread. */
@interface GWGitWatch : NSObject
@property (nonatomic, copy) NSString *root;
@property (nonatomic, weak) GWGitExtension *owner;
- (void)start;
- (void)stopWatching;
- (void)deliver:(NSArray *)folders;
@end

static void GWGitWatchCallback(ConstFSEventStreamRef stream, void *info, size_t count, void *paths,
                               const FSEventStreamEventFlags flags[],
                               const FSEventStreamEventId ids[])
{
  GWGitWatch *watch = (__bridge GWGitWatch *)info;
  NSMutableArray *folders = [NSMutableArray array];
  for (size_t i = 0; i < count; i++) {
    NSString *folder = [NSString stringWithUTF8String:((char **)paths)[i]];
    if (folder != nil) {
      [folders addObject:[folder stringByStandardizingPath]];
    }
  }
  [watch performSelectorOnMainThread:@selector(deliver:) withObject:folders waitUntilDone:NO];
}

@implementation GWGitWatch {
  /* The watch thread's alone. */
  FSEventStreamRef _stream;
  /* The main thread's alone: events still on their way are dropped. */
  BOOL _stopped;
}

- (void)start
{
  [self performSelector:@selector(startOnWatchThread)
               onThread:[GWGitThread watchThread]
             withObject:nil
          waitUntilDone:NO];
}

- (void)startOnWatchThread
{
  FSEventStreamContext context = { 0, (__bridge void *)self, NULL, NULL, NULL };
  _stream = FSEventStreamCreate(GW_ALLOCATOR_DEFAULT, GWGitWatchCallback, &context,
                                GW_CF_ARRAY(@[ _root ]),
                                kFSEventStreamEventIdSinceNow, 1.0, kFSEventStreamCreateFlagNone);
  if (_stream == NULL) {
    [self performSelectorOnMainThread:@selector(failed) withObject:nil waitUntilDone:NO];
    return;
  }
  FSEventStreamScheduleWithRunLoop(_stream, GW_CF_RUNLOOP([NSRunLoop currentRunLoop]),
                                   GW_RUNLOOP_DEFAULT_MODE);
  if (!FSEventStreamStart(_stream)) {
    [self stopOnWatchThread];
    [self performSelectorOnMainThread:@selector(failed) withObject:nil waitUntilDone:NO];
  }
}

- (void)failed
{
  if (!_stopped) {
    [_owner watchFailed:self];
  }
}

- (void)deliver:(NSArray *)folders
{
  if (!_stopped) {
    [_owner changeInTree:_root folders:folders];
  }
}

/* Queued after the start, so it finds the stream the start made. */
- (void)stopWatching
{
  _stopped = YES;
  [self performSelector:@selector(stopOnWatchThread)
               onThread:[GWGitThread watchThread]
             withObject:nil
          waitUntilDone:NO];
}

- (void)stopOnWatchThread
{
  if (_stream != NULL) {
    FSEventStreamStop(_stream);
    FSEventStreamInvalidate(_stream);
    FSEventStreamRelease(_stream);
    _stream = NULL;
  }
}

@end

#pragma mark - The extension

@implementation GWGitExtension {
  NSString *_git;
  __weak id<GWExtensionHost> _host;
  /* Side in points -> the emblem drawn for it. */
  NSMutableDictionary *_emblems;
  /* Tree -> @[ count, date read ]. */
  NSMutableDictionary *_counts;
  NSMutableSet *_counting;
  /* Tree -> the number of changes seen, so a count overtaken by one is
   * known. */
  NSMutableDictionary *_generations;
  /* Path -> @[ is a tree's top, date looked ]. */
  NSMutableDictionary *_tops;
  /* Parent folder -> paths still to look at, while its thread runs. */
  NSMutableDictionary *_looking;
  /* Tree -> GWGitWatch, the most recently counted last in _watchOrder. */
  NSMutableDictionary *_watches;
  NSMutableArray *_watchOrder;
  /* Output windows stay while shown. */
  NSMutableArray *_windows;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil) {
    NSString *search = [[[NSProcessInfo processInfo] environment] objectForKey:@"PATH"];
    _git = GWGitFindExecutable(@"git", search ?: @"/usr/local/bin:/usr/bin:/bin");
    _counts = [NSMutableDictionary dictionary];
    _counting = [NSMutableSet set];
    _generations = [NSMutableDictionary dictionary];
    _tops = [NSMutableDictionary dictionary];
    _looking = [NSMutableDictionary dictionary];
    _watches = [NSMutableDictionary dictionary];
    _watchOrder = [NSMutableArray array];
    _windows = [NSMutableArray array];
  }
  return self;
}

- (void)extensionDidLoadWithHost:(id<GWExtensionHost>)host
{
  _host = host;
}

#pragma mark Menu

- (BOOL)extensionCanHandlePaths:(NSArray *)paths
{
  /* Without git there is nothing the menu could do (S-EXT-101); a folder in
   * no tree offers the commands that make one (S-EXT-110). */
  return _git != nil && (GWGitCommonWorkTree(paths) != nil || GWGitOffersInitClone(paths));
}

- (NSMenuItem *)menuItemFor:(GWGitCommand)command selection:(NSDictionary *)selection
{
  NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:GWGitCommandTitle(command)
                                                action:@selector(runCommand:)
                                         keyEquivalent:@""];
  [item setTarget:self];
  [item setTag:command];
  [item setRepresentedObject:selection];
  return item;
}

- (void)extensionAppendToContextMenu:(NSMenu *)menu forPaths:(NSArray *)paths
{
  NSString *root = GWGitCommonWorkTree(paths);
  if (root == nil) {
    [self appendPlainFolderMenuTo:menu forFolder:[paths firstObject]];
    return;
  }
  BOOL hasFiles = NO;
  for (NSString *path in paths) {
    BOOL folder = NO;
    hasFiles = hasFiles ||
               ![[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&folder] ||
               !folder;
  }
  NSDictionary *selection = @{ @"root" : root, @"paths" : GWGitRelativePaths(paths, root) };
  NSMenu *submenu = [[NSMenu alloc] initWithTitle:@"Git"];
  BOOL first = YES;
  for (NSArray *group in GWGitMenuGroups(hasFiles)) {
    if (!first) {
      [submenu addItem:(NSMenuItem *)[NSMenuItem separatorItem]];
    }
    first = NO;
    for (NSNumber *number in group) {
      GWGitCommand command = (GWGitCommand)[number integerValue];
      NSMenuItem *item = [self menuItemFor:command selection:selection];
      [submenu addItem:item];
      if (command == GWGitCommandBranch) {
        NSMenu *branches = [[NSMenu alloc] initWithTitle:GWGitCommandTitle(command)];
        for (NSNumber *each in GWGitBranchCommands()) {
          [branches addItem:[self menuItemFor:(GWGitCommand)[each integerValue]
                                    selection:selection]];
        }
        [item setAction:NULL];
        [submenu setSubmenu:branches forItem:item];
      }
    }
  }
  NSMenuItem *top = [[NSMenuItem alloc] initWithTitle:@"Git" action:NULL keyEquivalent:@""];
  [menu addItem:top];
  [menu setSubmenu:submenu forItem:top];
}

/* The Git submenu of a folder in no tree: Initialize and Clone, which run in
 * the folder itself (S-EXT-110). */
- (void)appendPlainFolderMenuTo:(NSMenu *)menu forFolder:(NSString *)folder
{
  if (!GWGitOffersInitClone(folder != nil ? @[ folder ] : @[])) {
    return;
  }
  NSDictionary *selection = @{ @"root" : folder, @"paths" : @[] };
  NSMenu *submenu = [[NSMenu alloc] initWithTitle:@"Git"];
  for (NSNumber *number in GWGitPlainFolderCommands()) {
    [submenu addItem:[self menuItemFor:(GWGitCommand)[number integerValue] selection:selection]];
  }
  NSMenuItem *top = [[NSMenuItem alloc] initWithTitle:@"Git" action:NULL keyEquivalent:@""];
  [menu addItem:top];
  [menu setSubmenu:submenu forItem:top];
}

- (void)runCommand:(NSMenuItem *)sender
{
  @try {
    NSDictionary *selection = [sender representedObject];
    GWGitCommand command = (GWGitCommand)[sender tag];
    NSString *root = [selection objectForKey:@"root"];
    NSArray *paths = [selection objectForKey:@"paths"];
    switch (command) {
      case GWGitCommandTerminal:
        [_host extensionOpenTerminalAtFolder:root];
        return;
      case GWGitCommandClone: {
        NSString *address = [self askCloneAddress];
        if (GWGitArguments(command, @[], address) != nil) {
          [self runCommand:command
                 arguments:GWGitArguments(command, @[], address)
                    inTree:root
                     title:GWGitWindowTitle(command, [root lastPathComponent], address)];
        }
        return;
      }
      case GWGitCommandOpenRemote:
        [self openRemoteOfTree:root];
        return;
      case GWGitCommandSwitchBranch:
        [self switchBranchInTree:root];
        return;
      case GWGitCommandNewBranch:
      case GWGitCommandDeleteBranch: {
        BOOL creating = command == GWGitCommandNewBranch;
        NSString *name = [self
            askBranchTitled:GWGitWindowWord(command)
                     prompt:creating ? GWLocalized(@"Create and check out the branch:", @"prompt")
                                     : GWLocalized(@"Delete the branch:", @"prompt")
                    choices:nil];
        [self runBranchCommand:command named:name inTree:root];
        return;
      }
      case GWGitCommandDiscard:
        /* Changes thrown away are gone: the user says so first (S-EXT-104). */
        if (GWRunAlert(GWLocalized(@"Discard Changes", @"alert title"),
                       GWLocalized(@"The changes to the selected items since the last commit "
                                   @"will be lost. This cannot be undone.",
                                   @"alert"),
                       @[ GWLocalized(@"Cancel", @"button"), GWLocalized(@"Discard", @"button") ],
                       0) != 1) {
          return;
        }
        break;
      case GWGitCommandCommit: {
        BOOL stage = NO;
        NSString *message = [self askCommitMessageForTree:root stageFirst:&stage];
        if (message != nil) {
          [self commit:message inTree:root stageFirst:stage];
        }
        return;
      }
      default:
        break;
    }
    NSArray *arguments = GWGitArguments(command, paths, nil);
    if (arguments != nil) {
      [self runCommand:command arguments:arguments inTree:root];
    }
  }
  @catch (NSException *exception) {
    NSLog(@"Git extension: %@", [exception reason]);
  }
}

/* Commit, after staging everything when the panel says so; a failed
 * staging ends the commit and shows why. */
- (void)commit:(NSString *)message inTree:(NSString *)root stageFirst:(BOOL)stage
{
  NSArray *arguments = GWGitArguments(GWGitCommandCommit, @[], message);
  if (arguments == nil) {
    return;
  }
  if (!stage) {
    [self runCommand:GWGitCommandCommit arguments:arguments inTree:root];
    return;
  }
  [self runQuietly:GWGitCommandStageAll
            inTree:root
            ending:^(int status, NSString *output) {
              if (status != 0) {
                [self showFailure:output ofCommand:GWGitCommandStageAll inTree:root status:status];
                return;
              }
              [self runCommand:GWGitCommandCommit arguments:arguments inTree:root];
            }];
}

/* The branch commands that need a name; nothing runs without one. */
- (void)runBranchCommand:(GWGitCommand)command named:(NSString *)name inTree:(NSString *)root
{
  NSArray *arguments = GWGitArguments(command, @[], name);
  if (arguments != nil) {
    [self runCommand:command arguments:arguments inTree:root];
  }
}

/* Asks for one of the local branches, so the panel lists what git has. */
- (void)switchBranchInTree:(NSString *)root
{
  [self runQuietly:GWGitCommandBranchList
            inTree:root
            ending:^(int status, NSString *output) {
              if (status != 0) {
                [self showFailure:output
                        ofCommand:GWGitCommandSwitchBranch
                           inTree:root
                           status:status];
                return;
              }
              NSMutableArray *branches = [NSMutableArray array];
              for (NSString *line in [output componentsSeparatedByString:@"\n"]) {
                if ([line length] > 0) {
                  [branches addObject:line];
                }
              }
              if ([branches count] == 0) {
                [self->_host extensionShowError:GWLocalized(@"There is no branch yet.", @"alert")
                                          title:GWLocalized(@"Switch Branch", @"alert title")];
                return;
              }
              NSString *name =
                  [self askBranchTitled:GWGitWindowWord(GWGitCommandSwitchBranch)
                                 prompt:GWLocalized(@"Check out the branch:", @"prompt")
                                choices:branches];
              [self runBranchCommand:GWGitCommandSwitchBranch named:name inTree:root];
            }];
}

/* Opens the page of the origin in the web browser. */
- (void)openRemoteOfTree:(NSString *)root
{
  [self runQuietly:GWGitCommandRemoteURL
            inTree:root
            ending:^(int status, NSString *output) {
              NSURL *page = status == 0 ? GWGitRemoteWebURL(output) : nil;
              if (page == nil || ![self->_host extensionOpenURL:page]) {
                [self->_host
                    extensionShowError:GWLocalized(
                                           @"This repository has no remote with a web page.",
                                           @"alert")
                                 title:GWLocalized(@"Open Remote", @"alert title")];
              }
            }];
}

/* A run whose output the extension reads and no window shows. */
- (void)runQuietly:(GWGitCommand)command
            inTree:(NSString *)root
            ending:(void (^)(int status, NSString *output))ending
{
  GWGitRun *run = [[GWGitRun alloc] init];
  __weak GWGitExtension *weakSelf = self;
  run.completion = ^(BOOL started, int status, NSData *output, BOOL timedOut) {
    if (!started) {
      [weakSelf showNotStartedTitled:GWGitCommandTitle(command)];
      return;
    }
    NSString *text = [[NSString alloc] initWithData:output encoding:NSUTF8StringEncoding]
                         ?: [[NSString alloc] initWithData:output
                                                  encoding:NSISOLatin1StringEncoding];
    ending(timedOut ? -1 : status, text ?: @"");
  };
  NSTimeInterval timeout = GWGitCommandUsesNetwork(command) ? NetworkTimeout : LocalTimeout;
  [run runGit:_git arguments:GWGitArguments(command, @[], nil) inTree:root timeout:timeout];
}

- (void)showNotStartedTitled:(NSString *)title
{
  [_host extensionShowError:GWLocalized(@"git could not be started.", @"alert") title:title];
}

- (void)showFailure:(NSString *)output
          ofCommand:(GWGitCommand)command
             inTree:(NSString *)root
             status:(int)status
{
  NSTextView *text = [self showWindowTitled:[self windowTitleOf:command inTree:root]];
  [text setString:[output stringByAppendingFormat:@"\n(git ended with status %d)", status]];
}

- (NSString *)windowTitleOf:(GWGitCommand)command inTree:(NSString *)root
{
  return GWGitWindowTitle(command, [root lastPathComponent], nil);
}

- (void)runCommand:(GWGitCommand)command arguments:(NSArray *)arguments inTree:(NSString *)root
{
  [self runCommand:command
         arguments:arguments
            inTree:root
             title:[self windowTitleOf:command inTree:root]];
}

- (void)runCommand:(GWGitCommand)command
         arguments:(NSArray *)arguments
            inTree:(NSString *)root
             title:(NSString *)title
{
  /* Commands that only change files show a window only when they fail. */
  BOOL quiet = command == GWGitCommandAdd || command == GWGitCommandDiscard;
  NSTextView *text = quiet ? nil : [self showWindowTitled:title];
  [text setString:GWLocalized(@"Running git...", @"status")];
  GWGitRun *run = [[GWGitRun alloc] init];
  __weak GWGitExtension *weakSelf = self;
  run.completion = ^(BOOL started, int status, NSData *output, BOOL timedOut) {
    if (!started) {
      [weakSelf showNotStartedTitled:title];
      return;
    }
    [weakSelf command:title
        endedWithStatus:status
                 output:output
               timedOut:timedOut
                   text:text
                 inTree:root];
  };
  NSTimeInterval timeout = GWGitCommandUsesNetwork(command) ? NetworkTimeout : LocalTimeout;
  [run runGit:_git arguments:arguments inTree:root timeout:timeout];
}

- (void)command:(NSString *)title
    endedWithStatus:(int)status
             output:(NSData *)output
           timedOut:(BOOL)timedOut
               text:(NSTextView *)text
             inTree:(NSString *)root
{
  NSString *result = [[NSString alloc] initWithData:output encoding:NSUTF8StringEncoding]
                         ?: [[NSString alloc] initWithData:output
                                                  encoding:NSISOLatin1StringEncoding];
  if (timedOut) {
    result = [result stringByAppendingString:@"\n(git took too long and was stopped)"];
  }
  else if (status != 0) {
    result = [result stringByAppendingFormat:@"\n(git ended with status %d)", status];
  }
  else if ([result length] == 0) {
    result = @"(no output)";
  }
  if (text == nil && (status != 0 || timedOut)) {
    text = [self showWindowTitled:title];
  }
  [text setString:result ?: @""];
  /* The tree's count may have changed with the command (S-EXT-106); the old
   * number stays on the badge until the recount returns (Q-A-0051). */
  [self markCountStaleInTree:root];
  [_host extensionBadgesDidChange];
}

/* The next drawing of the tree's icons counts again, showing the old number
 * meanwhile instead of a blank badge. */
- (void)markCountStaleInTree:(NSString *)root
{
  /* Init or clone may just have made it a tree. */
  NSArray *top = [_tops objectForKey:root];
  if (top != nil) {
    [_tops setObject:@[ [top objectAtIndex:0], [NSDate distantPast] ] forKey:root];
  }
  NSArray *entry = [_counts objectForKey:root];
  if (entry != nil) {
    [_counts setObject:@[ [entry objectAtIndex:0], [NSDate distantPast] ] forKey:root];
  }
  /* A count still running is now behind. */
  [_generations setObject:@([[self generationOfTree:root] unsignedIntegerValue] + 1) forKey:root];
}

/* A plain window with the output in a fixed-width font. */
- (NSTextView *)showWindowTitled:(NSString *)title
{
  NSPanel *window = [[NSPanel alloc]
      initWithContentRect:NSMakeRect(0, 0, 640, 400)
                styleMask:NSTitledWindowMask | NSClosableWindowMask | NSResizableWindowMask
                  backing:NSBackingStoreBuffered
                    defer:NO];
  [window setTitle:title];
  [window setReleasedWhenClosed:NO];
  [window setHidesOnDeactivate:NO];
  NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:[[window contentView] bounds]];
  [scroll setHasVerticalScroller:YES];
  [scroll setHasHorizontalScroller:YES];
  [scroll setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
  NSTextView *text = [[NSTextView alloc] initWithFrame:[[scroll contentView] bounds]];
  [text setEditable:NO];
  [text setFont:[NSFont userFixedPitchFontOfSize:11]];
  [text setAutoresizingMask:NSViewWidthSizable];
  [scroll setDocumentView:text];
  [window setContentView:scroll];
  [window center];
  [window makeKeyAndOrderFront:nil];
  [_windows addObject:window];
  [[NSNotificationCenter defaultCenter] addObserver:self
                                           selector:@selector(windowWillClose:)
                                               name:NSWindowWillCloseNotification
                                             object:window];
  return text;
}

- (void)windowWillClose:(NSNotification *)note
{
  [[NSNotificationCenter defaultCenter] removeObserver:self
                                                  name:NSWindowWillCloseNotification
                                                object:[note object]];
  [_windows removeObjectIdenticalTo:[note object]];
}

/* Runs a small panel with the content the caller builds, and answers
 * whether the user chose the default button.  Cancel and the escape key
 * end it otherwise. */
- (BOOL)runPanelTitled:(NSString *)title
                  size:(NSSize)size
               content:(void (^)(NSView *content))build
            doneButton:(NSString *)done
        firstResponder:(NSView * (^)(void))responder
{
  NSPanel *panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, size.width, size.height)
                                              styleMask:NSTitledWindowMask
                                                backing:NSBackingStoreBuffered
                                                  defer:NO];
  [panel setTitle:title];
  NSView *content = [panel contentView];
  build(content);
  NSButton *ok = [[NSButton alloc] initWithFrame:NSMakeRect(size.width - 120, 16, 100, 26)];
  [ok setTitle:done];
  [ok setKeyEquivalent:@"\r"];
  [ok setTarget:NSApp];
  [ok setAction:@selector(stopModal)];
  [content addSubview:ok];
  NSButton *cancel = [[NSButton alloc] initWithFrame:NSMakeRect(size.width - 230, 16, 100, 26)];
  [cancel setTitle:GWLocalized(@"Cancel", @"button")];
  [cancel setKeyEquivalent:@"\e"];
  [cancel setTarget:NSApp];
  [cancel setAction:@selector(abortModal)];
  [content addSubview:cancel];
  [panel center];
  NSView *first = responder();
  if (first != nil) {
    [panel makeFirstResponder:first];
  }
  NSInteger answer = [NSApp runModalForWindow:panel];
  [panel orderOut:nil];
  return answer == NSRunStoppedResponse;
}

static NSTextField *PanelLabel(NSString *text, NSRect frame)
{
  NSTextField *label = [[NSTextField alloc] initWithFrame:frame];
  [label setStringValue:text];
  [label setEditable:NO];
  [label setBordered:NO];
  [label setDrawsBackground:NO];
  return label;
}

/* The message of a commit, asked in a small modal panel, with the choice
 * to stage everything first (on, as git add -A); nil when the user cancels
 * or gives none (S-EXT-104). */
- (NSString *)askCommitMessageForTree:(NSString *)root stageFirst:(BOOL *)stage
{
  __block NSTextView *text = nil;
  __block NSButton *staging = nil;
  BOOL done = [self runPanelTitled:GWLocalized(@"Commit Changes", @"window title")
      size:NSMakeSize(420, 230)
      content:^(NSView *content) {
        [content addSubview:PanelLabel(GWLocalized(@"Enter a commit message.", @"label"),
                                       NSMakeRect(20, 196, 380, 18))];
        staging = [[NSButton alloc] initWithFrame:NSMakeRect(20, 168, 380, 20)];
        [staging setButtonType:NSSwitchButton];
        [staging setTitle:GWLocalized(@"Stage all changes first (git add -A)", @"checkbox")];
        [staging setState:NSOnState];
        [content addSubview:staging];
        NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(20, 56, 380, 104)];
        [scroll setHasVerticalScroller:YES];
        [scroll setBorderType:NSBezelBorder];
        text = [[NSTextView alloc] initWithFrame:[[scroll contentView] bounds]];
        [scroll setDocumentView:text];
        [content addSubview:scroll];
      }
      doneButton:GWLocalized(@"Commit", @"button")
      firstResponder:^NSView * {
        return text;
      }];
  if (!done) {
    return nil;
  }
  NSString *message = [[text string] copy];
  if (stage != NULL) {
    *stage = [staging state] == NSOnState;
  }
  return GWGitArguments(GWGitCommandCommit, @[], message) != nil ? message : nil;
}

/* The address of a repository to clone into the folder, asked in a small modal
 * panel as the old application does; nil when cancelled. */
- (NSString *)askCloneAddress
{
  __block NSTextField *field = nil;
  BOOL done = [self runPanelTitled:GWLocalized(@"Clone Repository", @"window title")
      size:NSMakeSize(420, 130)
      content:^(NSView *content) {
        [content addSubview:PanelLabel(
                                GWLocalized(@"Repository URL to clone into this folder:", @"label"),
                                NSMakeRect(20, 92, 380, 18))];
        field = [[NSTextField alloc] initWithFrame:NSMakeRect(20, 60, 380, 22)];
        [content addSubview:field];
      }
      doneButton:GWLocalized(@"OK", @"button")
      firstResponder:^NSView * {
        return field;
      }];
  return done ? [field stringValue] : nil;
}

/* A branch, asked in a small modal panel: one of the choices in a pop-up,
 * or a name typed when there are none.  nil when cancelled. */
- (NSString *)askBranchTitled:(NSString *)title prompt:(NSString *)prompt choices:(NSArray *)choices
{
  __block NSControl *field = nil;
  BOOL done = [self runPanelTitled:title
      size:NSMakeSize(360, 130)
      content:^(NSView *content) {
        [content addSubview:PanelLabel(prompt, NSMakeRect(20, 92, 320, 18))];
        if (choices != nil) {
          NSPopUpButton *popUp = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(20, 60, 320, 24)
                                                            pullsDown:NO];
          [popUp addItemsWithTitles:choices];
          field = popUp;
        }
        else {
          NSTextField *name = [[NSTextField alloc] initWithFrame:NSMakeRect(20, 60, 320, 22)];
          field = name;
        }
        [content addSubview:field];
      }
      doneButton:GWLocalized(@"OK", @"button")
      firstResponder:^NSView * {
        return field;
      }];
  if (!done) {
    return nil;
  }
  return choices != nil ? [(NSPopUpButton *)field titleOfSelectedItem]
                        : [(NSTextField *)field stringValue];
}

#pragma mark Badges

/* Whether path is a tree's top, as far as known.  Badges are asked for
 * while icons are drawn, and looking reads inside path, which waits as long
 * as a disk that stopped answering does: so it happens on a thread per
 * parent folder, and such a disk holds up only its neighbours' badges. */
- (BOOL)knowsTreeTop:(NSString *)path
{
  NSArray *entry = [_tops objectForKey:path];
  if (entry == nil || -[[entry objectAtIndex:1] timeIntervalSinceNow] > CountLifetime) {
    NSString *parent = [path stringByDeletingLastPathComponent];
    NSMutableSet *waiting = [_looking objectForKey:parent];
    if (waiting == nil) {
      [_looking setObject:[NSMutableSet set] forKey:parent];
      [NSThread detachNewThreadSelector:@selector(lookAtPaths:) toTarget:self withObject:@[ path ]];
    }
    else {
      [waiting addObject:path];
    }
  }
  return [[entry firstObject] boolValue];
}

- (void)lookAtPaths:(NSArray *)paths
{
  @autoreleasepool {
    NSMutableDictionary *found = [NSMutableDictionary dictionary];
    for (NSString *path in paths) {
      [found setObject:@(GWGitIsWorkTreeRoot(path)) forKey:path];
    }
    [self performSelectorOnMainThread:@selector(lookedAt:) withObject:found waitUntilDone:NO];
  }
}

- (void)lookedAt:(NSDictionary *)found
{
  BOOL changed = NO;
  if ([_tops count] >= MostTops) {
    NSMutableArray *old = [NSMutableArray array];
    for (NSString *path in _tops) {
      NSArray *entry = [_tops objectForKey:path];
      if (![[entry objectAtIndex:0] boolValue] &&
          -[[entry objectAtIndex:1] timeIntervalSinceNow] > CountLifetime) {
        [old addObject:path];
      }
    }
    [_tops removeObjectsForKeys:old];
  }
  for (NSString *path in found) {
    NSNumber *top = [found objectForKey:path];
    changed = changed || [top boolValue] != [[[_tops objectForKey:path] firstObject] boolValue];
    [_tops setObject:@[ top, [NSDate date] ] forKey:path];
  }
  NSString *parent = [[[found allKeys] firstObject] stringByDeletingLastPathComponent];
  NSMutableSet *waiting = [_looking objectForKey:parent];
  [waiting minusSet:[NSSet setWithArray:[found allKeys]]];
  if ([waiting count] > 0) {
    NSArray *next = [waiting allObjects];
    [waiting removeAllObjects];
    [NSThread detachNewThreadSelector:@selector(lookAtPaths:) toTarget:self withObject:next];
  }
  else {
    [_looking removeObjectForKey:parent];
  }
  if (changed) {
    [_host extensionBadgesDidChange];
  }
}

- (NSImage *)extensionEmblemForPath:(NSString *)path side:(CGFloat)side
{
  if (![self knowsTreeTop:path]) {
    return nil;
  }
  if (_emblems == nil) {
    _emblems = [NSMutableDictionary dictionary];
  }
  NSNumber *key = @(side);
  NSImage *emblem = [_emblems objectForKey:key];
  if (emblem == nil) {
    emblem = GWGitEmblemImage(side);
    [_emblems setObject:emblem forKey:key];
  }
  return emblem;
}

- (NSInteger)extensionBadgeCountForPath:(NSString *)path
{
  if (_git == nil || ![self knowsTreeTop:path]) {
    return 0;
  }
  NSArray *entry = [_counts objectForKey:path];
  BOOL stale = entry == nil || -[[entry objectAtIndex:1] timeIntervalSinceNow] > CountLifetime;
  if (stale && ![_counting containsObject:path] && [_counting count] < MostCountRuns) {
    [self startCountOfTree:path];
  }
  return entry != nil ? [[entry objectAtIndex:0] integerValue] : 0;
}

- (void)startCountOfTree:(NSString *)root
{
  GWGitRun *run = [[GWGitRun alloc] init];
  __weak GWGitExtension *weakSelf = self;
  /* The badge shows 99+ at most, so the status is counted as it comes and
   * git is stopped at the limit (S-EXT-109, Q-A-0049). */
  GWGitStatusCounter *counter = [[GWGitStatusCounter alloc] initWithLimit:GWGitCountLimit];
  /* On the run thread, which alone touches the counter until git ended. */
  run.chunkHandler = ^BOOL(NSData *chunk) {
    [counter appendData:chunk];
    return [counter reachedLimit];
  };
  NSNumber *generation = [self generationOfTree:root];
  run.completion = ^(BOOL started, int status, NSData *output, BOOL timedOut) {
    BOOL counted = [counter reachedLimit] || (started && status == 0 && !timedOut);
    [weakSelf tree:root
        countedEntries:counted ? (NSInteger)[counter count] : 0
               started:started
            generation:generation];
  };
  [_counting addObject:root];
  [run runGit:_git
      arguments:GWGitArguments(GWGitCommandCount, @[], nil)
         inTree:root
        timeout:LocalTimeout];
}

/* Grows with each change that makes the tree's count stale. */
- (NSNumber *)generationOfTree:(NSString *)root
{
  return [_generations objectForKey:root] ?: @0;
}

/* The end of a count started at generation.  A tree changed meanwhile has
 * a newer count to come: the number is shown, but counted again at once
 * (S-EXT-111).  A git that did not start is tried at the next drawing. */
- (void)tree:(NSString *)root
    countedEntries:(NSInteger)count
           started:(BOOL)started
        generation:(NSNumber *)generation
{
  if (!started) {
    [_counting removeObject:root];
    return;
  }
  [self tree:root countedEntries:count];
  if (![generation isEqual:[self generationOfTree:root]]) {
    [self markCountStaleInTree:root];
    [_host extensionBadgesDidChange];
  }
}

- (void)tree:(NSString *)root countedEntries:(NSInteger)count
{
  [_counting removeObject:root];
  NSArray *old = [_counts objectForKey:root];
  [_counts setObject:@[ @(count), [NSDate date] ] forKey:root];
  [self watchTree:root];
  if (old == nil || [[old objectAtIndex:0] integerValue] != count) {
    [_host extensionBadgesDidChange];
  }
}

/* A counted tree is watched, so a change made outside Workspace is seen
 * without waiting for the count to grow old (S-EXT-107). */
- (void)watchTree:(NSString *)root
{
  [_watchOrder removeObject:root];
  [_watchOrder addObject:root];
  if ([_watches objectForKey:root] == nil) {
    GWGitWatch *watch = [[GWGitWatch alloc] init];
    watch.root = root;
    watch.owner = self;
    [_watches setObject:watch forKey:root];
    [watch start];
  }
  while ([_watchOrder count] > MostWatchedTrees) {
    NSString *oldest = [_watchOrder firstObject];
    [(GWGitWatch *)[_watches objectForKey:oldest] stopWatching];
    [_watches removeObjectForKey:oldest];
    [_watchOrder removeObjectAtIndex:0];
  }
}

/* A tree that cannot be watched is tried again at its next count. */
- (void)watchFailed:(GWGitWatch *)watch
{
  if ([_watches objectForKey:watch.root] == watch) {
    [_watches removeObjectForKey:watch.root];
  }
}

- (void)changeInTree:(NSString *)root folders:(NSArray *)folders
{
  NSArray *entry = [_counts objectForKey:root];
  NSTimeInterval since = entry != nil ? -[[entry objectAtIndex:1] timeIntervalSinceNow] : 1e9;
  BOOL counting = [_counting containsObject:root];
  for (NSString *folder in folders) {
    if (GWGitChangeAffectsCount(root, folder, counting, since)) {
      [self markCountStaleInTree:root];
      [_host extensionBadgesDidChange];
      return;
    }
  }
}

@end

/* The distance of p from the segment from a to b. */
static CGFloat EmblemDistance(NSPoint p, NSPoint a, NSPoint b)
{
  CGFloat dx = b.x - a.x, dy = b.y - a.y;
  CGFloat t = ((p.x - a.x) * dx + (p.y - a.y) * dy) / (dx * dx + dy * dy);
  t = MAX(0, MIN(1, t));
  return hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy));
}

/* Whether a point of the emblem, as a fraction of its side from its
 * center with y growing downwards as it was measured, is shaded: inside
 * the disc and outside the branch cut out of it.  The branch is a line
 * from beyond the upper left edge down to the right dot at 45 degrees and
 * from where it crosses a line straight down to the lower dot. */
static BOOL EmblemShades(NSPoint p)
{
  static const CGFloat HalfLine = 0.045, DotRadius = 0.095;
  NSPoint right = NSMakePoint(0.18, 0), bottom = NSMakePoint(-0.07, 0.25);
  return hypot(p.x, p.y) <= 0.5 && hypot(p.x - right.x, p.y - right.y) > DotRadius &&
         hypot(p.x - bottom.x, p.y - bottom.y) > DotRadius &&
         EmblemDistance(p, NSMakePoint(-0.7, -0.88), right) > HalfLine &&
         EmblemDistance(p, NSMakePoint(-0.07, -0.25), bottom) > HalfLine;
}

/* The pixels are worked out one by one, four by four samples each, so
 * the picture looks the same with every drawing backend. */
NSImage *GWGitEmblemImage(CGFloat side)
{
  static const int Samples = 4;
  NSInteger pixels = MAX(1, (NSInteger)ceil(side));
  NSBitmapImageRep *rep =
      [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                              pixelsWide:pixels
                                              pixelsHigh:pixels
                                           bitsPerSample:8
                                         samplesPerPixel:4
                                                hasAlpha:YES
                                                isPlanar:NO
                                          colorSpaceName:NSCalibratedRGBColorSpace
                                             bytesPerRow:pixels * 4
                                            bitsPerPixel:32];
  unsigned char *data = [rep bitmapData];
  for (NSInteger row = 0; row < pixels; row++) {
    for (NSInteger column = 0; column < pixels; column++) {
      int inside = 0;
      for (int i = 0; i < Samples * Samples; i++) {
        NSPoint p = NSMakePoint((column + (i % Samples + 0.5) / Samples) / pixels - 0.5,
                                (row + (i / Samples + 0.5) / Samples) / pixels - 0.5);
        inside += EmblemShades(p) ? 1 : 0;
      }
      /* A shade of the folder under it rather than a color of its own:
       * black, a little darker towards the bottom. */
      CGFloat alpha = 0.14 + 0.04 * (row + 0.5) / pixels;
      unsigned char *pixel = data + (row * pixels + column) * 4;
      pixel[0] = pixel[1] = pixel[2] = 0;
      pixel[3] = (unsigned char)round(255 * alpha * inside / (Samples * Samples));
    }
  }
  NSImage *image = [[NSImage alloc] initWithSize:NSMakeSize(side, side)];
  [image addRepresentation:rep];
  return image;
}
