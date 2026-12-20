/* t_FSNAliasOwnership.m - the alias factories must own the strings they
 * keep: an alias built from autoreleased path components has to survive
 * the pool those components came from.
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */
#import <Foundation/Foundation.h>
#import "Testing.h"
#import "FSNAlias.h"
#import "GWAlias.h"
#include <unistd.h>
#include <fcntl.h>

/* A freed string is only caught for sure when it is a zombie: without the
 * zombies the freed memory usually still holds the old bytes and the test
 * would pass by luck. */
static void
ensureZombies(int argc, char **argv)
{
  if (getenv("NSZombieEnabled") == NULL)
    {
      setenv("NSZombieEnabled", "YES", 1);
      execv("/proc/self/exe", argv);
      execv(argv[0], argv);
    }
}

int
main(int argc, char **argv)
{
  ensureZombies(argc, argv);
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *root = [NSString stringWithFormat: @"%@/aliaso_t_%ld",
			     NSTemporaryDirectory(), (long)getpid()];
  NSString *target = [root stringByAppendingPathComponent: @"notes.txt"];
  NSString *log = [root stringByAppendingPathComponent: @"stderr.log"];

  START_SET("a parsed alias owns its strings")
    {
      [fm createDirectoryAtPath: root withIntermediateDirectories: YES
		     attributes: nil error: NULL];
      PASS([@"data" writeToFile: target atomically: YES], "target written");

      FSNAlias *parsed;
      {
	NSAutoreleasePool *inner = [NSAutoreleasePool new];
	NSData *record = [[GWAlias aliasForPath: target] record];

	parsed = [[FSNAlias alloc] initWithData: record];
	[inner release];
      }

      /* Zombies log to stderr; catch that instead of a crash. */
      int saved = dup(2);
      int fd = open([log fileSystemRepresentation], O_WRONLY | O_CREAT | O_TRUNC, 0600);
      dup2(fd, 2);
      close(fd);
      NSString *name = [[parsed targetName] copy];
      NSString *path = [[parsed posixPath] copy];
      NSString *mount = [[parsed volumeMountPoint] copy];
      NSString *volume = [[parsed volumeName] copy];
      [parsed release];
      fflush(stderr);
      dup2(saved, 2);
      close(saved);

      NSString *captured = [NSString stringWithContentsOfFile: log];
      PASS([captured rangeOfString: @"deallocated"].location == NSNotFound,
	   "no message reached a deallocated string (%s)", [captured UTF8String]);
      PASS_EQUAL(name, @"notes.txt", "target name survives the pool");
      PASS_EQUAL(path, target, "posix path survives the pool");
      PASS(mount != nil && volume != nil, "mount point and volume name survive the pool");
      [name release]; [path release]; [mount release]; [volume release];
      [fm removeItemAtPath: root error: NULL];
    }
  END_SET("a parsed alias owns its strings")

  [arp release];
  return 0;
}
