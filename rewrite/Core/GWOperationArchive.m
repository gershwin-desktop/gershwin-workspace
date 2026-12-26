/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Compress and Extract as operations of the engine (S-OPS-701 to
 * S-OPS-706).  They run on the operation's thread like a copy: the
 * progress row reads their counters, Stop ends the tool and removes what
 * it wrote, and a failure ends the operation with one error.  The output
 * is written under a hidden name in the destination folder and appears
 * under its real name only when complete, never replacing anything. */

#import <GWCoreServices/GWTaskLaunch.h>

#import "GWArchiving.h"
#import "GWLocalization.h"
#import "GWOperationPrivate.h"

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
    [self
        failArchive:GWOperationErrorArchiveToolMissing
               path:path
              title:title
               text:[NSString stringWithFormat:GWLocalized(
                                                   @"The program %@ is needed for this, but it is "
                                                   @"not installed.",
                                                   @"alert"),
                                               name]];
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
  char *buffer = strdup([[ScratchFolder(folder)
      stringByAppendingPathComponent:@".gw-compress-XXXXXX"] fileSystemRepresentation]);
  int fd = mkstemp(buffer);
  NSString *temporary = fd >= 0 ? PathFrom(buffer) : nil;
  free(buffer);
  if (fd < 0) {
    [self failArchive:GWOperationErrorArchiveFailed
                 path:folder
                title:title
                 text:GWErrorSentence([NSString stringWithUTF8String:strerror(errno)])];
    return;
  }
  fchmod(fd, 0644);
  close(fd);

  /* Each name ended by a NUL: a name is never read as an option. */
  NSMutableData *names = [NSMutableData data];
  for (NSString *each in request.names) {
    const char *bytes = [each fileSystemRepresentation];
    [names appendBytes:bytes length:strlen(bytes) + 1];
  }
  NSString *source = request.source;
  NSMutableString *pending = [NSMutableString string];
  NSMutableString *errors = [NSMutableString string];
  GWToolRun run =
      [self runTool:tool
           arguments:GWArchiveCompressArguments(temporary)
           directory:source
               input:names
            outputFD:-1
              output:nil
          errorChunk:^(NSString *chunk) {
            for (NSString *member in GWArchiveTakeProgressLines(pending, chunk, 'a', errors)) {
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
  NSString *archive = nil;
  if (run.launched && !run.stopped && run.status == 0) {
    archive = PlaceFile(temporary, folder, name);
  }
  if (archive == nil) {
    /* A stopped or failed compression leaves nothing behind. */
    unlink([temporary fileSystemRepresentation]);
    if (!run.stopped) {
      [self failArchive:GWOperationErrorArchiveFailed
                   path:folder
                  title:title
                   text:GWArchiveFailureReason(errors)];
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

- (void)runExtract
{
  GWOperationRequest *request = self.request;
  NSString *archive = [request.source stringByAppendingPathComponent:[request.names firstObject]];
  NSString *folder = request.destination ?: request.source;
  NSString *title = [NSString stringWithFormat:GWLocalized(@"%@ could not be extracted.", @"alert"),
                                               Quoted([archive lastPathComponent])];
  [self setCurrentPath:archive];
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
      /* A lone top folder is the result itself, under its own name; a lone
       * file or several items get a folder named after the archive
       * (S-OPS-703). */
      NSArray *top = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:scratch error:NULL];
      NSString *only =
          [top count] == 1 ? [scratch stringByAppendingPathComponent:[top firstObject]] : nil;
      struct stat st;
      BOOL loneFolder =
          only != nil && lstat([only fileSystemRepresentation], &st) == 0 && S_ISDIR(st.st_mode);
      if (!loneFolder) {
        chmod([scratch fileSystemRepresentation], 0755);
      }
      result = PlaceFolder(loneFolder ? only : scratch, folder,
                           loneFolder ? [only lastPathComponent] : GWArchiveFolderName(archive));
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
