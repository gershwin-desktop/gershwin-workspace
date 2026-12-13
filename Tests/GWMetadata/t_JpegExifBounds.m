/* t_JpegExifBounds.m - the JPEG extractor reads crafted headers without
 * reading or writing past what the file holds: the indexer parses every
 * JPEG a user has, whatever made it.  Each Exif section ends where an
 * inaccessible page begins, so a stray access past it fails the run.
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */
#import <Foundation/Foundation.h>
#import "Testing.h"
#import "jhead.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>

BOOL ReadJpegFile(const char *FileName, NSMutableDictionary *imageInfo);
void DiscardData(void);
void ResetJpgfile(void);

/* An APP1 Exif section of exactly length bytes, little-endian, whose
 * first directory holds the entries given as (tag, format, components,
 * value) and whose data area follows it. */
typedef struct {
  unsigned tag, format, components, value;
} Entry;

static unsigned char *section;
static unsigned sectionLength;
static void *mapping;
static size_t mappingLength;

/* length zeroed bytes, the last of them just before a page that cannot be
 * read or written. */
static unsigned char *guardedSection(unsigned length)
{
  size_t page = (size_t)sysconf(_SC_PAGESIZE);
  size_t usable = (length + page - 1) / page * page;

  if (mapping != NULL) {
    munmap(mapping, mappingLength);
  }
  mappingLength = usable + page;
  mapping = mmap(NULL, mappingLength, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON, -1, 0);
  mprotect((unsigned char *)mapping + usable, page, PROT_NONE);
  sectionLength = length;
  return (unsigned char *)mapping + usable - length;
}

static void put16(unsigned char *p, unsigned v)
{
  p[0] = v & 0xff;
  p[1] = (v >> 8) & 0xff;
}

static void put32(unsigned char *p, unsigned v)
{
  put16(p, v & 0xffff);
  put16(p + 2, v >> 16);
}

/* Offsets of data are relative to the TIFF header at byte 8. */
static unsigned dataOffset(unsigned count)
{
  return 8 + 2 + 12 * count + 4;
}

static void makeSection(const Entry *entries, unsigned count, const void *data,
                        unsigned dataLength)
{
  unsigned i;

  section = guardedSection(8 + dataOffset(count) + dataLength);
  put16(section, 0);
  memcpy(section + 2, "Exif\0\0", 6);
  memcpy(section + 8, "II", 2);
  put16(section + 10, 0x2a);
  put32(section + 12, 8);
  put16(section + 16, count);
  for (i = 0; i < count; i++) {
    unsigned char *e = section + 18 + 12 * i;

    put16(e, entries[i].tag);
    put16(e + 2, entries[i].format);
    put32(e + 4, entries[i].components);
    put32(e + 8, entries[i].value);
  }
  memcpy(section + 8 + dataOffset(count), data, dataLength);
}

static NSDictionary *parse(void)
{
  NSMutableDictionary *info = [NSMutableDictionary dictionary];

  process_EXIF(section, sectionLength, info);
  return info;
}

/* A JPEG file holding the bytes given after its start marker. */
static NSDictionary *readFile(const unsigned char *bytes, size_t length)
{
  NSString *path = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"exif-%d.jpg", getpid()]];
  NSMutableDictionary *info = [NSMutableDictionary dictionary];
  FILE *f = fopen([path fileSystemRepresentation], "wb");

  fputc(0xff, f);
  fputc(0xd8, f);
  fwrite(bytes, 1, length, f);
  fclose(f);
  ResetJpgfile();
  ReadJpegFile([path fileSystemRepresentation], info);
  DiscardData();
  unlink([path fileSystemRepresentation]);
  return info;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSDictionary *info;
  unsigned char longDate[300];
  Entry make = { 0x010f, 2, 6, 0 };
  Entry date = { 0x0132, 2, sizeof(longDate), 0 };
  Entry comment = { 0x9286, 7, 12, 0 };
  Entry hugeMake = { 0x010f, 2, 0x80000010, 0 };
  Entry subdir = { 0x8769, 4, 1, 0 };

  make.value = dataOffset(1);
  makeSection(&make, 1, "Canon", 6);
  PASS_EQUAL([parse() objectForKey:@"GSMDItemAcquisitionMake"], @"Canon",
             "the camera make is read");

  makeSection(&hugeMake, 1, "Canon", 6);
  info = parse();
  PASS([info objectForKey:@"GSMDItemAcquisitionMake"] == nil,
       "a value whose size overflows is passed over");

  /* A date of 300 characters without an end, at the end of the section. */
  memset(longDate, 'A', sizeof(longDate));
  date.value = dataOffset(1);
  makeSection(&date, 1, longDate, sizeof(longDate));
  info = parse();
  PASS([[info objectForKey:@"GSMDItemExposureTimeString"] length] <= sizeof(longDate),
       "a date without an end is read up to the end of its value");

  /* A comment that says it is ASCII and ends where the section ends. */
  comment.value = dataOffset(1);
  makeSection(&comment, 1, "ASCII\0\0\0Hi!!", 12);
  PASS_EQUAL([parse() objectForKey:@"GSMDItemComment"], @"Hi!!",
             "a comment is read up to the end of its value");

  comment.components = 0;
  makeSection(&comment, 1, "", 0);
  info = parse();
  PASS([info objectForKey:@"GSMDItemComment"] == nil, "an empty comment is passed over");

  /* A directory link to the last byte of the section. */
  makeSection(&subdir, 1, "", 0);
  put32(section + 18 + 8, sectionLength - 8 - 1);
  parse();
  PASS(YES, "a directory that would start past the end is passed over");

  /* Shorter than the Exif header. */
  section = guardedSection(10);
  memcpy(section + 2, "Exif", 4);
  parse();
  PASS(YES, "a section shorter than its header is passed over");

  {
    /* A comment section ending in a carriage return, then the end. */
    const unsigned char com[] = { 0xff, 0xfe, 0x00, 0x05, 'a', 'b', '\r', 0xff, 0xda, 0x00, 0x02 };
    const unsigned char sof[] = { 0xff, 0xc0, 0x00, 0x02, 0xff, 0xda, 0x00, 0x02 };
    const unsigned char exif[] = { 0xff, 0xe1, 0x00, 0x03, 'E', 0xff, 0xda, 0x00, 0x02 };
    const unsigned char size[] = { 0xff, 0xc0, 0x00, 0x08, 8, 0x01, 0x2c, 0x00, 0xc8,
                                   3,    0xff, 0xda, 0x00, 0x02 };

    info = readFile(com, sizeof(com));
    PASS_EQUAL([info objectForKey:@"GSMDItemComment"], @"ab?",
               "a comment ending in a carriage return is read to its end");
    info = readFile(sof, sizeof(sof));
    PASS([info objectForKey:@"GSMDItemPixelWidth"] == nil,
         "a frame header too short for the size is passed over");
    readFile(exif, sizeof(exif));
    PASS(YES, "an application section too short for its name is passed over");
    info = readFile(size, sizeof(size));
    PASS_EQUAL([info objectForKey:@"GSMDItemPixelWidth"], @200, "the width is read");
    PASS_EQUAL([info objectForKey:@"GSMDItemPixelHeight"], @300, "the height is read");
  }

  munmap(mapping, mappingLength);
  [arp release];
  return 0;
}
