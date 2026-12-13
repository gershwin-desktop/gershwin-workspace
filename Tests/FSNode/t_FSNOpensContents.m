/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* Opening an item reads it to tell what it is. Reading a FIFO waits for
 * a writer that may never come, and a device or socket is no document, so
 * only files and folders, also through a link, are opened at all. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "FSNFunctions.h"

#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <unistd.h>

int
main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"t_FSNOpensContents-%d", getpid()]];
  NSString *fifo = [dir stringByAppendingPathComponent: @"fifo"];
  NSString *socketPath = [dir stringByAppendingPathComponent: @"socket"];
  NSString *file = [dir stringByAppendingPathComponent: @"file"];
  struct sockaddr_un addr;
  int s;

  [fm createDirectoryAtPath: dir withIntermediateDirectories: YES attributes: nil error: NULL];
  [@"text" writeToFile: file atomically: NO];
  mkfifo([fifo fileSystemRepresentation], 0600);
  symlink("fifo", [[dir stringByAppendingPathComponent: @"to-fifo"] fileSystemRepresentation]);
  symlink("file", [[dir stringByAppendingPathComponent: @"to-file"] fileSystemRepresentation]);
  memset(&addr, 0, sizeof(addr));
  addr.sun_family = AF_UNIX;
  strncpy(addr.sun_path, [socketPath fileSystemRepresentation], sizeof(addr.sun_path) - 1);
  s = socket(AF_UNIX, SOCK_STREAM, 0);
  bind(s, (struct sockaddr *)&addr, sizeof(addr));

  PASS(FSNOpensContentsAtPath(file), "a file is opened");
  PASS(FSNOpensContentsAtPath(dir), "a folder is opened");
  PASS(FSNOpensContentsAtPath([dir stringByAppendingPathComponent: @"to-file"]),
       "a link to a file is opened");
  PASS(!FSNOpensContentsAtPath(fifo), "a FIFO is not");
  PASS(!FSNOpensContentsAtPath([dir stringByAppendingPathComponent: @"to-fifo"]),
       "nor a link to one");
  PASS(!FSNOpensContentsAtPath(@"/dev/null"), "nor a device");
  PASS(!FSNOpensContentsAtPath(socketPath), "nor a socket");

  close(s);
  [fm removeItemAtPath: dir error: NULL];
  [arp release];
  return 0;
}
