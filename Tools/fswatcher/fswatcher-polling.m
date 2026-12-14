/* fswatcher.m
 *  
 * Copyright (C) 2004-2018 Free Software Foundation, Inc.
 *
 * Author: Enrico Sersale <enrico@imago.ro>
 * Date: February 2004
 *
 * This file is part of the GNUstep Workspace application
 *
 * This program is free software; you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation; either version 2 of the License, or
 * (at your option) any later version.
 * 
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 * 
 * You should have received a copy of the GNU General Public License
 * along with this program; if not, write to the Free Software
 * Foundation, Inc., 31 Milk Street #960789 Boston, MA 02196 USA.
 */

#import "fswatcher.h"
#include "config.h"

/* Without inotify or kqueue, each watched path is looked at once a second
 * and its modification date and, for a folder, its names are compared. */

@interface FSWatcher ()

- (void)watcherTimeOut:(NSTimer *)sender;

/* Sends an event about a watched path itself, to the global watchers too
 * when the path is one they look at. */
- (void)deliverPathEvent:(NSString *)event forPath:(NSString *)path;

@end


@interface Watcher ()
{
  NSString *watchedPath;
  BOOL isdir;
  NSArray *pathContents;
  int listeners;
  NSDate *date;
  BOOL isOld;
  NSFileManager *fm;
  FSWatcher *fswatcher;
  NSTimer *timer;
}

- (id)initWithWatchedPath:(NSString *)path
                fswatcher:(id)fsw;

- (void)watchFile;

- (BOOL)isOld;

- (NSTimer *)timer;

@end


@implementation	FSWatcher

- (void)dealloc
{
  [self stopServingClients];
  [super dealloc];
}

- (id)init
{
  self = [super init];

  if (self && [self startServingClients] == NO)
    {
      DESTROY (self);
    }
  return self;
}

- (Watcher *)startWatchingPath:(NSString *)path
{
  Watcher *watcher;

  if ([fm fileExistsAtPath: path] == NO)
    {
      return nil;
    }
  watcher = [[Watcher alloc] initWithWatchedPath: path fswatcher: self];
  NSMapInsert (watchers, path, watcher);
  return AUTORELEASE (watcher);
}

- (Watcher *)watcherForPath:(NSString *)path
{
  return (Watcher *)NSMapGet(watchers, path);
}

- (void)watcherTimeOut:(NSTimer *)sender
{
  Watcher *watcher = (Watcher *)[sender userInfo];

  if ([watcher isOld]) {
    [self removeWatcher: watcher];
  } else {
    [watcher watchFile];
  }
}

- (void)removeWatcher:(Watcher *)watcher
{
  NSString *path = [watcher watchedPath];
  NSTimer *timer = [watcher timer];

  if (timer && [timer isValid]) {
    [timer invalidate];
  }

  RETAIN (path);
  NSMapRemove(watchers, path);
  RELEASE (path);
}

- (void)deliverPathEvent:(NSString *)event forPath:(NSString *)path
{
  NSDictionary *info = [NSDictionary dictionaryWithObjectsAndKeys:
                                       path, @"path",
                                       event, @"event",
                                       nil];

  [self notifyClients: info];
  if ([self isGlobalValidPath: path]) {
    [self notifyGlobalWatchingClients: info];
  }
}

@end


@implementation Watcher

- (void)dealloc
{
  if (timer && [timer isValid])
    [timer invalidate];

  RELEASE (watchedPath);
  RELEASE (pathContents);
  RELEASE (date);
  [super dealloc];
}

- (id)initWithWatchedPath:(NSString *)path
                fswatcher:(id)fsw
{
  self = [super init];

  if (self)
    {
      NSDictionary *attributes;

      ASSIGN (watchedPath, path);
      fm = [NSFileManager defaultManager];
      attributes = [fm fileAttributesAtPath: path traverseLink: YES];
      ASSIGN (date, [attributes fileModificationDate]);

      isdir = ([attributes fileType] == NSFileTypeDirectory);
      if (isdir) {
        ASSIGN (pathContents, ([fm directoryContentsAtPath: watchedPath]));
      }

      fswatcher = fsw;
      listeners = 1;
      isOld = NO;

      timer = [NSTimer scheduledTimerWithTimeInterval: 1.0
                                               target: fswatcher
                                             selector: @selector(watcherTimeOut:)
                                             userInfo: self
                                              repeats: YES];
    }

  return self;
}

/* The names in a that are not in b. */
static NSArray *namesMissing(NSArray *a, NSArray *b)
{
  NSMutableSet *missing = [NSMutableSet setWithArray: a];

  [missing minusSet: [NSSet setWithArray: b]];
  return [missing allObjects];
}

- (void)watchFile
{
  CREATE_AUTORELEASE_POOL(pool);
  NSDictionary *attributes;
  NSDate *moddate;

  if (isOld)
    {
      RELEASE (pool);
      return;
    }

  attributes = [fm fileAttributesAtPath: watchedPath traverseLink: YES];

  if (attributes == nil) {
    [fswatcher deliverPathEvent: GWWatchedPathDeleted forPath: watchedPath];
    isOld = YES;
    RELEASE (pool);
    return;
  }

  moddate = [attributes fileModificationDate];

  if ([date isEqualToDate: moddate] == NO) {
    ASSIGN (date, moddate);

    if (isdir) {
      NSArray *newconts = [fm directoryContentsAtPath: watchedPath];
      NSArray *deleted;
      NSArray *created;

      /* if there is an error in fileAttributesAtPath */
      /* or watchedPath doesn't exist anymore         */
      if (newconts == nil) {
        [fswatcher deliverPathEvent: GWWatchedPathDeleted forPath: watchedPath];
        isOld = YES;
        RELEASE (pool);
        return;
      }

      deleted = namesMissing(pathContents, newconts);
      created = namesMissing(newconts, pathContents);
      ASSIGN (pathContents, newconts);

      [fswatcher deliverFiles: deleted
                  inDirectory: watchedPath
                        event: GWFileDeletedInWatchedDirectory
                  globalEvent: GWWatchedPathDeleted];
      [fswatcher deliverFiles: created
                  inDirectory: watchedPath
                        event: GWFileCreatedInWatchedDirectory
                  globalEvent: GWFileCreatedInWatchedDirectory];

      if ([deleted count] == 0 && [created count] == 0) {
        [fswatcher deliverPathEvent: GWWatchedFileModified forPath: watchedPath];
      }
    } else {
      [fswatcher deliverPathEvent: GWWatchedFileModified forPath: watchedPath];
    }
  }

  RELEASE (pool);
}

- (void)addListener
{
  listeners++;
}

/* A watcher whose path went away is dropped at its next tick, whoever
 * still listens. */
- (void)removeListener
{
  if (isOld) {
    return;
  }
  listeners--;
  if (listeners <= 0) {
    isOld = YES;
  }
}

- (NSString *)watchedPath
{
  return watchedPath;
}

- (BOOL)isOld
{
  return isOld;
}

- (NSTimer *)timer
{
  return timer;
}

@end
