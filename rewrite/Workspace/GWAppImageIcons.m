/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWAppImageIcons.h"
#import <Foundation/Foundation.h>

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

/* What the store holds for path: @[verdict] or @[verdict, PNG data]. */
static NSArray *StoredIcon(NSString *path)
{
  GWThumbnailStore *store = [GWThumbnailStore sharedStore];
  GWAppImageVerdict verdict = [store appImageVerdictForPath:path];
  NSString *file = verdict == GWAppImageWithIcon ? [store imagePathForSource:path] : nil;
  NSData *png = file != nil ? [NSData dataWithContentsOfFile:file] : nil;
  if (verdict == GWAppImageWithIcon && png == nil) {
    /* The picture went away under the index: look at the file again. */
    verdict = GWAppImageUnknown;
  }
  return png != nil ? @[ @(verdict), png ] : @[ @(verdict) ];
}

@implementation GWAppImageIcons {
  /* Main thread only: stamp key -> NSImage, or NSNull for the generic icon. */
  NSMutableDictionary *_icons;
  /* Shared with the worker: @[path, key] pairs, and the keys asked for. */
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
  NSString *path = item.path;
  NSString *key =
      [NSString stringWithFormat:@"%@|%.0f|%llu", path,
                                 [item.modificationDate timeIntervalSince1970], item.size];
  id icon = [_icons objectForKey:key];
  if (icon == nil) {
    /* One lookup in the store for a path not seen yet.  It takes the
     * stamp of the file, so on a share it goes through the guard: a share
     * that stopped answering shows the generic icon and is asked again
     * at the next drawing. */
    id stored = nil;
    if (![GWStallGuard
            performWork:^id {
              return StoredIcon(path);
            }
                forPath:path
                 result:&stored
                   late:nil] ||
        stored == nil) {
      return nil;
    }
    GWAppImageVerdict verdict = [[stored objectAtIndex:0] integerValue];
    icon = [stored count] > 1 ? [[NSImage alloc] initWithData:[stored objectAtIndex:1]] : nil;
    if (icon == nil && verdict == GWAppImageUnknown) {
      [self lookAt:path key:key];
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

- (void)lookAt:(NSString *)path key:(NSString *)key
{
  @synchronized(self) {
    if ([_looked containsObject:key]) {
      return;
    }
    [_looked addObject:key];
    [_waiting addObject:@[ path, key ]];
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
    NSArray *job = nil;
    @synchronized(self) {
      job = [_waiting firstObject];
      if (job == nil) {
        _working = NO;
        return;
      }
      [_waiting removeObjectAtIndex:0];
    }
    @autoreleasepool {
      if ([GWStallGuard isStalledAtPath:[job objectAtIndex:0]]) {
        /* A share that stopped answering would hold every later look up
         * behind this one; it is asked again once it is drawn again. */
        @synchronized(self) {
          [_looked removeObject:[job objectAtIndex:1]];
        }
        [self performSelectorOnMainThread:@selector(forget:)
                               withObject:[job objectAtIndex:1]
                            waitUntilDone:NO];
        continue;
      }
      NSData *png = [self examine:[job objectAtIndex:0]];
      if (png != nil) {
        [self performSelectorOnMainThread:@selector(iconArrived:)
                               withObject:@[ [job objectAtIndex:1], png ]
                            waitUntilDone:NO];
      }
    }
  }
}

/* Reads the icon of one file and records the verdict; the PNG when there
 * is one. */
- (NSData *)examine:(NSString *)path
{
  GWThumbnailStore *store = [GWThumbnailStore sharedStore];
  GWAppImageIconResult result = GWAppImageIconNotAppImage;
  NSData *png = GWAppImageIconOfFile(path, &result);
  switch (result) {
    case GWAppImageIconRead:
      if (![store storePNG:png forSource:path kind:GWThumbnailKindIcon]) {
        [store recordAppImageVerdict:YES broken:NO forPath:path];
      }
      break;
    case GWAppImageIconMissing:
      [store recordAppImageVerdict:YES broken:NO forPath:path];
      break;
    case GWAppImageIconNotAppImage:
      [store recordAppImageVerdict:NO broken:NO forPath:path];
      break;
    case GWAppImageIconDamaged:
      /* A damaged AppImage is not opened again on every start. */
      [store recordAppImageVerdict:YES broken:YES forPath:path];
      break;
    case GWAppImageIconUnsupported:
      /* Nothing is recorded: a build that reads the compression reads it. */
      break;
  }
  return png;
}

- (void)forget:(NSString *)key
{
  [_icons removeObjectForKey:key];
}

- (void)iconArrived:(NSArray *)arrival
{
  NSImage *icon = [[NSImage alloc] initWithData:[arrival objectAtIndex:1]];
  if (icon == nil) {
    return;
  }
  [_icons setObject:icon forKey:[arrival objectAtIndex:0]];
  for (NSWindow *window in [NSApp windows]) {
    if ([window isVisible]) {
      [[window contentView] setNeedsDisplay:YES];
    }
  }
}

@end
