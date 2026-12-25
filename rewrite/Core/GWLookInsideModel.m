/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWLookInsideModel.h"

#include <string.h>

#include <sys/stat.h>

static NSSet *Extensions(NSString *list)
{
  return [NSSet setWithArray:[list componentsSeparatedByString:@" "]];
}

BOOL GWSampleIsText(NSData *sample)
{
  /* Any byte sequence decodes as Latin-1 when it is not UTF-8 (S-LOOK-101),
   * so only control bytes tell a binary file: a zero byte or a C0 control
   * that is no whitespace or escape. */
  const unsigned char *b = [sample bytes];
  for (NSUInteger i = 0; i < [sample length]; i++) {
    if (b[i] < 0x20 && memchr("\t\n\v\f\r\033", b[i], 6) == NULL) {
      return NO;
    }
  }
  return YES;
}

/* The sound and film extensions, built once: every icon drawn asks for
 * its kind.  +initialize runs once and before any other thread can use
 * them, as the runtime guarantees, so workers may ask as well. */
@interface GWPreviewExtensions : NSObject
@end

static NSSet *AudioExtensions;
static NSSet *VideoExtensions;

@implementation GWPreviewExtensions
+ (void)initialize
{
  if (self == [GWPreviewExtensions class]) {
    AudioExtensions = Extensions(@"mp3 m4a aac wav aif aiff flac ogg oga opus wma mid midi");
    VideoExtensions = Extensions(@"mov mp4 m4v avi mkv mpg mpeg webm ogv wmv flv 3gp");
  }
}
@end

GWPreviewKind GWPreviewKindOfExtension(NSString *extension)
{
  if ([extension isEqualToString:@"rtf"] || [extension isEqualToString:@"rtfd"]) {
    return GWPreviewKindRichText;
  }
  if ([extension isEqualToString:@"pdf"]) {
    return GWPreviewKindPDF;
  }
  [GWPreviewExtensions class];
  if ([AudioExtensions containsObject:extension]) {
    return GWPreviewKindAudio;
  }
  if ([VideoExtensions containsObject:extension]) {
    return GWPreviewKindVideo;
  }
  return GWPreviewKindNone;
}

GWPreviewKind GWPreviewKindOfPath(NSString *path, NSSet *imageExtensions)
{
  struct stat st;
  if (path == nil || stat([path fileSystemRepresentation], &st) != 0) {
    return GWPreviewKindNone;
  }
  NSString *extension = [[path pathExtension] lowercaseString];
  GWPreviewKind byExtension = GWPreviewKindOfExtension(extension);
  /* An rtfd is a folder but one document. */
  if (byExtension == GWPreviewKindRichText) {
    return byExtension;
  }
  if (S_ISDIR(st.st_mode)) {
    return GWPreviewKindFolder;
  }
  if (byExtension == GWPreviewKindPDF) {
    return byExtension;
  }
  if ([imageExtensions containsObject:extension]) {
    return GWPreviewKindImage;
  }
  if (byExtension != GWPreviewKindNone) {
    return byExtension;
  }
  NSFileHandle *file = [NSFileHandle fileHandleForReadingAtPath:path];
  NSData *sample = [file readDataOfLength:4096];
  [file closeFile];
  if (sample != nil && [sample length] > 0 && GWSampleIsText(sample)) {
    return GWPreviewKindText;
  }
  return GWPreviewKindGeneric;
}

GWLookInsideToggle GWLookInsideToggleFor(BOOL panelOpen, NSUInteger selectedCount)
{
  /* Closing always wins, whatever is selected now. */
  if (panelOpen) {
    return GWLookInsideToggleClose;
  }
  return selectedCount > 0 ? GWLookInsideToggleOpen : GWLookInsideToggleNothing;
}

GWLookInsideToggle GWLookInsideMenuToggleFor(BOOL panelOpen)
{
  return panelOpen ? GWLookInsideToggleClose : GWLookInsideToggleOpen;
}

NSUInteger GWLookInsideStep(NSUInteger index, NSInteger step, NSUInteger count)
{
  if (count == 0) {
    return 0;
  }
  NSInteger next = ((NSInteger)index + step) % (NSInteger)count;
  if (next < 0) {
    next += (NSInteger)count;
  }
  return (NSUInteger)next;
}

NSArray *GWLookInsideOverviewCells(NSUInteger count, NSSize bounds)
{
  NSMutableArray *cells = [NSMutableArray array];
  if (count == 0 || bounds.width <= 0 || bounds.height <= 0) {
    return cells;
  }
  /* The fewest rows whose square cells fit, so cells are as large as can be. */
  NSUInteger columns = count, rows = 1;
  CGFloat side = 0;
  for (NSUInteger c = 1; c <= count; c++) {
    NSUInteger r = (count + c - 1) / c;
    CGFloat s = MIN(MIN(bounds.width / c, bounds.height / r), 256);
    if (s > side) {
      side = s;
      columns = c;
      rows = r;
    }
  }
  CGFloat left = (bounds.width - columns * side) / 2;
  CGFloat top = (bounds.height - rows * side) / 2;
  for (NSUInteger i = 0; i < count; i++) {
    NSUInteger row = i / columns, column = i % columns;
    [cells addObject:[NSValue valueWithRect:NSMakeRect(left + column * side, top + row * side, side,
                                                       side)]];
  }
  return cells;
}

NSRect GWLookInsidePanelFrame(NSRect usable, NSSize stored, CGFloat scale)
{
  /* The area is device pixels, a stored size and the smallest size are
   * points: a stored size taken for pixels would shrink the window by the
   * factor at every opening. */
  scale = scale > 0 ? scale : 1;
  NSSize size = NSMakeSize(stored.width * scale, stored.height * scale);
  if (size.width <= 0 || size.height <= 0) {
    size = NSMakeSize(NSWidth(usable) * 0.8, NSHeight(usable) * 0.8);
  }
  size.width = MIN(size.width, NSWidth(usable));
  size.height = MIN(size.height, NSHeight(usable));
  size.width = floor(MAX(size.width, MIN(420 * scale, NSWidth(usable))));
  size.height = floor(MAX(size.height, MIN(300 * scale, NSHeight(usable))));
  return NSMakeRect(floor(NSMidX(usable) - size.width / 2), floor(NSMidY(usable) - size.height / 2),
                    size.width, size.height);
}

#pragma mark - Cover art

const NSUInteger GWCoverArtHeadLength = 4 * 1024 * 1024;

static uint32_t BigEndian(const unsigned char *b, NSUInteger n)
{
  uint32_t v = 0;
  for (NSUInteger i = 0; i < n; i++) {
    v = (v << 8) | b[i];
  }
  return v;
}

static uint32_t SyncSafe(const unsigned char *b)
{
  return ((uint32_t)(b[0] & 0x7f) << 21) | ((uint32_t)(b[1] & 0x7f) << 14) |
         ((uint32_t)(b[2] & 0x7f) << 7) | (uint32_t)(b[3] & 0x7f);
}

/* The end of a text in a frame: one zero byte, or two aligned ones for
 * the UTF-16 encodings 1 and 2.  Answers the offset after it. */
static NSUInteger SkipText(const unsigned char *b, NSUInteger at, NSUInteger end, int encoding)
{
  if (encoding == 1 || encoding == 2) {
    for (; at + 1 < end; at += 2) {
      if (b[at] == 0 && b[at + 1] == 0) {
        return at + 2;
      }
    }
    return end;
  }
  for (; at < end; at++) {
    if (b[at] == 0) {
      return at + 1;
    }
  }
  return end;
}

static NSData *ID3Picture(const unsigned char *b, NSUInteger length)
{
  if (length < 10 || memcmp(b, "ID3", 3) != 0) {
    return nil;
  }
  int version = b[3];
  NSUInteger end = MIN(length, 10 + (NSUInteger)SyncSafe(b + 6));
  NSUInteger at = 10;
  if ((b[5] & 0x40) && version >= 3 && at + 4 <= end) {
    /* An extended header: its size counts itself in 2.4 only. */
    at += version == 4 ? SyncSafe(b + at) : BigEndian(b + at, 4) + 4;
  }
  NSData *first = nil;
  BOOL small = version == 2;
  NSUInteger headerLength = small ? 6 : 10;
  while (at + headerLength <= end && b[at] != 0) {
    NSUInteger size = small          ? BigEndian(b + at + 3, 3)
                      : version == 4 ? SyncSafe(b + at + 4)
                                     : BigEndian(b + at + 4, 4);
    NSUInteger body = at + headerLength;
    if (size == 0 || body + size > end) {
      break;
    }
    BOOL picture = small ? memcmp(b + at, "PIC", 3) == 0 : memcmp(b + at, "APIC", 4) == 0;
    if (picture && size > 2) {
      NSUInteger frameEnd = body + size;
      int encoding = b[body];
      NSUInteger p = body + 1;
      /* 2.2 names the format in three letters, later versions a MIME
       * type ending in a zero byte. */
      p = small ? p + 3 : SkipText(b, p, frameEnd, 0);
      if (p < frameEnd) {
        int type = b[p];
        p = SkipText(b, p + 1, frameEnd, encoding);
        if (p < frameEnd) {
          NSData *data = [NSData dataWithBytes:b + p length:frameEnd - p];
          if (type == 3) {
            return data;
          }
          if (first == nil) {
            first = data;
          }
        }
      }
    }
    at = body + size;
  }
  return first;
}

static NSData *FLACPicture(const unsigned char *b, NSUInteger length)
{
  if (length < 8 || memcmp(b, "fLaC", 4) != 0) {
    return nil;
  }
  NSUInteger at = 4;
  NSData *first = nil;
  while (at + 4 <= length) {
    BOOL last = (b[at] & 0x80) != 0;
    int type = b[at] & 0x7f;
    NSUInteger size = BigEndian(b + at + 1, 3);
    NSUInteger body = at + 4;
    if (body + size > length) {
      break;
    }
    if (type == 6 && size >= 32) {
      NSUInteger p = body;
      NSUInteger end = body + size;
      uint32_t pictureType = BigEndian(b + p, 4);
      p += 4;
      p += 4 + BigEndian(b + p, 4); /* MIME type */
      if (p + 4 <= end) {
        p += 4 + BigEndian(b + p, 4); /* description */
      }
      p += 16; /* width, height, depth, colours */
      if (p + 4 <= end) {
        NSUInteger dataLength = BigEndian(b + p, 4);
        p += 4;
        if (p + dataLength <= end && dataLength > 0) {
          NSData *data = [NSData dataWithBytes:b + p length:dataLength];
          if (pictureType == 3) {
            return data;
          }
          if (first == nil) {
            first = data;
          }
        }
      }
    }
    if (last) {
      break;
    }
    at = body + size;
  }
  return first;
}

NSData *GWEmbeddedCoverArt(NSData *head)
{
  const unsigned char *b = [head bytes];
  NSUInteger length = [head length];
  return ID3Picture(b, length) ?: FLACPicture(b, length);
}
