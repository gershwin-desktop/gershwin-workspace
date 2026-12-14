/* SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "fswatcher-descriptor.h"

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
