/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_GWMetaArchiveMetadataBudget.m - extracting an archive holds the Finder
 * metadata of every item in memory until the items are written. Each entry
 * was capped at 1 MB, but not their sum, so an archive of a few hundred
 * kilobytes, packed with highly compressible metadata entries, took as much
 * memory as it liked. The metadata kept for one extraction is now capped
 * as a whole; items past the cap are extracted without it. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "GWMetaArchive.h"

#include <archive.h>
#include <archive_entry.h>
#include <sys/resource.h>

#define ENTRY_COUNT 300
#define ENTRY_SIZE (1000 * 1000)

static long
maxResidentKilobytes(void)
{
  struct rusage ru;

  getrusage(RUSAGE_SELF, &ru);
  return ru.ru_maxrss;
}

/* ENTRY_COUNT files, each with an AppleDouble companion in __MACOSX of
 * ENTRY_SIZE bytes, nearly all zeros. */
static void
writeArchive(NSString *path)
{
  struct archive *a = archive_write_new();
  NSMutableData *ad = [NSMutableData dataWithLength: ENTRY_SIZE];
  static const unsigned char magic[8] = { 0x00, 0x05, 0x16, 0x07, 0x00, 0x02, 0x00, 0x00 };
  NSData *content = [@"x" dataUsingEncoding: NSUTF8StringEncoding];
  NSUInteger i;

  [ad replaceBytesInRange: NSMakeRange(0, sizeof(magic)) withBytes: magic];
  archive_write_set_format_zip(a);
  archive_write_open_filename(a, [path fileSystemRepresentation]);
  for (i = 0; i < ENTRY_COUNT; i++)
    {
      NSString *names[2];
      NSData *datas[2] = { content, ad };
      int k;

      names[0] = [NSString stringWithFormat: @"f%lu.txt", (unsigned long)i];
      names[1] = [NSString stringWithFormat: @"__MACOSX/._f%lu.txt", (unsigned long)i];
      for (k = 0; k < 2; k++)
        {
          struct archive_entry *e = archive_entry_new();

          archive_entry_set_pathname(e, [names[k] UTF8String]);
          archive_entry_set_filetype(e, AE_IFREG);
          archive_entry_set_perm(e, 0644);
          archive_entry_set_size(e, [datas[k] length]);
          archive_write_header(a, e);
          archive_write_data(a, [datas[k] bytes], [datas[k] length]);
          archive_entry_free(e);
        }
    }
  archive_write_close(a);
  archive_write_free(a);
}

int
main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"t_GWMetaArchiveMetadataBudget_%d", (int)getpid()]];
  NSString *zip = [root stringByAppendingPathComponent: @"many.zip"];
  NSString *dest = [root stringByAppendingPathComponent: @"out"];
  NSError *err = nil;
  NSString *last;
  long before, grown;
  BOOL ok;

  [fm removeFileAtPath: root handler: nil];
  [fm createDirectoryAtPath: dest withIntermediateDirectories: YES attributes: nil error: NULL];
  {
    NSAutoreleasePool *inner = [NSAutoreleasePool new];

    writeArchive(zip);
    [inner release];
  }

  before = maxResidentKilobytes();
  ok = [GWMetaArchive extractArchive: zip toDir: dest error: &err];
  grown = maxResidentKilobytes() - before;

  PASS(ok, "the archive is extracted");
  last = [dest stringByAppendingPathComponent:
    [NSString stringWithFormat: @"f%d.txt", ENTRY_COUNT - 1]];
  PASS([fm fileExistsAtPath: [dest stringByAppendingPathComponent: @"f0.txt"]]
         && [fm fileExistsAtPath: last],
       "items past the metadata cap are extracted all the same");
  PASS(grown < 128 * 1024,
       "%d MB of metadata entries do not all stay in memory (peak grew by %ld MB)",
       (int)(ENTRY_COUNT * (long)ENTRY_SIZE / 1000000), grown / 1024);

  [fm removeFileAtPath: root handler: nil];
  [arp release];
  return 0;
}
