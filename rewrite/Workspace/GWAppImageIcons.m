/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWAppImageIcons.h"
#import <Foundation/Foundation.h>

/* The extraction tool gets this long per run. */
static const NSTimeInterval ToolLimit = 10;

@interface GWAppImageIcons : NSObject
+ (instancetype)shared;
- (NSImage *)iconForItem:(GWItem *)item size:(CGFloat)size;
@end

NSImage *GWAppImageIconForItem(GWItem *item, CGFloat size)
{
  if (item.kind != GWItemKindFile ||
      ![[[item.name pathExtension] lowercaseString] isEqualToString:@"appimage"]) {
    return nil;
  }
  return [[GWAppImageIcons shared] iconForItem:item size:size];
}

static NSString *FindTool(NSString *name)
{
  NSString *search = [[[NSProcessInfo processInfo] environment] objectForKey:@"PATH"];
  for (NSString *folder in [search ?: @"/usr/bin:/bin" componentsSeparatedByString:@":"]) {
    NSString *path = [folder stringByAppendingPathComponent:name];
    if ([folder length] > 0 && [[NSFileManager defaultManager] isExecutableFileAtPath:path]) {
      return path;
    }
  }
  return nil;
}

/* Runs tool, never through a shell, for at most ToolLimit; YES when it
 * ended with status 0. */
static BOOL RunTool(NSString *tool, NSArray *arguments)
{
  NSTask *task = [[NSTask alloc] init];
  [task setLaunchPath:tool];
  [task setArguments:arguments];
  [task setStandardOutput:[NSFileHandle fileHandleWithNullDevice]];
  [task setStandardError:[NSFileHandle fileHandleWithNullDevice]];
  @try {
    [task launch];
  }
  @catch (NSException *e) {
    return NO;
  }
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:ToolLimit];
  while ([task isRunning] && [limit timeIntervalSinceNow] > 0) {
    [NSThread sleepForTimeInterval:0.05];
  }
  if ([task isRunning]) {
    [task terminate];
    [task waitUntilExit];
    return NO;
  }
  return [task terminationStatus] == 0;
}

@implementation GWAppImageIcons {
  /* Main thread only: stamp key -> NSImage, or NSNull for the generic icon. */
  NSMutableDictionary *_icons;
  /* Shared with the worker. */
  NSMutableArray *_waiting;
  NSMutableSet *_looked;
  BOOL _working;
}

+ (instancetype)shared
{
  static GWAppImageIcons *shared;
  if (shared == nil) {
    shared = [[GWAppImageIcons alloc] init];
  }
  return shared;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil) {
    _icons = [NSMutableDictionary dictionary];
    _waiting = [NSMutableArray array];
    _looked = [NSMutableSet set];
  }
  return self;
}

- (NSImage *)iconForItem:(GWItem *)item size:(CGFloat)size
{
  NSString *key =
      [NSString stringWithFormat:@"%@|%.0f|%llu", item.path,
                                 [item.modificationDate timeIntervalSince1970], item.size];
  id icon = [_icons objectForKey:key];
  if (icon == nil) {
    /* One lookup for a path the store does not know; the look at the
     * file itself runs in the background, once. */
    GWThumbnailStore *store = [GWThumbnailStore sharedStore];
    GWAppImageVerdict verdict = [store appImageVerdictForPath:item.path];
    NSString *file = verdict == GWAppImageWithIcon ? [store imagePathForSource:item.path] : nil;
    icon = file != nil ? [[NSImage alloc] initWithContentsOfFile:file] : nil;
    if (icon == nil && verdict == GWAppImageUnknown) {
      [self lookAt:item.path];
    }
    [_icons setObject:icon ?: [NSNull null] forKey:key];
  }
  if (icon == [NSNull null]) {
    return nil;
  }
  NSImage *sized = [icon copy];
  [sized setSize:NSMakeSize(size, size)];
  return sized;
}

- (void)lookAt:(NSString *)path
{
  @synchronized(self) {
    if ([_looked containsObject:path]) {
      return;
    }
    [_looked addObject:path];
    [_waiting addObject:path];
    if (_working) {
      return;
    }
    _working = YES;
  }
  [NSThread detachNewThreadSelector:@selector(work:) toTarget:self withObject:nil];
}

- (void)work:(id)unused
{
  for (;;) {
    NSString *path = nil;
    @synchronized(self) {
      path = [_waiting firstObject];
      if (path == nil) {
        _working = NO;
        return;
      }
      [_waiting removeObjectAtIndex:0];
    }
    @autoreleasepool {
      if ([self examine:path]) {
        [self performSelectorOnMainThread:@selector(iconArrived:) withObject:path waitUntilDone:NO];
      }
    }
  }
}

/* Looks at one file; YES when an icon was stored. */
- (BOOL)examine:(NSString *)path
{
  GWThumbnailStore *store = [GWThumbnailStore sharedStore];
  NSFileHandle *file = [NSFileHandle fileHandleForReadingAtPath:path];
  NSData *head = [file readDataOfLength:4096];
  [file closeFile];
  if (head == nil) {
    return NO;
  }
  if (!GWIsAppImageHead(head)) {
    [store recordAppImageVerdict:NO broken:NO forPath:path];
    return NO;
  }
  unsigned long long offset = GWAppImagePayloadOffset(head);
  NSString *tool = FindTool(@"unsquashfs");
  if (((const unsigned char *)[head bytes])[10] != 2 || offset == 0) {
    /* A type 1 image is an ISO file system; its icon is not read. */
    [store recordAppImageVerdict:YES broken:NO forPath:path];
    return NO;
  }
  if (tool == nil) {
    /* Nothing is recorded: with the tool installed later it is read. */
    return NO;
  }
  NSString *folder = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"gw-appimage-%@",
                                                                [[NSProcessInfo processInfo]
                                                                    globallyUniqueString]]];
  NSString *offsetText = [NSString stringWithFormat:@"%llu", offset];
  NSArray *base = @[ @"-no-progress", @"-o", offsetText, @"-d", folder, path ];
  BOOL ok = RunTool(tool, [base arrayByAddingObject:@".DirIcon"]);
  NSString *icon = [folder stringByAppendingPathComponent:@".DirIcon"];
  NSString *target = [[NSFileManager defaultManager] pathContentOfSymbolicLinkAtPath:icon];
  if (ok && target != nil) {
    /* The icon is mostly a link to a picture at the top of the image. */
    while ([target hasPrefix:@"./"] || [target hasPrefix:@"/"]) {
      target = [target substringFromIndex:[target hasPrefix:@"/"] ? 1 : 2];
    }
    [[NSFileManager defaultManager] removeItemAtPath:folder error:NULL];
    ok = [target length] > 0 && [target rangeOfString:@".."].location == NSNotFound &&
         RunTool(tool, [base arrayByAddingObject:target]);
    icon = [folder stringByAppendingPathComponent:target];
  }
  /* The icon is stored as the image carries it: drawing is left to the
   * main thread, so a picture in another format counts as none. */
  NSData *png = ok ? [NSData dataWithContentsOfFile:icon] : nil;
  [[NSFileManager defaultManager] removeItemAtPath:folder error:NULL];
  if (!ok) {
    /* An AppImage the tool cannot read is not opened again on every
     * start. */
    [store recordAppImageVerdict:YES broken:YES forPath:path];
    return NO;
  }
  if (png == nil || ![store storePNG:png forSource:path kind:GWThumbnailKindIcon]) {
    [store recordAppImageVerdict:YES broken:NO forPath:path];
    return NO;
  }
  return YES;
}

- (void)iconArrived:(NSString *)path
{
  for (NSString *key in [_icons allKeys]) {
    if ([key hasPrefix:[path stringByAppendingString:@"|"]]) {
      [_icons removeObjectForKey:key];
    }
  }
  for (NSWindow *window in [NSApp windows]) {
    if ([window isVisible]) {
      [[window contentView] setNeedsDisplay:YES];
    }
  }
}

@end
