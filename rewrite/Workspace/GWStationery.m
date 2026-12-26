/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "GWStationery.h"
#import <GWCore/GWCore.h>
#include <sys/stat.h>
#include <unistd.h>

BOOL GWStationeryIsPad(NSString *path)
{
  BOOL folder = NO;
  if (![[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&folder] || folder) {
    return NO;
  }
  return (GWFinderFlagsOf(GWReadFinderInfo(path)) & GWFinderFlagStationery) != 0;
}

static BOOL PathExists(NSString *path)
{
  struct stat st;
  return lstat([path fileSystemRepresentation], &st) == 0;
}

/* The folder the copy goes to: the pad's own when it can be written to,
 * else one of the user's temporary files. */
static NSString *FolderForCopy(NSString *path)
{
  NSString *folder = [path stringByDeletingLastPathComponent];
  if (access([folder fileSystemRepresentation], W_OK | X_OK) == 0) {
    return folder;
  }
  NSString *fallback = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"Stationery-%d", (int)getuid()]];
  [[NSFileManager defaultManager] createDirectoryAtPath:fallback
                            withIntermediateDirectories:YES
                                             attributes:@{
                                               NSFilePosixPermissions : @(0700)
                                             }
                                                  error:NULL];
  return fallback;
}

NSString *GWStationeryOpenTarget(NSString *path)
{
  if (!GWStationeryIsPad(path)) {
    return path;
  }
  NSString *folder = FolderForCopy(path);
  NSString *name = GWCopyName([path lastPathComponent], ^BOOL(NSString *candidate) {
    return PathExists([folder stringByAppendingPathComponent:candidate]);
  });
  NSString *copy = [folder stringByAppendingPathComponent:name];
  NSError *error = nil;
  /* Fails when the name was taken meanwhile; the pad is never touched. */
  if (![[NSFileManager defaultManager] copyItemAtPath:path toPath:copy error:&error]) {
    NSLog(@"Workspace: the stationery pad %@ cannot be copied: %@", path, error);
    return nil;
  }
  if (!GWCarryClassicHelpers(path, copy, NO)) {
    NSLog(@"Workspace: the helper files of the stationery pad %@ cannot be copied", path);
  }
  /* Type, creator and label are in the Finder information, which may live
   * in the pad's sidecar instead of an attribute, so it is written
   * explicitly, without the stationery flag. */
  NSData *info = GWReadFinderInfo(path);
  GWWriteFinderInfo(copy, GWFinderInfoWithFlags(info, 0, GWFinderFlagStationery));
  NSString *comment = [GWItemInfo infoForPath:path].comment;
  if ([comment length] > 0) {
    NSString *reason = nil;
    [GWItemInfo setComment:comment ofPath:copy error:&reason];
  }
  return copy;
}
