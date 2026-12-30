/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* searchtool: a search in a process of its own (S-SRCH-202), so one that
 * blocks never stalls Workspace.  The metadata index answers a search of the
 * computer and of every folder it covers; only other folders are walked
 * (S-SRCH-210).  An index that cannot answer ends the search with the reason
 * on standard error and status 1, never with a walk.  Protocol
 * (ours, Search.md 1.8): the query arrives on standard input as an XML
 * property list followed by a NUL byte; found paths leave on standard
 * output, each followed by a NUL, after the word "searchtool-ready".  The
 * end of standard input means stop: the application closed it, or it is
 * gone. */

#import <Foundation/Foundation.h>
#import <GWCore/GWSearchIndex.h>
#import <GWCore/GWSearchMatcher.h>

#include <signal.h>
#include <string.h>
#include <unistd.h>

static BOOL WriteAll(const char *bytes, size_t length)
{
  while (length > 0) {
    ssize_t done = write(STDOUT_FILENO, bytes, length);
    if (done <= 0) {
      return NO;
    }
    bytes += done;
    length -= (size_t)done;
  }
  return YES;
}

static BOOL Send(NSString *text)
{
  const char *bytes = [text fileSystemRepresentation];
  return WriteAll(bytes, strlen(bytes) + 1);
}

@interface GWStopWatcher : NSObject
@end

@implementation GWStopWatcher
- (void)watch
{
  char c;
  /* Anything after the query is ignored; only its end counts. */
  while (read(STDIN_FILENO, &c, 1) > 0) {
  }
  GWSearchIndexStop();
  _exit(0);
}
@end

/* The application also ends a search with a signal; the index query must not
 * outlive it. */
static void Terminated(int signal)
{
  GWSearchIndexStop();
  _exit(0);
}

int main(int argc, char **argv)
{
  @autoreleasepool {
    NSMutableData *query = [NSMutableData data];
    char c;
    for (;;) {
      ssize_t got = read(STDIN_FILENO, &c, 1);
      if (got <= 0) {
        return 1;
      }
      if (c == '\0') {
        break;
      }
      [query appendBytes:&c length:1];
    }
    id plist = [NSPropertyListSerialization propertyListWithData:query
                                                         options:NSPropertyListImmutable
                                                          format:NULL
                                                           error:NULL];
    GWSearchSpec *spec = [GWSearchSpec specWithPropertyList:plist];
    if (spec == nil) {
      return 1;
    }
    signal(SIGTERM, Terminated);
    [NSThread detachNewThreadSelector:@selector(watch)
                             toTarget:[[GWStopWatcher alloc] init]
                           withObject:nil];
    if (!Send(@"searchtool-ready")) {
      return 1;
    }
    BOOL (^send)(NSString *) = ^BOOL(NSString *path) {
      return Send(path);
    };
    GWSearchIndex *index = [GWSearchIndex userIndex];
    if ([index answersSpec:spec]) {
      NSError *error = nil;
      if (![index searchWithSpec:spec date:[NSDate date] handler:send error:&error]) {
        NSLog(@"search: %@; nothing was searched", [error localizedDescription]);
        return 1;
      }
      return 0;
    }
    NSLog(@"search: %@ is not indexed, walking it", spec.scope);
    GWSearchMatcher *matcher = [[GWSearchMatcher alloc] initWithSpec:spec date:[NSDate date]];
    [matcher walkWithHandler:send];
  }
  return 0;
}
