/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWSearchIndex.h"
#import "GWHiddenPolicy.h"
#import "GWSearchMatcher.h"

#include <errno.h>
#include <poll.h>
#include <signal.h>
#include <string.h>
#include <unistd.h>

NSString *const GWSearchIndexErrorDomain = @"GWSearchIndexErrorDomain";

/* Shorter words are left out of the index. */
static const NSUInteger ShortestIndexedWord = 4;
/* How often a silent tool is checked for having ended. */
static const int PollMilliseconds = 100;

static volatile sig_atomic_t ToolPid;

void GWSearchIndexStop(void)
{
  if (ToolPid > 0) {
    kill((pid_t)ToolPid, SIGTERM);
  }
}

static BOOL IsInside(NSString *path, NSString *folder)
{
  if ([folder isEqualToString:@"/"]) {
    return ![path isEqualToString:@"/"];
  }
  return [path hasPrefix:[folder stringByAppendingString:@"/"]];
}

static BOOL IsAtOrInside(NSString *path, NSString *folder)
{
  return [path isEqualToString:folder] || IsInside(path, folder);
}

static NSError *IndexError(NSString *reason)
{
  return [NSError errorWithDomain:GWSearchIndexErrorDomain
                             code:1
                         userInfo:@{ NSLocalizedDescriptionKey : reason }];
}

/* The index compares without case for ASCII letters only, and quotes and
 * wildcards mean something in its query language.  Everything else becomes
 * a wildcard, so no match is lost; the matcher sorts out the surplus. */
static NSString *NamePattern(NSString *text)
{
  NSMutableString *pattern = [NSMutableString string];
  for (NSUInteger i = 0; i < [text length]; i++) {
    unichar c = [text characterAtIndex:i];
    BOOL plain = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') ||
                 c == '.' || c == '-' || c == '_';
    if (plain) {
      [pattern appendFormat:@"%C", c];
    }
    else if (![pattern hasSuffix:@"*"]) {
      [pattern appendString:@"*"];
    }
  }
  return pattern;
}

/* The index holds single words made of letters, so a phrase is asked for
 * word by word.  A short word is not in the index and would rule out every
 * file; it is asked for only when nothing longer is there, as a part of
 * longer words. */
static NSArray *IndexedWords(NSString *text)
{
  NSMutableArray *all = [NSMutableArray array];
  NSMutableArray *indexed = [NSMutableArray array];
  NSCharacterSet *separators = [[NSCharacterSet letterCharacterSet] invertedSet];
  for (NSString *word in [text componentsSeparatedByCharactersInSet:separators]) {
    if ([word length] == 0) {
      continue;
    }
    [all addObject:word];
    if ([word length] >= ShortestIndexedWord) {
      [indexed addObject:word];
    }
  }
  return [indexed count] > 0 ? indexed : all;
}

@implementation GWSearchIndex {
  NSArray *_folders;
  NSArray *_excluded;
  NSString *_tool;
}

+ (instancetype)userIndex
{
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  NSArray *folders = nil;
  if ([defaults boolForKey:@"GSMetadataIndexingEnabled"]) {
    folders = [defaults arrayForKey:@"GSMetadataIndexablePaths"];
  }
  return [[self alloc] initWithFolders:folders
                       excludedFolders:[defaults arrayForKey:@"GSMetadataExcludedPaths"]
                                  tool:[NSTask launchPathForTool:@"mdfind"]];
}

- (instancetype)initWithFolders:(NSArray *)folders
                excludedFolders:(NSArray *)excluded
                           tool:(NSString *)tool
{
  self = [super init];
  if (self != nil) {
    _folders = [folders copy] ?: @[];
    _excluded = [excluded copy] ?: @[];
    _tool = [tool copy];
  }
  return self;
}

- (BOOL)coversFolder:(NSString *)folder
{
  for (NSString *component in [folder pathComponents]) {
    if ([component hasPrefix:@"."]) {
      return NO;
    }
  }
  for (NSString *excluded in _excluded) {
    if (IsAtOrInside(folder, excluded)) {
      return NO;
    }
  }
  for (NSString *indexed in _folders) {
    if (IsAtOrInside(folder, indexed)) {
      return YES;
    }
  }
  return NO;
}

- (BOOL)answersSpec:(GWSearchSpec *)spec
{
  return [spec.scope isEqualToString:GWSearchScopeComputer] || [self coversFolder:spec.scope];
}

+ (NSString *)queryForSpec:(GWSearchSpec *)spec
{
  NSMutableArray *terms = [NSMutableArray array];
  for (GWSearchRow *row in [spec effectiveRows]) {
    if ([row.criterion isEqualToString:GWSearchContents]) {
      NSArray *words = IndexedWords(row.value);
      if ([words count] == 0) {
        return nil;
      }
      for (NSString *word in words) {
        [terms addObject:[NSString stringWithFormat:@"GSMDItemTextContent == \"*%@*\"c", word]];
      }
    }
    else if ([row.criterion isEqualToString:GWSearchName]) {
      NSString *pattern = NamePattern(row.value);
      if ([row.op isEqualToString:GWSearchContains]) {
        pattern = [NSString stringWithFormat:@"*%@*", pattern];
      }
      else if ([row.op isEqualToString:GWSearchStartsWith]) {
        pattern = [pattern stringByAppendingString:@"*"];
      }
      else if ([row.op isEqualToString:GWSearchEndsWith]) {
        pattern = [@"*" stringByAppendingString:pattern];
      }
      else if (![row.op isEqualToString:GWSearchIs]) {
        continue;
      }
      [terms addObject:[NSString stringWithFormat:@"GSMDItemFSName == \"%@\"c", pattern]];
    }
  }
  if ([terms count] == 0) {
    /* The other criteria are tested on each indexed path. */
    return @"GSMDItemFSName == \"*\"c";
  }
  return [terms componentsJoinedByString:@" && "];
}

/* Runs the tool and hands over each line it writes.  NO when the tool
 * failed; an end the handler asked for is no failure. */
- (BOOL)runToolWithArguments:(NSArray *)arguments handler:(BOOL (^)(NSString *line))handler
{
  NSPipe *output = [NSPipe pipe];
  NSTask *task = [[NSTask alloc] init];
  NSMutableDictionary *environment = [[[NSProcessInfo processInfo] environment] mutableCopy];
  /* Paths are UTF-8 whatever the locale says. */
  [environment setObject:@"NSUTF8StringEncoding" forKey:@"GNUSTEP_STRING_ENCODING"];
  [task setEnvironment:environment];
  [task setLaunchPath:_tool];
  [task setArguments:arguments];
  [task setStandardInput:[NSFileHandle fileHandleWithNullDevice]];
  [task setStandardOutput:output];
  @try {
    [task launch];
  }
  @catch (NSException *e) {
    return NO;
  }
  ToolPid = [task processIdentifier];
  [[output fileHandleForWriting] closeFile];

  int fd = [[output fileHandleForReading] fileDescriptor];
  NSMutableData *pending = [NSMutableData data];
  char buffer[8192];
  BOOL go = YES;
  while (go) {
    @autoreleasepool {
      /* A query daemon the tool had to start inherits the pipe and keeps it
       * open, so the end of the tool counts as well as the end of the
       * output.  Asked before the poll, so nothing written is missed. */
      BOOL running = [task isRunning];
      struct pollfd p = { .fd = fd, .events = POLLIN };
      int ready = poll(&p, 1, running ? PollMilliseconds : 0);
      if (ready < 0 && errno == EINTR) {
        continue;
      }
      if (ready == 0 && running) {
        continue;
      }
      ssize_t got = ready > 0 ? read(fd, buffer, sizeof(buffer)) : 0;
      if (got < 0 && errno == EINTR) {
        continue;
      }
      if (got <= 0) {
        break;
      }
      [pending appendBytes:buffer length:(NSUInteger)got];
      const char *bytes = [pending bytes];
      NSUInteger start = 0;
      const char *end;
      while (go && (end = memchr(bytes + start, '\n', [pending length] - start)) != NULL) {
        NSUInteger length = (NSUInteger)(end - bytes) - start;
        NSString *line =
            [[NSFileManager defaultManager] stringWithFileSystemRepresentation:bytes + start
                                                                        length:length];
        start += length + 1;
        if ([line length] > 0) {
          go = handler(line);
        }
      }
      [pending replaceBytesInRange:NSMakeRange(0, start) withBytes:NULL length:0];
    }
  }
  if (!go) {
    [task terminate];
  }
  [task waitUntilExit];
  ToolPid = 0;
  [[output fileHandleForReading] closeFile];
  return !go ||
         ([task terminationReason] == NSTaskTerminationReasonExit && [task terminationStatus] == 0);
}

- (BOOL)searchWithSpec:(GWSearchSpec *)spec
                  date:(NSDate *)now
               handler:(BOOL (^)(NSString *path))found
                 error:(NSError **)error
{
  NSString *reason = nil;
  NSString *query = [GWSearchIndex queryForSpec:spec];
  if ([_folders count] == 0) {
    reason = @"no folder is indexed";
  }
  else if (_tool == nil) {
    reason = @"the index query tool mdfind is not installed";
  }
  else if (query == nil) {
    reason = @"the index holds words only, and the text to look for has none";
  }
  if (reason != nil) {
    if (error != NULL) {
      *error = IndexError(reason);
    }
    return NO;
  }

  /* The contents are the index's to judge: it knows the words of documents
   * whose bytes do not spell them.  The rest is tested on the file, so it
   * means the same as in a walk and a file that is gone drops out. */
  NSMutableArray *rows = [NSMutableArray array];
  for (GWSearchRow *row in [spec effectiveRows]) {
    if (![row.criterion isEqualToString:GWSearchContents]) {
      [rows addObject:row];
    }
  }
  GWSearchSpec *rest = [spec copy];
  rest.text = @"";
  rest.rows = rows;
  GWSearchMatcher *matcher = [[GWSearchMatcher alloc] initWithSpec:rest date:now];

  BOOL computer = [spec.scope isEqualToString:GWSearchScopeComputer];
  NSArray *arguments = computer ? @[ query ] : @[ @"-onlyin", spec.scope, query ];
  BOOL answered =
      [self runToolWithArguments:arguments
                         handler:^BOOL(NSString *path) {
                           if (!computer && !IsInside(path, spec.scope)) {
                             return YES;
                           }
                           struct stat st;
                           if (lstat([path fileSystemRepresentation], &st) != 0) {
                             return YES;
                           }
                           BOOL matches =
                               [rows count] > 0
                                   ? [matcher matchesPath:path stat:&st]
                                   : ![GWHiddenPolicy isAlwaysHiddenName:[path lastPathComponent]];
                           return matches ? found(path) : YES;
                         }];
  if (!answered && error != NULL) {
    *error = IndexError(@"the metadata index did not answer");
  }
  return answered;
}

@end
