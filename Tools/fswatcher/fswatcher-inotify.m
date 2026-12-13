/* fswatcher-inotify.m
 *  
 * Copyright (C) 2007-2015 Free Software Foundation, Inc.
 *
 * Author: Enrico Sersale <enrico@fibernet.ro>
 * Date: January 2007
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
#include <sys/types.h>
#include <sys/inotify.h>
#include <unistd.h>
#include <stdint.h>

/* IN_ATTRIB is watched because a Finder label, a tag or a comment lives in an
   extended attribute: writing one changes neither the content nor the
   modification date, so without it nobody (viewers, the indexer) would hear
   of it. It is reported like a modification. */
#define GW_INOTIFY_DIRMASK (IN_CREATE | IN_DELETE | IN_DELETE_SELF \
                | IN_MOVED_FROM | IN_MOVED_TO | IN_MOVE_SELF | IN_MODIFY \
                | IN_ATTRIB)
#define GW_INOTIFY_FILEMASK (IN_CLOSE_WRITE | IN_MODIFY | IN_ATTRIB \
                | IN_DELETE_SELF | IN_MOVE_SELF)



@interface FSWatcher ()
{
  NSMapTable *watchDescrMap;

  NSFileHandle *inotifyHandle;
  NSMutableData *inotifyPendingData;
  uint32_t filemask;
  uint32_t dirmask;
  NSString *lastMovedPath;
  uint32_t moveCookie;
}

- (Watcher *)watcherWithWatchDescriptor:(int)wd;

- (void)checkLastMovedPath:(id)sender;

- (void)recoverLostEvents;

- (void)sendBatchedFiles:(NSMutableArray *)files
             inDirectory:(NSString *)path
                   event:(NSString *)event;

- (void)inotifyDataReady:(NSNotification *)notif;

@end


@interface Watcher ()
{
  NSString *watchedPath;
  int watchDescriptor;
  BOOL isdir;
  int listeners;
  FSWatcher *fswatcher;
  /* A folder's entry names as its events left them; read again after the
   * kernel dropped events, the difference is what those events said. */
  NSMutableSet *contents;
}

- (id)initWithWatchedPath:(NSString *)path
          watchDescriptor:(int)wdesc
                fswatcher:(id)fsw;

- (int)watchDescriptor;

- (BOOL)isDirWatcher;

- (void)noteEntryAdded:(NSString *)name;

- (void)noteEntryRemoved:(NSString *)name;

/* Reads the folder again: NO when it cannot be read. */
- (BOOL)getCreatedFiles:(NSArray **)created
           deletedFiles:(NSArray **)deleted;

@end


@implementation	FSWatcher

- (void)dealloc
{
  [self stopServingClients];
  [nc removeObserver: self
                name: NSFileHandleReadCompletionNotification
              object: inotifyHandle];
  if (watchDescrMap) {
    NSFreeMapTable (watchDescrMap);
  }
  RELEASE (inotifyHandle);
  RELEASE (inotifyPendingData);
  RELEASE (lastMovedPath);
  [super dealloc];
}

- (id)init
{
  int fd;

  self = [super init];
  if (self == nil) {
    return nil;
  }
  if ([self startServingClients] == NO || (fd = inotify_init()) == -1) {
    DESTROY (self);
    return nil;
  }

  inotifyHandle = [[NSFileHandle alloc] initWithFileDescriptor: fd
                                                closeOnDealloc: YES];
  if (inotifyHandle == nil) {
    close(fd);
    DESTROY (self);
    return nil;
  }

  dirmask = GW_INOTIFY_DIRMASK;
  filemask = GW_INOTIFY_FILEMASK;
  inotifyPendingData = [[NSMutableData alloc] initWithCapacity: 4096];
  watchDescrMap = NSCreateMapTable(NSIntMapKeyCallBacks,
                                   NSNonOwnedPointerMapValueCallBacks, 0);

  [nc addObserver: self
         selector: @selector(inotifyDataReady:)
             name: NSFileHandleReadCompletionNotification
           object: inotifyHandle];

  [inotifyHandle readInBackgroundAndNotify];
  return self;
}

- (Watcher *)startWatchingPath:(NSString *)path
{
  Watcher *watcher;
  BOOL isdir;
  int wd;

  if ([fm fileExistsAtPath: path isDirectory: &isdir] == NO) {
    return nil;
  }
  wd = inotify_add_watch([inotifyHandle fileDescriptor], [path UTF8String],
                         (isdir ? dirmask : filemask));
  if (wd == -1) {
    return nil;
  }
  watcher = [[Watcher alloc] initWithWatchedPath: path
                                 watchDescriptor: wd
                                       fswatcher: self];
  NSMapInsert (watchers, path, watcher);
  NSMapInsert (watchDescrMap, (void *)(intptr_t)wd, (void *)watcher);
  return AUTORELEASE (watcher);
}

- (Watcher *)watcherForPath:(NSString *)path
{
  return (Watcher *)NSMapGet(watchers, path);
}

- (Watcher *)watcherWithWatchDescriptor:(int)wd
{
  return (Watcher *)NSMapGet(watchDescrMap, (void *)(intptr_t)wd);
}

- (void)removeWatcher:(Watcher *)watcher
{
  NSString *path = [watcher watchedPath];
  int wd = [watcher watchDescriptor];
  
  if (wd != -1) {      
    inotify_rm_watch([inotifyHandle fileDescriptor], wd);    
    NSMapRemove(watchDescrMap, (void *)(intptr_t)wd);      
  }

  
  RETAIN (path);
  NSMapRemove(watchers, path);  
  RELEASE (path);
}

- (void)checkLastMovedPath:(id)sender
{
  if (lastMovedPath != nil) {  
    NSMutableDictionary *notifdict = [NSMutableDictionary dictionary];
    
    [notifdict setObject: lastMovedPath forKey: @"path"];        
    [notifdict setObject: GWWatchedPathDeleted forKey: @"event"];
    
    [self notifyGlobalWatchingClients: notifdict];   
    
  }
}

static inline uint32_t eventType(uint32_t mask)
{
  uint32_t type = IN_IGNORED;

  if ((mask & IN_CREATE) == IN_CREATE) {
    type = IN_CREATE;
  } else if ((mask & IN_DELETE) == IN_DELETE) {
    type = IN_DELETE;  
  } else if ((mask & IN_DELETE_SELF) == IN_DELETE_SELF) {
    type = IN_DELETE_SELF;
  } else if ((mask & IN_MOVED_FROM) == IN_MOVED_FROM) {
    type = IN_MOVED_FROM;
  } else if ((mask & IN_MOVED_TO) == IN_MOVED_TO) {
    type = IN_MOVED_TO;
  } else if ((mask & IN_MOVE_SELF) == IN_MOVE_SELF) {
    type = IN_MOVE_SELF;
  } else if ((mask & IN_CLOSE_WRITE) == IN_CLOSE_WRITE) {
    type = IN_CLOSE_WRITE;
  } else if ((mask & IN_MODIFY) == IN_MODIFY) {
    type = IN_MODIFY;
  } else if ((mask & IN_ATTRIB) == IN_ATTRIB) {
    type = IN_ATTRIB;
  }
  
  return type;  
}

/* The kernel dropped events when its queue overflowed. What changed in
 * each watched folder is found by reading it again; a watched file may
 * have changed, so it is told so. */
- (void)recoverLostEvents
{
  NSArray *all = NSAllMapTableValues(watchers);
  Watcher *watcher;

  DESTROY (lastMovedPath);
  moveCookie = 0;

  for (watcher in all) {
    NSString *path = [watcher watchedPath];
    NSArray *created = nil;
    NSArray *deleted = nil;

    if ([watcher isDirWatcher] == NO) {
      [self notifyClients: [NSDictionary dictionaryWithObjectsAndKeys:
                                           path, @"path",
                                           GWWatchedFileModified, @"event",
                                           nil]];
    } else if ([watcher getCreatedFiles: &created deletedFiles: &deleted]) {
      [self deliverFiles: deleted
             inDirectory: path
                   event: GWFileDeletedInWatchedDirectory
             globalEvent: GWWatchedPathDeleted];
      [self deliverFiles: created
             inDirectory: path
                   event: GWFileCreatedInWatchedDirectory
             globalEvent: GWFileCreatedInWatchedDirectory];
    } else {
      /* The folder went away with the lost events. */
      [self notifyClients: [NSDictionary dictionaryWithObjectsAndKeys:
                                           path, @"path",
                                           GWWatchedPathDeleted, @"event",
                                           nil]];
      [self removeWatcher: watcher];
    }
  }
}

/* Sends the names gathered by -inotifyDataReady: and empties the list. */
- (void)sendBatchedFiles:(NSMutableArray *)files
             inDirectory:(NSString *)path
                   event:(NSString *)event
{
  if ([files count] == 0) {
    return;
  }
  [self notifyClients: [NSDictionary dictionaryWithObjectsAndKeys:
                                       path, @"path",
                                       event, @"event",
                                       [NSArray arrayWithArray: files], @"files",
                                       nil]];
  [files removeAllObjects];
}

- (void)inotifyDataReady:(NSNotification *)notif
{
  NSDictionary *info = [notif userInfo];
  NSData *data = [info objectForKey: NSFileHandleNotificationDataItem];
  unsigned evsize = sizeof(struct inotify_event);
  /* Names created, or deleted, in one folder one after the other are sent
   * as one notification, so a viewer adds thousands of new files with one
   * layout pass instead of one each.  A run ends at any other event, which
   * keeps every viewer's order of events. */
  NSMutableArray *batchFiles = [NSMutableArray array];
  NSString *batchPath = nil;
  NSString *batchEvent = nil;

  if (data && [data length] > 0) {
    [inotifyPendingData appendData: data];
  }

  const uint8_t *bytes = (const uint8_t *)[inotifyPendingData bytes];
  const uint8_t *limit = bytes + [inotifyPendingData length];

  while ((size_t)(limit - bytes) >= (size_t)evsize) {
    const struct inotify_event *eventp = (const struct inotify_event *)(const void *)bytes;
    size_t recordSize = (size_t)evsize + (size_t)eventp->len;

    if (recordSize < (size_t)evsize) {
      /* Overflow or corrupt input; drop buffer contents to avoid looping forever. */
      [inotifyPendingData setLength: 0];
      break;
    }

    /* NSFileHandle can deliver partial reads; keep incomplete tail for next notification. */
    if ((size_t)(limit - bytes) < recordSize) {
      break;
    }

    uint32_t type = eventType(eventp->mask);

    /* IN_DELETE_SELF/IN_MOVE_SELF describe the watched object itself, so the
     * kernel never appends a trailing name (len stays 0); requiring
     * eventp->len unconditionally silently dropped both events below,
     * which is why the watch was never retired from our own bookkeeping
     * when the kernel retired (or relocated) it. */
    /* A watch on a file (not a folder) reports changes of that file with
     * no name either, so those must pass; for a folder such an event
     * describes the folder itself and is dropped below. */
    if ((eventp->mask & IN_Q_OVERFLOW) == IN_Q_OVERFLOW) {
      [self sendBatchedFiles: batchFiles inDirectory: batchPath event: batchEvent];
      [self recoverLostEvents];

    } else if (type != IN_IGNORED
          && (eventp->len || type == IN_DELETE_SELF || type == IN_MOVE_SELF
              || type == IN_MODIFY || type == IN_CLOSE_WRITE
              || type == IN_ATTRIB)) {
      Watcher *watcher = [self watcherWithWatchDescriptor: eventp->wd];

      if (watcher) {
        CREATE_AUTORELEASE_POOL(arp);
        NSMutableDictionary *notifdict = [NSMutableDictionary dictionary];
        NSString *basepath = [watcher watchedPath];
        NSString *fullpath = basepath;
        /* No trailing name field exists when len == 0; reading eventp->name
         * then would walk off the end of this event into unrelated bytes. */
        NSString *fname = (eventp->len
                              ? [NSString stringWithUTF8String: eventp->name]
                              : @"");
        BOOL dirwatch = [watcher isDirWatcher];
        BOOL notify = (eventp->len || [watcher isDirWatcher] == NO
                        || type == IN_DELETE_SELF || type == IN_MOVE_SELF);
        /* Set when this event means the watched path itself no longer
         * denotes what we are watching, so the watch must be dropped
         * the same way fswatcher-kqueue.m's handleKevent: drops it on
         * NOTE_DELETE/NOTE_RENAME/NOTE_REVOKE. */
        BOOL watchedObjectGone = NO;

        [notifdict setObject: basepath forKey: @"path"];

        if (dirwatch) {
          /* A moved folder is gone from the path its viewers show, as
           * fswatcher-kqueue.m reports NOTE_RENAME; the watch follows the
           * folder, so it is dropped to let the path be watched again. */
          if (type == IN_DELETE_SELF || type == IN_MOVE_SELF) {
            [notifdict setObject: GWWatchedPathDeleted forKey: @"event"];
            watchedObjectGone = YES;

          } else if (type == IN_DELETE || type == IN_MOVED_FROM) {
            [notifdict setObject: [NSArray arrayWithObject: fname] 
                          forKey: @"files"];            
            [notifdict setObject: GWFileDeletedInWatchedDirectory 
                          forKey: @"event"];
            fullpath = [basepath stringByAppendingPathComponent: fname];
            [watcher noteEntryRemoved: fname];
                           
          } else if (type == IN_CREATE || type == IN_MOVED_TO) {
            [notifdict setObject: [NSArray arrayWithObject: fname] 
                          forKey: @"files"];            
            [notifdict setObject: GWFileCreatedInWatchedDirectory 
                          forKey: @"event"];
            fullpath = [basepath stringByAppendingPathComponent: fname];
            [watcher noteEntryAdded: fname];
              
          } else if (type == IN_MODIFY || type == IN_ATTRIB) {
            [notifdict setObject: GWWatchedFileModified forKey: @"event"];
            fullpath = [basepath stringByAppendingPathComponent: fname];
            
            if ([self watcherForPath: fullpath] != nil) { 
              [notifdict setObject: fullpath forKey: @"path"];
            } else {
              fullpath = basepath;
              notify = NO;               
            }
            
          } else {
            notify = NO;
          }
          
        } else {
          if (type == IN_MODIFY || type == IN_CLOSE_WRITE
                || type == IN_ATTRIB) {
            [notifdict setObject: GWWatchedFileModified forKey: @"event"];
          } else if (type == IN_DELETE_SELF) {
            [notifdict setObject: GWWatchedPathDeleted forKey: @"event"];
            watchedObjectGone = YES;
          } else if (type == IN_MOVE_SELF) {
            [notifdict setObject: GWWatchedPathRenamed forKey: @"event"];
            watchedObjectGone = YES;
          } else {
            notify = NO;
          }
        }

        if (notify) {
          NSString *event = [notifdict objectForKey: @"event"];
          BOOL batchable = (dirwatch && eventp->len
                            && (event == GWFileCreatedInWatchedDirectory
                                || event == GWFileDeletedInWatchedDirectory));

          if (batchable == NO || [basepath isEqual: batchPath] == NO
              || event != batchEvent) {
            [self sendBatchedFiles: batchFiles inDirectory: batchPath event: batchEvent];
            ASSIGN (batchPath, basepath);
            batchEvent = event;
          }
          if (batchable) {
            [batchFiles addObject: fname];
          } else {
            [self notifyClients: notifdict];
          }
        }

        if (watchedObjectGone) {
          /* watcher is the sole strong reference held by the `watchers`
           * map; nothing below this point uses the Watcher object itself
           * (only the primitives already captured above), so it is safe
           * to retire it here. */
          [self removeWatcher: watcher];
        }         
                
        notify = (notify && [self isGlobalValidPath: fullpath]);
        
        if (notify) {
          [notifdict removeAllObjects]; 
          
          [notifdict setObject: fullpath forKey: @"path"];
          
          if (type == IN_DELETE || type == IN_DELETE_SELF) {       
            [notifdict setObject: GWWatchedPathDeleted forKey: @"event"];
            
          } else if (type == IN_CREATE) {
            [notifdict setObject: GWFileCreatedInWatchedDirectory 
                          forKey: @"event"];        
                     
          } else if (type == IN_MODIFY || type == IN_ATTRIB
                        || ((dirwatch == NO) && type == IN_CLOSE_WRITE)) {
            [notifdict setObject: GWWatchedFileModified forKey: @"event"];        
                 
          } else if (type == IN_MOVED_FROM || type == IN_MOVE_SELF) {  
            ASSIGN (lastMovedPath, fullpath);
            moveCookie = eventp->cookie;          
            notify = NO;
            
            [NSTimer scheduledTimerWithTimeInterval: 0.1 
                                 target: self 
          										 selector: @selector(checkLastMovedPath:) 
                               userInfo: nil 
                                repeats: NO];
            
          } else if (type == IN_MOVED_TO) {              
            if ((eventp->cookie == moveCookie) && (lastMovedPath != nil)) {
              [notifdict setObject: lastMovedPath forKey: @"oldpath"];
              [notifdict setObject: GWWatchedPathRenamed forKey: @"event"];
            
            } else {
              [notifdict setObject: GWFileCreatedInWatchedDirectory 
                            forKey: @"event"];             
            }
            
            DESTROY (lastMovedPath);
            moveCookie = 0;
          
          } else {
            notify = NO;
          }
          
          if (notify) {
            [self notifyGlobalWatchingClients: notifdict];
          }                   
        } 
        
        RELEASE (arp);
      }    
    }
    
    bytes += recordSize;
  }

  [self sendBatchedFiles: batchFiles inDirectory: batchPath event: batchEvent];
  RELEASE (batchPath);

  /* Remove processed bytes from the pending buffer, keep incomplete tail. */
  {
    NSUInteger processed = (NSUInteger)(bytes - (const uint8_t *)[inotifyPendingData bytes]);
    if (processed > 0) {
      [inotifyPendingData replaceBytesInRange: NSMakeRange(0, processed) withBytes: NULL length: 0];
    }
  }
      
  [inotifyHandle readInBackgroundAndNotify];
}

@end


@implementation Watcher

- (void)dealloc
{ 
  RELEASE (watchedPath);  
  RELEASE (contents);
  [super dealloc];
}

- (id)initWithWatchedPath:(NSString *)path
          watchDescriptor:(int)wdesc
                fswatcher:(id)fsw
{
  self = [super init];
  
  if (self) { 
    NSFileManager *fm = [NSFileManager defaultManager];
		NSDictionary *attributes = [fm fileAttributesAtPath: path traverseLink: YES];
    		
    ASSIGN (watchedPath, path); 
    watchDescriptor = wdesc;    
    isdir = ([attributes fileType] == NSFileTypeDirectory);        
    if (isdir) {
      contents = [[NSMutableSet alloc] initWithArray:
                                         [fm directoryContentsAtPath: path]];
    }
    listeners = 1;
    fswatcher = fsw;
  }
  
  return self;
}

- (void)addListener
{
  listeners++;
}

- (void)removeListener
{ 
  listeners--;
  if (listeners <= 0) {     
    [fswatcher removeWatcher: self];
  } 
}

- (NSString *)watchedPath
{
	return watchedPath;
}

- (int)watchDescriptor
{
  return watchDescriptor;
}

- (BOOL)isDirWatcher
{
  return isdir;
}

- (void)noteEntryAdded:(NSString *)name
{
  [contents addObject: name];
}

- (void)noteEntryRemoved:(NSString *)name
{
  [contents removeObject: name];
}

- (BOOL)getCreatedFiles:(NSArray **)created
           deletedFiles:(NSArray **)deleted
{
  NSArray *names = [[NSFileManager defaultManager] directoryContentsAtPath: watchedPath];
  NSMutableSet *now;
  NSMutableSet *added;
  NSMutableSet *removed;

  if (names == nil) {
    return NO;
  }
  now = [NSMutableSet setWithArray: names];
  added = [NSMutableSet setWithSet: now];
  removed = [NSMutableSet setWithSet: contents];
  [added minusSet: contents];
  [removed minusSet: now];
  *created = [added allObjects];
  *deleted = [removed allObjects];
  ASSIGN (contents, now);
  return YES;
}

@end
