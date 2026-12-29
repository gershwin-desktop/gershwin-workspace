/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWHiddenPolicy.h"
#import "GWItem.h"
#import "GWItemPrivate.h"
#import "GWSettings.h"
#import "GWSort.h"

#include <string.h>

BOOL GWIsAlwaysHiddenRawName(const char *name)
{
  if (name[0] == '.') {
    /* The store file is also written under temporary names that start
     * with its own name; ".finf" and ".rsrc" are the classic helpers
     * (GWIsClassicHelperName). */
    return strncmp(name, ".DS_Store", 9) == 0 || name[1] == '_' || strcmp(name, ".gwsort") == 0 ||
           strcmp(name, ".finf") == 0 || strcmp(name, ".rsrc") == 0;
  }
  return strcmp(name, "__MACOSX") == 0 || strcmp(name, "Icon\r") == 0;
}

@implementation GWHiddenPolicy {
  NSSet *_hiddenPaths;
  /* The last components of the hidden paths: an item of another name is
   * on none of them, and is not asked for its path, which an item makes
   * only when asked (S-CORE-130). */
  NSSet *_hiddenPathNames;
}

+ (instancetype)currentPolicy
{
  GWSettings *settings = [GWSettings sharedSettings];
  return [[self alloc] initWithHideDotFiles:settings.hideDotFiles hiddenPaths:settings.hiddenPaths];
}

- (instancetype)initWithHideDotFiles:(BOOL)hideDotFiles hiddenPaths:(NSArray *)hiddenPaths
{
  self = [super init];
  if (self != nil) {
    _hideDotFiles = hideDotFiles;
    _hiddenPaths = [NSSet setWithArray:hiddenPaths ?: @[]];
    NSMutableSet *names = [NSMutableSet set];
    for (NSString *path in _hiddenPaths) {
      [names addObject:[path lastPathComponent]];
    }
    _hiddenPathNames = [names copy];
  }
  return self;
}

+ (BOOL)isAlwaysHiddenName:(NSString *)name
{
  const char *raw = [name UTF8String];
  return raw != NULL && GWIsAlwaysHiddenRawName(raw);
}

- (BOOL)showsItem:(GWItem *)item folderHiddenNames:(NSSet *)folderHiddenNames
{
  /* Asked for every entry of every listing: nothing is made here, and no
   * set is asked that is empty.  A listing never yields the names that are
   * always hidden. */
  BOOL dotName = [item hasDotName];
  if (dotName && _hideDotFiles) {
    return NO;
  }
  if (![item wasListed] && [GWHiddenPolicy isAlwaysHiddenName:item.name]) {
    return NO;
  }
  if ([folderHiddenNames count] > 0 && [folderHiddenNames containsObject:item.name]) {
    return NO;
  }
  if ([_hiddenPathNames count] > 0 && [_hiddenPathNames containsObject:item.name] &&
      [_hiddenPaths containsObject:item.path]) {
    return NO;
  }
  return !(_hideDotFiles && item.invisible);
}

+ (NSArray *)hiddenNamesInFolder:(NSString *)path
{
  NSString *text =
      [NSString stringWithContentsOfFile:[path stringByAppendingPathComponent:@".hidden"]
                                encoding:NSUTF8StringEncoding
                                   error:NULL];
  NSMutableOrderedSet *names = [NSMutableOrderedSet orderedSet];
  for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
    NSString *name =
        [line stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if ([name length] > 0) {
      [names addObject:name];
    }
  }
  return [names array];
}

+ (NSArray *)hideableNamesInFolder:(NSString *)path
{
  NSMutableArray *names = [NSMutableArray array];
  for (NSString *name in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:path
                                                                             error:NULL]) {
    if (![name hasPrefix:@"."] && ![self isAlwaysHiddenName:name]) {
      [names addObject:name];
    }
  }
  [names sortUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
    return GWCompareNames(a, b);
  }];
  return names;
}

+ (BOOL)writeHiddenNames:(NSArray *)names inFolder:(NSString *)path
{
  NSMutableString *text = [NSMutableString string];
  for (NSString *name in names) {
    [text appendFormat:@"%@\n", name];
  }
  return [text writeToFile:[path stringByAppendingPathComponent:@".hidden"]
                atomically:YES
                  encoding:NSUTF8StringEncoding
                     error:NULL];
}

@end
