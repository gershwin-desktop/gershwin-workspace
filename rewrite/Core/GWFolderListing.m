/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWFolderListing.h"
#import "GWHiddenPolicy.h"
#import "GWItem.h"
#import "GWItemPrivate.h"

#include <dirent.h>
#include <fcntl.h>
#include <stdlib.h>
#include <string.h>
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

/* The inode numbers a listing named, to tell one named twice; a plain
 * table, as an object per entry was a tenth of the listing. */
typedef struct {
  unsigned long long *slots;
  size_t capacity; /* a power of two */
  size_t count;
  BOOL zero; /* 0 marks a free slot, so the number 0 is kept apart */
} InodeSet;

static BOOL InodeSetInsert(InodeSet *set, unsigned long long inode);

static void InodeSetGrow(InodeSet *set)
{
  InodeSet bigger = { NULL, set->capacity == 0 ? 1024 : set->capacity * 2, 0, set->zero };
  bigger.slots = calloc(bigger.capacity, sizeof(unsigned long long));
  for (size_t i = 0; i < set->capacity; i++) {
    if (set->slots[i] != 0) {
      InodeSetInsert(&bigger, set->slots[i]);
    }
  }
  free(set->slots);
  *set = bigger;
}

/* NO when the number was there already. */
static BOOL InodeSetInsert(InodeSet *set, unsigned long long inode)
{
  if (inode == 0) {
    BOOL fresh = !set->zero;
    set->zero = YES;
    return fresh;
  }
  if (set->count * 2 >= set->capacity) {
    InodeSetGrow(set);
  }
  size_t mask = set->capacity - 1;
  size_t at = (size_t)((inode * 0x9E3779B97F4A7C15ULL) >> 20) & mask;
  while (set->slots[at] != 0) {
    if (set->slots[at] == inode) {
      return NO;
    }
    at = (at + 1) & mask;
  }
  set->slots[at] = inode;
  set->count++;
  return YES;
}

@implementation GWFolderListing

/* One pass, and per entry one name and one small item: no path, no
 * identity object, no system call where the file system names the entry's
 * type (S-CORE-130).  The names never listed are told from the bytes. */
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
  GWItemFolder *shared = [[GWItemFolder alloc] initWithPath:path device:device];
  NSMutableArray *items = [NSMutableArray array];
  /* The entries that have a "._" sidecar, by name. */
  NSMutableSet *sidecars = nil;
  InodeSet named = { NULL, 0, 0, NO };
  struct dirent *entry;
  while ((entry = readdir(directory)) != NULL) {
    const char *raw = entry->d_name;
    if (raw[0] == '.') {
      if (raw[1] == '\0' || (raw[1] == '.' && raw[2] == '\0')) {
        continue;
      }
      if (raw[1] == '_' && raw[2] != '\0') {
        NSString *owner = [[NSString alloc] initWithBytes:raw + 2
                                                   length:strlen(raw + 2)
                                                 encoding:NSUTF8StringEncoding];
        if (owner != nil) {
          sidecars = sidecars ?: [NSMutableSet set];
          [sidecars addObject:owner];
        }
      }
      else if (strcmp(raw, ".finf") == 0) {
        shared.hasClassicHelpers = YES;
      }
    }
    if (GWIsAlwaysHiddenRawName(raw)) {
      continue;
    }
    NSString *name = [[NSString alloc] initWithBytes:raw
                                              length:strlen(raw)
                                            encoding:NSUTF8StringEncoding];
    if (name == nil) {
      continue;
    }
    BOOL known;
    GWItemKind kind = KindOfDirent(entry, &known);
    unsigned long long inode = (unsigned long long)entry->d_ino;
    /* A FUSE program such as sshfs lists every entry under one made-up
     * number (all bits set, or 0); the entry itself still has its own, as
     * the item made from its path does.  One named twice is no identity
     * either. */
    BOOL madeUp = inode == 0 || inode == 0xffffffffULL || inode == (unsigned long long)(ino_t)-1;
    madeUp = !InodeSetInsert(&named, inode) || madeUp;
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
          InodeSetInsert(&named, inode);
        }
      }
    }
    [items addObject:[[GWItem alloc] initInFolder:shared
                                             name:name
                                             kind:kind
                                            inode:inode
                                          dotName:raw[0] == '.']];
  }
  closedir(directory);
  free(named.slots);
  if (sidecars != nil) {
    for (GWItem *item in items) {
      if ([sidecars containsObject:item.name]) {
        [item noteSidecarListed];
      }
    }
  }
  return items;
}

@end
