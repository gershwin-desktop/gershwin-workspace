/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* dladdr(3) and dl_iterate_phdr(3) are extensions of the C library, which
 * glibc declares only with this. */
#define _GNU_SOURCE 1

#import "GWAdministrator.h"
#import "GWFileCopier.h"
#import "GWLocalization.h"
#import "GWOperationQueue.h"
#import "GWPrivilegedChannel.h"
#import "GWTrash.h"

#include <dlfcn.h>
#include <errno.h>
#include <limits.h>
#include <link.h>
#include <poll.h>
#include <signal.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/statvfs.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <unistd.h>

NSString *const GWAdministratorCompletedKey = @"completed";
NSString *const GWAdministratorSkippedKey = @"skipped";
NSString *const GWAdministratorRemovedKey = @"removed";
NSString *const GWAdministratorModesKey = @"modes";
NSString *const GWAdministratorErrorKey = @"error";

/* The scan stays quick on a huge tree: past these it assumes the rest is
 * like what it saw (S-OPS-012). */
static const int ScanDepth = 32;
static const NSInteger ScanEntries = 10000;

#pragma mark - The permission scan (S-OPS-012)

static BOOL MayChangeEntriesOf(NSString *folder)
{
  return access([folder fileSystemRepresentation], W_OK | X_OK) == 0;
}

/* The path that keeps item from being taken out of its folder, or nil. */
static NSString *BlockerOfRemoval(NSString *item)
{
  NSString *folder = [item stringByDeletingLastPathComponent];
  struct stat parent;
  struct stat st;
  if (!MayChangeEntriesOf(folder)) {
    return folder;
  }
  /* A sticky folder lets only the owners of the folder or the item take
   * it out. */
  if (stat([folder fileSystemRepresentation], &parent) == 0 && (parent.st_mode & S_ISVTX) &&
      lstat([item fileSystemRepresentation], &st) == 0 && parent.st_uid != getuid() &&
      st.st_uid != getuid()) {
    return item;
  }
  return nil;
}

static BOOL IsRealFolder(NSString *path)
{
  struct stat st;
  return lstat([path fileSystemRepresentation], &st) == 0 && S_ISDIR(st.st_mode);
}

/* The first folder of the tree at path whose entries the user may not
 * remove; links are not followed. */
static NSString *LockedFolderInTree(NSString *path, int depth, NSInteger *budget)
{
  if (!IsRealFolder(path)) {
    return nil;
  }
  if (!MayChangeEntriesOf(path)) {
    return path;
  }
  if (depth == 0) {
    return nil;
  }
  for (NSString *name in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:path
                                                                             error:NULL]) {
    if (--*budget < 0) {
      return nil;
    }
    NSString *found =
        LockedFolderInTree([path stringByAppendingPathComponent:name], depth - 1, budget);
    if (found != nil) {
      return found;
    }
  }
  return nil;
}

/* A folder that does not exist yet (the Trash) will be made in its
 * nearest existing parent. */
static unsigned long long DeviceOf(NSString *path)
{
  unsigned long long device = 0;
  while ([path length] > 1 && !GWDeviceOfPath(path, &device)) {
    path = [path stringByDeletingLastPathComponent];
  }
  return device;
}

static BOOL OnSameVolume(NSString *a, NSString *b)
{
  return DeviceOf(a) == DeviceOf(b);
}

BOOL GWPathIsOnReadOnlyVolume(NSString *path)
{
  struct statvfs vfs;
  return statvfs([path fileSystemRepresentation], &vfs) == 0 && (vfs.f_flag & ST_RDONLY);
}

static NSString *ScanRequest(GWOperationRequest *request, GWTrash *trash)
{
  GWOperationKind kind = request.kind;
  NSString *source = kind == GWOperationKindEmptyTrash ? trash.path : request.source;
  NSArray *names = kind == GWOperationKindEmptyTrash ? [trash visibleNames] : request.names;
  NSMutableArray *receivers = [NSMutableArray array];
  BOOL removes = NO;
  BOOL wholeTrees = kind == GWOperationKindDelete || kind == GWOperationKindEmptyTrash;
  switch (kind) {
    case GWOperationKindCopy:
    case GWOperationKindLink:
    case GWOperationKindAlias:
      [receivers addObject:request.destination ?: source];
      break;
    case GWOperationKindMove:
      [receivers addObject:request.destination];
      removes = YES;
      wholeTrees = !OnSameVolume(source, request.destination);
      break;
    case GWOperationKindTrash:
      [receivers addObject:trash.path];
      removes = YES;
      wholeTrees = !OnSameVolume(source, trash.path);
      break;
    case GWOperationKindPutBack:
      for (NSString *name in names) {
        NSString *original = [trash originalPathForName:name];
        if (original != nil) {
          [receivers addObject:[original stringByDeletingLastPathComponent]];
        }
      }
      removes = YES;
      break;
    case GWOperationKindRename:
      [receivers addObject:request.destination];
      removes = YES;
      break;
    case GWOperationKindDelete:
    case GWOperationKindEmptyTrash:
      removes = YES;
      break;
    case GWOperationKindDuplicate:
    case GWOperationKindNewFolder:
    case GWOperationKindNewFile:
      [receivers addObject:source];
      break;
    case GWOperationKindCompress:
    case GWOperationKindExtract:
      /* Never run as the administrator: a folder the user may not change
       * is an error of the tool (S-OPS-705). */
      break;
  }
  for (NSString *folder in receivers) {
    /* A rename stays where it is: the item is named, below. */
    if (IsRealFolder(folder) && !MayChangeEntriesOf(folder) &&
        !(kind == GWOperationKindRename && [folder isEqual:source])) {
      return folder;
    }
  }
  NSInteger budget = ScanEntries;
  for (NSString *name in removes ? names : @[]) {
    NSString *item = [source stringByAppendingPathComponent:name];
    NSString *blocker = BlockerOfRemoval(item);
    /* A folder that changes its parent rewrites its own ".." entry. */
    if (blocker == nil && kind != GWOperationKindDelete && kind != GWOperationKindEmptyTrash &&
        IsRealFolder(item) && !MayChangeEntriesOf(item)) {
      blocker = item;
    }
    if (blocker == nil && wholeTrees) {
      blocker = LockedFolderInTree(item, ScanDepth, &budget);
    }
    if (blocker != nil) {
      /* The alert names the item the user tried to change, not the folder
       * that keeps it. */
      return [blocker isEqual:source] ? item : blocker;
    }
  }
  return nil;
}

NSString *GWPathNeedingAdministrator(GWOperationRequest *request, GWTrash *trash)
{
  NSString *blocked = ScanRequest(request, trash);
  /* Nobody could change a read-only volume: the operation runs as the user
   * and reports item by item. */
  return (blocked != nil && !GWPathIsOnReadOnlyVolume(blocked)) ? blocked : nil;
}

BOOL GWFolderTakesItems(NSString *folder)
{
  static int elevates = -1;
  if (access([folder fileSystemRepresentation], W_OK) == 0) {
    return YES;
  }
  if (elevates < 0) {
    elevates = geteuid() != 0 && GWElevationToolPath() != nil;
  }
  return elevates && !GWPathIsOnReadOnlyVolume(folder);
}

NSString *GWElevationToolPath(void)
{
  for (NSString *path in @[ @"/usr/bin/sudo", @"/usr/local/bin/sudo", @"/usr/sbin/sudo" ]) {
    if ([[NSFileManager defaultManager] isExecutableFileAtPath:path]) {
      return path;
    }
  }
  return nil;
}

/* Adds the folder of each shared object the process has loaded, once and
 * in load order (dl_iterate_phdr(3)). */
static int AddLoadedFolder(struct dl_phdr_info *info, size_t size, void *data)
{
  NSMutableArray *folders = (__bridge NSMutableArray *)data;
  (void)size;
  if (info->dlpi_name != NULL && info->dlpi_name[0] == '/') {
    NSString *folder =
        [[NSString stringWithUTF8String:info->dlpi_name] stringByDeletingLastPathComponent];
    if (folder != nil && ![folders containsObject:folder]) {
      [folders addObject:folder];
    }
  }
  return 0;
}

NSArray *GWAdministratorSideCommand(NSString *executable)
{
  return GWAdministratorSideCommandWithArguments(
      executable, @[ [NSString stringWithUTF8String:GWFileOperationHelperFlag] ]);
}

NSArray *GWAdministratorSideCommandWithArguments(NSString *executable, NSArray *arguments)
{
  if (executable == nil) {
    return nil;
  }
  /* The elevation tool clears the environment, LD_LIBRARY_PATH included,
   * and the loader configuration need not name the folders the
   * application's frameworks were found in: without them the side could
   * not even start, after the user gave the password.  So the command
   * itself names the folders of the very libraries this process runs
   * with, its own framework first. */
  NSMutableArray *folders = [NSMutableArray array];
  Dl_info own;
  if (dladdr((void *)GWAdministratorSideCommand, &own) != 0 && own.dli_fname != NULL &&
      own.dli_fname[0] == '/') {
    [folders addObject:[[NSString stringWithUTF8String:own.dli_fname]
                           stringByDeletingLastPathComponent]];
  }
  dl_iterate_phdr(AddLoadedFolder, (__bridge void *)folders);
  NSString *libraries =
      [@"LD_LIBRARY_PATH=" stringByAppendingString:[folders componentsJoinedByString:@":"]];
  return [@[ @"/usr/bin/env", libraries, executable ] arrayByAddingObjectsFromArray:arguments];
}

NSArray *GWAdministratorCommand(NSString *executable)
{
  return GWAdministratorCommandWithArguments(
      executable, @[ [NSString stringWithUTF8String:GWFileOperationHelperFlag] ]);
}

GWElevatedEnd GWElevatedEndForExitStatus(int status)
{
  /* sudo(8) ends with 1 when it was given no password or a wrong one,
   * and its prompt has said so; a helper reports its own failures with
   * another status (GWElevatedHelperFailedStatus). */
  return status == 0 ? GWElevatedEndDone
                     : (status == 1 ? GWElevatedEndRefused : GWElevatedEndFailed);
}

NSArray *GWAdministratorCommandWithArguments(NSString *executable, NSArray *arguments)
{
  NSString *tool = GWElevationToolPath();
  NSArray *side = GWAdministratorSideCommandWithArguments(executable, arguments);
  if (tool == nil || side == nil || geteuid() == 0) {
    return nil;
  }
  return [@[ tool, @"-A" ] arrayByAddingObjectsFromArray:side];
}

#pragma mark - Messages (S-OPS-014)

/* A missing or wrong argument reads as nil, never as a crash. */
static id Argument(NSArray *message, NSUInteger index, Class kind)
{
  id value = index < [message count] ? [message objectAtIndex:index] : nil;
  return [value isKindOfClass:kind] ? value : nil;
}

static BOOL Send(int descriptor, NSArray *message)
{
  NSData *frame = GWPrivilegedEncodeMessage(message);
  return frame != nil && GWPrivilegedWriteAll(descriptor, frame);
}

static NSDictionary *ErrorPlist(NSError *error)
{
  NSString *path = [[error userInfo] objectForKey:GWOperationErrorPathKey]
                       ?: [[error userInfo] objectForKey:NSFilePathErrorKey];
  return @{
    @"domain" : [error domain] ?: GWOperationErrorDomain,
    @"code" : @([error code]),
    @"reason" : [error localizedDescription] ?: @"",
    @"path" : path ?: @""
  };
}

static NSError *ErrorFromPlist(NSDictionary *plist)
{
  if (![plist isKindOfClass:[NSDictionary class]]) {
    return nil;
  }
  NSString *domain = [plist objectForKey:@"domain"];
  NSNumber *code = [plist objectForKey:@"code"];
  NSString *reason = [plist objectForKey:@"reason"];
  NSString *path = [plist objectForKey:@"path"];
  if (![domain isKindOfClass:[NSString class]] || ![code isKindOfClass:[NSNumber class]]) {
    return nil;
  }
  NSMutableDictionary *info = [NSMutableDictionary dictionary];
  if ([reason isKindOfClass:[NSString class]] && [reason length] > 0) {
    [info setObject:reason forKey:NSLocalizedDescriptionKey];
  }
  if ([path isKindOfClass:[NSString class]] && [path length] > 0) {
    [info setObject:path forKey:GWOperationErrorPathKey];
    [info setObject:path forKey:NSFilePathErrorKey];
  }
  return [NSError errorWithDomain:domain code:[code integerValue] userInfo:info];
}

/* An absolute folder that is reached through no link, as realpath(3)
 * answers it; a link swapped in later cannot redirect the root side. */
static BOOL IsPlainFolder(id path)
{
  char resolved[PATH_MAX];
  if (![path isKindOfClass:[NSString class]] || ![path isAbsolutePath] ||
      realpath([path fileSystemRepresentation], resolved) == NULL) {
    return NO;
  }
  return strcmp(resolved, [path fileSystemRepresentation]) == 0 && IsRealFolder(path);
}

static BOOL ArePlainNames(id names)
{
  if (![names isKindOfClass:[NSArray class]] || [names count] == 0) {
    return NO;
  }
  for (id name in names) {
    if (![name isKindOfClass:[NSString class]] || [name length] == 0 ||
        [name rangeOfString:@"/"].location != NSNotFound || [name isEqual:@"."] ||
        [name isEqual:@".."]) {
      return NO;
    }
  }
  return YES;
}

static NSString *Resolved(NSString *path)
{
  char resolved[PATH_MAX];
  if (path == nil || realpath([path fileSystemRepresentation], resolved) == NULL) {
    return path;
  }
  return [[NSFileManager defaultManager] stringWithFileSystemRepresentation:resolved
                                                                     length:strlen(resolved)];
}

#pragma mark - The administrator side

@interface GWAdministratorSide : NSObject <GWOperationDelegate>
@end

@implementation GWAdministratorSide {
  int _output;
  GWOperationQueue *_queue;
  GWOperation *_operation;
  void (^_conflictReply)(GWConflictChoice choice, BOOL all);
  void (^_errorReply)(GWErrorChoice choice);
  BOOL _done;
  int _status;
}

- (void)send:(NSArray *)message
{
  Send(_output, message);
}

- (void)readInput:(id)unused
{
  @autoreleasepool {
    NSMutableData *buffer = [NSMutableData data];
    char bytes[4096];
    BOOL malformed = NO;
    while (!malformed) {
      ssize_t count = read(STDIN_FILENO, bytes, sizeof(bytes));
      if (count < 0 && errno == EINTR) {
        continue;
      }
      if (count <= 0) {
        break;
      }
      [buffer appendBytes:bytes length:(NSUInteger)count];
      for (NSArray *message in GWPrivilegedTakeMessages(buffer, &malformed)) {
        [self performSelectorOnMainThread:@selector(receive:) withObject:message waitUntilDone:NO];
      }
    }
    [self performSelectorOnMainThread:@selector(inputEnded) withObject:nil waitUntilDone:NO];
  }
}

- (void)finishWithStatus:(int)status end:(NSDictionary *)end
{
  [self send:@[ GWPrivilegedEndOperation, end ]];
  _status = status;
  _done = YES;
}

- (void)startOperation:(NSDictionary *)plist
{
  NSNumber *kind = [plist objectForKey:@"kind"];
  NSString *source = [plist objectForKey:@"source"];
  NSString *destination = [plist objectForKey:@"destination"];
  NSString *trashPath = [plist objectForKey:@"trash"];
  NSArray *targets = [plist objectForKey:@"targets"];
  NSNumber *options = [plist objectForKey:@"options"];
  BOOL valid = [kind isKindOfClass:[NSNumber class]] && [kind integerValue] >= 0 &&
               [kind integerValue] <= GWOperationKindAlias && IsPlainFolder(source) &&
               (destination == nil || IsPlainFolder(destination)) && IsPlainFolder(trashPath) &&
               ArePlainNames([plist objectForKey:@"names"]) &&
               (targets == nil || ArePlainNames(targets)) &&
               [options isKindOfClass:[NSNumber class]];
  NSError *error = nil;
  if (valid) {
    GWOperationRequest *request =
        [GWOperationRequest requestWithKind:(GWOperationKind)[kind integerValue]
                                     source:source
                                destination:destination
                                      names:[plist objectForKey:@"names"]];
    request.targetNames = targets;
    request.options = (GWOperationOptions)[options unsignedIntegerValue];
    request.duplicatesInPlace = [[plist objectForKey:@"inPlace"] boolValue];
    request.confirmed = YES;
    GWTrash *trash = [[GWTrash alloc] initWithPath:trashPath];
    trash.keepsOriginsUnchanged = YES;
    _queue = [[GWOperationQueue alloc] initWithTrash:trash];
    _operation = [_queue addRequest:request delegate:self error:&error];
  }
  if (_operation == nil) {
    NSDictionary *reason = error != nil ? ErrorPlist(error) : @{
      @"domain" : GWOperationErrorDomain,
      @"code" : @(GWOperationErrorMissingItem),
      @"reason" : GWLocalized(@"the request names items that cannot be changed safely",
                              @"reason, made a sentence")
    };
    [self finishWithStatus:1 end:@{ GWAdministratorErrorKey : reason }];
  }
}

- (void)receive:(NSArray *)message
{
  NSString *name = [message objectAtIndex:0];
  if ([name isEqual:GWPrivilegedOperation] && _queue == nil) {
    NSDictionary *plist = Argument(message, 1, [NSDictionary class]);
    if (plist != nil) {
      [self startOperation:plist];
    }
  }
  else if ([name isEqual:GWPrivilegedAnswer]) {
    NSNumber *choice = Argument(message, 1, [NSNumber class]);
    BOOL all = [Argument(message, 2, [NSNumber class]) boolValue];
    void (^conflict)(GWConflictChoice, BOOL) = _conflictReply;
    void (^error)(GWErrorChoice) = _errorReply;
    _conflictReply = nil;
    _errorReply = nil;
    if (choice == nil) {
      [_operation stop];
    }
    else if (conflict != nil) {
      conflict((GWConflictChoice)[choice integerValue], all);
    }
    else if (error != nil) {
      error((GWErrorChoice)[choice integerValue]);
    }
  }
  else if ([name isEqual:GWPrivilegedStop]) {
    [_operation stop];
  }
}

- (void)inputEnded
{
  /* The user's side is gone: nobody is left to answer or to report to. */
  [_operation stop];
  if (_operation == nil) {
    _done = YES;
  }
}

- (int)run
{
  /* The channel gets a descriptor of its own, and standard output goes to
   * the error output, so no stray print can break a message. */
  _output = dup(STDOUT_FILENO);
  dup2(STDERR_FILENO, STDOUT_FILENO);
  [self send:@[ GWPrivilegedReady ]];
  [NSThread detachNewThreadSelector:@selector(readInput:) toTarget:self withObject:nil];
  /* A timer keeps the run loop waiting instead of returning at once. */
  NSTimer *keep = [NSTimer scheduledTimerWithTimeInterval:3600
                                                   target:self
                                                 selector:@selector(self)
                                                 userInfo:nil
                                                  repeats:YES];
  while (!_done) {
    @autoreleasepool {
      [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate distantFuture]];
    }
  }
  [keep invalidate];
  return _status;
}

- (void)operation:(GWOperation *)operation
    resolveConflict:(GWOperationConflict *)conflict
              reply:(void (^)(GWConflictChoice choice, BOOL applyToAll))reply
{
  _conflictReply = [reply copy];
  [self send:@[
    GWPrivilegedAskConflict, @(conflict.type), conflict.sourcePath, conflict.destinationPath
  ]];
}

- (void)operation:(GWOperation *)operation
      handleError:(NSError *)error
            reply:(void (^)(GWErrorChoice choice))reply
{
  _errorReply = [reply copy];
  [self send:@[ GWPrivilegedAskToSkip, ErrorPlist(error) ]];
}

- (void)operationDidUpdateProgress:(GWOperation *)operation
{
  [self send:@[ GWPrivilegedProgressDone, [operation status], operation.currentPath ?: @"" ]];
}

- (void)operationDidFinish:(GWOperation *)operation
{
  NSMutableArray *completed = [NSMutableArray array];
  for (GWOperationItem *item in operation.completedItems) {
    [completed addObject:@[ item.fromPath ?: @"", item.toPath ?: @"" ]];
  }
  NSMutableDictionary *end = [NSMutableDictionary dictionary];
  [end setObject:completed forKey:GWAdministratorCompletedKey];
  [end setObject:operation.skippedPaths ?: @[] forKey:GWAdministratorSkippedKey];
  [end setObject:operation.removedSourceFolders ?: @[] forKey:GWAdministratorRemovedKey];
  [end setObject:operation.removedSourceFolderModes ?: @{} forKey:GWAdministratorModesKey];
  if (operation.error != nil) {
    [end setObject:ErrorPlist(operation.error) forKey:GWAdministratorErrorKey];
  }
  [self finishWithStatus:operation.state == GWOperationStateDone ? 0 : 1 end:end];
}

@end

int GWAdministratorMain(void)
{
  /* A write to a side that went away fails instead of ending the process. */
  signal(SIGPIPE, SIG_IGN);
  @autoreleasepool {
    return [[[GWAdministratorSide alloc] init] run];
  }
}

#pragma mark - The user's side

/* Starts command with fresh pipes for its standard input, output and
 * error output, a fixed environment and nothing else open; -1 on failure. */
static pid_t Spawn(NSArray *command, int *input, int *output, int *errors)
{
  int pipes[3][2];
  int made = 0;
  for (; made < 3; made++) {
    if (pipe(pipes[made]) != 0) {
      break;
    }
  }
  if (made < 3) {
    for (int i = 0; i < made; i++) {
      close(pipes[i][0]);
      close(pipes[i][1]);
    }
    return -1;
  }
  NSUInteger count = [command count];
  char **arguments = calloc(count + 1, sizeof(char *));
  for (NSUInteger i = 0; i < count; i++) {
    arguments[i] = strdup([[command objectAtIndex:i] fileSystemRepresentation]);
  }
  /* What the password prompt needs to appear, nothing more. */
  const char *kept[] = { "DISPLAY",           "XAUTHORITY", "SUDO_ASKPASS",
                         "ASKPASS_REQUESTER", "HOME",       "LANG" };
  char *environment[sizeof(kept) / sizeof(kept[0]) + 2];
  int used = 0;
  environment[used++] = strdup("PATH=/usr/bin:/bin:/usr/sbin:/sbin");
  for (size_t i = 0; i < sizeof(kept) / sizeof(kept[0]); i++) {
    const char *value = getenv(kept[i]);
    if (value != NULL) {
      size_t length = strlen(kept[i]) + strlen(value) + 2;
      environment[used] = malloc(length);
      snprintf(environment[used++], length, "%s=%s", kept[i], value);
    }
  }
  environment[used] = NULL;
  long limit = sysconf(_SC_OPEN_MAX);
  int highest = (int)(limit > 0 && limit < 65536 ? limit : 65536);
  pid_t pid = fork();
  if (pid == 0) {
    /* Only calls that are safe after fork in a threaded process. */
    dup2(pipes[0][0], STDIN_FILENO);
    dup2(pipes[1][1], STDOUT_FILENO);
    dup2(pipes[2][1], STDERR_FILENO);
    for (int fd = 3; fd < highest; fd++) {
      close(fd);
    }
    execve(arguments[0], arguments, environment);
    _exit(127);
  }
  for (NSUInteger i = 0; i < count; i++) {
    free(arguments[i]);
  }
  free(arguments);
  for (int i = 0; i < used; i++) {
    free(environment[i]);
  }
  close(pipes[0][0]);
  close(pipes[1][1]);
  close(pipes[2][1]);
  *input = pipes[0][1];
  *output = pipes[1][0];
  *errors = pipes[2][0];
  if (pid < 0) {
    close(*input);
    close(*output);
    close(*errors);
  }
  return pid;
}

/* path as the request named it, where the run used the resolved form. */
static NSString *Unresolved(NSString *path, NSDictionary *originals)
{
  for (NSString *resolved in originals) {
    NSString *original = [originals objectForKey:resolved];
    if ([path isEqual:resolved]) {
      return original;
    }
    if ([path hasPrefix:[resolved stringByAppendingString:@"/"]]) {
      return [original stringByAppendingPathComponent:[path substringFromIndex:[resolved length]]];
    }
  }
  return path;
}

static NSArray *UnresolvedPaths(id paths, NSDictionary *originals)
{
  NSMutableArray *result = [NSMutableArray array];
  for (id path in [paths isKindOfClass:[NSArray class]] ? paths : @[]) {
    if ([path isKindOfClass:[NSString class]]) {
      [result addObject:[path length] > 0 ? Unresolved(path, originals) : @""];
    }
  }
  return result;
}

/* The end as the operation reads it: paths as the request named them. */
static NSDictionary *EndOfRun(NSDictionary *plist, NSDictionary *originals)
{
  NSMutableArray *completed = [NSMutableArray array];
  id pairs = [plist objectForKey:GWAdministratorCompletedKey];
  for (id pair in [pairs isKindOfClass:[NSArray class]] ? pairs : @[]) {
    NSArray *paths = UnresolvedPaths(pair, originals);
    if ([paths count] == 2) {
      [completed addObject:paths];
    }
  }
  NSMutableDictionary *modes = [NSMutableDictionary dictionary];
  NSDictionary *stored = [plist objectForKey:GWAdministratorModesKey];
  for (id path in [stored isKindOfClass:[NSDictionary class]] ? stored : @{}) {
    if ([path isKindOfClass:[NSString class]]) {
      [modes setObject:[stored objectForKey:path] forKey:Unresolved(path, originals)];
    }
  }
  NSMutableDictionary *end = [NSMutableDictionary dictionary];
  [end setObject:completed forKey:GWAdministratorCompletedKey];
  [end setObject:UnresolvedPaths([plist objectForKey:GWAdministratorSkippedKey], originals)
          forKey:GWAdministratorSkippedKey];
  [end setObject:UnresolvedPaths([plist objectForKey:GWAdministratorRemovedKey], originals)
          forKey:GWAdministratorRemovedKey];
  [end setObject:modes forKey:GWAdministratorModesKey];
  NSError *error = ErrorFromPlist([plist objectForKey:GWAdministratorErrorKey]);
  if (error != nil) {
    [end setObject:error forKey:GWAdministratorErrorKey];
  }
  return end;
}

/* Puts a question of the administrator side to the relay; the answer, or
 * nil for a question that does not make sense. */
static NSArray *AnswerQuestion(NSArray *message, id<GWAdministratorRelay> relay,
                               NSDictionary *originals)
{
  NSString *name = [message objectAtIndex:0];
  if ([name isEqual:GWPrivilegedAskConflict]) {
    NSNumber *type = Argument(message, 1, [NSNumber class]);
    NSString *source = Argument(message, 2, [NSString class]);
    NSString *destination = Argument(message, 3, [NSString class]);
    BOOL all = NO;
    /* The choices offered depend on the kind, so an unknown kind is never
     * answered with a guess. */
    if (type == nil || [type integerValue] < GWConflictTypeFiles ||
        [type integerValue] > GWConflictTypeMixed || source == nil || destination == nil) {
      return @[ GWPrivilegedAnswer, @(GWConflictChoiceStop), @NO ];
    }
    GWConflictChoice choice = [relay administratorAsksConflict:(GWConflictType)[type integerValue]
                                                        source:Unresolved(source, originals)
                                                   destination:Unresolved(destination, originals)
                                                    applyToAll:&all];
    return @[ GWPrivilegedAnswer, @(choice), @(all) ];
  }
  if ([name isEqual:GWPrivilegedAskToSkip]) {
    NSError *error = ErrorFromPlist(Argument(message, 1, [NSDictionary class]));
    if (error == nil) {
      return @[ GWPrivilegedAnswer, @(GWErrorChoiceStop), @NO ];
    }
    NSString *path = [[error userInfo] objectForKey:GWOperationErrorPathKey];
    if (path != nil) {
      NSMutableDictionary *info = [[error userInfo] mutableCopy];
      [info setObject:Unresolved(path, originals) forKey:GWOperationErrorPathKey];
      [info setObject:Unresolved(path, originals) forKey:NSFilePathErrorKey];
      error = [NSError errorWithDomain:[error domain] code:[error code] userInfo:info];
    }
    return @[ GWPrivilegedAnswer, @([relay administratorAsksAboutError:error]), @NO ];
  }
  return nil;
}

NSDictionary *GWRunAsAdministrator(NSArray *command, GWOperationRequest *request,
                                   NSString *trashPath, id<GWAdministratorRelay> relay,
                                   NSError **failure)
{
  /* The administrator side refuses paths through links, so it gets the
   * resolved ones; the results are mapped back. */
  NSMutableDictionary *originals = [NSMutableDictionary dictionary];
  NSMutableDictionary *plist = [NSMutableDictionary dictionary];
  NSDictionary *named = @{
    @"source" : request.source ?: trashPath,
    @"destination" : request.destination ?: @"",
    @"trash" : trashPath
  };
  for (NSString *key in named) {
    NSString *path = [named objectForKey:key];
    if ([path length] > 0) {
      NSString *resolved = Resolved(path);
      [plist setObject:resolved forKey:key];
      if (![resolved isEqual:path]) {
        [originals setObject:path forKey:resolved];
      }
    }
  }
  [plist setObject:@(request.kind) forKey:@"kind"];
  [plist setObject:request.names ?: @[] forKey:@"names"];
  [plist setObject:@(request.options) forKey:@"options"];
  [plist setObject:@(request.duplicatesInPlace) forKey:@"inPlace"];
  if (request.targetNames != nil) {
    [plist setObject:request.targetNames forKey:@"targets"];
  }

  /* A write to a side that went away fails instead of ending the process. */
  signal(SIGPIPE, SIG_IGN);
  int input = -1;
  int output = -1;
  int errors = -1;
  pid_t pid = Spawn(command, &input, &output, &errors);
  int status = 0;
  BOOL ready = NO;
  BOOL stopSent = NO;
  BOOL malformed = NO;
  NSDictionary *end = nil;
  NSMutableData *buffer = [NSMutableData data];
  NSMutableData *errorText = [NSMutableData data];
  struct pollfd watched[2] = { { output, POLLIN, 0 }, { errors, POLLIN, 0 } };
  while (pid > 0 && end == nil && !malformed && watched[0].fd >= 0) {
    if ([relay isStopped] && !stopSent) {
      stopSent = YES;
      /* Before the operation went over, the password prompt is still up:
       * the elevation tool is ended instead. */
      if (ready) {
        Send(input, @[ GWPrivilegedStop ]);
      }
      else {
        kill(pid, SIGTERM);
      }
    }
    if (poll(watched, 2, 100) <= 0) {
      continue;
    }
    for (int i = 0; i < 2; i++) {
      char bytes[4096];
      if (watched[i].fd < 0 || watched[i].revents == 0) {
        continue;
      }
      ssize_t count = read(watched[i].fd, bytes, sizeof(bytes));
      if (count <= 0 && !(count < 0 && errno == EINTR)) {
        watched[i].fd = -1;
      }
      else if (count > 0) {
        [(i == 0 ? buffer : errorText) appendBytes:bytes length:(NSUInteger)count];
      }
    }
    for (NSArray *message in GWPrivilegedTakeMessages(buffer, &malformed)) {
      NSString *name = [message objectAtIndex:0];
      if ([name isEqual:GWPrivilegedReady] && !ready) {
        ready = YES;
        /* Sent only now: earlier it could fill the pipe while the
         * password is asked for. */
        Send(input, @[ GWPrivilegedOperation, plist ]);
      }
      else if ([name isEqual:GWPrivilegedProgressDone]) {
        [relay administratorReportedStatus:Argument(message, 1, [NSDictionary class])
                               currentPath:Unresolved(Argument(message, 2, [NSString class]),
                                                      originals)];
      }
      else if ([name isEqual:GWPrivilegedEndOperation]) {
        end = EndOfRun(Argument(message, 1, [NSDictionary class]) ?: @{}, originals);
      }
      else {
        NSArray *answer = AnswerQuestion(message, relay, originals);
        if (answer != nil) {
          Send(input, answer);
        }
      }
    }
  }
  if (pid > 0) {
    if (end == nil) {
      kill(pid, SIGTERM);
    }
    close(input);
    while (errors >= 0 && [errorText length] < 65536) {
      char bytes[4096];
      ssize_t count = read(errors, bytes, sizeof(bytes));
      if (count <= 0) {
        break;
      }
      [errorText appendBytes:bytes length:(NSUInteger)count];
    }
    close(output);
    close(errors);
    while (waitpid(pid, &status, 0) < 0 && errno == EINTR) {
    }
  }
  if (end != nil) {
    return end;
  }
  if (failure != NULL) {
    NSString *text = [[[NSString alloc] initWithData:errorText encoding:NSUTF8StringEncoding]
        stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    /* The elevation tool ends with status 1 when it was given no
     * password: its prompt has told the user why (S-OPS-013).  Any other
     * end before the ready message is the side failing to start, such as
     * a library its loader cannot find, which the user must hear about
     * since the password was accepted. */
    BOOL refused = !ready && pid > 0 &&
                   ((WIFEXITED(status) &&
                     GWElevatedEndForExitStatus(WEXITSTATUS(status)) == GWElevatedEndRefused) ||
                    [relay isStopped]);
    *failure =
        [NSError errorWithDomain:GWOperationErrorDomain
                            code:refused ? GWOperationErrorAdministratorRefused
                                         : GWOperationErrorAdministratorEnded
                        userInfo:@{
                          NSLocalizedDescriptionKey : [text length] > 0
                              ? text
                              : GWLocalized(@"The operation as administrator ended unexpectedly.",
                                            @"alert")
                        }];
  }
  return nil;
}
