/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWGitExtension.h"
#import "GWGitRules.h"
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

#pragma mark - One run of git

/* Runs git with its output, both streams, read in the background as it
 * comes, so a large output never blocks git or the application. */
@interface GWGitRun : NSObject
@property (nonatomic, copy) void (^completion)(int status, NSData *output, BOOL timedOut);
/* When set, the output is handed over in pieces as it comes and not kept;
 * the handler returns YES to say it has seen enough, and git is stopped
 * (S-EXT-109).  The output given to the completion is then empty. */
@property (nonatomic, copy) BOOL (^chunkHandler)(NSData *chunk);
- (BOOL)runGit:(NSString *)git
     arguments:(NSArray *)arguments
        inTree:(NSString *)root
       timeout:(NSTimeInterval)timeout;
@end

@implementation GWGitRun {
  NSTask *_task;
  NSData *_output;
  NSTimer *_timer;
  BOOL _read;
  BOOL _ended;
  BOOL _timedOut;
  /* Kept alive until the run is over; nobody else holds a run. */
  GWGitRun *_keepAlive;
}

- (BOOL)runGit:(NSString *)git
     arguments:(NSArray *)arguments
        inTree:(NSString *)root
       timeout:(NSTimeInterval)timeout
{
  NSPipe *pipe = [NSPipe pipe];
  _task = [[NSTask alloc] init];
  [_task setLaunchPath:git];
  [_task setArguments:arguments];
  [_task setCurrentDirectoryPath:root];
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
    return NO;
  }
  if (streaming) {
    [reader readInBackgroundAndNotify];
  }
  else {
    [reader readToEndOfFileInBackgroundAndNotify];
  }
  _timer = [NSTimer scheduledTimerWithTimeInterval:timeout
                                            target:self
                                          selector:@selector(timedOut:)
                                          userInfo:nil
                                           repeats:NO];
  _keepAlive = self;
  return YES;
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
  void (^completion)(int, NSData *, BOOL) = _completion;
  _completion = nil;
  if (completion != nil) {
    completion([_task terminationStatus], _output ?: [NSData data], _timedOut);
  }
  _keepAlive = nil;
}

@end

#pragma mark - Watching a tree

@class GWGitExtension;

@interface GWGitExtension ()
- (void)changeInTree:(NSString *)root folders:(NSArray *)folders;
@end

/* One event stream over one working tree (S-EXT-107). */
@interface GWGitWatch : NSObject
@property (nonatomic, copy) NSString *root;
@property (nonatomic, weak) GWGitExtension *owner;
- (BOOL)start;
- (void)stopWatching;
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
  [watch.owner changeInTree:watch.root folders:folders];
}

@implementation GWGitWatch {
  FSEventStreamRef _stream;
}

- (BOOL)start
{
  FSEventStreamContext context = { 0, (__bridge void *)self, NULL, NULL, NULL };
  _stream = FSEventStreamCreate(kCFAllocatorDefault, GWGitWatchCallback, &context, @[ _root ],
                                kFSEventStreamEventIdSinceNow, 1.0, kFSEventStreamCreateFlagNone);
  if (_stream == NULL) {
    return NO;
  }
  FSEventStreamScheduleWithRunLoop(_stream, [NSRunLoop mainRunLoop], kCFRunLoopDefaultMode);
  if (!FSEventStreamStart(_stream)) {
    [self stopWatching];
    return NO;
  }
  return YES;
}

- (void)stopWatching
{
  if (_stream != NULL) {
    FSEventStreamStop(_stream);
    FSEventStreamInvalidate(_stream);
    FSEventStreamRelease(_stream);
    _stream = NULL;
  }
}

- (void)dealloc
{
  [self stopWatching];
}

@end

#pragma mark - The extension

@implementation GWGitExtension {
  NSString *_git;
  __weak id<GWExtensionHost> _host;
  NSImage *_badge;
  /* Tree -> @[ count, date read ]. */
  NSMutableDictionary *_counts;
  NSMutableSet *_counting;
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
  /* Without git there is nothing the menu could do (S-EXT-101). */
  return _git != nil && GWGitCommonWorkTree(paths) != nil;
}

- (void)extensionAppendToContextMenu:(NSMenu *)menu forPaths:(NSArray *)paths
{
  NSString *root = GWGitCommonWorkTree(paths);
  if (root == nil) {
    return;
  }
  NSDictionary *selection = @{ @"root" : root, @"paths" : GWGitRelativePaths(paths, root) };
  NSMenu *submenu = [[NSMenu alloc] initWithTitle:@"Git"];
  GWGitCommand groups[3][3] = { { GWGitCommandStatus, GWGitCommandLog, GWGitCommandDiff },
                                { GWGitCommandAdd, GWGitCommandDiscard, GWGitCommandCommit },
                                { GWGitCommandPull, GWGitCommandPush, GWGitCommandCount } };
  for (int group = 0; group < 3; group++) {
    if (group > 0) {
      [submenu addItem:(NSMenuItem *)[NSMenuItem separatorItem]];
    }
    for (int i = 0; i < 3; i++) {
      GWGitCommand command = groups[group][i];
      if (command == GWGitCommandCount) {
        continue;
      }
      NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:GWGitCommandTitle(command)
                                                    action:@selector(runCommand:)
                                             keyEquivalent:@""];
      [item setTarget:self];
      [item setTag:command];
      [item setRepresentedObject:selection];
      [submenu addItem:item];
    }
  }
  NSMenuItem *top = [[NSMenuItem alloc] initWithTitle:@"Git" action:NULL keyEquivalent:@""];
  [menu addItem:top];
  [menu setSubmenu:submenu forItem:top];
}

- (void)runCommand:(NSMenuItem *)sender
{
  @try {
    NSDictionary *selection = [sender representedObject];
    GWGitCommand command = [sender tag];
    NSString *root = [selection objectForKey:@"root"];
    NSArray *paths = [selection objectForKey:@"paths"];
    NSString *message = nil;
    if (command == GWGitCommandDiscard) {
      /* Changes thrown away are gone: the user says so first (S-EXT-104). */
      if (NSRunAlertPanel(@"Discard Changes",
                          @"The changes to the selected items since the last commit will be "
                          @"lost. This cannot be undone.",
                          @"Cancel", @"Discard", nil) != NSAlertAlternateReturn) {
        return;
      }
    }
    if (command == GWGitCommandCommit) {
      message = [self askCommitMessageForTree:root];
      if (message == nil) {
        return;
      }
    }
    NSArray *arguments = GWGitArguments(command, paths, message);
    if (arguments == nil) {
      return;
    }
    [self runCommand:command arguments:arguments inTree:root];
  }
  @catch (NSException *exception) {
    NSLog(@"Git extension: %@", [exception reason]);
  }
}

- (void)runCommand:(GWGitCommand)command arguments:(NSArray *)arguments inTree:(NSString *)root
{
  NSString *title =
      [NSString stringWithFormat:@"Git %@ - %@",
                                 [GWGitCommandTitle(command)
                                     stringByTrimmingCharactersInSet:[NSCharacterSet
                                                                         punctuationCharacterSet]],
                                 [root lastPathComponent]];
  /* Commands that only change files show a window only when they fail. */
  BOOL quiet = command == GWGitCommandAdd || command == GWGitCommandDiscard;
  NSTextView *text = quiet ? nil : [self showWindowTitled:title];
  [text setString:@"Running git..."];
  GWGitRun *run = [[GWGitRun alloc] init];
  __weak GWGitExtension *weakSelf = self;
  run.completion = ^(int status, NSData *output, BOOL timedOut) {
    [weakSelf command:title
        endedWithStatus:status
                 output:output
               timedOut:timedOut
                   text:text
                 inTree:root];
  };
  NSTimeInterval timeout = GWGitCommandUsesNetwork(command) ? NetworkTimeout : LocalTimeout;
  if (![run runGit:_git arguments:arguments inTree:root timeout:timeout]) {
    [_host extensionShowError:@"git could not be started." title:title];
  }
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
    result = @"Done.";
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
  NSArray *entry = [_counts objectForKey:root];
  if (entry != nil) {
    [_counts setObject:@[ [entry objectAtIndex:0], [NSDate distantPast] ] forKey:root];
  }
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

/* The message of a commit, asked in a small modal panel; nil when the
 * user cancels or gives none (S-EXT-104). */
- (NSString *)askCommitMessageForTree:(NSString *)root
{
  NSPanel *panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, 420, 190)
                                              styleMask:NSTitledWindowMask
                                                backing:NSBackingStoreBuffered
                                                  defer:NO];
  [panel setTitle:[NSString stringWithFormat:@"Commit - %@", [root lastPathComponent]]];
  NSView *content = [panel contentView];
  NSTextField *label = [[NSTextField alloc] initWithFrame:NSMakeRect(20, 156, 380, 18)];
  [label setStringValue:@"Commit the staged changes with this message:"];
  [label setEditable:NO];
  [label setBordered:NO];
  [label setDrawsBackground:NO];
  [content addSubview:label];
  NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(20, 56, 380, 94)];
  [scroll setHasVerticalScroller:YES];
  [scroll setBorderType:NSBezelBorder];
  NSTextView *text = [[NSTextView alloc] initWithFrame:[[scroll contentView] bounds]];
  [scroll setDocumentView:text];
  [content addSubview:scroll];
  NSButton *commit = [[NSButton alloc] initWithFrame:NSMakeRect(300, 16, 100, 26)];
  [commit setTitle:@"Commit"];
  [commit setKeyEquivalent:@"\r"];
  [commit setTarget:NSApp];
  [commit setAction:@selector(stopModal)];
  [content addSubview:commit];
  NSButton *cancel = [[NSButton alloc] initWithFrame:NSMakeRect(190, 16, 100, 26)];
  [cancel setTitle:@"Cancel"];
  [cancel setKeyEquivalent:@"\e"];
  [cancel setTarget:NSApp];
  [cancel setAction:@selector(abortModal)];
  [content addSubview:cancel];
  [panel center];
  [panel makeFirstResponder:text];
  NSInteger answer = [NSApp runModalForWindow:panel];
  [panel orderOut:nil];
  if (answer != NSRunStoppedResponse) {
    return nil;
  }
  NSString *message = [[text string] copy];
  return GWGitArguments(GWGitCommandCommit, @[], message) != nil ? message : nil;
}

#pragma mark Badges

- (NSImage *)extensionBadgeImageForPath:(NSString *)path
{
  if (!GWGitIsWorkTreeRoot(path)) {
    return nil;
  }
  if (_badge == nil) {
    _badge = [self makeBadge];
  }
  return _badge;
}

/* An orange tile with a branch drawn on it, so no artwork is needed. */
- (NSImage *)makeBadge
{
  NSImage *image = [[NSImage alloc] initWithSize:NSMakeSize(32, 32)];
  [image lockFocus];
  [[NSColor colorWithCalibratedRed:0.94 green:0.31 blue:0.2 alpha:1] set];
  [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(1, 1, 30, 30) xRadius:6 yRadius:6] fill];
  [[NSColor whiteColor] set];
  NSBezierPath *branch = [NSBezierPath bezierPath];
  [branch setLineWidth:3];
  [branch moveToPoint:NSMakePoint(11, 7)];
  [branch lineToPoint:NSMakePoint(11, 25)];
  [branch moveToPoint:NSMakePoint(11, 13)];
  [branch curveToPoint:NSMakePoint(21, 21)
         controlPoint1:NSMakePoint(11, 18)
         controlPoint2:NSMakePoint(21, 15)];
  [branch stroke];
  for (NSValue *centre in @[
         [NSValue valueWithPoint:NSMakePoint(11, 7)], [NSValue valueWithPoint:NSMakePoint(11, 25)],
         [NSValue valueWithPoint:NSMakePoint(21, 22)]
       ]) {
    NSPoint p = [centre pointValue];
    [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(p.x - 3.5, p.y - 3.5, 7, 7)] fill];
  }
  [image unlockFocus];
  return image;
}

- (NSInteger)extensionBadgeCountForPath:(NSString *)path
{
  if (_git == nil || !GWGitIsWorkTreeRoot(path)) {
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
  run.chunkHandler = ^BOOL(NSData *chunk) {
    [counter appendData:chunk];
    return [counter reachedLimit];
  };
  run.completion = ^(int status, NSData *output, BOOL timedOut) {
    BOOL counted = [counter reachedLimit] || (status == 0 && !timedOut);
    [weakSelf tree:root countedEntries:counted ? (NSInteger)[counter count] : 0];
  };
  [_counting addObject:root];
  if (![run runGit:_git
          arguments:GWGitArguments(GWGitCommandCount, @[], nil)
             inTree:root
            timeout:LocalTimeout]) {
    [_counting removeObject:root];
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
    if ([watch start]) {
      [_watches setObject:watch forKey:root];
    }
  }
  while ([_watchOrder count] > MostWatchedTrees) {
    NSString *oldest = [_watchOrder firstObject];
    [(GWGitWatch *)[_watches objectForKey:oldest] stopWatching];
    [_watches removeObjectForKey:oldest];
    [_watchOrder removeObjectAtIndex:0];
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
