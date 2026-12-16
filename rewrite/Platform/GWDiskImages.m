/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWDiskImages.h"
#import <AppKit/NSApplication.h> /* the modal run loop modes */

#include <unistd.h>

/* The result is handed over after this settle (S-PLAT-609). */
static const NSTimeInterval SettleDelay = 0.5;

BOOL GWIsAttachableImagePath(NSString *path)
{
  static NSSet *extensions;
  if (extensions == nil) {
    extensions = [NSSet setWithObjects:@"iso", @"img", @"dmg", @"squashfs", @"sqfs", nil];
  }
  return [extensions containsObject:[[path pathExtension] lowercaseString]];
}

static int RunTool(NSString *tool, NSArray *arguments, NSString **output)
{
  NSTask *task = [[NSTask alloc] init];
  NSPipe *pipe = [NSPipe pipe];
  [task setLaunchPath:tool];
  [task setArguments:arguments];
  [task setStandardOutput:pipe];
  [task setStandardError:pipe];
  [task setStandardInput:[NSFileHandle fileHandleWithNullDevice]];
  @try {
    [task launch];
  }
  @catch (NSException *exception) {
    if (output != NULL) {
      *output = [exception reason];
    }
    return -1;
  }
  NSData *data = [[pipe fileHandleForReading] readDataToEndOfFile];
  [task waitUntilExit];
  if (output != NULL) {
    *output = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
  }
  return [task terminationStatus];
}

static NSString *FindTool(NSString *name)
{
  NSString *search = [[[NSProcessInfo processInfo] environment] objectForKey:@"PATH"];
  NSArray *folders = [[search ?: @"" componentsSeparatedByString:@":"]
      arrayByAddingObjectsFromArray:@[ @"/usr/local/bin", @"/usr/bin", @"/bin" ]];
  for (NSString *folder in folders) {
    NSString *path = [folder stringByAppendingPathComponent:name];
    if ([folder length] > 0 && [[NSFileManager defaultManager] isExecutableFileAtPath:path]) {
      return path;
    }
  }
  return nil;
}

@implementation GWDiskImageAttacher

- (instancetype)init
{
  self = [super init];
  if (self != nil) {
    _runner = ^int(NSString *tool, NSArray *arguments, NSString **output) {
      return RunTool(tool, arguments, output);
    };
    _toolLocator = ^NSString *(NSString *name) {
      return FindTool(name);
    };
    _tableReader = ^NSArray * {
      return [GWMountEntry currentEntries];
    };
    NSString *runtime = [[[NSProcessInfo processInfo] environment] objectForKey:@"XDG_RUNTIME_DIR"];
    NSString *base = [runtime length] > 0
                         ? runtime
                         : [NSHomeDirectory() stringByAppendingPathComponent:@".cache"];
    _mountFolder = [base stringByAppendingPathComponent:@"gershwin-images"];
    _retries = 10;
    _retryDelay = 0.3;
  }
  return self;
}

/* The FUSE programs serve one kind of image each and run as the user, so
 * no disk service is asked to map images (PLAN section 7). */
- (NSArray *)commandsForImage:(NSString *)image mountPoint:(NSString *)mountPoint
{
  NSString *extension = [[image pathExtension] lowercaseString];
  NSMutableArray *commands = [NSMutableArray array];
  NSArray *fuse = @[];
  if ([extension isEqualToString:@"iso"] || [extension isEqualToString:@"img"]) {
    fuse = @[ @"fuseiso" ];
  }
  else if ([extension isEqualToString:@"dmg"]) {
    fuse = @[ @"darling-dmg", @"apfs-fuse" ];
  }
  else if ([extension isEqualToString:@"squashfs"] || [extension isEqualToString:@"sqfs"]) {
    fuse = @[ @"squashfuse" ];
  }
  for (NSString *name in fuse) {
    NSString *tool = _toolLocator(name);
    if (tool != nil) {
      [commands addObject:@[ tool, image, mountPoint ]];
    }
  }
  return commands;
}

/* A free folder for the mount, named after the image. */
- (NSString *)mountPointForImage:(NSString *)image
{
  NSFileManager *manager = [NSFileManager defaultManager];
  NSString *name = [[image lastPathComponent] stringByDeletingPathExtension];
  if ([name length] == 0 || [name hasPrefix:@"."]) {
    name = @"Disk Image";
  }
  for (NSUInteger n = 1; n < 100; n++) {
    NSString *candidate =
        n == 1 ? name : [NSString stringWithFormat:@"%@ %lu", name, (unsigned long)n];
    NSString *path = [_mountFolder stringByAppendingPathComponent:candidate];
    NSArray *contents = [manager contentsOfDirectoryAtPath:path error:NULL];
    if (![manager fileExistsAtPath:path] ||
        (contents != nil && [contents count] == 0 && ![self isMounted:path])) {
      return path;
    }
  }
  return nil;
}

- (BOOL)isMounted:(NSString *)path
{
  for (GWMountEntry *entry in _tableReader()) {
    if ([[entry mountPoint] isEqualToString:path]) {
      return YES;
    }
  }
  return NO;
}

/* Waits until the mount shows in the table.  Contents that appear count
 * as a mount too. */
- (BOOL)waitForMountOf:(NSString *)mountPoint
{
  for (NSUInteger attempt = 0; attempt <= _retries; attempt++) {
    if ([self isMounted:mountPoint] ||
        [[[NSFileManager defaultManager] contentsOfDirectoryAtPath:mountPoint
                                                             error:NULL] count] > 0) {
      return YES;
    }
    if (attempt < _retries) {
      [NSThread sleepForTimeInterval:_retryDelay];
    }
  }
  return NO;
}

- (NSString *)attachImage:(NSString *)image error:(NSString **)message
{
  NSString *mountPoint = [self mountPointForImage:image];
  NSArray *commands = mountPoint != nil ? [self commandsForImage:image mountPoint:mountPoint] : @[];
  if ([commands count] == 0) {
    if (message != NULL) {
      *message = @"No program that attaches disk images of this kind is installed.";
    }
    return nil;
  }
  NSMutableArray *reasons = [NSMutableArray array];
  for (NSArray *command in commands) {
    NSString *tool = [command firstObject];
    NSArray *arguments = [command subarrayWithRange:NSMakeRange(1, [command count] - 1)];
    [[NSFileManager defaultManager] createDirectoryAtPath:mountPoint
                              withIntermediateDirectories:YES
                                               attributes:nil
                                                    error:NULL];
    NSString *output = nil;
    if (_runner(tool, arguments, &output) == 0 && [self waitForMountOf:mountPoint]) {
      return mountPoint;
    }
    /* Quiet until every tool has failed. */
    NSString *reason =
        [output stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    [reasons addObject:[NSString
                           stringWithFormat:@"%@: %@", [tool lastPathComponent],
                                            [reason length] > 0 ? reason : @"nothing was mounted"]];
    /* The folder goes only when empty: never a mount's contents. */
    rmdir([mountPoint fileSystemRepresentation]);
  }
  if (message != NULL) {
    *message = [reasons componentsJoinedByString:@"\n"];
  }
  return nil;
}

- (void)attachImage:(NSString *)image
         completion:(void (^)(NSString *mountPoint, NSString *message))completion
{
  NSDictionary *job = @{ @"image" : image, @"completion" : [completion copy] };
  [NSThread detachNewThreadSelector:@selector(attachJob:) toTarget:self withObject:job];
}

- (void)attachJob:(NSDictionary *)job
{
  @autoreleasepool {
    NSString *message = nil;
    NSString *mountPoint = [self attachImage:[job objectForKey:@"image"] error:&message];
    NSMutableDictionary *result = [job mutableCopy];
    if (mountPoint != nil) {
      [result setObject:mountPoint forKey:@"mountPoint"];
    }
    if (message != nil) {
      [result setObject:message forKey:@"message"];
    }
    [NSThread sleepForTimeInterval:SettleDelay];
    [self performSelectorOnMainThread:@selector(deliver:)
                           withObject:result
                        waitUntilDone:NO
                                modes:@[ NSDefaultRunLoopMode, NSModalPanelRunLoopMode ]];
  }
}

- (void)deliver:(NSDictionary *)result
{
  void (^completion)(NSString *, NSString *) = [result objectForKey:@"completion"];
  completion([result objectForKey:@"mountPoint"], [result objectForKey:@"message"]);
}

@end
