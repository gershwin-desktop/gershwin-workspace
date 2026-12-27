/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Compress and Extract as operations of the engine (S-OPS-701 to
 * S-OPS-706).  They run on the operation's thread like a copy: the
 * progress row reads their counters, Stop ends the tool and removes what
 * it wrote, and a failure ends the operation with one error.  The output
 * is written under a hidden name in the destination folder and appears
 * under its real name only when complete, never replacing anything.
 * Labels, comments, forks and every other user attribute travel in the
 * AppleDouble companions of the other side's convention (S-OPS-709). */

#import <GWCoreServices/GWMissingProgram.h>
#import <GWCoreServices/GWTaskLaunch.h>

#import "GSAppleDouble.h"
#import "GSFileMetadata.h"
#import "GWAlias.h"
#import "GWArchiving.h"
#import "GWClassicFile.h"
#import "GWFileCopier.h"
#import "GWLocalization.h"
#import "GWOperationPrivate.h"

#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <signal.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

/* How long the worker waits for the tool before it looks at Stop again. */
static const int PollMilliseconds = 100;

/* The line the shell around a tool ends its standard error with. */
#define GWStatusMark "@gw-tool-status "

typedef struct {
  BOOL launched;
  BOOL stopped;
  int status;
} GWToolRun;

static NSString *Quoted(NSString *name)
{
  return [NSString stringWithFormat:@"\u201c%@\u201d", name ?: @""];
}

static NSError *ArchiveError(GWOperationErrorCode code, NSString *path, NSString *title,
                             NSString *text)
{
  NSMutableDictionary *info = [NSMutableDictionary dictionary];
  [info setObject:title forKey:NSLocalizedDescriptionKey];
  if (text != nil) {
    [info setObject:text forKey:NSLocalizedRecoverySuggestionErrorKey];
  }
  if (path != nil) {
    [info setObject:path forKey:GWOperationErrorPathKey];
  }
  return [NSError errorWithDomain:GWOperationErrorDomain code:code userInfo:info];
}

static BOOL Exists(NSString *path)
{
  struct stat st;
  return lstat([path fileSystemRepresentation], &st) == 0;
}

static NSString *PathFrom(const char *buffer)
{
  return [[NSFileManager defaultManager] stringWithFileSystemRepresentation:buffer
                                                                     length:strlen(buffer)];
}

static void NonBlocking(int fd)
{
  int flags = fcntl(fd, F_GETFL);
  if (flags >= 0) {
    fcntl(fd, F_SETFL, flags | O_NONBLOCK);
  }
}

/* Reads what is there; NO at the end of the stream. */
static BOOL Drain(int fd, NSMutableData *into)
{
  char buffer[65536];
  for (;;) {
    ssize_t n = read(fd, buffer, sizeof buffer);
    if (n > 0) {
      [into appendBytes:buffer length:(NSUInteger)n];
      continue;
    }
    if (n == 0) {
      return NO;
    }
    return errno == EAGAIN || errno == EINTR;
  }
}

/* Where an output is written until it is complete (S-OPS-701): on the
 * file system of folder, so the rename that shows it is instant, and out
 * of folder where the temporary folder allows, so nothing appears in it
 * before the result; else under a hidden name in folder itself. */
static NSString *ScratchFolder(NSString *folder)
{
  NSString *temporary = NSTemporaryDirectory();
  struct stat there, here;
  if (stat([temporary fileSystemRepresentation], &there) == 0 &&
      stat([folder fileSystemRepresentation], &here) == 0 && there.st_dev == here.st_dev &&
      access([temporary fileSystemRepresentation], W_OK) == 0) {
    return temporary;
  }
  return folder;
}

/* Moves file to a free name in folder without ever replacing an item:
 * a hard link fails when the name is taken.  A file system without hard
 * links gets a rename to a name that was free a moment before. */
static NSString *PlaceFile(NSString *file, NSString *folder, NSString *name)
{
  for (;;) {
    NSString *target = [folder
        stringByAppendingPathComponent:GWArchiveFreeName(name, NO, ^BOOL(NSString *candidate) {
          return Exists([folder stringByAppendingPathComponent:candidate]);
        })];
    if (link([file fileSystemRepresentation], [target fileSystemRepresentation]) == 0) {
      unlink([file fileSystemRepresentation]);
      return target;
    }
    if (errno == EEXIST) {
      continue;
    }
    if (rename([file fileSystemRepresentation], [target fileSystemRepresentation]) == 0) {
      return target;
    }
    return nil;
  }
}

/* The same for a folder: the name is taken by an empty folder first,
 * which the rename then replaces. */
static NSString *PlaceFolder(NSString *source, NSString *folder, NSString *name)
{
  for (;;) {
    NSString *target = [folder
        stringByAppendingPathComponent:GWArchiveFreeName(name, YES, ^BOOL(NSString *candidate) {
          return Exists([folder stringByAppendingPathComponent:candidate]);
        })];
    if (mkdir([target fileSystemRepresentation], 0700) != 0) {
      if (errno == EEXIST) {
        continue;
      }
      return nil;
    }
    if (rename([source fileSystemRepresentation], [target fileSystemRepresentation]) == 0) {
      return target;
    }
    rmdir([target fileSystemRepresentation]);
    return nil;
  }
}

/* The largest companion an extraction reads; a larger one stays the
 * item's sidecar, so an archive of crafted companions cannot make it hold
 * much in memory. */
static const off_t CompanionLimit = 32 * 1024 * 1024;

/* The companion of the item at path as a zip carries it, nil when the item
 * has nothing worth one; NO when its attributes could not be read. */
static BOOL CompanionOf(NSString *path, NSData **companion)
{
  GSAppleDouble *ad = nil;
  NSArray *names = nil;
  *companion = nil;
  if (!GWItemAppleDouble(path, &ad, &names)) {
    return NO;
  }
  NSData *info = [ad finderInfo];
  /* An all-zero FinderInfo or an empty fork says nothing. */
  if (info != nil && [info isEqual:[NSMutableData dataWithLength:[info length]]]) {
    [ad setFinderInfo:nil];
  }
  if ([[ad resourceFork] length] == 0) {
    [ad setResourceFork:nil];
  }
  NSData *quarantine = [[ad extendedAttributes] objectForKey:@"com.apple.quarantine"];
  if (quarantine != nil) {
    [ad setXattr:[GSFileMetadata sidecarQuarantine:quarantine] forKey:@"com.apple.quarantine"];
  }
  if (ad != nil &&
      ([ad hasFinderInfo] || [ad hasResourceFork] || [[ad extendedAttributes] count] > 0)) {
    *companion = [ad appleDoubleData];
  }
  return YES;
}

/* Adds relative (below source) to names and, for a folder, everything
 * below it; a "._x" sidecar beside its item x is no member, as what it
 * holds is in x's companion, which goes below stage/__MACOSX.  The reason
 * when something could not be read, else nil. */
static NSString *CollectMembers(NSString *source, NSString *relative, NSString *stage,
                                NSMutableData *names, NSUInteger *companions, BOOL (^stopped)(void))
{
  NSString *path = [source stringByAppendingPathComponent:relative];
  NSData *companion = nil;
  if (stopped()) {
    return @"";
  }
  if (!CompanionOf(path, &companion)) {
    return GWErrorSentence([NSString stringWithUTF8String:strerror(errno)]);
  }
  if (companion != nil) {
    NSString *file = [stage stringByAppendingPathComponent:GWArchiveCompanionMember(relative)];
    [[NSFileManager defaultManager] createDirectoryAtPath:[file stringByDeletingLastPathComponent]
                              withIntermediateDirectories:YES
                                               attributes:nil
                                                    error:NULL];
    if (![companion writeToFile:file atomically:NO]) {
      return GWErrorSentence([NSString stringWithUTF8String:strerror(errno)]);
    }
    (*companions)++;
  }
  const char *bytes = [relative fileSystemRepresentation];
  [names appendBytes:bytes length:strlen(bytes) + 1];
  struct stat st;
  if (lstat([path fileSystemRepresentation], &st) != 0 || !S_ISDIR(st.st_mode)) {
    return nil;
  }
  DIR *folder = opendir([path fileSystemRepresentation]);
  if (folder == NULL) {
    return GWErrorSentence([NSString stringWithUTF8String:strerror(errno)]);
  }
  NSMutableSet *children = [NSMutableSet set];
  struct dirent *entry;
  while ((entry = readdir(folder)) != NULL) {
    if (strcmp(entry->d_name, ".") != 0 && strcmp(entry->d_name, "..") != 0) {
      [children addObject:PathFrom(entry->d_name)];
    }
  }
  closedir(folder);
  for (NSString *child in [[children allObjects] sortedArrayUsingSelector:@selector(compare:)]) {
    if ([child hasPrefix:@"._"] && [children containsObject:[child substringFromIndex:2]]) {
      continue;
    }
    NSString *reason = CollectMembers(source, [relative stringByAppendingPathComponent:child],
                                      stage, names, companions, stopped);
    if (reason != nil) {
      return reason;
    }
  }
  return nil;
}

/* Gives each item below folder what its "._" sidecar holds as attributes
 * and removes the sidecar; one that is no AppleDouble, is too large, or
 * does not fit the attributes stays.  A read-only item is opened up for
 * the moment, as its attributes cannot be set otherwise. */
static void ApplySidecarsBelow(NSString *folder)
{
  NSMutableArray *sidecars = [NSMutableArray array];
  for (NSString *relative in [[NSFileManager defaultManager] enumeratorAtPath:folder]) {
    if ([[relative lastPathComponent] hasPrefix:@"._"]) {
      [sidecars addObject:[folder stringByAppendingPathComponent:relative]];
    }
  }
  for (NSString *sidecar in sidecars) {
    NSString *item = [[sidecar stringByDeletingLastPathComponent]
        stringByAppendingPathComponent:[[sidecar lastPathComponent] substringFromIndex:2]];
    struct stat side, st;
    if ([[sidecar lastPathComponent] length] <= 2 ||
        lstat([sidecar fileSystemRepresentation], &side) != 0 || !S_ISREG(side.st_mode) ||
        side.st_size > CompanionLimit || lstat([item fileSystemRepresentation], &st) != 0 ||
        S_ISLNK(st.st_mode)) {
      continue;
    }
    BOOL locked = (st.st_mode & S_IWUSR) == 0;
    if (locked) {
      chmod([item fileSystemRepresentation], (st.st_mode & 07777) | S_IWUSR);
    }
    [GSFileMetadata moveSidecarIntoAttributesOfFileAtPath:item];
    if (locked) {
      chmod([item fileSystemRepresentation], st.st_mode & 07777);
    }
  }
}

/* Applies the companions of an extracted archive (S-OPS-709): those in
 * "__MACOSX" (a zip) become the sidecars of their items, then the
 * sidecars, from there or members beside their items (a tar), become
 * attributes where the volume keeps them.  No "__MACOSX" is left. */
static void ApplyCompanions(NSString *scratch)
{
  NSFileManager *files = [NSFileManager defaultManager];
  NSString *store = [scratch stringByAppendingPathComponent:@"__MACOSX"];
  struct stat st;
  if (lstat([store fileSystemRepresentation], &st) == 0 && S_ISDIR(st.st_mode)) {
    for (NSString *relative in [[files enumeratorAtPath:store] allObjects]) {
      NSString *name = [relative lastPathComponent];
      NSString *folder =
          [scratch stringByAppendingPathComponent:[relative stringByDeletingLastPathComponent]];
      NSString *item =
          [folder stringByAppendingPathComponent:[name substringFromIndex:MIN([name length], 2)]];
      NSString *sidecar = [folder stringByAppendingPathComponent:name];
      if ([name length] > 2 && [name hasPrefix:@"._"] && Exists(item) && !Exists(sidecar)) {
        rename([[store stringByAppendingPathComponent:relative] fileSystemRepresentation],
               [sidecar fileSystemRepresentation]);
      }
    }
    [files removeItemAtPath:store error:NULL];
  }
  if ([GSFileMetadata storesMetadataInAppleDoubleAtPath:scratch] != 1) {
    ApplySidecarsBelow(scratch);
  }
}

/* Shows what was extracted into root under a free name in folder, nil when
 * it could not be.  A lone top folder is the result itself, under its own
 * name; a lone file or several items get a folder named after the archive
 * (S-OPS-703), but with loneFile a lone file is put beside the archive.  A
 * sidecar the lone item kept goes along with it. */
static NSString *PlaceExtracted(NSString *root, NSString *folder, NSString *name, BOOL loneFile)
{
  NSMutableArray *top =
      [[[NSFileManager defaultManager] contentsOfDirectoryAtPath:root error:NULL] mutableCopy];
  NSString *sidecar = nil;
  for (NSString *each in top) {
    if ([top count] == 2 && [top containsObject:[@"._" stringByAppendingString:each]]) {
      sidecar = [@"._" stringByAppendingString:each];
    }
  }
  if (sidecar != nil) {
    [top removeObject:sidecar];
  }
  NSString *only = [top count] == 1 ? [root stringByAppendingPathComponent:[top firstObject]] : nil;
  struct stat st;
  BOOL known = only != nil && lstat([only fileSystemRepresentation], &st) == 0;
  BOOL loneFolder = known && S_ISDIR(st.st_mode);
  BOOL lone = loneFolder || (known && loneFile && S_ISREG(st.st_mode));
  if (!lone) {
    chmod([root fileSystemRepresentation], 0755);
  }
  NSString *result = lone && !loneFolder ? PlaceFile(only, folder, [only lastPathComponent])
                                         : PlaceFolder(lone ? only : root, folder,
                                                       lone ? [only lastPathComponent] : name);
  /* A link cannot replace a sidecar that is there already. */
  if (result != nil && lone && sidecar != nil) {
    link([[root stringByAppendingPathComponent:sidecar] fileSystemRepresentation],
         [GWSidecarPath(result) fileSystemRepresentation]);
  }
  return result;
}

/* unar writes no file for an item with an empty data fork, only its
 * AppleDouble file, and keeps type and creator only there.  Both are made
 * good from the listing: an application that is all resources must be there,
 * and nothing forgets what it is. */
static void CompleteItems(NSString *root, NSDictionary *members)
{
  for (NSString *name in members) {
    NSData *info = [members objectForKey:name];
    NSString *path = [root stringByAppendingPathComponent:name];
    NSString *sidecar = GWSidecarPath(path);
    struct stat st;
    struct stat side;
    if (!Exists(path) && lstat([sidecar fileSystemRepresentation], &side) == 0) {
      int fd = open([path fileSystemRepresentation], O_WRONLY | O_CREAT | O_EXCL, 0644);
      if (fd >= 0) {
        struct timespec times[2] = { side.st_atim, side.st_mtim };
        futimens(fd, times);
        close(fd);
      }
    }
    if ([info length] == 0 || lstat([path fileSystemRepresentation], &st) != 0 ||
        !S_ISREG(st.st_mode) || [GWAlias finderInfoAtPath:path] != nil) {
      continue;
    }
    [GWAlias storeFinderInfo:info resourceFork:nil atPath:path useSidecar:NO error:NULL];
  }
}

@implementation GWOperation (Archive)

/* Runs tool until it ends or Stop ends it.  input goes to its standard
 * input; its standard output goes to outputFD, or into output, or
 * nowhere; what it writes on its standard error goes to errorChunk line
 * by line as it comes.
 *
 * The tool runs under /bin/sh, which writes its exit status as the last
 * line of the standard error: GNUstep collects children with
 * waitpid(-1) from whichever thread's run loop notices first, and the
 * status of a tool that ends before NSTask has recorded it is lost, so
 * the task's own status cannot be waited for.  The end of the standard
 * error is the end of the run. */
- (GWToolRun)runTool:(NSString *)tool
           arguments:(NSArray *)arguments
           directory:(NSString *)directory
               input:(NSData *)input
            outputFD:(int)outputFD
              output:(NSMutableData *)output
          errorChunk:(void (^)(NSString *chunk))errorChunk
{
  GWToolRun run = { NO, NO, -1 };
  NSTask *task = [[NSTask alloc] init];
  [task setLaunchPath:@"/bin/sh"];
  [task setArguments:[@[
          @"-c", @"\"$0\" \"$@\"; s=$?; printf '\\n" GWStatusMark "%d\\n' \"$s\" >&2", tool
        ] arrayByAddingObjectsFromArray:arguments]];
  [task setEnvironment:GWArchiveToolEnvironment()];
  if (directory != nil) {
    [task setCurrentDirectoryPath:directory];
  }
  NSPipe *inPipe = input != nil ? [NSPipe pipe] : nil;
  NSPipe *outPipe = outputFD < 0 && output != nil ? [NSPipe pipe] : nil;
  NSPipe *errPipe = [NSPipe pipe];
  /* No terminal either: the task has a session of its own, so a password
   * prompt of the tool fails at once instead of waiting (S-OPS-705). */
  [task setStandardInput:inPipe ?: (id)[NSFileHandle fileHandleWithNullDevice]];
  if (outputFD >= 0) {
    [task setStandardOutput:[[NSFileHandle alloc] initWithFileDescriptor:outputFD
                                                          closeOnDealloc:NO]];
  }
  else {
    [task setStandardOutput:outPipe ?: (id)[NSFileHandle fileHandleWithNullDevice]];
  }
  [task setStandardError:errPipe];
  /* Not from this thread: it ends with the operation, maybe before the
   * task is collected (S-OPS-708). */
  if (!GWLaunchTask(task, NULL)) {
    return run;
  }
  run.launched = YES;
  int errFD = [[errPipe fileHandleForReading] fileDescriptor];
  int outFD = outPipe != nil ? [[outPipe fileHandleForReading] fileDescriptor] : -1;
  int inFD = inPipe != nil ? [[inPipe fileHandleForWriting] fileDescriptor] : -1;
  NonBlocking(errFD);
  if (outFD >= 0) {
    NonBlocking(outFD);
  }
  if (inFD >= 0) {
    NonBlocking(inFD);
  }
  NSUInteger written = 0;
  BOOL errOpen = YES;
  BOOL outOpen = outFD >= 0;
  NSMutableData *errData = [NSMutableData data];
  NSMutableString *lines = [NSMutableString string];
  NSString *mark = @"" GWStatusMark;
  while (errOpen || outOpen) {
    if (!run.stopped && self.isStopped) {
      /* The task leads its own session: the shell and the tool go together. */
      kill(-[task processIdentifier], SIGTERM);
      run.stopped = YES;
    }
    struct pollfd fds[3];
    nfds_t count = 0;
    if (errOpen) {
      fds[count++] = (struct pollfd){ errFD, POLLIN, 0 };
    }
    if (outOpen) {
      fds[count++] = (struct pollfd){ outFD, POLLIN, 0 };
    }
    if (inFD >= 0) {
      fds[count++] = (struct pollfd){ inFD, POLLOUT, 0 };
    }
    poll(fds, count, PollMilliseconds);
    if (errOpen) {
      [errData setLength:0];
      errOpen = Drain(errFD, errData);
      NSString *chunk = [[NSString alloc] initWithData:errData encoding:NSUTF8StringEncoding]
                            ?: [[NSString alloc] initWithData:errData
                                                     encoding:NSISOLatin1StringEncoding];
      [lines appendString:chunk ?: @""];
      if (!errOpen && [lines length] > 0 && ![lines hasSuffix:@"\n"]) {
        [lines appendString:@"\n"];
      }
      /* Whole lines only, so the status line is always seen whole. */
      NSRange last = [lines rangeOfString:@"\n" options:NSBackwardsSearch];
      if (last.location != NSNotFound) {
        NSMutableString *whole = [NSMutableString string];
        for (NSString *line in
             [[lines substringToIndex:last.location] componentsSeparatedByString:@"\n"]) {
          if ([line hasPrefix:mark]) {
            run.status = [[line substringFromIndex:[mark length]] intValue];
          }
          else {
            [whole appendFormat:@"%@\n", line];
          }
        }
        [lines deleteCharactersInRange:NSMakeRange(0, last.location + 1)];
        if (errorChunk != nil && [whole length] > 0) {
          errorChunk(whole);
        }
      }
    }
    if (outOpen) {
      outOpen = Drain(outFD, output);
    }
    if (inFD >= 0) {
      ssize_t n = written < [input length]
                      ? write(inFD, (const char *)[input bytes] + written, [input length] - written)
                      : 0;
      if (n > 0) {
        written += (NSUInteger)n;
      }
      if (written >= [input length] || (n < 0 && errno != EAGAIN && errno != EINTR)) {
        [[inPipe fileHandleForWriting] closeFile];
        inFD = -1;
      }
    }
  }
  if (inFD >= 0) {
    [[inPipe fileHandleForWriting] closeFile];
  }
  /* Collected here if no run loop has done it yet; never waited for. */
  (void)[task isRunning];
  return run;
}

- (void)failArchive:(GWOperationErrorCode)code
               path:(NSString *)path
              title:(NSString *)title
               text:(NSString *)text
{
  [self setFinalError:ArchiveError(code, path, title, text)];
}

/* A missing tool is named; nothing else is run in its place. */
- (NSString *)toolNamed:(NSString *)name forTitle:(NSString *)title path:(NSString *)path
{
  NSString *tool = GWArchiveToolPath(name, nil);
  if (tool == nil) {
    [self failArchive:GWOperationErrorArchiveToolMissing
                 path:path
                title:title
                 text:GWMissingProgramMessage(name, GWLocalized(@"The program %@ is needed for "
                                                                @"this, but it is not installed.",
                                                                @"alert"))];
  }
  return tool;
}

- (void)runCompress
{
  GWOperationRequest *request = self.request;
  NSString *folder = request.destination ?: request.source;
  NSString *name = GWArchiveNameForItems(request.names);
  NSString *title =
      [NSString stringWithFormat:GWLocalized(@"The archive %@ could not be created.", @"alert"),
                                 Quoted(name)];
  NSString *tool = [self toolNamed:@"bsdtar" forTitle:title path:folder];
  if (tool == nil) {
    return;
  }
  /* The archive and the companions are written in a folder of their own,
   * removed at the end whatever happened. */
  char *buffer = strdup([[ScratchFolder(folder)
      stringByAppendingPathComponent:@".gw-compress-XXXXXX"] fileSystemRepresentation]);
  NSString *stage = mkdtemp(buffer) != NULL ? PathFrom(buffer) : nil;
  free(buffer);
  if (stage == nil) {
    [self failArchive:GWOperationErrorArchiveFailed
                 path:folder
                title:title
                 text:GWErrorSentence([NSString stringWithUTF8String:strerror(errno)])];
    return;
  }
  NSString *temporary = [stage stringByAppendingPathComponent:@"archive.zip"];
  NSString *metadata = nil;

  /* Each name ended by a NUL: a name is never read as an option. */
  NSMutableData *names = [NSMutableData data];
  NSString *source = request.source;
  NSUInteger companions = 0;
  NSString *reason = nil;
  for (NSString *each in request.names) {
    reason = CollectMembers(source, each, stage, names, &companions, ^BOOL(void) {
      return self.isStopped;
    });
    if (reason != nil) {
      break;
    }
  }
  GWToolRun run = { NO, self.isStopped, -1 };
  NSMutableString *errors = [NSMutableString string];
  if (reason == nil && companions > 0) {
    metadata = [stage stringByAppendingPathComponent:@"metadata.tar"];
    run = [self runTool:tool
              arguments:@[ @"-cf", metadata, @"__MACOSX" ]
              directory:stage
                  input:nil
               outputFD:-1
                 output:nil
             errorChunk:^(NSString *chunk) {
               [errors appendString:chunk];
             }];
    if (!run.launched || run.status != 0) {
      reason = GWArchiveFailureReason(errors);
    }
  }
  if (reason == nil && !self.isStopped) {
    NSMutableString *pending = [NSMutableString string];
    run = [self runTool:tool
              arguments:GWArchiveCompressArguments(temporary, metadata)
              directory:source
                  input:names
               outputFD:-1
                 output:nil
             errorChunk:^(NSString *chunk) {
               for (NSString *member in GWArchiveTakeProgressLines(pending, chunk, 'a', errors)) {
                 if ([member hasPrefix:@"__MACOSX/"]) {
                   continue;
                 }
                 NSString *path = [source stringByAppendingPathComponent:member];
                 struct stat st;
                 [self setCurrentPath:path];
                 [self addObjects:1 visible:![[path lastPathComponent] hasPrefix:@"."]];
                 if (lstat([path fileSystemRepresentation], &st) == 0 && S_ISREG(st.st_mode)) {
                   [self addBytes:(unsigned long long)st.st_size];
                 }
               }
             }];
    [errors appendString:pending];
  }
  NSString *archive = nil;
  if (reason == nil && run.launched && !run.stopped && run.status == 0) {
    archive = PlaceFile(temporary, folder, name);
  }
  /* A stopped or failed compression leaves nothing behind. */
  [[NSFileManager defaultManager] removeItemAtPath:stage error:NULL];
  if (archive == nil) {
    if (!run.stopped && !self.isStopped) {
      [self failArchive:GWOperationErrorArchiveFailed
                   path:folder
                  title:title
                   text:reason ?: GWArchiveFailureReason(errors)];
    }
    return;
  }
  [self recordFrom:nil to:archive];
}

/* Reads the listing: the totals, and no member that would leave the
 * folder (S-OPS-704).  NO when the operation is over. */
- (BOOL)checkMembersOf:(NSString *)archive tool:(NSString *)tool title:(NSString *)title
{
  NSMutableData *listing = [NSMutableData data];
  NSMutableString *errors = [NSMutableString string];
  GWToolRun run = [self runTool:tool
                      arguments:GWArchiveListArguments(archive)
                      directory:nil
                          input:nil
                       outputFD:-1
                         output:listing
                     errorChunk:^(NSString *chunk) {
                       [errors appendString:chunk];
                     }];
  if (run.stopped) {
    return NO;
  }
  if (!run.launched || run.status != 0) {
    [self failArchive:GWOperationErrorArchiveFailed
                 path:archive
                title:title
                 text:GWArchiveFailureReason(errors)];
    return NO;
  }
  NSString *text = [[NSString alloc] initWithData:listing encoding:NSUTF8StringEncoding]
                       ?: [[NSString alloc] initWithData:listing
                                                encoding:NSISOLatin1StringEncoding];
  unsigned long long objects = 0;
  unsigned long long bytes = 0;
  for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
    NSString *member = nil;
    unsigned long long size = 0;
    if (!GWArchiveParseListLine(line, &member, &size)) {
      continue;
    }
    if (!GWArchiveMemberIsSafe(member)) {
      [self failArchive:GWOperationErrorArchiveUnsafeMember
                   path:archive
                  title:title
                   text:[NSString
                            stringWithFormat:GWLocalized(@"It holds the item %@, which would be "
                                                         @"placed outside the folder it is "
                                                         @"extracted to.",
                                                         @"alert"),
                                             Quoted(member)]];
      return NO;
    }
    objects++;
    bytes += size;
  }
  [self setTotalObjects:objects bytes:bytes];
  return YES;
}

/* Expands a classic archive with unar, which keeps the resource forks as
 * AppleDouble files (made attributes below where the volume takes them). */
- (void)runExtractClassic:(NSString *)archive into:(NSString *)folder title:(NSString *)title
{
  NSString *lister = [self toolNamed:@"lsar" forTitle:title path:archive];
  NSString *tool = lister != nil ? [self toolNamed:@"unar" forTitle:title path:archive] : nil;
  if (tool == nil) {
    return;
  }
  NSMutableData *listing = [NSMutableData data];
  NSArray *list = GWArchiveDistributionCommand(lister, @[ @"-j", archive ], nil);
  GWToolRun run = [self runTool:[list firstObject]
                      arguments:[list subarrayWithRange:NSMakeRange(1, [list count] - 1)]
                      directory:nil
                          input:nil
                       outputFD:-1
                         output:listing
                     errorChunk:nil];
  if (run.stopped) {
    return;
  }
  BOOL encrypted = NO;
  NSString *unsafe = nil;
  NSDictionary *members = GWClassicArchiveMembers(listing, &encrypted, &unsafe);
  if (members == nil) {
    NSString *text = nil;
    if (encrypted) {
      text =
          GWLocalized(@"The archive is protected by a password, which is not supported.", @"alert");
    }
    else if (unsafe != nil) {
      text = [NSString
          stringWithFormat:GWLocalized(@"It holds the item %@, which would be placed outside the "
                                       @"folder it is extracted to.",
                                       @"alert"),
                           Quoted(unsafe)];
    }
    [self failArchive:unsafe != nil ? GWOperationErrorArchiveUnsafeMember
                                    : GWOperationErrorArchiveFailed
                 path:archive
                title:title
                 text:text ?: GWArchiveFailureReason(@"")];
    return;
  }
  [self setTotalObjects:[members count] bytes:0];
  char *buffer = strdup([[ScratchFolder(folder)
      stringByAppendingPathComponent:@".gw-extract-XXXXXX"] fileSystemRepresentation]);
  NSString *scratch = mkdtemp(buffer) != NULL ? PathFrom(buffer) : nil;
  free(buffer);
  if (scratch == nil) {
    [self failArchive:GWOperationErrorArchiveFailed
                 path:folder
                title:title
                 text:GWErrorSentence([NSString stringWithUTF8String:strerror(errno)])];
    return;
  }
  /* unar puts everything into one folder of its choosing below out. */
  NSString *out = [scratch stringByAppendingPathComponent:@"out"];
  NSArray *expand = GWArchiveDistributionCommand(
      tool, @[ @"-q", @"-k", @"hidden", @"-d", @"-o", out, archive ], nil);
  run = [self runTool:[expand firstObject]
            arguments:[expand subarrayWithRange:NSMakeRange(1, [expand count] - 1)]
            directory:nil
                input:nil
             outputFD:-1
               output:nil
           errorChunk:nil];
  NSString *result = nil;
  if (run.launched && !run.stopped && run.status == 0) {
    NSArray *made = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:out error:NULL];
    if ([made count] == 1) {
      NSString *root = [out stringByAppendingPathComponent:[made firstObject]];
      CompleteItems(root, members);
      ApplyCompanions(root);
      [self addObjects:[members count] visible:[members count]];
      result =
          PlaceExtracted(root, folder, GWArchiveFolderName(archive), GWIsClassicEncoding(archive));
    }
  }
  [[NSFileManager defaultManager] removeItemAtPath:scratch error:NULL];
  if (result == nil) {
    if (!run.stopped) {
      [self failArchive:GWOperationErrorArchiveFailed
                   path:archive
                  title:title
                   text:GWArchiveFailureReason(@"")];
    }
    return;
  }
  [self recordFrom:nil to:result];
}

- (void)runExtract
{
  GWOperationRequest *request = self.request;
  NSString *archive = [request.source stringByAppendingPathComponent:[request.names firstObject]];
  NSString *folder = request.destination ?: request.source;
  NSString *title = [NSString stringWithFormat:GWLocalized(@"%@ could not be extracted.", @"alert"),
                                               Quoted([archive lastPathComponent])];
  [self setCurrentPath:archive];
  if (GWArchiveKindOfPath(archive) == GWArchiveKindClassic) {
    [self runExtractClassic:archive into:folder title:title];
    return;
  }
  BOOL single = GWArchiveKindOfPath(archive) == GWArchiveKindCompressedFile;
  NSString *tool = [self toolNamed:single ? GWArchiveDecompressorName(archive) : @"bsdtar"
                          forTitle:title
                              path:archive];
  if (tool == nil) {
    return;
  }
  if (single) {
    [self setTotalObjects:1 bytes:0];
  }
  else if (![self checkMembersOf:archive tool:tool title:title]) {
    return;
  }
  char *buffer = strdup([[ScratchFolder(folder)
      stringByAppendingPathComponent:@".gw-extract-XXXXXX"] fileSystemRepresentation]);
  NSString *scratch = mkdtemp(buffer) != NULL ? PathFrom(buffer) : nil;
  free(buffer);
  if (scratch == nil) {
    [self failArchive:GWOperationErrorArchiveFailed
                 path:folder
                title:title
                 text:GWErrorSentence([NSString stringWithUTF8String:strerror(errno)])];
    return;
  }
  NSString *result = nil;
  GWToolRun run = { NO, NO, -1 };
  NSMutableString *errors = [NSMutableString string];
  if (single) {
    NSString *file = [scratch stringByAppendingPathComponent:GWArchiveFolderName(archive)];
    int fd = open([file fileSystemRepresentation], O_WRONLY | O_CREAT | O_EXCL, 0644);
    if (fd >= 0) {
      run = [self runTool:tool
                arguments:GWArchiveDecompressArguments(archive)
                directory:nil
                    input:nil
                 outputFD:fd
                   output:nil
               errorChunk:^(NSString *chunk) {
                 [errors appendString:chunk];
               }];
      close(fd);
    }
    if (run.launched && !run.stopped && run.status == 0) {
      result = PlaceFile(file, folder, [file lastPathComponent]);
    }
  }
  else {
    NSMutableString *pending = [NSMutableString string];
    run = [self runTool:tool
              arguments:GWArchiveExtractArguments(archive, scratch)
              directory:nil
                  input:nil
               outputFD:-1
                 output:nil
             errorChunk:^(NSString *chunk) {
               for (NSString *member in GWArchiveTakeProgressLines(pending, chunk, 'x', errors)) {
                 NSString *path = [scratch stringByAppendingPathComponent:member];
                 struct stat st;
                 [self setCurrentPath:path];
                 [self addObjects:1 visible:1];
                 /* The member is complete once its line is. */
                 if (lstat([path fileSystemRepresentation], &st) == 0 && S_ISREG(st.st_mode)) {
                   [self addBytes:(unsigned long long)st.st_size];
                 }
               }
             }];
    [errors appendString:pending];
    if (run.launched && !run.stopped && run.status == 0) {
      ApplyCompanions(scratch);
      result = PlaceExtracted(scratch, folder, GWArchiveFolderName(archive), NO);
    }
  }
  /* What is left of the scratch folder: empty after a lone folder moved
   * out, partial after a stop or failure, gone when it became the result. */
  [[NSFileManager defaultManager] removeItemAtPath:scratch error:NULL];
  if (result == nil) {
    if (!run.stopped) {
      [self failArchive:GWOperationErrorArchiveFailed
                   path:archive
                  title:title
                   text:GWArchiveFailureReason(errors)];
    }
    return;
  }
  [self recordFrom:nil to:result];
}

@end
