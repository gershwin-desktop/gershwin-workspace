/* SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 *
 * The watcher of the kernel backends (inotify, kqueue): a path the kernel
 * reports on through a watch descriptor.
 */

#ifndef FSWATCHER_DESCRIPTOR_H
#define FSWATCHER_DESCRIPTOR_H

#import "fswatcher.h"

@interface Watcher ()
{
  NSString *watchedPath;
  int watchDescriptor;
  BOOL isdir;
  int listeners;
  FSWatcher *fswatcher;
  /* A folder's entry names as of the last event.  kqueue only says that a
   * folder changed and inotify can drop events, so the change is found by
   * comparing listings.  Main thread only. */
  NSMutableSet *contents;
}

- (id)initWithWatchedPath:(NSString *)path
          watchDescriptor:(int)wdesc
                fswatcher:(id)fsw;

- (int)watchDescriptor;

- (BOOL)isDirWatcher;

- (void)noteEntryAdded:(NSString *)name;

- (void)noteEntryRemoved:(NSString *)name;

/* Reads the folder again and returns the entries that appeared and vanished
 * since the previous listing.  Returns NO when the folder cannot be read. */
- (BOOL)getCreatedFiles:(NSArray **)created
           deletedFiles:(NSArray **)deleted;

@end

#endif
