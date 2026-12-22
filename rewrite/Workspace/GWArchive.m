/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWArchive.h"

#include <stdlib.h>
#include <unistd.h>

BOOL GWIsArchivePath(NSString *path)
{
  static NSSet *extensions;
  if (extensions == nil) {
    extensions = [NSSet setWithObjects:@"7z", @"ar", @"bz2", @"cab", @"cbz", @"cpio", @"gz", @"iso",
                                       @"lzma", @"rar", @"tar", @"tbz2", @"tgz", @"tlz", @"txz",
                                       @"xz", @"zip", @"zst", nil];
  }
  return [extensions containsObject:[[path pathExtension] lowercaseString]];
}

NSString *GWArchiveFolderName(NSString *path)
{
  NSString *name = [[path lastPathComponent] stringByDeletingPathExtension];
  if ([[[name pathExtension] lowercaseString] isEqualToString:@"tar"]) {
    name = [name stringByDeletingPathExtension];
  }
  return name;
}

/* The first of "name", "name 2", ... that nothing in folder has. */
static NSString *FreePath(NSString *folder, NSString *name)
{
  NSString *path = [folder stringByAppendingPathComponent:name];
  NSFileManager *files = [NSFileManager defaultManager];
  for (unsigned long n = 2; [files fileAttributesAtPath:path traverseLink:NO] != nil; n++) {
    path = [folder stringByAppendingPathComponent:[NSString stringWithFormat:@"%@ %lu", name, n]];
  }
  return path;
}

/* The BSDs' own tar is bsdtar. */
static NSString *ExpandingTool(void)
{
  for (NSString *folder in @[ @"/usr/bin", @"/usr/local/bin", @"/bin" ]) {
    NSString *tool = [folder stringByAppendingPathComponent:@"bsdtar"];
    if ([[NSFileManager defaultManager] isExecutableFileAtPath:tool]) {
      return tool;
    }
  }
  return nil;
}

static BOOL RunTool(NSString *tool, NSArray *arguments)
{
  NSTask *task = [[NSTask alloc] init];
  [task setLaunchPath:tool];
  [task setArguments:arguments];
  [task setStandardOutput:[NSFileHandle fileHandleWithNullDevice]];
  [task setStandardError:[NSFileHandle fileHandleWithNullDevice]];
  @try {
    [task launch];
    [task waitUntilExit];
  }
  @catch (NSException *e) {
    return NO;
  }
  return [task terminationStatus] == 0;
}

NSString *GWExpandArchive(NSString *path)
{
  NSString *tool = ExpandingTool();
  NSString *folder = [path stringByDeletingLastPathComponent];
  /* Hidden until complete, and on the same file system so that the rename
   * is instant. */
  NSString *scratch = [folder stringByAppendingPathComponent:@".gw-expand-XXXXXX"];
  char *buffer = strdup([scratch fileSystemRepresentation]);
  if (tool == nil || mkdtemp(buffer) == NULL) {
    free(buffer);
    return nil;
  }
  scratch = [[NSFileManager defaultManager] stringWithFileSystemRepresentation:buffer
                                                                        length:strlen(buffer)];
  free(buffer);
  NSString *result = nil;
  NSFileManager *files = [NSFileManager defaultManager];
  NSString *contents = [scratch stringByAppendingPathComponent:@"contents"];
  /* bsdtar refuses members that would leave the folder. */
  if ([files createDirectoryAtPath:contents
          withIntermediateDirectories:NO
                           attributes:nil
                                error:NULL] &&
      RunTool(tool, @[ @"-xf", path, @"-C", contents ])) {
    NSArray *top = [files contentsOfDirectoryAtPath:contents error:NULL];
    NSString *source = contents;
    BOOL isFolder = NO;
    if ([top count] == 1) {
      NSString *only = [contents stringByAppendingPathComponent:[top firstObject]];
      NSDictionary *info = [files fileAttributesAtPath:only traverseLink:NO];
      isFolder = [[info fileType] isEqualToString:NSFileTypeDirectory];
      if (isFolder) {
        source = only;
      }
    }
    NSString *destination = FreePath(folder, GWArchiveFolderName(path));
    if (rename([source fileSystemRepresentation], [destination fileSystemRepresentation]) == 0) {
      result = destination;
    }
  }
  [files removeItemAtPath:scratch error:NULL];
  return result;
}
