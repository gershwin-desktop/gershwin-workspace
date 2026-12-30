/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Quirk cards about the search walker: Q-A-0318 (the search process ends
 * when whoever asked for it is gone) and Q-A-0319 (virtual file systems are
 * not entered when the whole computer is searched). */

#import "CoreTestSupport.h"
#import "GWSearchCriteria.h"
#import "GWSearchMatcher.h"
#import "Testing.h"
#import <Foundation/Foundation.h>
#include <fcntl.h>
#include <signal.h>
#include <sys/wait.h>
#include <unistd.h>

static NSArray *Walk(GWSearchSpec *spec)
{
  NSMutableArray *found = [NSMutableArray array];
  GWSearchMatcher *matcher = [[GWSearchMatcher alloc] initWithSpec:spec date:[NSDate date]];
  [matcher walkWithHandler:^BOOL(NSString *path) {
    [found addObject:path];
    return YES;
  }];
  return [found sortedArrayUsingSelector:@selector(compare:)];
}

/* A spec for the folder with the excluded folders the request names. */
static GWSearchSpec *Spec(NSString *scope, NSString *text, NSArray *excluded)
{
  GWSearchSpec *spec = [[GWSearchSpec alloc] init];
  spec.scope = scope;
  spec.text = text;
  NSMutableDictionary *plist = [[spec propertyList] mutableCopy];
  [plist setObject:excluded forKey:@"excluded"];
  return [GWSearchSpec specWithPropertyList:plist];
}

/* The built walker, wherever the tests are run from. */
static NSString *SearchToolPath(void)
{
  NSArray *candidates = @[
    @"../../Workspace/obj/searchtool", @"../../Workspace/WorkspaceNext.app/Resources/searchtool",
    @"../Workspace/obj/searchtool", @"Workspace/obj/searchtool"
  ];
  for (NSString *path in candidates) {
    if ([[NSFileManager defaultManager] isExecutableFileAtPath:path]) {
      return [path stringByStandardizingPath];
    }
  }
  return nil;
}

int main(void)
{
  @autoreleasepool {
    START_SET("Q-A-0319 searchtool excluded virtual file systems when the whole computer is searched")
    NSString *root = MakeTempFolder();
    MakeFolder(root, @"virtual");
    MakeFolder(root, @"real");
    WriteFile([root stringByAppendingPathComponent:@"virtual"], @"needle-v.txt", 1);
    WriteFile([root stringByAppendingPathComponent:@"real"], @"needle-r.txt", 1);
    NSString *virtual = [root stringByAppendingPathComponent:@"virtual"];
    NSArray *found = Walk(Spec(root, @"needle", @[ virtual ]));
    PASS([found count] == 1 && [[found firstObject] hasSuffix:@"needle-r.txt"],
         "a folder the request excludes is not entered")
    found = Walk(Spec(root, @"needle", @[]));
    PASS([found count] == 2, "with no exclusions both are walked")
    found = Walk(Spec(virtual, @"needle", @[ virtual ]));
    PASS([found count] == 1,
         "the excluded set comes from the request: a root the user chose inside it is walked")
    GWSearchSpec *computer = [[GWSearchSpec alloc] init];
    PASS([computer.excludedPaths isEqual:(@[ @"/proc", @"/dev", @"/run", @"/sys" ])],
         "a computer-wide request names the kernel's views")
    RemoveFolder(root);
    END_SET("Q-A-0319 searchtool excluded virtual file systems when the whole computer is searched")

    START_SET("Q-A-0318 searchtool stops when the requester is gone")
    NSString *tool = SearchToolPath();
    if (tool == nil) {
      SKIP("the walker is not built")
    }
    /* A slow search: the contents of every file of a folder no index
     * covers. */
    GWSearchSpec *spec = [[GWSearchSpec alloc] init];
    spec.scope = @"/usr";
    spec.text = @"gw-quirk-0318-no-such-text";
    spec.match = GWSearchMatchContents;
    NSData *query = [NSPropertyListSerialization dataWithPropertyList:[spec propertyList]
                                                               format:NSPropertyListXMLFormat_v1_0
                                                              options:0
                                                                error:NULL];
    int toChild[2], fromChild[2];
    PASS(pipe(toChild) == 0 && pipe(fromChild) == 0, "the pipes open");
    pid_t pid = fork();
    if (pid == 0) {
      dup2(toChild[0], STDIN_FILENO);
      dup2(fromChild[1], STDOUT_FILENO);
      close(toChild[1]);
      close(fromChild[0]);
      execl([tool fileSystemRepresentation], "searchtool", (char *)NULL);
      _exit(127);
    }
    close(toChild[0]);
    close(fromChild[1]);
    (void)write(toChild[1], [query bytes], [query length]);
    (void)write(toChild[1], "\0", 1);
    /* The word it says when it is ready. */
    char ready[32] = { 0 };
    size_t got = 0;
    while (got < sizeof(ready) - 1) {
      ssize_t n = read(fromChild[0], ready + got, 1);
      if (n <= 0 || ready[got] == '\0') {
        break;
      }
      got++;
    }
    int status = 0;
    BOOL running = pid > 0 && strcmp(ready, "searchtool-ready") == 0 &&
                   waitpid(pid, &status, WNOHANG) == 0;
    if (!running) {
      if (pid > 0) {
        kill(pid, SIGKILL);
        waitpid(pid, &status, 0);
      }
      SKIP("the walker did not stay busy long enough to be stopped")
    }
    /* The requester goes away: its end of the pipe closes. */
    close(toChild[1]);
    BOOL ended = NO;
    for (int i = 0; i < 100 && !ended; i++) {
      ended = waitpid(pid, &status, WNOHANG) == pid;
      if (!ended) {
        usleep(50000);
      }
    }
    if (!ended) {
      kill(pid, SIGKILL);
      waitpid(pid, &status, 0);
    }
    close(fromChild[0]);
    PASS(ended, "the walker ends within five seconds of its requester closing the pipe")
    END_SET("Q-A-0318 searchtool stops when the requester is gone")
  }
  return 0;
}
