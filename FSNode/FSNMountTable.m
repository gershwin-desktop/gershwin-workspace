/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "FSNMountTable.h"

NSString *FSNCurrentMountTable(void)
{
  return [NSString stringWithContentsOfFile:@"/proc/mounts"
                                   encoding:NSUTF8StringEncoding
                                      error:NULL];
}

/* The table writes a space, tab, newline or backslash in a path as a
 * backslash and three octal digits. */
static NSString *unescapedMountField(NSString *field)
{
  NSMutableString *out;
  NSUInteger i, len = [field length];

  if ([field rangeOfString:@"\\"].location == NSNotFound) {
    return field;
  }
  out = [NSMutableString stringWithCapacity:len];
  for (i = 0; i < len; i++) {
    unichar c = [field characterAtIndex:i];

    if (c == '\\' && i + 3 < len) {
      unichar a = [field characterAtIndex:i + 1];
      unichar b = [field characterAtIndex:i + 2];
      unichar d = [field characterAtIndex:i + 3];

      if (a >= '0' && a <= '7' && b >= '0' && b <= '7' && d >= '0' && d <= '7') {
        unichar value = (unichar)((a - '0') * 64 + (b - '0') * 8 + (d - '0'));

        [out appendString:[NSString stringWithCharacters:&value length:1]];
        i += 3;
        continue;
      }
    }
    [out appendString:[NSString stringWithCharacters:&c length:1]];
  }
  return out;
}

NSString *FSNFUSESubtypeOfMountPoint(NSString *mountPoint, NSString *mounts)
{
  NSString *line;

  if (mountPoint == nil || mounts == nil) {
    return nil;
  }
  for (line in [mounts componentsSeparatedByString:@"\n"]) {
    NSArray *fields = [line componentsSeparatedByString:@" "];
    NSString *type;

    if ([fields count] < 3 ||
        [unescapedMountField([fields objectAtIndex:1]) isEqual:mountPoint] == NO) {
      continue;
    }
    type = [fields objectAtIndex:2];
    if ([type isEqual:@"fuse"] || [type isEqual:@"fuseblk"]) {
      return @"";
    }
    if ([type hasPrefix:@"fuse."]) {
      return [type substringFromIndex:5];
    }
    return nil;
  }
  return nil;
}

BOOL FSNIsDiskImageFUSESubtype(NSString *subtype)
{
  static NSSet *diskImagePrograms = nil;

  if (diskImagePrograms == nil) {
    diskImagePrograms = [[NSSet alloc]
        initWithObjects:@"fuseiso", @"darling-dmg", @"apfs-fuse", @"squashfuse", nil];
  }
  return subtype != nil && [diskImagePrograms containsObject:subtype];
}

BOOL FSNIsNetworkFUSEMount(NSString *mountPoint, NSString *mounts)
{
  NSString *subtype = FSNFUSESubtypeOfMountPoint(mountPoint, mounts);

  return [subtype length] > 0 && FSNIsDiskImageFUSESubtype(subtype) == NO;
}
