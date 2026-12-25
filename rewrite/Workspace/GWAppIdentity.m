/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWAppIdentity.h"
#import "GWDockWindowMatch.h"
#import <GWPlatform/GWApplicationWindows.h>
#import <GWPlatform/GWURLOpener.h>
#import <GWPlatform/GWWindowServer.h>

#if defined(__FreeBSD__) || defined(__DragonFly__)
#include <sys/param.h>
#include <sys/sysctl.h>
#include <sys/user.h>
#endif

/* The environment block of pid: NUL separated NAME=value strings. */
static NSData *EnvironmentOfProcess(int pid)
{
  if (pid <= 0) {
    return nil;
  }
#if defined(__linux__)
  return [NSData dataWithContentsOfFile:[NSString stringWithFormat:@"/proc/%d/environ", pid]];
#elif defined(__FreeBSD__) || defined(__DragonFly__)
  int mib[4] = { CTL_KERN, KERN_PROC, KERN_PROC_ENV, pid };
  size_t size = 0;
  if (sysctl(mib, 4, NULL, &size, NULL, 0) != 0 || size == 0) {
    return nil;
  }
  NSMutableData *data = [NSMutableData dataWithLength:size];
  if (sysctl(mib, 4, [data mutableBytes], &size, NULL, 0) != 0) {
    return nil;
  }
  [data setLength:size];
  return data;
#else
  /* OpenBSD lets only privileged readers have another process's
   * environment, and Windows keeps none to read. */
  return nil;
#endif
}

NSString *GWEnvironmentValueOfProcess(int pid, NSString *name)
{
  NSData *environment = EnvironmentOfProcess(pid);
  const char *bytes = [environment bytes];
  NSUInteger length = [environment length];
  const char *wanted = [[name stringByAppendingString:@"="] UTF8String];
  size_t wantedLength = strlen(wanted);
  NSUInteger start = 0;
  for (NSUInteger i = 0; i <= length; i++) {
    if (i == length || bytes[i] == '\0') {
      if (i - start > wantedLength && memcmp(bytes + start, wanted, wantedLength) == 0) {
        return [[NSString alloc] initWithBytes:bytes + start + wantedLength
                                        length:i - start - wantedLength
                                      encoding:NSUTF8StringEncoding];
      }
      start = i + 1;
    }
  }
  return nil;
}

int GWProcessOfLaunch(NSString *launchID, int uid)
{
  if ([launchID length] == 0) {
    return 0;
  }
  for (NSNumber *pid in [GWProcessTree processNamesOfUser:uid]) {
    if ([GWEnvironmentValueOfProcess([pid intValue], GWLaunchIDVariable)
            isEqualToString:launchID]) {
      return [pid intValue];
    }
  }
  return 0;
}

static NSString *Resolved(NSString *path)
{
  return [path length] > 0 ? [path stringByResolvingSymlinksInPath] : nil;
}

static void AddFolded(NSMutableSet *set, NSString *name)
{
  NSString *folded = GWFoldedWindowClass(name);
  if ([folded length] > 0) {
    [set addObject:folded];
  }
}

/* An AppImage is named "Program-1.2.3-x86_64.AppImage" and the like; its
 * program is the part before the first separator that a version or a
 * processor follows. */
static NSString *AppImageProgramName(NSString *file)
{
  NSString *stem = [file stringByDeletingPathExtension];
  NSCharacterSet *separators = [NSCharacterSet characterSetWithCharactersInString:@"-_ ."];
  NSArray *parts = [stem componentsSeparatedByCharactersInSet:separators];
  NSMutableArray *kept = [NSMutableArray array];
  for (NSString *part in parts) {
    if ([part length] == 0 ||
        [[NSCharacterSet decimalDigitCharacterSet] characterIsMember:[part characterAtIndex:0]] ||
        [@[ @"x86", @"x86_64", @"amd64", @"aarch64", @"arm64", @"armhf", @"i386", @"i686" ]
            containsObject:[part lowercaseString]]) {
      break;
    }
    [kept addObject:part];
  }
  return [kept count] > 0 ? [kept componentsJoinedByString:@""] : stem;
}

/* Whether a command hands a file to its program, as "python3 app.py" or
 * "sh run.sh" do: the program is then a runner that many others use too,
 * so it does not identify this one.  Options and nothing else leave the
 * program its own. */
static BOOL RunsAnotherFile(NSArray *command)
{
  for (NSUInteger i = 1; i < [command count]; i++) {
    if (![[command objectAtIndex:i] hasPrefix:@"-"]) {
      return YES;
    }
  }
  return NO;
}

@implementation GWAppIdentity {
  NSString *_path;
  NSSet *_classNames;
  NSSet *_executables;
}

@synthesize path = _path;
@synthesize classNames = _classNames;
@synthesize executables = _executables;

+ (GWAppIdentity *)identityOfFile:(NSString *)path
{
  if ([path length] == 0) {
    return nil;
  }
  NSMutableSet *classes = [NSMutableSet set];
  NSMutableSet *programs = [NSMutableSet set];
  NSString *extension = [[path pathExtension] lowercaseString];
  if ([extension isEqualToString:@"app"]) {
    [classes addObjectsFromArray:GWWindowClassNamesOfBundle(path)];
    NSString *binary = [[NSBundle bundleWithPath:path] executablePath];
    if (binary != nil) {
      [programs addObject:Resolved(binary)];
    }
  }
  else if ([extension isEqualToString:@"desktop"]) {
    GWDesktopEntry *entry = [GWDesktopEntry entryAtPath:path desktopID:[path lastPathComponent]];
    AddFolded(classes, entry.startupWMClass);
    NSString *stem = [[path lastPathComponent] stringByDeletingPathExtension];
    AddFolded(classes, stem);
    /* A reverse domain id names the program in its last part. */
    AddFolded(classes, [[stem componentsSeparatedByString:@"."] lastObject]);
    NSArray *command = GWDesktopLaunchCommand(entry, [[NSProcessInfo processInfo] environment]);
    NSString *program = [command firstObject];
    if (program != nil && !RunsAnotherFile(command)) {
      AddFolded(classes, [program lastPathComponent]);
      [programs addObject:Resolved(program)];
    }
  }
  else {
    AddFolded(classes, [path lastPathComponent]);
    if ([extension isEqualToString:@"appimage"]) {
      AddFolded(classes, AppImageProgramName([path lastPathComponent]));
    }
    [programs addObject:Resolved(path)];
  }
  return [[GWAppIdentity alloc] initWithPath:path classNames:classes executables:programs];
}

- (instancetype)initWithPath:(NSString *)path
                  classNames:(NSSet *)classNames
                 executables:(NSSet *)executables
{
  if ((self = [super init])) {
    _path = [path copy];
    _classNames = [classNames copy];
    _executables = [executables copy];
  }
  return self;
}

#if !__has_feature(objc_arc)
- (void)dealloc
{
  [_path release];
  [_classNames release];
  [_executables release];
  [super dealloc];
}
#endif

@end

@implementation GWRunningProgram {
  NSString *_windowClass;
  NSString *_instance;
  NSSet *_pids;
  NSSet *_executables;
  NSSet *_appImages;
  NSSet *_launchIDs;
  NSSet *_ancestors;
}

@synthesize windowClass = _windowClass;
@synthesize instance = _instance;
@synthesize pids = _pids;
@synthesize executables = _executables;
@synthesize appImages = _appImages;
@synthesize launchIDs = _launchIDs;
@synthesize ancestors = _ancestors;

+ (GWRunningProgram *)programWithClass:(NSString *)windowClass
                              instance:(NSString *)instance
                                  pids:(NSSet *)pids
                                  tree:(GWProcessTree *)tree
{
  NSMutableSet *programs = [NSMutableSet set];
  NSMutableSet *images = [NSMutableSet set];
  NSMutableSet *launches = [NSMutableSet set];
  NSMutableSet *above = [NSMutableSet set];
  for (NSNumber *pid in pids) {
    NSString *program = Resolved([GWProcessTree executableOfProcess:[pid intValue]]);
    if (program != nil) {
      [programs addObject:program];
    }
    NSString *image = Resolved(GWEnvironmentValueOfProcess([pid intValue], @"APPIMAGE"));
    if (image != nil) {
      [images addObject:image];
    }
    NSString *launch = GWEnvironmentValueOfProcess([pid intValue], GWLaunchIDVariable);
    if ([launch length] > 0) {
      [launches addObject:launch];
    }
    /* Capped as the walks of the process table are, as a reused process
     * id can close a cycle (S-DOCK-024). */
    int current = [pid intValue];
    for (int step = 0; step < 64 && current > 1; step++) {
      [above addObject:@(current)];
      current = [tree parentOfPid:current];
    }
  }
  return [[GWRunningProgram alloc] initWithClass:windowClass
                                        instance:instance
                                            pids:pids
                                     executables:programs
                                       appImages:images
                                       launchIDs:launches
                                       ancestors:above];
}

- (instancetype)initWithClass:(NSString *)windowClass
                     instance:(NSString *)instance
                         pids:(NSSet *)pids
                  executables:(NSSet *)executables
                    appImages:(NSSet *)appImages
                    launchIDs:(NSSet *)launchIDs
                    ancestors:(NSSet *)ancestors
{
  if ((self = [super init])) {
    _windowClass = [windowClass copy];
    _instance = [instance copy];
    _pids = [pids copy];
    _executables = [executables copy];
    _appImages = [appImages copy];
    _launchIDs = [launchIDs copy];
    _ancestors = [ancestors copy];
  }
  return self;
}

#if !__has_feature(objc_arc)
- (void)dealloc
{
  [_windowClass release];
  [_instance release];
  [_pids release];
  [_executables release];
  [_appImages release];
  [_launchIDs release];
  [_ancestors release];
  [super dealloc];
}
#endif

@end

GWAppMatch GWAppIdentityMatch(GWAppIdentity *identity, GWRunningProgram *program, int launchedPid,
                              NSString *launchID)
{
  if (identity == nil || program == nil) {
    return GWAppMatchNone;
  }
  if (([launchID length] > 0 && [program.launchIDs containsObject:launchID]) ||
      (launchedPid > 0 && [program.ancestors containsObject:@(launchedPid)])) {
    return GWAppMatchLaunch;
  }
  NSMutableSet *files = [NSMutableSet setWithSet:identity.executables];
  if (identity.path != nil) {
    [files addObject:Resolved(identity.path)];
  }
  if ([program.executables intersectsSet:identity.executables] ||
      [program.appImages intersectsSet:files]) {
    return GWAppMatchExecutable;
  }
  if ([identity.classNames containsObject:GWFoldedWindowClass(program.windowClass)] ||
      [identity.classNames containsObject:GWFoldedWindowClass(program.instance)]) {
    return GWAppMatchClass;
  }
  return GWAppMatchNone;
}

GWAppMatch GWAppIdentityMatchWindow(GWAppIdentity *identity, GWClientWindow *window,
                                    int launchedPid, NSString *launchID, GWProcessTree *tree)
{
  NSSet *pids = window.pid > 0 ? [NSSet setWithObject:@(window.pid)] : [NSSet set];
  return GWAppIdentityMatch(identity,
                            [GWRunningProgram programWithClass:window.windowClass
                                                      instance:window.windowInstance
                                                          pids:pids
                                                          tree:tree],
                            launchedPid, launchID);
}
