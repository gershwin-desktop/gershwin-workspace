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

  START_SET("the record follows the version 2 layout (S-ALIAS-005)")
    {
      NSString *dir = [NSTemporaryDirectory()
        stringByAppendingPathComponent:[NSString stringWithFormat:@"t_alrec%d", getpid()]];
      NSString *longName = [[@"" stringByPaddingToLength:80 withString:@"n" startingAtIndex:0]
        stringByAppendingString:@".txt"];
      NSString *file = [dir stringByAppendingPathComponent:longName];
      NSString *odd = [dir stringByAppendingPathComponent:@"caf\u00e9:x.txt"];
      NSFileManager *fm = [NSFileManager defaultManager];
      FSNAlias *a, *back;
      NSMutableData *rec;
      const uint8_t *b;
      struct stat st;

      [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
      [fm createFileAtPath:file contents:[NSData data] attributes:nil];
      [fm createFileAtPath:odd contents:[NSData data] attributes:nil];

      back = [[[FSNAlias alloc] initWithData:[[FSNAlias aliasWithPath:file] aliasData]] autorelease];
      PASS_EQUAL([back targetName], longName, "a name over 63 bytes reads back whole (tag 14)");

      rec = [[[[FSNAlias aliasWithPath:odd] aliasData] mutableCopy] autorelease];
      b = [rec bytes];
      PASS(b[50] == 10 && memcmp(b + 51, "caf\x8e/x.txt", 10) == 0,
           "the short name is in the Finder encoding, a colon written as a slash");
      back = [[[FSNAlias alloc] initWithData:rec] autorelease];
      PASS_EQUAL([back targetName], [odd lastPathComponent], "and reads back");

      a = [FSNAlias aliasWithTargetPath:@"/Volumes/x/a.txt"
                             volumeName:[@"" stringByPaddingToLength:40 withString:@"v" startingAtIndex:0]];
      b = [[a aliasData] bytes];
      PASS(b[10] == 27 && b[38] == 0 && b[39] == 0 && b[40] == 0 && b[41] == 0,
           "the volume name keeps to its 27 bytes");
      PASS(b[44] == 0 && b[45] == 0 && b[134] == 0 && b[135] == 0 && b[136] == 0 && b[137] == 0,
           "drive type and volume attributes are 0");

      lstat([file fileSystemRepresentation], &st);
      b = [[[FSNAlias aliasWithPath:file] aliasData] bytes];
      PASS(b[114] == 0 && b[115] == 0 && b[116] == 0 && b[117] == 0 && b[46] == 0 && b[49] == 0,
           "no ids off HFS+: the reference resolves by path (S-ALIAS-007)");

      /* A record with ids (as the Finder writes on HFS+) reads them, and an
       * item at its path is the original whatever its id (S-ALIAS-101). */
      rec = [[[[FSNAlias aliasWithPath:file] aliasData] mutableCopy] autorelease];
      ((uint8_t *)[rec mutableBytes])[117] = 7;
      ((uint8_t *)[rec mutableBytes])[49] = 9;
      back = [[[FSNAlias alloc] initWithData:rec] autorelease];
      PASS([back targetCNID] == 7 && [back parentCNID] == 9, "the ids read back");
      PASS_EQUAL([back resolvePath], file, "path first, whatever the id at the path");
      [fm removeItemAtPath:dir error:NULL];
    }
  END_SET("the record follows the version 2 layout (S-ALIAS-005)")

  START_SET("a record without a mount point tag")
    {
      NSMutableData *d = [NSMutableData dataWithLength:150];
      uint8_t *b = [d mutableBytes];
      uint8_t tag[4] = {0, 18, 0, 11};
      FSNAlias *a;

      b[5] = 0; b[7] = 2;
      b[50] = 5; memcpy(b + 51, "a.txt", 5);
      [d appendBytes:tag length:4];
      [d appendBytes:"Users/a.txt" length:11];
      [d appendBytes:"\0\xff\xff\0\0" length:5];
      b = [d mutableBytes];
      b[4] = (uint8_t)([d length] >> 8); b[5] = (uint8_t)[d length];
      a = [[[FSNAlias alloc] initWithData:d] autorelease];
      PASS_EQUAL([a posixPath], @"/Users/a.txt", "a path without a leading slash is on the startup volume");
    }
  END_SET("a record without a mount point tag")

  [arp release];
  return 0;
}
