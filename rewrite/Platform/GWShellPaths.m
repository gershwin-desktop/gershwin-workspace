/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWShellPaths.h"

NSString *GWGoToFolderPath(NSString *typed, NSString *base)
{
  NSString *text =
      [typed stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
  if ([text length] == 0) {
    return nil;
  }
  text = [text stringByExpandingTildeInPath];
  if (![text isAbsolutePath]) {
    text = [([base length] > 0 ? base : NSHomeDirectory()) stringByAppendingPathComponent:text];
  }
  return [text stringByStandardizingPath];
}

NSString *GWFolderCompletionSuffix(NSString *typed, NSString *base)
{
  /* Trailing white space is part of what the user typed, so it is never
   * completed past. */
  if ([typed length] == 0 || [typed hasSuffix:@"/"] || [typed hasSuffix:@" "]) {
    return nil;
  }
  NSString *path = GWGoToFolderPath(typed, base);
  NSString *prefix = [typed lastPathComponent];
  if (path == nil || [prefix length] == 0 || [prefix isEqualToString:@"~"] ||
      [prefix isEqualToString:@"."] || [prefix isEqualToString:@".."]) {
    return nil;
  }
  NSFileManager *files = [NSFileManager defaultManager];
  NSString *folder = [path stringByDeletingLastPathComponent];
  BOOL directory = NO;
  if ([files fileExistsAtPath:path isDirectory:&directory] && directory) {
    return nil;
  }
  NSArray *names = [[files contentsOfDirectoryAtPath:folder error:NULL]
      sortedArrayUsingSelector:@selector(compare:)];
  BOOL hidden = [prefix hasPrefix:@"."];
  for (NSString *name in names) {
    if (![name hasPrefix:prefix] || [name length] == [prefix length] ||
        ([name hasPrefix:@"."] && !hidden)) {
      continue;
    }
    /* Folders only: a link to a folder counts, since it opens as one. */
    if ([files fileExistsAtPath:[folder stringByAppendingPathComponent:name]
                    isDirectory:&directory] &&
        directory) {
      return [name substringFromIndex:[prefix length]];
    }
  }
  return nil;
}

BOOL GWHasPackageLayout(NSString *path)
{
  BOOL folder = NO;
  if ([[path pathExtension] length] == 0) {
    return NO;
  }
  return [[NSFileManager defaultManager]
             fileExistsAtPath:[path stringByAppendingPathComponent:@"Contents"]
                  isDirectory:&folder] &&
         folder;
}

BOOL GWPathIsAtOrInside(NSString *path, NSString *root)
{
  if ([path length] == 0 || [root length] == 0) {
    return NO;
  }
  NSString *p = [path stringByStandardizingPath];
  NSString *r = [root stringByStandardizingPath];
  if ([p isEqualToString:r]) {
    return YES;
  }
  /* "/media/disk" does not hold "/media/disk2". */
  NSString *prefix = [r hasSuffix:@"/"] ? r : [r stringByAppendingString:@"/"];
  return [p hasPrefix:prefix];
}

NSArray *GWTerminalArguments(NSString *arguments)
{
  NSMutableArray *words = [NSMutableArray array];
  NSCharacterSet *space = [NSCharacterSet whitespaceAndNewlineCharacterSet];
  for (NSString *word in [arguments componentsSeparatedByCharactersInSet:space]) {
    if ([word length] > 0) {
      [words addObject:word];
    }
  }
  return words;
}
