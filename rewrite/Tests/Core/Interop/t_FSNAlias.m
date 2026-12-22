/* t_FSNAlias.m - ObjectTesting coverage for Alias records (issue #71:
 * Support Aliases for interoperability).  Headless, Foundation-only.
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */
#import <Foundation/Foundation.h>
#import "Testing.h"
#import <arpa/inet.h>
#import <sys/stat.h>
#import "FSNAlias.h"
#import "GWAlias.h"
#import "Bookmark1068.h"

/* Under the private temporary folder of the user: a fixed folder in /tmp
 * left by another user cannot be written into. */
#define BASE [NSTemporaryDirectory() stringByAppendingPathComponent: @"opencode"]

static void
putU16(NSMutableData *d, NSUInteger off, uint16_t v)
{
  v = htons(v);
  [d replaceBytesInRange:NSMakeRange(off, 2) withBytes:(uint8_t *)&v];
}

static void
putU32(NSMutableData *d, NSUInteger off, uint32_t v)
{
  v = htonl(v);
  [d replaceBytesInRange:NSMakeRange(off, 4) withBytes:(uint8_t *)&v];
}

static NSData *
pascalString(NSString *s, NSUInteger fieldSize)
{
  NSMutableData *d = [NSMutableData dataWithLength:fieldSize];
  NSData *utf8 = [s dataUsingEncoding:NSUTF8StringEncoding];
  uint8_t len = (uint8_t)[utf8 length];

  [(NSMutableData *)d replaceBytesInRange:NSMakeRange(0, 1) withBytes:&len];
  [(NSMutableData *)d replaceBytesInRange:NSMakeRange(1, [utf8 length])
				withBytes:[utf8 bytes]];
  return d;
}

/* Decode a contiguous lower-case hex string into NSData (for embedding a
 * known-good bookmark captured from a real 10.6.8 installation). */
static void
appendTlv(NSMutableData *d, uint16_t tag, NSData *value)
{
  uint16_t t = htons(tag);
  uint16_t l = htons((uint16_t)[value length]);
  uint8_t pad = 0;

  [d appendBytes:&t length:2];
  [d appendBytes:&l length:2];
  [d appendData:value];
  if ([value length] % 2 != 0)
    {
      [d appendBytes:&pad length:1];
    }
}

/* Hand-built version 2 record: file "report.txt" on volume "MacHD",
 * POSIX path taken from the argument. */
static NSData *
v2RecordWithPosixPath(NSString *posixPath)
{
  NSMutableData *d = [NSMutableData data];
  uint8_t magic[4] = { 'a', 'l', 'i', 's' };

  [d increaseLengthBy:150];   /* v2 fixed header, filled in below */
  [d replaceBytesInRange:NSMakeRange(0, 4) withBytes:magic];

  putU16(d, 6, 2);                        /* version 2 */
  putU16(d, 8, 0);                        /* kind: file */
  [d replaceBytesInRange:NSMakeRange(10, 28)
			withBytes:[pascalString(@"MacHD", 28) bytes]];
  putU32(d, 38, 400000000u);              /* volume date */
  ((uint8_t *)[d mutableBytes])[42] = 'H';
  ((uint8_t *)[d mutableBytes])[43] = '+';
  putU16(d, 44, 0);                       /* disk type: fixed */
  putU32(d, 46, 2);                       /* parent CNID */
  [d replaceBytesInRange:NSMakeRange(50, 64)
			withBytes:[pascalString(@"report.txt", 64) bytes]];
  putU32(d, 114, 777);                    /* target CNID */
  putU32(d, 118, 350000000u);             /* target creation date */

  appendTlv(d, 18, [posixPath dataUsingEncoding:NSUTF8StringEncoding]);
  appendTlv(d, 0xFFFF, [NSData data]);    /* end of record */
  putU16(d, 4, (uint16_t)[d length]);     /* total record size */
  return d;
}

static NSData *
v3FolderRecord(void)
{
  NSMutableData *d = [NSMutableData data];
  uint8_t magic[4] = { 'a', 'l', 'i', 's' };

  [d increaseLengthBy:54];   /* v3 fixed header */
  [d replaceBytesInRange:NSMakeRange(0, 4) withBytes:magic];
  putU16(d, 6, 3);                        /* version 3 */
  putU16(d, 8, 1);                        /* kind: folder */

  NSData *posix = [@"/Users/test/Documents"
		     dataUsingEncoding:NSUTF8StringEncoding];
  appendTlv(d, 18, posix);
  appendTlv(d, 0xFFFF, [NSData data]);
  putU16(d, 4, (uint16_t)[d length]);
  return d;
}

static NSString *
tmpRoot(void)
{
  return [NSString stringWithFormat:@"%@/alias_t_%ld", BASE, (long)getpid()];
}

static BOOL
makeTree(NSString *rel)
{
  NSString *dir = [tmpRoot() stringByAppendingPathComponent: rel];
  return [[NSFileManager defaultManager]
	   createDirectoryAtPath: dir
	   withIntermediateDirectories: YES attributes: nil error: NULL];
}

static NSString *
writeFile(NSString *rel, NSString *contents)
{
  NSString *path = [tmpRoot() stringByAppendingPathComponent: rel];
  NSData *data = [contents dataUsingEncoding:NSUTF8StringEncoding];

  if ([data writeToFile: path atomically: NO] == NO)
    {
      return nil;
    }
  return path;
}

int
main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  START_SET("v2 record parsing")
    {
      NSData *rec = v2RecordWithPosixPath(@"/Users/test/report.txt");

      PASS([FSNAlias isAliasData: rec], "'alis' magic recognised");
      PASS([FSNAlias isAliasData: [@"junkjunk" dataUsingEncoding:NSUTF8StringEncoding]] == NO,
	   "non-alias data rejected");

      FSNAlias *a = [[FSNAlias alloc] initWithData: rec];
      PASS(a != nil, "v2 record parses");
      PASS([a version] == 2, "version is 2");
      PASS([a isDirectory] == NO, "kind file");
      PASS_EQUAL([a targetName], @"report.txt", "target name");
      PASS_EQUAL([a volumeName], @"MacHD", "volume name");
      PASS_EQUAL([a posixPath], @"/Users/test/report.txt", "posix path tlv");
      PASS([a resolvePath] == nil, "missing target does not resolve");
    }
  END_SET("v2 record parsing")

  START_SET("tlv padding")
    {
      /* "/Users/test/x" is 13 octets - odd, so a pad byte must be
       * skipped before the next TLV. */
      NSData *rec = v2RecordWithPosixPath(@"/Users/test/x");
      FSNAlias *a = [[FSNAlias alloc] initWithData: rec];

      PASS(a != nil, "record with odd-length TLV parses");
      PASS_EQUAL([a posixPath], @"/Users/test/x", "odd-length posix path");
    }
  END_SET("tlv padding")

  START_SET("v3 record parsing")
    {
      FSNAlias *a = [[FSNAlias alloc] initWithData: v3FolderRecord()];

      PASS(a != nil, "v3 record parses");
      PASS([a version] == 3, "version is 3");
      PASS([a isDirectory], "kind folder");
      PASS_EQUAL([a posixPath], @"/Users/test/Documents", "posix path tlv");
    }
  END_SET("v3 record parsing")

  START_SET("serialization round-trip")
    {
      NSString *root = tmpRoot();
      [[NSFileManager defaultManager] removeItemAtPath: root error: NULL];
      PASS(makeTree(@"vol/sub"), "temp tree created");
      NSString *filePath = writeFile(@"vol/sub/report.txt", @"hello");
      PASS(filePath != nil, "target file written");

      /* GWAlias writes, FSNAlias reads: the two must agree. */
      NSData *data = [[GWAlias aliasForPath: filePath] record];
      PASS([data length] >= 150, "record at least minimum size");

      struct stat st;
      PASS(stat([filePath fileSystemRepresentation], &st) == 0, "stat ok");

      FSNAlias *b = [[FSNAlias alloc] initWithData: data];
      PASS(b != nil, "own record parses back");
      PASS_EQUAL([b posixPath], filePath, "posix path round-trips");
      PASS_EQUAL([b targetName], @"report.txt", "name round-trips");
      PASS([b isDirectory] == NO, "kind round-trips");
      /* Spec section 9: a foreign filesystem's inode must NOT be fabricated
       * into the HFS CNID field. */
      PASS([b targetCNID] == 0, "foreign inode not stored as CNID");

      NSString *mount = [b volumeMountPoint];
      BOOL isPrefix = [filePath hasPrefix: mount];
      PASS(isPrefix && [[NSFileManager defaultManager]
			 fileExistsAtPath: mount],
	   "volume mount point recorded");

      [[NSFileManager defaultManager] removeItemAtPath: root error: NULL];
    }
  END_SET("serialization round-trip")

  START_SET("resolution")
    {
      NSString *root = tmpRoot();
      [[NSFileManager defaultManager] removeItemAtPath: root error: NULL];
      makeTree(@"vol/sub");
      NSString *orig = writeFile(@"vol/sub/report.txt", @"hello");

      FSNAlias *a = [[[FSNAlias alloc]
		       initWithData: [[GWAlias aliasForPath: orig] record]]
		      autorelease];

      /* Path-first: while the target remains at its path, resolution is by
       * path (spec section 10). */
      PASS_EQUAL([a resolvePath], orig, "resolves while target in place");

      /* The target is moved elsewhere.  With no Mac File Manager identity
       * (CNID == 0, the foreign case), there is no additional identity to
       * locate it by, so resolution fails (Tier C, spec section 25). */
      NSFileManager *fm = [NSFileManager defaultManager];
      makeTree(@"vol/other/deep/nest");
      NSString *moved = [tmpRoot()
			  stringByAppendingPathComponent:
			    @"vol/other/deep/nest/report.txt"];
      PASS([fm moveItemAtPath: orig toPath: moved error: NULL],
	   "target moved away");

      PASS([a resolvePath] == nil,
	   "no relocation recovery without identity (Tier C)");

      /* Pathname-first behaviour: an identically-named replacement at the
       * original path resolves to that replacement (spec section 10). */
      NSString *imposter = writeFile(@"vol/sub/report.txt", @"fake");
      PASS(imposter != nil, "different file at old path");
      PASS_EQUAL([a resolvePath], imposter,
		 "path-first resolves to same-named replacement");

      /* With the replacement gone as well, there is nothing to resolve. */
      [fm removeItemAtPath: imposter error: NULL];
      PASS([a resolvePath] == nil, "deleted target does not resolve");

      [[NSFileManager defaultManager] removeItemAtPath: root error: NULL];
    }
  END_SET("resolution")

  START_SET("10.6 bookmark (Finder interoperability)")
    {
      /* Reference bookmark captured from a real 10.6.8 installation: a
       * hand-built bookmark with the CNID array omitted and the volume UUID
       * left empty, since GNUstep has no CNID and no volume UUID for a Mac-only
       * path.  A bookmark of this form (no CNID, empty UUID) resolves to the
       * file on 10.6.8 via the path list alone. */
      NSData *reference = ReferenceBookmark();

      FSNAlias *a = [[[FSNAlias alloc] initWithData: reference] autorelease];
      PASS([FSNAlias isAliasData: reference], "isAliasData accepts a bookmark");
      PASS_EQUAL([a posixPath], ReferenceBookmarkPath,
		 "the 10.6.8 bookmark reads its path");
      PASS_EQUAL([a targetName], @"wsfile.txt", "and its target's name");
    }
  END_SET("10.6 bookmark (Finder interoperability)")

  START_SET("truncated bookmark data is rejected, not read out of bounds")
    {
      /* _initWithBookmarkData: picks its header-size field from offset 16
       * when the "mark" marker is present at offset 8, else from offset 12.
       * Both reads must be bounds-checked against the buffer's own length,
       * not against a fixed minimum unrelated to the offset being read.
       * Each buffer here is allocated at exactly the tested length, so a
       * regression that reads past it is a memory fault (or, under a
       * bounds-checked allocator/ASan, an immediate abort) rather than a
       * silent pass. */

      /* 16 bytes: "book" at 0, "mark" at 8 - selects the offset-16 header
       * field, which needs len >= 20.  16 is 4 bytes short. */
      NSMutableData *markShort = [NSMutableData dataWithLength: 16];
      uint8_t *mb = [markShort mutableBytes];
      memcpy(mb, "book", 4);
      memcpy(mb + 8, "mark", 4);
      FSNAlias *fromMarkShort = [[FSNAlias alloc] initWithData: markShort];
      PASS(fromMarkShort == nil,
	   "16-byte book+mark buffer (needs 20) yields nil, not an OOB read");

      /* 12 bytes: "book" at 0, no "mark" - selects the offset-12 header
       * field, which needs len >= 16.  12 is 4 bytes short. */
      NSMutableData *plainShort = [NSMutableData dataWithLength: 12];
      uint8_t *pb = [plainShort mutableBytes];
      memcpy(pb, "book", 4);
      FSNAlias *fromPlainShort = [[FSNAlias alloc] initWithData: plainShort];
      PASS(fromPlainShort == nil,
	   "12-byte book buffer (needs 16) yields nil, not an OOB read");
    }
  END_SET("truncated bookmark data is rejected, not read out of bounds")

  [arp release];
  return 0;
}
