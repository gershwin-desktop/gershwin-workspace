/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_FSNAliasReview - regressions found when the alias code was reviewed for
 * reuse in GWCore (T-041).  Each crafted bookmark is parsed in a child
 * process, so a crash or a hang fails one check instead of the tool. */

#import "FSNAlias.h"
#import "Testing.h"
#import <Foundation/Foundation.h>
#include <signal.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>

enum { HeaderSize = 48 };

static void putLE32(NSMutableData *d, uint32_t v)
{
  uint8_t b[4] = { (uint8_t)v, (uint8_t)(v >> 8), (uint8_t)(v >> 16), (uint8_t)(v >> 24) };

  [d appendBytes:b length:4];
}

/* Appends a record and returns its offset in the data area. */
static uint32_t record(NSMutableData *d, uint32_t type, NSData *payload)
{
  uint32_t at = (uint32_t)([d length] - HeaderSize);

  putLE32(d, (uint32_t)[payload length]);
  putLE32(d, type);
  [d appendData:payload];
  while ([d length] % 4) {
    [d appendBytes:"" length:1];
  }
  return at;
}

static NSMutableData *bookmarkHeader(void)
{
  NSMutableData *d = [NSMutableData dataWithLength:HeaderSize];
  uint8_t *b = [d mutableBytes];

  memcpy(b, "book", 4);
  b[12] = HeaderSize;
  return d;
}

/* TOC with the given key -> offset pairs (keys[i], offs[i]). */
static void toc(NSMutableData *d, const uint32_t *keys, const uint32_t *offs, uint32_t n,
                uint32_t claimed)
{
  uint32_t i;

  putLE32(d, 0xFFFFFFFEu);
  putLE32(d, 1);
  putLE32(d, 0);
  putLE32(d, claimed);
  for (i = 0; i < n; i++) {
    putLE32(d, keys[i]);
    putLE32(d, offs[i]);
    putLE32(d, 0);
  }
}

/* Parses `data` from a buffer that ends right before an unmapped page, in a
 * child given `seconds`; YES when the child came back on its own. */
static BOOL parsesSafely(NSData *data, unsigned seconds, NSString **pathOut)
{
  int fds[2];
  pid_t pid;
  int status = 0;
  char buf[512];
  ssize_t got;

  if (pipe(fds) != 0) {
    return NO;
  }
  pid = fork();
  if (pid == 0) {
    long page = sysconf(_SC_PAGESIZE);
    size_t len = [data length];
    size_t span = ((len + page - 1) / page) * page;
    uint8_t *map = mmap(NULL, span + page, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON, -1, 0);
    uint8_t *start;
    FSNAlias *a;
    const char *p;

    alarm(seconds);
    mprotect(map + span, page, PROT_NONE);
    start = map + span - len;
    memcpy(start, [data bytes], len);
    a = [[FSNAlias alloc] initWithData:[NSData dataWithBytesNoCopy:start
                                                            length:len
                                                      freeWhenDone:NO]];
    p = [[a posixPath] UTF8String];
    if (p) {
      write(fds[1], p, strlen(p));
    }
    _exit(0);
  }
  close(fds[1]);
  got = read(fds[0], buf, sizeof(buf) - 1);
  close(fds[0]);
  waitpid(pid, &status, 0);
  if (pathOut) {
    *pathOut = got > 0 ? [[[NSString alloc] initWithBytes:buf
                                                   length:(NSUInteger)got
                                                 encoding:NSUTF8StringEncoding] autorelease]
                       : nil;
  }
  return WIFEXITED(status) && WEXITSTATUS(status) == 0;
}

/* YES when mount is the topmost folder above path on path's device. */
static BOOL isMountOf(NSString *mount, NSString *path)
{
  struct stat item, top, above;

  if (mount == nil || stat([path fileSystemRepresentation], &item) != 0 ||
      stat([mount fileSystemRepresentation], &top) != 0 || top.st_dev != item.st_dev) {
    return NO;
  }
  return [mount isEqualToString:@"/"] ||
         stat([[mount stringByDeletingLastPathComponent] fileSystemRepresentation], &above) != 0 ||
         above.st_dev != item.st_dev;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  START_SET("a TOC claiming more entries than the bookmark holds")
  {
    NSMutableData *d = bookmarkHeader();

    record(d, 0x0101, [@"x" dataUsingEncoding:NSUTF8StringEncoding]);
    toc(d, NULL, NULL, 0, 500);
    putLE32(d, 0x1004); /* the start of the first entry, no more */
    PASS(parsesSafely(d, 10, NULL), "rejected without reading past the end");
  }
  END_SET("a TOC claiming more entries than the bookmark holds")

  START_SET("an array that lists itself many times")
  {
    NSMutableData *d = bookmarkHeader();
    NSMutableData *self8 = [NSMutableData data];
    uint32_t at = (uint32_t)([d length] - HeaderSize);
    uint32_t key = 0x1004, i;

    for (i = 0; i < 8; i++) {
      putLE32(self8, at);
    }
    record(d, 0x0601, self8);
    toc(d, &key, &at, 1, 1);
    PASS(parsesSafely(d, 10, NULL), "given up on in bounded time");
  }
  END_SET("an array that lists itself many times")

  START_SET("a volume path or name that is not a string")
  {
    NSMutableData *d = bookmarkHeader();
    NSMutableData *one = [NSMutableData data];
    uint32_t s = record(d, 0x0101, [@"x" dataUsingEncoding:NSUTF8StringEncoding]);
    uint32_t arr;
    uint32_t keys[3] = { 0x1004, 0x2002, 0xF017 };
    uint32_t offs[3];
    NSString *path = nil;

    putLE32(one, s);
    arr = record(d, 0x0601, one);
    offs[0] = arr;
    offs[1] = arr;
    offs[2] = arr;
    toc(d, keys, offs, 3, 3);
    PASS(parsesSafely(d, 10, &path), "parsed without an exception");
    PASS_EQUAL(path, @"/x", "the path is read, the odd fields ignored");
  }
  END_SET("a volume path or name that is not a string")

  START_SET("an alias records its volume and the folder holding it")
  {
    NSString *cwd = [[NSFileManager defaultManager] currentDirectoryPath];
    NSString *here = [cwd stringByAppendingPathComponent:@"t_FSNAliasReview.m"];
    NSString *dir = [NSTemporaryDirectory()
        stringByAppendingPathComponent:[NSString stringWithFormat:@"t_alrev%d", getpid()]];
    NSString *folder = [dir stringByAppendingPathComponent:@"holderFolderQ"];
    NSString *file = [folder stringByAppendingPathComponent:@"f"];
    NSData *record;

    PASS(isMountOf([[FSNAlias aliasWithPath:here] volumeMountPoint], here),
         "the mount point of a file in the source tree");
    PASS(isMountOf([[FSNAlias aliasWithPath:@"/"] volumeMountPoint], @"/"),
         "the mount point of the root folder");
    [[NSFileManager defaultManager] createDirectoryAtPath:folder
                              withIntermediateDirectories:YES
                                               attributes:nil
                                                    error:NULL];
    [[NSFileManager defaultManager] createFileAtPath:file contents:[NSData data] attributes:nil];
    PASS(isMountOf([[FSNAlias aliasWithPath:file] volumeMountPoint], file),
         "the mount point of a temporary file");
    record = [[FSNAlias aliasWithPath:file] aliasData];
    /* Tag 0, the first after the 150-byte header, is the parent's name. */
    PASS([record length] > 154 + 13 &&
             memcmp((const char *)[record bytes] + 150, "\0\0\0\x0d", 4) == 0 &&
             memcmp((const char *)[record bytes] + 154, "holderFolderQ", 13) == 0,
         "the record names the folder holding the target");
    [[NSFileManager defaultManager] removeItemAtPath:dir error:NULL];
  }
  END_SET("an alias records its volume and the folder holding it")

  [arp release];
  return 0;
}
