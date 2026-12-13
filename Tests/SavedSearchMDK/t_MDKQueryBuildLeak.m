/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_MDKQueryBuildLeak.m - building a query leaked two strings for every
 * attribute and text content condition in it: the CREATE TEMP TABLE and
 * CREATE TEMP TRIGGER statements were made as mutable copies that nothing
 * released. */

#import <Foundation/Foundation.h>
#import <Foundation/NSDebug.h>
#import "Testing.h"
#import "MDKQuery.h"
#include <stdlib.h>
#include <sys/resource.h>

static const int Rounds = 20000;

static long maxRSSKB(void)
{
  struct rusage usage;

  getrusage(RUSAGE_SELF, &usage);
  return usage.ru_maxrss;
}

int main(void)
{
  CREATE_AUTORELEASE_POOL(arp);
  NSString *tmp = [NSTemporaryDirectory()
                   stringByAppendingPathComponent: @"gw-mdkleak-defaults"];
  long before;
  long after;
  int i;

  /* gnustep-tests keeps every freed object as a zombie, which would grow
   * the process here; what this test measures is what is never freed. */
  NSZombieEnabled = NO;

  /* MDKQuery writes its attribute defaults on first use. */
  setenv("GNUSTEP_USER_DEFAULTS_DIR", [tmp fileSystemRepresentation], 1);
  [[NSFileManager defaultManager] createDirectoryAtPath: tmp
                            withIntermediateDirectories: YES
                                             attributes: nil error: NULL];
  /* The first queries set up what all queries share. */
  for (i = 0; i < 200; i++) {
    CREATE_AUTORELEASE_POOL(inner);
    [MDKQuery queryFromString: @"GSMDItemFSSize >= 5 && GSMDItemTextContent == \"hello\"cd"
                inDirectories: nil];
    RELEASE(inner);
  }

  before = maxRSSKB();
  for (i = 0; i < Rounds; i++) {
    CREATE_AUTORELEASE_POOL(inner);
    MDKQuery *q = [MDKQuery queryFromString:
      @"GSMDItemFSSize >= 5 && GSMDItemTextContent == \"hello\"cd" inDirectories: nil];

    if (q == nil || [q isBuilt] == NO) {
      break;
    }
    RELEASE(inner);
  }
  after = maxRSSKB();
  PASS(i == Rounds, "the query is built");
  /* Four statements of some 200 bytes each leaked per query came to more
   * than 15 MB over 20000 queries. */
  PASS(after - before < 4096, "building 20000 queries does not grow the process (%ld KB)",
       after - before);

  [[NSFileManager defaultManager] removeItemAtPath: tmp error: NULL];
  RELEASE(arp);
  return 0;
}
