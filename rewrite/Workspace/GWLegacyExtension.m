/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWLegacyExtension.h"
#include <objc/runtime.h>
#include <sys/stat.h>
#include <unistd.h>

/* The calls of the older protocol, as its documentation names them. */
@protocol GWLegacyExtensionCalls
- (BOOL)extensionCanHandleNodes:(NSArray *)nodes;
- (void)extensionAppendToContextMenu:(NSMenu *)menu forNodes:(NSArray *)nodes;
- (NSImage *)badgeImageForNode:(id)node;
@end

NSArray *GWLegacyExtensionSearchFolders(void)
{
  NSMutableArray *folders = [NSMutableArray array];
  for (NSString *library in NSSearchPathForDirectoriesInDomains(NSLibraryDirectory,
                                                                NSAllDomainsMask, YES)) {
    NSString *folder = [library stringByAppendingPathComponent:@"Bundles"];
    if (![folders containsObject:folder]) {
      [folders addObject:folder];
    }
  }
  return folders;
}

NSArray *GWLegacyExtensionReplacedNames(void)
{
  /* The Git and Cloud extensions of this tree do what these did. */
  return @[ @"GitContextMenu", @"CloudContextMenu" ];
}

BOOL GWLegacyExtensionClassIsUsable(Class principal)
{
  /* The protocol is declared by the extension's own copy of the header, so
   * it is a different protocol object here: it is found by its name. */
  for (Class c = principal; c != Nil; c = class_getSuperclass(c)) {
    unsigned int count = 0;
    Protocol *__unsafe_unretained *list = class_copyProtocolList(c, &count);
    BOOL found = NO;
    for (unsigned int i = 0; i < count && !found; i++) {
      found = strcmp(protocol_getName(list[i]), "GWorkspaceExtension") == 0;
    }
    free(list);
    if (found) {
      return YES;
    }
  }
  return NO;
}

@implementation GWLegacyExtension {
  id _extension;
}

- (instancetype)initWithExtension:(id)extension
{
  self = [super init];
  if (self != nil) {
    _extension = extension;
  }
  return self;
}

static NSArray *Nodes(NSArray *paths)
{
  NSMutableArray *nodes = [NSMutableArray array];
  for (NSString *path in paths) {
    [nodes addObject:[GWLegacyNode nodeWithPath:path]];
  }
  return nodes;
}

- (BOOL)extensionCanHandlePaths:(NSArray *)paths
{
  if (![_extension respondsToSelector:@selector(extensionAppendToContextMenu:forNodes:)]) {
    return NO;
  }
  return ![_extension respondsToSelector:@selector(extensionCanHandleNodes:)] ||
         [_extension extensionCanHandleNodes:Nodes(paths)];
}

- (void)extensionAppendToContextMenu:(NSMenu *)menu forPaths:(NSArray *)paths
{
  if ([_extension respondsToSelector:@selector(extensionAppendToContextMenu:forNodes:)]) {
    [_extension extensionAppendToContextMenu:menu forNodes:Nodes(paths)];
  }
}

- (NSImage *)extensionBadgeImageForPath:(NSString *)path
{
  if (![_extension respondsToSelector:@selector(badgeImageForNode:)]) {
    return nil;
  }
  return [_extension badgeImageForNode:[GWLegacyNode nodeWithPath:path]];
}

@end

@implementation GWLegacyNode {
  NSString *_path;
}

+ (instancetype)nodeWithPath:(NSString *)path
{
  GWLegacyNode *node = [[self alloc] init];
  node->_path = [path copy];
#if !__has_feature(objc_arc)
  [node autorelease];
#endif
  return node;
}

- (BOOL)stat:(struct stat *)st follow:(BOOL)follow
{
  const char *path = [_path fileSystemRepresentation];
  return (follow ? stat(path, st) : lstat(path, st)) == 0;
}

- (NSString *)path
{
  return _path;
}

- (NSString *)name
{
  return [_path lastPathComponent];
}

- (NSString *)lastPathComponent
{
  return [_path lastPathComponent];
}

- (NSString *)parentPath
{
  return [_path stringByDeletingLastPathComponent];
}

- (NSString *)parentName
{
  return [[self parentPath] lastPathComponent];
}

- (GWLegacyNode *)parent
{
  return [_path isEqualToString:@"/"] ? nil : [GWLegacyNode nodeWithPath:[self parentPath]];
}

- (BOOL)isDirectory
{
  struct stat st;
  return [self stat:&st follow:YES] && S_ISDIR(st.st_mode);
}

- (BOOL)isPlain
{
  struct stat st;
  return [self stat:&st follow:YES] && S_ISREG(st.st_mode);
}

- (BOOL)isLink
{
  struct stat st;
  return [self stat:&st follow:NO] && S_ISLNK(st.st_mode);
}

- (BOOL)isPackage
{
  return [self isDirectory] && [[NSWorkspace sharedWorkspace] isFilePackageAtPath:_path];
}

- (BOOL)isApplication
{
  return [self isPackage] && [[_path pathExtension] isEqualToString:@"app"];
}

- (BOOL)isMountPoint
{
  struct stat st, up;
  return
      [self stat:&st follow:YES] && (stat([[self parentPath] fileSystemRepresentation], &up) != 0 ||
                                     st.st_dev != up.st_dev || [_path isEqualToString:@"/"]);
}

- (BOOL)isValid
{
  struct stat st;
  return [self stat:&st follow:NO];
}

- (BOOL)isReadable
{
  return access([_path fileSystemRepresentation], R_OK) == 0;
}

- (BOOL)isWritable
{
  return access([_path fileSystemRepresentation], W_OK) == 0;
}

- (BOOL)isExecutable
{
  return access([_path fileSystemRepresentation], X_OK) == 0;
}

- (unsigned long long)fileSize
{
  struct stat st;
  return [self stat:&st follow:YES] ? (unsigned long long)st.st_size : 0;
}

- (NSDate *)modificationDate
{
  return [[[NSFileManager defaultManager] attributesOfItemAtPath:_path
                                                           error:NULL] fileModificationDate];
}

- (NSDate *)creationDate
{
  return [[[NSFileManager defaultManager] attributesOfItemAtPath:_path error:NULL]
      objectForKey:NSFileCreationDate];
}

- (BOOL)isEqual:(id)other
{
  return [other isKindOfClass:[GWLegacyNode class]] && [[other path] isEqualToString:_path];
}

- (NSUInteger)hash
{
  return [_path hash];
}

- (NSString *)description
{
  return _path;
}

@end
