/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-or-later
 */

/* FSNSelectionIdentity.m - Finds the items of a selection again after a
 * folder was read anew. */

#import "FSNSelectionIdentity.h"

#include <sys/types.h>
/* Device and inode identify an item across a rename on POSIX systems; where
 * there are none (Windows) an item is only found again by its path. */
#if !defined(_WIN32)
#include <sys/stat.h>
#include <dirent.h>
#endif

@implementation FSNSelectionIdentity

+ (NSString *)identityOfPath:(NSString *)path
{
#if defined(_WIN32)
  return nil;
#else
  struct stat sb;

  if (path == nil || lstat ([path fileSystemRepresentation], &sb) != 0)
    {
      return nil;
    }
  return [NSString stringWithFormat: @"%llu:%llu", (unsigned long long)sb.st_dev,
                                     (unsigned long long)sb.st_ino];
#endif
}

+ (NSArray *)pathsOfNodes:(NSArray *)nodes
{
  return [nodes valueForKey: @"path"];
}

+ (NSDictionary *)identitiesForNodes:(NSArray *)nodes
{
  NSArray *paths = [self pathsOfNodes: nodes];
  NSMutableDictionary *identities = [NSMutableDictionary dictionaryWithCapacity: [paths count]];
  NSUInteger i;

  for (i = 0; i < [paths count]; i++)
    {
      NSString *path = [paths objectAtIndex: i];
      NSString *identity = [self identityOfPath: path];

      if (identity != nil)
        {
          [identities setObject: identity forKey: path];
        }
    }
  return identities;
}

#if !defined(_WIN32)
/* The inodes of a folder's entries from one directory read: the system
 * hands them over with the names, so nothing is examined per entry.
 * Name -> inode, nil when the folder cannot be read. */
static NSDictionary *
inodesInFolder (NSString *folder)
{
  DIR *dir = opendir ([folder fileSystemRepresentation]);
  NSMutableDictionary *inodes = [NSMutableDictionary dictionary];
  struct dirent *entry;

  if (dir == NULL)
    {
      return nil;
    }
  while ((entry = readdir (dir)) != NULL)
    {
      [inodes setObject: [NSNumber numberWithUnsignedLongLong: (unsigned long long)entry->d_ino]
                 forKey: [NSString stringWithUTF8String: entry->d_name]];
    }
  closedir (dir);
  return inodes;
}

#endif

+ (NSArray *)pathsToSelectAmong:(NSArray *)currentPaths
               forSelectedPaths:(NSArray *)selectedPaths
                     identities:(NSDictionary *)identities
{
#if defined(_WIN32)
  NSSet *present = [NSSet setWithArray: currentPaths];
  NSMutableArray *kept = [NSMutableArray array];
  NSUInteger n;

  for (n = 0; n < [selectedPaths count]; n++)
    {
      if ([present containsObject: [selectedPaths objectAtIndex: n]])
        {
          [kept addObject: [selectedPaths objectAtIndex: n]];
        }
    }
  return kept;
#else
  NSSet *current = [NSSet setWithArray: currentPaths];
  NSSet *selected = [NSSet setWithArray: selectedPaths];
  NSMutableArray *result = [NSMutableArray arrayWithCapacity: [selectedPaths count]];
  /* folder -> name -> inode, and folder -> device; read only for the
   * folders of items that went away. */
  NSMutableDictionary *listings = [NSMutableDictionary dictionary];
  NSMutableDictionary *devices = [NSMutableDictionary dictionary];
  NSMutableSet *taken = [NSMutableSet set];
  NSUInteger i;

  for (i = 0; i < [selectedPaths count]; i++)
    {
      NSString *path = [selectedPaths objectAtIndex: i];
      NSString *identity;
      NSString *folder;
      NSArray *parts;
      unsigned long long device, inode;
      NSDictionary *listing;
      NSString *found = nil;

      if ([current containsObject: path])
        {
          [result addObject: path];
          continue;
        }

      identity = [identities objectForKey: path];
      if (identity == nil)
        {
          continue;
        }
      parts = [identity componentsSeparatedByString: @":"];
      if ([parts count] != 2)
        {
          continue;
        }
      device = strtoull ([[parts objectAtIndex: 0] UTF8String], NULL, 10);
      inode = strtoull ([[parts objectAtIndex: 1] UTF8String], NULL, 10);

      /* A rename in place stays in its folder, on its device. */
      folder = [path stringByDeletingLastPathComponent];
      listing = [listings objectForKey: folder];
      if (listing == nil)
        {
          struct stat sb;

          listing = inodesInFolder (folder);
          if (listing == nil || stat ([folder fileSystemRepresentation], &sb) != 0)
            {
              continue;
            }
          [listings setObject: listing forKey: folder];
          [devices setObject: [NSNumber numberWithUnsignedLongLong: (unsigned long long)sb.st_dev]
                      forKey: folder];
        }
      if ([[devices objectForKey: folder] unsignedLongLongValue] != device)
        {
          continue;
        }

      for (NSString *name in listing)
        {
          NSString *candidate = [folder stringByAppendingPathComponent: name];

          if ([[listing objectForKey: name] unsignedLongLongValue] == inode
              && [current containsObject: candidate] && [selected containsObject: candidate] == NO
              && [taken containsObject: candidate] == NO)
            {
              found = candidate;
              break;
            }
        }
      if (found != nil)
        {
          [taken addObject: found];
          [result addObject: found];
        }
    }
  return result;
#endif
}

@end
