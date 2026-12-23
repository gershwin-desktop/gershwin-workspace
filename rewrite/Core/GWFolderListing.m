/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWFolderListing.h"
#import "GWHiddenPolicy.h"
#import "GWItem.h"

#include <dirent.h>
#include <fcntl.h>
#include <sys/stat.h>

static GWItemKind KindOfDirent(const struct dirent *entry, BOOL *known)
{
  *known = YES;
#if defined(DT_DIR)
  switch (entry->d_type) {
    case DT_DIR:
      return GWItemKindFolder;
    case DT_REG:
      return GWItemKindFile;
    case DT_LNK:
      return GWItemKindSymbolicLink;
    case DT_UNKNOWN:
      break;
    default:
      return GWItemKindOther;
  }
#endif
  *known = NO;
  return GWItemKindOther;
}

@implementation GWFolderListing

+ (NSArray *)itemsInFolder:(NSString *)path
{
  const char *folder = [path fileSystemRepresentation];
  DIR *directory = opendir(folder);
  if (directory == NULL) {
    return nil;
  }
  struct stat folderStat;
  unsigned long long device =
      fstat(dirfd(directory), &folderStat) == 0 ? (unsigned long long)folderStat.st_dev : 0;
  NSMutableArray *items = [NSMutableArray array];
  /* Inode numbers the listing named; one named twice is no identity. */
  NSMutableSet *named = [NSMutableSet set];
  struct dirent *entry;
  while ((entry = readdir(directory)) != NULL) {
    const char *raw = entry->d_name;
    if (strcmp(raw, ".") == 0 || strcmp(raw, "..") == 0) {
      continue;
    }
    NSString *name = [[NSString alloc] initWithBytes:raw
                                              length:strlen(raw)
                                            encoding:NSUTF8StringEncoding];
    if (name == nil || [GWHiddenPolicy isAlwaysHiddenName:name]) {
      continue;
    }
    BOOL known;
    GWItemKind kind = KindOfDirent(entry, &known);
    unsigned long long inode = (unsigned long long)entry->d_ino;
    /* A FUSE program such as sshfs lists every entry under one made-up
     * number (all bits set, or 0); the entry itself still has its own, as
     * the item made from its path does. */
    BOOL madeUp = inode == 0 || inode == 0xffffffffULL || inode == (unsigned long long)(ino_t)-1 ||
                  [named containsObject:@(inode)];
    if (!known || madeUp) {
      /* A file system that does not say what an entry is. */
      struct stat st;
      if (fstatat(dirfd(directory), raw, &st, AT_SYMLINK_NOFOLLOW) == 0) {
        kind = S_ISDIR(st.st_mode)   ? GWItemKindFolder
               : S_ISREG(st.st_mode) ? GWItemKindFile
               : S_ISLNK(st.st_mode) ? GWItemKindSymbolicLink
                                     : GWItemKindOther;
        if (madeUp) {
          inode = (unsigned long long)st.st_ino;
        }
      }
    }
    [named addObject:@(inode)];
    GWItemIdentity *identity = [GWItemIdentity identityWithDevice:device inode:inode];
    [items addObject:[[GWItem alloc] initWithFolder:path name:name kind:kind identity:identity]];
  }
  closedir(directory);
  return items;
}

+ (NSSet *)hiddenNamesInFolder:(NSString *)path
{
  NSString *text =
      [NSString stringWithContentsOfFile:[path stringByAppendingPathComponent:@".hidden"]
                                encoding:NSUTF8StringEncoding
                                   error:NULL];
  NSMutableSet *names = [NSMutableSet set];
  for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
    NSString *name =
        [line stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if ([name length] > 0) {
      [names addObject:name];
    }
  }
  return names;
}

@end
