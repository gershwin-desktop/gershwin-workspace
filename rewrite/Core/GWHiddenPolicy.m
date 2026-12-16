/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWHiddenPolicy.h"
#import "GWItem.h"
#import "GWSettings.h"

@implementation GWHiddenPolicy {
  NSSet *_hiddenPaths;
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
  }
  return self;
}

+ (BOOL)isAlwaysHiddenName:(NSString *)name
{
  /* The store file is also written under temporary names that start with
   * its own name. */
  return [name hasPrefix:@".DS_Store"] || [name hasPrefix:@"._"] ||
         [name isEqualToString:@".gwsort"] || [name isEqualToString:@"__MACOSX"] ||
         [name isEqualToString:@"Icon\r"];
}

- (BOOL)showsItem:(GWItem *)item folderHiddenNames:(NSSet *)folderHiddenNames
{
  NSString *name = item.name;
  if ([GWHiddenPolicy isAlwaysHiddenName:name] || [folderHiddenNames containsObject:name] ||
      [_hiddenPaths containsObject:item.path]) {
    return NO;
  }
  if (_hideDotFiles && ([name hasPrefix:@"."] || item.invisible)) {
    return NO;
  }
  return YES;
}

@end
