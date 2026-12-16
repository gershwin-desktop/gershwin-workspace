/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 *
 * Written from the published descriptions of the icon family and resource
 * fork formats and of the Finder flags.
 */

#import "GWCustomIcon.h"
#import "GWAlias.h"
#import "GWItemInfo.h"

#include <errno.h>
#include <fcntl.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

NSString *const GWCustomIconDidChangeNotification = @"GWCustomIconDidChangeNotification";

enum {
  FinderFlagsOffset = 8,
  FinderFlagInvisible = 0x4000,
  FinderFlagIsAlias = 0x8000,
  FamilyHeader = 8,
  /* Nothing a well hands over is bigger; a larger fork is not read. */
  FamilyMax = 16 * 1024 * 1024
};

static uint32_t Get32(const unsigned char *b)
{
  return ((uint32_t)b[0] << 24) | ((uint32_t)b[1] << 16) | ((uint32_t)b[2] << 8) | b[3];
}

static void Put32(NSMutableData *data, uint32_t value)
{
  unsigned char b[4] = { (unsigned char)(value >> 24), (unsigned char)(value >> 16),
                         (unsigned char)(value >> 8), (unsigned char)value };
  [data appendBytes:b length:4];
}

/* The element types that hold a PNG image, by side. */
static const char *TypeForSide(NSUInteger side)
{
  switch (side) {
    case 128:
      return "ic07";
    case 256:
      return "ic08";
    case 512:
      return "ic09";
    case 1024:
      return "ic10";
    default:
      return NULL;
  }
}

NSData *GWIconFamilyWithPNGs(NSDictionary *pngBySide)
{
  NSMutableData *body = [NSMutableData data];
  NSArray *sides = [[pngBySide allKeys] sortedArrayUsingSelector:@selector(compare:)];
  for (NSNumber *side in sides) {
    const char *type = TypeForSide([side unsignedIntegerValue]);
    NSData *png = [pngBySide objectForKey:side];
    if (type == NULL || ![png isKindOfClass:[NSData class]] || [png length] == 0) {
      continue;
    }
    [body appendBytes:type length:4];
    Put32(body, (uint32_t)(8 + [png length]));
    [body appendData:png];
  }
  if ([body length] == 0) {
    return nil;
  }
  NSMutableData *family = [NSMutableData dataWithBytes:"icns" length:4];
  Put32(family, (uint32_t)(FamilyHeader + [body length]));
  [family appendData:body];
  return family;
}

NSData *GWLargestPNGInIconFamily(NSData *family)
{
  static const unsigned char signature[8] = { 0x89, 'P', 'N', 'G', '\r', '\n', 0x1A, '\n' };
  const unsigned char *b = [family bytes];
  NSUInteger length = [family length];
  if (length < FamilyHeader || memcmp(b, "icns", 4) != 0) {
    return nil;
  }
  NSUInteger end = MIN(length, (NSUInteger)Get32(b + 4));
  NSData *best = nil;
  NSUInteger at = FamilyHeader;
  while (at + 8 <= end) {
    NSUInteger size = Get32(b + at + 4);
    if (size < 8 || at + size > end) {
      break;
    }
    /* Any element whose bytes are a PNG counts, whatever its type says;
     * the largest file is the largest picture. */
    if (size - 8 > sizeof(signature) && memcmp(b + at + 8, signature, sizeof(signature)) == 0 &&
        (best == nil || size - 8 > [best length])) {
      best = [family subdataWithRange:NSMakeRange(at + 8, size - 8)];
    }
    at += size;
  }
  return best;
}

static NSData *FinderInfoOrEmpty(NSString *path)
{
  NSData *info = GWReadFinderInfo(path);
  return info ?: [NSMutableData dataWithLength:32];
}

static unsigned FlagsOf(NSData *info)
{
  const unsigned char *b = [info bytes];
  return ([info length] >= 32) ? (((unsigned)b[FinderFlagsOffset] << 8) | b[FinderFlagsOffset + 1])
                               : 0;
}

static NSData *WithFlags(NSData *info, unsigned flags)
{
  NSMutableData *copy = [info mutableCopy];
  unsigned char *b = [copy mutableBytes];
  b[FinderFlagsOffset] = (unsigned char)(flags >> 8);
  b[FinderFlagsOffset + 1] = (unsigned char)flags;
  return copy;
}

static BOOL IsFolder(NSString *path)
{
  struct stat st;
  return lstat([path fileSystemRepresentation], &st) == 0 && S_ISDIR(st.st_mode);
}

@implementation GWCustomIcon

+ (NSString *)iconFileOfPath:(NSString *)path
{
  if (IsFolder(path)) {
    return [path stringByAppendingPathComponent:@"Icon\r"];
  }
  return path;
}

+ (NSData *)iconFamilyAtPath:(NSString *)path
{
  if ((FlagsOf(GWReadFinderInfo(path)) & GWFinderFlagHasCustomIcon) == 0) {
    return nil;
  }
  NSString *file = [self iconFileOfPath:path];
  NSData *fork = [GWAlias resourceForkAtPath:file];
  if ([fork length] > FamilyMax) {
    return nil;
  }
  return [GWAlias resourceOfType:"icns" resourceID:GWCustomIconResourceID inResourceFork:fork];
}

+ (BOOL)setIconFamily:(NSData *)family atPath:(NSString *)path error:(NSString **)error
{
  BOOL folder = IsFolder(path);
  NSData *info = FinderInfoOrEmpty(path);
  /* An alias file's fork is its record; a second resource there is not
   * worth an alias that no longer resolves elsewhere. */
  if (!folder && (FlagsOf(info) & FinderFlagIsAlias) != 0) {
    if (error != NULL) {
      *error = @"An alias cannot have a custom icon.";
    }
    return NO;
  }
  NSString *file = [self iconFileOfPath:path];
  NSError *failure = nil;
  if (family == nil) {
    if (folder) {
      if (unlink([file fileSystemRepresentation]) != 0 && errno != ENOENT) {
        if (error != NULL) {
          *error = [NSString stringWithUTF8String:strerror(errno)];
        }
        return NO;
      }
      unlink([[[file stringByDeletingLastPathComponent] stringByAppendingPathComponent:@"._Icon\r"]
          fileSystemRepresentation]);
    }
    else if ([GWAlias resourceForkAtPath:file] != nil &&
             ![GWAlias storeFinderInfo:WithFlags(info, FlagsOf(info) & ~GWFinderFlagHasCustomIcon)
                          resourceFork:nil
                                atPath:file
                            useSidecar:NO
                                 error:&failure]) {
      if (error != NULL) {
        *error = [failure localizedDescription];
      }
      return NO;
    }
  }
  else {
    NSData *fork = [GWAlias resourceForkWithType:"icns"
                                      resourceID:GWCustomIconResourceID
                                            data:family];
    NSData *fileInfo = info;
    if (folder) {
      int fd = open([file fileSystemRepresentation], O_WRONLY | O_CREAT | O_NOFOLLOW, 0644);
      if (fd < 0) {
        if (error != NULL) {
          *error = [NSString stringWithUTF8String:strerror(errno)];
        }
        return NO;
      }
      close(fd);
      /* The icon file itself is never shown (S-CORE-008). */
      fileInfo = WithFlags([NSMutableData dataWithLength:32], FinderFlagInvisible);
    }
    else {
      fileInfo = WithFlags(info, FlagsOf(info) | GWFinderFlagHasCustomIcon);
    }
    if (![GWAlias storeFinderInfo:fileInfo
                     resourceFork:fork
                           atPath:file
                       useSidecar:NO
                            error:&failure]) {
      if (error != NULL) {
        *error = [failure localizedDescription];
      }
      return NO;
    }
    if (!folder) {
      return YES;
    }
  }
  /* The flag of the item itself, through the one writer. */
  return [GWItemInfo setFinderFlag:GWFinderFlagHasCustomIcon
                                on:family != nil
                            ofPath:path
                             error:error];
}

@end
