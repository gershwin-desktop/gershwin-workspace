/*
 * MDIndexingRules.m - which folders and suffixes the indexing preferences
 * accept
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "MDIndexingRules.h"
#import "FSNFunctions.h"

/* Whether one of folders holds path. */
static BOOL folderHoldsPath(NSArray *folders, NSString *path)
{
  NSString *folder;

  for (folder in folders)
    {
      if (isSubpathOfPath(folder, path))
        {
          return YES;
        }
    }
  return NO;
}

/* Whether path is one of folders or holds one of them. */
static BOOL pathCoversFolder(NSString *path, NSArray *folders)
{
  NSString *folder;

  for (folder in folders)
    {
      if ([path isEqual: folder] || isSubpathOfPath(path, folder))
        {
          return YES;
        }
    }
  return NO;
}

NSString *MDIndexingRefusalToIndex(NSString *path, NSArray *indexed, NSArray *excluded)
{
  if (isDotFile(path))
    {
      return NSLocalizedString(@"Paths containing \'.\' are not indexable!", @"");
    }
  if ([indexed containsObject: path])
    {
      return NSLocalizedString(@"The path is already present!", @"");
    }
  if (folderHoldsPath(indexed, path))
    {
      return NSLocalizedString(@"This path is a subpath of an already indexable path!", @"");
    }
  if ([excluded containsObject: path] || folderHoldsPath(excluded, path))
    {
      return NSLocalizedString(@"This path is excluded from the indexable paths!", @"");
    }
  return nil;
}

NSString *MDIndexingRefusalToExclude(NSString *path, NSArray *indexed, NSArray *excluded)
{
  if (isDotFile(path))
    {
      return NSLocalizedString(@"Paths containing \'.\' are not indexable by default!", @"");
    }
  if (folderHoldsPath(indexed, path) == NO)
    {
      return NSLocalizedString(@"An excluded path must be a subpath of an indexable path!", @"");
    }
  if ([excluded containsObject: path])
    {
      return NSLocalizedString(@"The path is already present!", @"");
    }
  if (folderHoldsPath(excluded, path))
    {
      return NSLocalizedString(@"This path is a subpath of an already excluded path!", @"");
    }
  if (pathCoversFolder(path, indexed))
    {
      return NSLocalizedString(@"This path would exclude a path defined as indexable!", @"");
    }
  return nil;
}

NSString *MDIndexingRefusalOfSuffix(NSString *suffix, NSArray *suffixes)
{
  NSCharacterSet *invalid = [NSCharacterSet characterSetWithCharactersInString: @". "];

  if ([suffix rangeOfCharacterFromSet: invalid].location != NSNotFound)
    {
      return NSLocalizedString(@"Invalid character in suffix!", @"");
    }
  if ([suffixes containsObject: suffix])
    {
      return NSLocalizedString(@"The suffix is already present!", @"");
    }
  return nil;
}
