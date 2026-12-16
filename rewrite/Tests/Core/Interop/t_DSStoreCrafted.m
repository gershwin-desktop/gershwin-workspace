/* t_DSStoreCrafted.m - A .DS_Store crafted to make the reader spin or
 * allocate without bound is refused quickly instead: one whose node
 * claims billions of records, and one whose block claims two gigabytes
 * and holds a value claiming most of them.
 *
 * Each load runs in a forked child under an alarm, so a load that spins
 * is ended and reported rather than hanging the suite.
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */
#import <Foundation/Foundation.h>
#import "Testing.h"
#import "DSStore.h"
#import "DSBuddyAllocator.h"
#import "DSStoreEntry.h"
#include "DSStoreReference.m"
#import "GWDSStore.h"

#include <sys/wait.h>
#include <unistd.h>

static const unsigned Seconds = 10;

/* A store whose one leaf node claims recordsCount records and holds the
 * single record given; returns the node's block number. */
static int
writeLeafFixture(NSString *path, uint32_t recordsCount, NSData *record)
{
  DSBuddyAllocator *alloc = [[DSBuddyAllocator alloc] initWithFile:path];
  BOOL opened = [alloc openForWriting];
  NSCAssert(opened, @"openForWriting failed for fixture");

  int superblk = [alloc allocate:20];
  [alloc setTOCName:@"DSDB" blockNumber:superblk];

  int node = [alloc allocate:256];
  DSBuddyBlock *b = [alloc getBlock:node];
  [b writeUInt32:0];               /* leaf */
  [b writeUInt32:recordsCount];
  [b writeBytes:record];
  [b zeroFill];
  [b close];

  DSBuddyBlock *s = [alloc getBlock:superblk];
  [s writeUInt32:(uint32_t)node];
  [s writeUInt32:1];
  [s writeUInt32:1];
  [s writeUInt32:1];
  [s writeUInt32:4096];
  [s zeroFill];
  [s close];

  [alloc setRootBlockAddress:0x100b];
  [alloc flush];
  [alloc release];
  return node;
}

/* Gives block `block' a size of 2^31 bytes in the file's offset table. */
static void
claimHugeBlock(NSString *path, int block)
{
  NSMutableData *data = [NSMutableData dataWithContentsOfFile:path];
  uint8_t *bytes = [data mutableBytes];
  NSUInteger entry = 0x1000 + 4 + 8 + 4 * (NSUInteger)block;
  uint32_t addr = ((uint32_t)bytes[entry] << 24) | ((uint32_t)bytes[entry + 1] << 16)
                  | ((uint32_t)bytes[entry + 2] << 8) | bytes[entry + 3];

  addr = (addr & ~0x1FU) | 31;
  bytes[entry] = addr >> 24;
  bytes[entry + 1] = addr >> 16;
  bytes[entry + 2] = addr >> 8;
  bytes[entry + 3] = addr;
  [data writeToFile:path atomically:NO];
}

/* A blob record for file "a" whose value claims `length' bytes. */
static NSData *
blobRecord(uint32_t length)
{
  NSMutableData *d = [NSMutableData data];
  uint8_t head[] = { 0, 0, 0, 1, 0, 'a', 'I', 'l', 'o', 'c', 'b', 'l', 'o', 'b' };
  uint8_t len[] = { length >> 24, length >> 16, length >> 8, length };

  [d appendBytes:head length:sizeof(head)];
  [d appendBytes:len length:sizeof(len)];
  return d;
}

/* Loads path in a child under an alarm: 0 loaded, 1 refused, -1 killed. */
static int
loadInChild(NSString *path)
{
  int status = 0;
  pid_t pid = fork();

  if (pid == 0)
    {
      NSAutoreleasePool *pool = [NSAutoreleasePool new];
      BOOL loaded;

      alarm(Seconds);
      /* (T-041) GWCore's engine is held to the same: a crafted store is
       * refused in bounded time by both. */
      loaded = [[DSStore storeWithPath:path] load];
      if (([[[GWDSStore storeAtPath:path] records] count] > 0) != loaded)
        {
          _exit(2);
        }
      [pool release];
      _exit(loaded ? 0 : 1);
    }
  waitpid(pid, &status, 0);
  return WIFEXITED(status) ? WEXITSTATUS(status) : -1;
}

int
main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat:@"t_dsstore_crafted_%d.DS_Store", (int)getpid()]];
  NSData *record = [[DSStoreEntry iconLocationEntryForFile:@"a" x:40 y:40] encode];
  int node;
  int result;

  [[NSFileManager defaultManager] removeFileAtPath:path handler:nil];
  writeLeafFixture(path, 1, record);
  PASS(loadInChild(path) == 0, "a well-formed fixture loads (both engines)");

  [[NSFileManager defaultManager] removeFileAtPath:path handler:nil];
  writeLeafFixture(path, 0xFFFFFFFFU, record);
  result = loadInChild(path);
  PASS(result != -1, "a node claiming 4294967295 records is read within %u s", Seconds);
  PASS(result == 1, "and the store is refused as corrupt");

  [[NSFileManager defaultManager] removeFileAtPath:path handler:nil];
  node = writeLeafFixture(path, 1, blobRecord(0x7FFFFF00U));
  claimHugeBlock(path, node);
  result = loadInChild(path);
  PASS(result == 1, "a block claiming more than the file holds is refused (%d)", result);

  [[NSFileManager defaultManager] removeFileAtPath:path handler:nil];
  [arp release];
  return 0;
}
