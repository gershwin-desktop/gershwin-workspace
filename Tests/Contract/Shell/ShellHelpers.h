/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* ShellHelpers.h - small helpers the Shell contract tests share: running
 * commands in the test's own session (bus, display), polling with a timeout,
 * reading answers of the test protocol as plain values, and per-test
 * fixture directories.  Header only, so each test stays one file. */

#import <Foundation/Foundation.h>
#import <unistd.h>
#import <sys/stat.h>
#import "WTPClient.h"

/* Runs argv[0] (found on PATH) with arguments; returns standard output.
 * status receives the exit status, or -1 when it did not start. */
static inline NSString *ShRun(NSArray *argv, int *status)
{
  NSTask *task = [[[NSTask alloc] init] autorelease];
  NSPipe *pipe = [NSPipe pipe];
  NSData *data;
  NSArray *dirs = [@"/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:/System/Library/Tools"
      componentsSeparatedByString: @":"];
  NSString *exe = [argv objectAtIndex: 0];
  NSUInteger i;

  if (![exe hasPrefix: @"/"])
    {
      for (i = 0; i < [dirs count]; i++)
        {
          NSString *c = [[dirs objectAtIndex: i] stringByAppendingPathComponent: exe];

          if ([[NSFileManager defaultManager] isExecutableFileAtPath: c])
            {
              exe = c;
              break;
            }
        }
    }
  [task setLaunchPath: exe];
  [task setArguments: [argv subarrayWithRange: NSMakeRange(1, [argv count] - 1)]];
  [task setStandardOutput: pipe];
  [task setStandardError: [NSFileHandle fileHandleWithNullDevice]];
  NS_DURING
    [task launch];
    data = [[pipe fileHandleForReading] readDataToEndOfFile];
    [task waitUntilExit];
    if (status != NULL)
      {
        *status = [task terminationStatus];
      }
  NS_HANDLER
    if (status != NULL)
      {
        *status = -1;
      }
    return @"";
  NS_ENDHANDLER
  return [[[NSString alloc] initWithData: data encoding: NSUTF8StringEncoding] autorelease];
}

/* A command run through /bin/sh -c. */
static inline NSString *ShSh(NSString *script, int *status)
{
  return ShRun([NSArray arrayWithObjects: @"/bin/sh", @"-c", script, nil], status);
}

/* Starts a process without waiting; returns its pid or 0. */
static inline int ShSpawn(NSArray *argv)
{
  NSTask *task = [[[NSTask alloc] init] autorelease];
  NSString *exe = [argv objectAtIndex: 0];
  NSString *found = ShSh([NSString stringWithFormat: @"command -v %@", exe], NULL);

  if (![exe hasPrefix: @"/"] && [found length] > 0)
    {
      exe = [found stringByTrimmingCharactersInSet:
                       [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    }
  [task setLaunchPath: exe];
  [task setArguments: [argv subarrayWithRange: NSMakeRange(1, [argv count] - 1)]];
  [task setStandardOutput: [NSFileHandle fileHandleWithNullDevice]];
  [task setStandardError: [NSFileHandle fileHandleWithNullDevice]];
  NS_DURING
    [task launch];
  NS_HANDLER
    return 0;
  NS_ENDHANDLER
  return [task processIdentifier];
}

/* Polls cond (a block-free selector pair keeps old compilers happy: the
 * caller passes an object and a selector returning BOOL) until it holds or
 * timeout seconds passed. */
static inline BOOL ShPoll(id target, SEL sel, NSTimeInterval timeout)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: timeout];

  do
    {
      if ((BOOL)(intptr_t)[target performSelector: sel])
        {
          return YES;
        }
      [NSThread sleepForTimeInterval: 0.1];
    }
  while ([deadline timeIntervalSinceNow] > 0);
  return NO;
}

/* A fresh fixture directory (symlinks resolved) named after the test. */
static inline NSString *ShFixture(NSString *name)
{
  NSString *root = [[NSTemporaryDirectory()
      stringByAppendingPathComponent: [NSString stringWithFormat: @"wtp-%@-%d", name, (int)getpid()]]
      stringByResolvingSymlinksInPath];
  NSFileManager *fm = [NSFileManager defaultManager];

  [fm removeItemAtPath: root error: NULL];
  [fm createDirectoryAtPath: root withIntermediateDirectories: YES attributes: nil error: NULL];
  return [root stringByResolvingSymlinksInPath];
}

static inline void ShWrite(NSString *path, NSString *text)
{
  [[NSFileManager defaultManager]
      createDirectoryAtPath: [path stringByDeletingLastPathComponent]
      withIntermediateDirectories: YES attributes: nil error: NULL];
  [[NSFileManager defaultManager] createFileAtPath: path
                                          contents: [text dataUsingEncoding: NSUTF8StringEncoding]
                                        attributes: nil];
}

/* Copies a remote (distributed) property list value into local objects. */
static inline id ShPlain(id o)
{
  if (o == nil)
    {
      return nil;
    }
  if ([o isKindOfClass: [NSArray class]])
    {
      NSMutableArray *m = [NSMutableArray array];
      NSUInteger i, n = [o count];

      for (i = 0; i < n; i++)
        {
          id e = ShPlain([o objectAtIndex: i]);

          if (e != nil)
            {
              [m addObject: e];
            }
        }
      return m;
    }
  if ([o isKindOfClass: [NSDictionary class]])
    {
      NSMutableDictionary *m = [NSMutableDictionary dictionary];
      NSArray *keys = [o allKeys];
      NSUInteger i;

      for (i = 0; i < [keys count]; i++)
        {
          NSString *k = [NSString stringWithString: [keys objectAtIndex: i]];
          id v = ShPlain([o objectForKey: [keys objectAtIndex: i]]);

          if (v != nil)
            {
              [m setObject: v forKey: k];
            }
        }
      return m;
    }
  if ([o isKindOfClass: [NSString class]])
    {
      return [NSString stringWithString: o];
    }
  if ([o isKindOfClass: [NSNumber class]])
    {
      return [NSNumber numberWithDouble: [o doubleValue]];
    }
  return [NSString stringWithFormat: @"%@", o];
}

static inline NSArray *ShWindows(WTPClient *c)
{
  return ShPlain([c.app windows]);
}

static inline NSArray *ShWindowsOfKind(WTPClient *c, NSString *kind)
{
  NSMutableArray *out = [NSMutableArray array];
  NSArray *all = ShWindows(c);
  NSUInteger i;

  for (i = 0; i < [all count]; i++)
    {
      if ([[[all objectAtIndex: i] objectForKey: WTPWindowKind] isEqual: kind])
        {
          [out addObject: [all objectAtIndex: i]];
        }
    }
  return out;
}

static inline NSArray *ShItems(WTPClient *c, NSNumber *win)
{
  return ShPlain([c.app itemsInWindow: win]);
}

static inline NSDictionary *ShItemNamed(WTPClient *c, NSNumber *win, NSString *name)
{
  NSArray *items = ShItems(c, win);
  NSUInteger i;

  for (i = 0; i < [items count]; i++)
    {
      if ([[[items objectAtIndex: i] objectForKey: WTPItemName] isEqual: name])
        {
          return [items objectAtIndex: i];
        }
    }
  return nil;
}

static inline NSArray *ShMenu(WTPClient *c, NSString *path)
{
  return ShPlain([c.app menuItemsUnder: path]);
}

static inline NSDictionary *ShMenuItem(WTPClient *c, NSString *path)
{
  NSString *parent = [path rangeOfString: @" > "].location == NSNotFound
                         ? @""
                         : [path substringToIndex: [path rangeOfString: @" > "
                                                              options: NSBackwardsSearch].location];
  NSArray *items = ShMenu(c, parent);
  NSUInteger i;

  for (i = 0; i < [items count]; i++)
    {
      if ([[[items objectAtIndex: i] objectForKey: WTPMenuPath] isEqual: path])
        {
          return [items objectAtIndex: i];
        }
    }
  return nil;
}

static inline NSArray *ShTiles(WTPClient *c)
{
  return ShPlain([c.app dockTiles]);
}

static inline NSDictionary *ShTileNamed(WTPClient *c, NSString *name)
{
  NSArray *t = ShTiles(c);
  NSUInteger i;

  for (i = 0; i < [t count]; i++)
    {
      if ([[[t objectAtIndex: i] objectForKey: WTPTileName] isEqual: name])
        {
          return [t objectAtIndex: i];
        }
    }
  return nil;
}

/* The viewer window of path, polling up to timeout. */
static inline NSDictionary *ShViewerFor(WTPClient *c, NSString *path, NSTimeInterval timeout)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: timeout];
  NSString *want = [path stringByResolvingSymlinksInPath];

  do
    {
      NSArray *v = ShWindowsOfKind(c, WTPKindViewer);
      NSUInteger i;

      for (i = 0; i < [v count]; i++)
        {
          NSString *p = [[[v objectAtIndex: i] objectForKey: WTPWindowPath]
              stringByResolvingSymlinksInPath];

          if ([p isEqualToString: want])
            {
              return [v objectAtIndex: i];
            }
        }
      [NSThread sleepForTimeInterval: 0.1];
    }
  while ([deadline timeIntervalSinceNow] > 0);
  return nil;
}

/* Closes every viewer window the test opened (all viewers whose path lies
 * under root). */
static inline void ShCloseViewersUnder(WTPClient *c, NSString *root)
{
  NSArray *v = ShWindowsOfKind(c, WTPKindViewer);
  NSUInteger i;

  for (i = 0; i < [v count]; i++)
    {
      NSString *p = [[[v objectAtIndex: i] objectForKey: WTPWindowPath]
          stringByResolvingSymlinksInPath];

      if ([p hasPrefix: root])
        {
          [c.app closeWindow: [[v objectAtIndex: i] objectForKey: WTPWindowNumber]];
        }
    }
  [c waitUntilIdle: 10.0];
}

/* The home directory of the application under test (the session sets it). */
static inline NSString *ShHome(void)
{
  NSString *h = [[[NSProcessInfo processInfo] environment] objectForKey: @"WTP_HOME"];

  return h != nil ? h : NSHomeDirectory();
}

static inline NSString *ShDisplay(void)
{
  NSString *d = [[[NSProcessInfo processInfo] environment] objectForKey: @"WTP_DISPLAY"];

  return d != nil ? d : [[[NSProcessInfo processInfo] environment] objectForKey: @"DISPLAY"];
}

/* xdotool with the session's display; returns standard output.  A search
 * walks the whole window tree, and a window that any program destroys
 * meanwhile kills xdotool with an X error before it prints anything: the
 * search then misses even windows that stay mapped all along (about one
 * search in thirty while other windows come and go).  A search only reads,
 * so it is made again until it walks the tree without such an error. */
static inline NSString *ShX(NSString *args)
{
  NSString *x = [NSString stringWithFormat: @"DISPLAY=%@ xdotool %@", ShDisplay(), args];

  if ([args hasPrefix: @"search "])
    {
      return ShSh([NSString stringWithFormat:
                     @"e=$(mktemp); i=0; while :; do out=$(%@ 2>\"$e\"); "
                     @"grep -q 'X Error' \"$e\" || break; i=$((i + 1)); "
                     @"[ $i -lt 10 ] || break; done; rm -f \"$e\"; "
                     @"[ -z \"$out\" ] || printf '%%s\\n' \"$out\"", x], NULL);
    }
  return ShSh(x, NULL);
}

/* The pids of the processes of the session user called name that still
 * run, lowest first.  pgrep also lists a killed process nobody has reaped
 * yet, and in the CI containers an orphan goes to an init that reaps
 * nothing: a program one test started and killed would then count as
 * running for the rest of the suite. */
static inline NSArray *ShLivePids(NSString *name)
{
  NSString *out = ShSh([NSString stringWithFormat:
                                   @"ps -u $(id -u) -o pid= -o stat= -o comm= "
                                   @"| awk '$2 !~ /^Z/ && $3 == \"%@\" { print $1 }' | sort -n",
                                   name],
                       NULL);
  NSArray *lines = [out componentsSeparatedByString: @"\n"];
  NSMutableArray *pids = [NSMutableArray array];
  NSUInteger i;

  for (i = 0; i < [lines count]; i++)
    {
      if ([[lines objectAtIndex: i] intValue] > 0)
        {
          [pids addObject: [lines objectAtIndex: i]];
        }
    }
  return pids;
}

/* The lowest pid of a running process called name, 0 when none runs. */
static inline int ShPidOf(NSString *name)
{
  NSArray *pids = ShLivePids(name);

  return [pids count] > 0 ? [[pids objectAtIndex: 0] intValue] : 0;
}

/* Kills every process of the session user called name and waits up to
 * timeout seconds until none runs; returns whether none does. */
static inline BOOL ShStopProgram(NSString *name, NSTimeInterval timeout)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: timeout];

  ShSh([NSString stringWithFormat: @"pkill -9 -u $(id -u) -x %@", name], NULL);
  while ([ShLivePids(name) count] > 0)
    {
      if ([deadline timeIntervalSinceNow] <= 0)
        {
          return NO;
        }
      [NSThread sleepForTimeInterval: 0.2];
    }
  return YES;
}

/* The process of the application under test: run-contract.sh names its
 * executable, which differs between the old and the new application. */
static inline NSString *ShAppPid(void)
{
  NSString *name = [[[NSProcessInfo processInfo] environment] objectForKey: @"WTP_APP_NAME"];
  int pid = ShPidOf([name length] > 0 ? name : @"Workspace");

  return pid > 0 ? [NSString stringWithFormat: @"%d", pid] : @"";
}

/* The mapped X windows of the application.  A modal dialog does not answer
 * the test protocol, so tests watch it from the X side. */
static inline NSSet *ShXWindowIds(void)
{
  NSString *out = ShX([NSString stringWithFormat: @"search --onlyvisible --pid %@", ShAppPid()]);
  NSArray *lines = [out componentsSeparatedByString: @"\n"];
  NSMutableSet *ids = [NSMutableSet set];
  NSUInteger i;

  for (i = 0; i < [lines count]; i++)
    {
      if ([[lines objectAtIndex: i] length] > 0)
        {
          [ids addObject: [lines objectAtIndex: i]];
        }
    }
  return ids;
}

static inline NSUInteger ShXWindowCount(void)
{
  return [ShXWindowIds() count];
}

/* Waits until none of the given windows is mapped (or timeout).  Other
 * windows of the application may come and go meanwhile. */
static inline BOOL ShWaitXWindowsGone(NSSet *ids, NSTimeInterval timeout)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: timeout];

  do
    {
      if (![ids intersectsSet: ShXWindowIds()])
        {
          return YES;
        }
      [NSThread sleepForTimeInterval: 0.1];
    }
  while ([deadline timeIntervalSinceNow] > 0);
  return NO;
}

/* Waits until the count of mapped windows differs from base (or timeout). */
static inline BOOL ShWaitXCountChange(NSUInteger base, NSTimeInterval timeout)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: timeout];

  do
    {
      if (ShXWindowCount() != base)
        {
          return YES;
        }
      [NSThread sleepForTimeInterval: 0.1];
    }
  while ([deadline timeIntervalSinceNow] > 0);
  return NO;
}

/* The WTP connection of the test with a reply timeout, so a call into an
 * application that sits in a modal loop fails instead of hanging. */
static inline void ShSetReplyTimeout(WTPClient *c, NSTimeInterval t)
{
  [[(NSDistantObject *)c.app connectionForProxy] setReplyTimeout: t];
}

/* The text of the last alert the theme logged, "" when none: the theme
 * logs the message and information of every alert it runs. */
static inline NSString *ShLastAlertText(void)
{
  return ShSh(@"grep -a 'EauAlertPanel runModal' \"$CONTRACT_KEEP\"/Contract-Shell-app.log "
              @"| tail -n 1", NULL);
}
