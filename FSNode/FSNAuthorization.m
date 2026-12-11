/*
 * FSNAuthorization.m
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "FSNAuthorization.h"

#ifdef _WIN32

/* Windows has neither sudo nor Unix permission bits: what the file manager
 * reports is all there is, and nobody is asked for a password. */

BOOL FSNUserCanChangeDirectory(NSString *dir)
{
  return [dir length] > 0 && [[NSFileManager defaultManager] isWritableFileAtPath:dir];
}

BOOL FSNUserCanRemoveItem(NSString *path)
{
  return FSNUserCanChangeDirectory([path stringByDeletingLastPathComponent]);
}

BOOL FSNUserCanRemoveTree(NSString *path, NSUInteger limit)
{
  return FSNUserCanRemoveItem(path);
}

BOOL FSNAdministratorCanChangePath(NSString *path)
{
  return NO;
}

#else

/* sys/types.h comes first on the BSDs. */
/* clang-format off */
#include <sys/types.h>
#include <sys/stat.h>
#include <sys/statvfs.h>
#include <fts.h>
#include <unistd.h>
/* clang-format on */

BOOL FSNUserCanChangeDirectory(NSString *dir)
{
  if ([dir length] == 0) {
    return NO;
  }
  return access([dir fileSystemRepresentation], W_OK | X_OK) == 0;
}

BOOL FSNUserCanRemoveItem(NSString *path)
{
  NSString *dir = [path stringByDeletingLastPathComponent];
  struct stat dirInfo;
  struct stat itemInfo;
  uid_t uid = getuid();

  if (FSNUserCanChangeDirectory(dir) == NO) {
    return NO;
  }
  if (stat([dir fileSystemRepresentation], &dirInfo) != 0 || (dirInfo.st_mode & S_ISVTX) == 0 ||
      uid == 0 || dirInfo.st_uid == uid) {
    return YES;
  }
  /* A sticky folder lets everyone add items but only their owners take
   * them away. An item that is gone already is no permission matter. */
  if (lstat([path fileSystemRepresentation], &itemInfo) != 0) {
    return YES;
  }
  return itemInfo.st_uid == uid;
}

BOOL FSNUserCanRemoveTree(NSString *path, NSUInteger limit)
{
  char *roots[2];
  FTS *fts;
  FTSENT *entry;
  NSUInteger seen = 0;
  BOOL allowed = YES;

  if (FSNUserCanRemoveItem(path) == NO) {
    return NO;
  }
  roots[0] = (char *)[path fileSystemRepresentation];
  roots[1] = NULL;
  /* Physical: what a link points to is not removed with the link. */
  fts = fts_open(roots, FTS_PHYSICAL | FTS_NOCHDIR | FTS_NOSTAT, NULL);
  if (fts == NULL) {
    return YES;
  }
  while (allowed && seen < limit && (entry = fts_read(fts)) != NULL) {
    seen++;
    if (entry->fts_info == FTS_DNR) {
      allowed = NO;
    }
    else if (entry->fts_info == FTS_D) {
      /* Its entries are listed, then removed from it. */
      allowed = access(entry->fts_path, R_OK | W_OK | X_OK) == 0;
    }
  }
  fts_close(fts);
  return allowed;
}

/* Whether sudo is on the PATH: without it there is nobody to ask. */
static BOOL sudoIsAvailable(void)
{
  static int available = -1;

  if (available == -1) {
    NSString *pathValue = [[[NSProcessInfo processInfo] environment] objectForKey:@"PATH"];
    NSFileManager *manager = [NSFileManager defaultManager];
    NSEnumerator *dirs = [[pathValue componentsSeparatedByString:@":"] objectEnumerator];
    NSString *dir;

    available = 0;
    while ((dir = [dirs nextObject]) != nil) {
      if ([dir length] > 0 &&
          [manager isExecutableFileAtPath:[dir stringByAppendingPathComponent:@"sudo"]]) {
        available = 1;
        break;
      }
    }
  }
  return available == 1;
}

BOOL FSNAdministratorCanChangePath(NSString *path)
{
  struct statvfs volume;

  if (geteuid() == 0 || [path length] == 0 || sudoIsAvailable() == NO) {
    return NO;
  }
  if (statvfs([path fileSystemRepresentation], &volume) != 0) {
    return NO;
  }
  return (volume.f_flag & ST_RDONLY) == 0;
}

#endif

BOOL FSNCanChangeDirectoryWithAuthorization(NSString *dir)
{
  return FSNUserCanChangeDirectory(dir) || FSNAdministratorCanChangePath(dir);
}

BOOL FSNCanRemoveItemWithAuthorization(NSString *path)
{
  return FSNUserCanRemoveItem(path) || FSNAdministratorCanChangePath(path);
}
