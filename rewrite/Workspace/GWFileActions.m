/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWFileActions.h"

#if defined(__linux__)
#include <sys/xattr.h>
#endif

@implementation GWFileActions

+ (BOOL)perform:(NSDragOperation)operation
          paths:(NSArray *)paths
       toFolder:(NSString *)folder
          error:(NSString **)error
{
  NSFileManager *fm = [NSFileManager defaultManager];
  for (NSString *path in paths) {
    NSString *target = [folder stringByAppendingPathComponent:[path lastPathComponent]];
    BOOL done = NO;
    NSError *failure = nil;
    if ([fm fileExistsAtPath:target]) {
      if (error != NULL) {
        *error = [NSString stringWithFormat:@"%@ already exists", [path lastPathComponent]];
      }
      return NO;
    }
    if (operation & NSDragOperationMove) {
      done = [fm moveItemAtPath:path toPath:target error:&failure];
    }
    else if (operation & NSDragOperationCopy) {
      done = [fm copyItemAtPath:path toPath:target error:&failure];
    }
    else if (operation & NSDragOperationLink) {
      done = [fm createSymbolicLinkAtPath:target withDestinationPath:path error:&failure];
    }
    if (!done) {
      if (error != NULL) {
        *error = [failure localizedDescription] ?: @"the operation failed";
      }
      return NO;
    }
  }
  return YES;
}

+ (NSString *)freeNameFor:(NSString *)base
                extension:(NSString *)extension
                 inFolder:(NSString *)folder
{
  NSFileManager *fm = [NSFileManager defaultManager];
  for (NSUInteger n = 1;; n++) {
    NSString *name = n == 1 ? base : [NSString stringWithFormat:@"%@ %lu", base, (unsigned long)n];
    if ([extension length] > 0) {
      name = [name stringByAppendingPathExtension:extension];
    }
    NSString *path = [folder stringByAppendingPathComponent:name];
    if (![fm fileExistsAtPath:path]) {
      return path;
    }
  }
}

+ (NSArray *)duplicatePaths:(NSArray *)paths
{
  NSMutableArray *made = [NSMutableArray array];
  for (NSString *path in paths) {
    NSString *name = [path lastPathComponent];
    BOOL keepExtension = ![self isPackage:path] && [[name pathExtension] length] > 0;
    NSString *base = keepExtension ? [name stringByDeletingPathExtension] : name;
    NSString *target = [self freeNameFor:[base stringByAppendingString:@" copy"]
                               extension:keepExtension ? [name pathExtension] : nil
                                inFolder:[path stringByDeletingLastPathComponent]];
    if ([[NSFileManager defaultManager] copyItemAtPath:path toPath:target error:NULL]) {
      [made addObject:target];
    }
  }
  return made;
}

+ (BOOL)setLabel:(GWLabel)label ofPath:(NSString *)path
{
#if defined(__linux__)
  /* The label lives in the Finder flags of FinderInfo (S-CORE-026); the
   * other bytes of a FinderInfo already there are kept. */
  const char *name = "user.com.apple.FinderInfo";
  unsigned char info[32];
  memset(info, 0, sizeof(info));
  ssize_t length = lgetxattr([path fileSystemRepresentation], name, info, sizeof(info));
  if (length < 0) {
    memset(info, 0, sizeof(info));
  }
  unsigned flags = ((unsigned)info[8] << 8) | info[9];
  flags = (flags & ~0x000Eu) | (((unsigned)label & 7u) << 1);
  info[8] = (unsigned char)(flags >> 8);
  info[9] = (unsigned char)flags;
  return lsetxattr([path fileSystemRepresentation], name, info, sizeof(info), 0) == 0;
#else
  /* Systems without user extended attributes keep no labels. */
  return NO;
#endif
}

+ (NSString *)newFolderIn:(NSString *)folder
{
  NSString *path = [self freeNameFor:@"untitled folder" extension:nil inFolder:folder];
  BOOL made = [[NSFileManager defaultManager] createDirectoryAtPath:path
                                        withIntermediateDirectories:NO
                                                         attributes:nil
                                                              error:NULL];
  return made ? path : nil;
}

+ (BOOL)compressPaths:(NSArray *)paths
{
  if ([paths count] == 0) {
    return NO;
  }
  NSString *folder = [[paths firstObject] stringByDeletingLastPathComponent];
  NSString *base = [paths count] == 1 ? [[paths firstObject] lastPathComponent] : @"Archive";
  NSString *archive = [self freeNameFor:base extension:@"zip" inFolder:folder];
  NSMutableArray *arguments = [NSMutableArray arrayWithObjects:@"-qry", archive, nil];
  for (NSString *path in paths) {
    [arguments addObject:[path lastPathComponent]];
  }
  NSTask *task = [[NSTask alloc] init];
  [task setLaunchPath:@"/usr/bin/env"];
  [task setArguments:[@[ @"zip" ] arrayByAddingObjectsFromArray:arguments]];
  [task setCurrentDirectoryPath:folder];
  @try {
    [task launch];
  }
  @catch (NSException *e) {
    return NO;
  }
  return YES;
}

+ (BOOL)renamePath:(NSString *)path toName:(NSString *)name error:(NSString **)error
{
  /* The names the file system or Finder cannot take (S-CORE-080). */
  if ([name length] == 0 || [name isEqualToString:@"."] || [name isEqualToString:@".."] ||
      [name rangeOfString:@"/"].location != NSNotFound ||
      [name rangeOfString:@":"].location != NSNotFound || strlen([name UTF8String]) > 255) {
    if (error != NULL) {
      *error = [NSString stringWithFormat:@"The name \"%@\" cannot be used.", name];
    }
    return NO;
  }
  NSString *target = [[path stringByDeletingLastPathComponent] stringByAppendingPathComponent:name];
  if ([target isEqualToString:path]) {
    return YES;
  }
  if ([[NSFileManager defaultManager] fileExistsAtPath:target]) {
    if (error != NULL) {
      *error = [NSString stringWithFormat:@"The name \"%@\" is already taken.", name];
    }
    return NO;
  }
  return [[NSFileManager defaultManager] moveItemAtPath:path toPath:target error:NULL];
}

+ (BOOL)moveToTrash:(NSArray *)paths
{
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *trash = [NSHomeDirectory() stringByAppendingPathComponent:@".local/share/Trash"];
  NSString *files = [trash stringByAppendingPathComponent:@"files"];
  NSString *info = [trash stringByAppendingPathComponent:@"info"];
  [fm createDirectoryAtPath:files withIntermediateDirectories:YES attributes:nil error:NULL];
  [fm createDirectoryAtPath:info withIntermediateDirectories:YES attributes:nil error:NULL];
  NSDateFormatter *stamp = [[NSDateFormatter alloc] init];
  [stamp setDateFormat:@"yyyy-MM-dd'T'HH:mm:ss"];
  BOOL all = YES;
  for (NSString *path in paths) {
    NSString *name = [path lastPathComponent];
    NSString *target = [self freeNameFor:[name stringByDeletingPathExtension]
                               extension:[name pathExtension]
                                inFolder:files];
    NSString *record = [NSString
        stringWithFormat:@"[Trash Info]\nPath=%@\nDeletionDate=%@\n",
                         [path stringByAddingPercentEscapesUsingEncoding:NSUTF8StringEncoding],
                         [stamp stringFromDate:[NSDate date]]];
    NSString *infoPath = [[info stringByAppendingPathComponent:[target lastPathComponent]]
        stringByAppendingPathExtension:@"trashinfo"];
    if (![record writeToFile:infoPath atomically:YES encoding:NSUTF8StringEncoding error:NULL] ||
        ![fm moveItemAtPath:path toPath:target error:NULL]) {
      [fm removeItemAtPath:infoPath error:NULL];
      all = NO;
    }
  }
  return all;
}

+ (BOOL)isPackage:(NSString *)path
{
  BOOL folder = NO;
  if (![[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&folder] || !folder) {
    return NO;
  }
  NSString *extension = [[path pathExtension] lowercaseString];
  return [@[ @"app", @"bundle", @"framework", @"plugin", @"service", @"prefpane" ]
      containsObject:extension];
}

@end
