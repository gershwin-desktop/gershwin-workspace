/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWDockPrograms.h"
#import "GWDockWindowMatch.h"

#include <unistd.h>

NSString *const GWProgramKey = @"key";
NSString *const GWProgramClass = @"class";
NSString *const GWProgramInstance = @"instance";
NSString *const GWProgramWindows = @"windows";
NSString *const GWProgramPids = @"pids";
NSString *const GWProgramHasMainWindow = @"main";
NSString *const GWProgramName = @"name";
NSString *const GWProgramIcon = @"iconfile";
NSString *const GWProgramImage = @"image";

/* The largest side a window icon is taken from. */
static const long LargestIconSide = 1024;
static const long WantedIconSide = 128;

NSArray *GWDockProgramGroups(NSArray *windows, NSSet *ownedPids, NSSet *bundleClasses)
{
  NSMutableArray *groups = [NSMutableArray array];
  NSMutableDictionary *byKey = [NSMutableDictionary dictionary];
  for (GWClientWindow *window in windows) {
    NSString *windowClass =
        [window.windowClass length] > 0 ? window.windowClass : window.windowInstance;
    NSString *key = GWFoldedWindowClass(windowClass);
    /* The toolkit's own applications announce themselves. */
    if (window.skipsTaskbar || [key length] == 0 || [key isEqualToString:@"gnustep"] ||
        (window.pid > 0 && [ownedPids containsObject:@(window.pid)]) ||
        [bundleClasses containsObject:key] ||
        [bundleClasses containsObject:GWFoldedWindowClass(window.windowInstance)]) {
      continue;
    }
    NSMutableDictionary *group = [byKey objectForKey:key];
    if (group == nil) {
      group = [@{
        GWProgramKey : key,
        GWProgramClass : windowClass,
        GWProgramInstance : window.windowInstance ?: windowClass,
        GWProgramWindows : [NSMutableArray array],
        GWProgramPids : [NSMutableSet set],
        GWProgramHasMainWindow : @NO
      } mutableCopy];
      [byKey setObject:group forKey:key];
      [groups addObject:group];
    }
    [[group objectForKey:GWProgramWindows] addObject:@(window.windowID)];
    if (window.pid > 0) {
      [[group objectForKey:GWProgramPids] addObject:@(window.pid)];
    }
    if (!window.secondary) {
      [group setObject:@YES forKey:GWProgramHasMainWindow];
    }
  }
  return groups;
}

/* How well entry fits, 3 best and 0 not at all. */
static int FitOf(GWDesktopEntry *entry, NSString *windowClass, NSString *instance)
{
  NSString *wanted = GWFoldedWindowClass(windowClass);
  NSString *own = GWFoldedWindowClass(instance);
  NSString *declared = GWFoldedWindowClass(entry.startupWMClass);
  if ([declared length] > 0 &&
      ([declared isEqualToString:wanted] || [declared isEqualToString:own])) {
    return 3;
  }
  NSString *stem = [[entry.desktopID stringByDeletingPathExtension] lowercaseString];
  /* A reverse domain id names the program in its last part. */
  NSString *last = GWFoldedWindowClass([[stem componentsSeparatedByString:@"."] lastObject]);
  if ([GWFoldedWindowClass(stem) isEqualToString:wanted] || [last isEqualToString:wanted] ||
      [last isEqualToString:own]) {
    return 2;
  }
  NSString *program = [[entry.exec componentsSeparatedByString:@" "] firstObject];
  return [GWFoldedWindowClass([program lastPathComponent]) isEqualToString:own] ? 1 : 0;
}

GWDesktopEntry *GWDockEntryForClass(NSString *windowClass, NSString *instance, NSArray *directories)
{
  GWDesktopEntry *best = nil;
  int fit = 0;
  NSFileManager *files = [NSFileManager defaultManager];
  for (NSString *directory in directories) {
    NSString *folder = [directory stringByAppendingPathComponent:@"applications"];
    NSArray *names = [[files contentsOfDirectoryAtPath:folder error:NULL]
        sortedArrayUsingSelector:@selector(compare:)];
    for (NSString *name in names) {
      if (![[name pathExtension] isEqualToString:@"desktop"]) {
        continue;
      }
      GWDesktopEntry *entry =
          [GWDesktopEntry entryAtPath:[folder stringByAppendingPathComponent:name] desktopID:name];
      int found = entry != nil ? FitOf(entry, windowClass, instance) : 0;
      if (found > fit) {
        best = entry;
        fit = found;
      }
    }
  }
  return best;
}

NSString *GWDockIconFile(NSString *icon, NSArray *directories)
{
  NSFileManager *files = [NSFileManager defaultManager];
  if ([icon length] == 0) {
    return nil;
  }
  if ([icon isAbsolutePath]) {
    return [files fileExistsAtPath:icon] ? icon : nil;
  }
  /* Icon names often have dots; only a picture type is a file name. */
  NSArray *names =
      [@[ @"png", @"xpm" ] containsObject:[[icon pathExtension] lowercaseString]] ? @[ icon ] : @[
        [icon stringByAppendingPathExtension:@"png"],
        [icon stringByAppendingPathExtension:@"xpm"]
      ];
  NSArray *folders = @[
    @"icons/hicolor/128x128/apps", @"icons/hicolor/256x256/apps", @"icons/hicolor/64x64/apps",
    @"icons/hicolor/48x48/apps", @"icons/hicolor/32x32/apps", @"pixmaps", @"icons"
  ];
  for (NSString *folder in folders) {
    for (NSString *directory in directories) {
      for (NSString *name in names) {
        NSString *path =
            [[directory stringByAppendingPathComponent:folder] stringByAppendingPathComponent:name];
        if ([files fileExistsAtPath:path]) {
          return path;
        }
      }
    }
  }
  return nil;
}

NSDictionary *GWDockWindowIcon(NSArray *cardinals)
{
  NSUInteger count = [cardinals count];
  NSUInteger best = 0;
  long bestWidth = 0, bestHeight = 0;
  for (NSUInteger i = 0; i + 2 <= count;) {
    long width = [[cardinals objectAtIndex:i] longValue];
    long height = [[cardinals objectAtIndex:i + 1] longValue];
    if (width <= 0 || height <= 0 || width > LargestIconSide || height > LargestIconSide ||
        (NSUInteger)(width * height) > count - i - 2) {
      break;
    }
    long side = MAX(width, height), chosen = MAX(bestWidth, bestHeight);
    BOOL better = chosen < WantedIconSide ? side > chosen : side >= WantedIconSide && side < chosen;
    if (better) {
      best = i + 2;
      bestWidth = width;
      bestHeight = height;
    }
    i += 2 + width * height;
  }
  if (bestWidth == 0) {
    return nil;
  }
  NSMutableData *pixels = [NSMutableData dataWithLength:bestWidth * bestHeight * 4];
  unsigned char *out = [pixels mutableBytes];
  for (long i = 0; i < bestWidth * bestHeight; i++) {
    unsigned long argb = [[cardinals objectAtIndex:best + i] unsignedLongValue];
    unsigned long alpha = (argb >> 24) & 0xff;
    out[4 * i] = ((argb >> 16) & 0xff) * alpha / 255;
    out[4 * i + 1] = ((argb >> 8) & 0xff) * alpha / 255;
    out[4 * i + 2] = (argb & 0xff) * alpha / 255;
    out[4 * i + 3] = alpha;
  }
  return @{@"width" : @(bestWidth), @"height" : @(bestHeight), @"pixels" : pixels};
}

static NSImage *ImageOfWindowIcon(NSDictionary *icon)
{
  NSInteger width = [[icon objectForKey:@"width"] integerValue];
  NSInteger height = [[icon objectForKey:@"height"] integerValue];
  NSBitmapImageRep *rep =
      [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                              pixelsWide:width
                                              pixelsHigh:height
                                           bitsPerSample:8
                                         samplesPerPixel:4
                                                hasAlpha:YES
                                                isPlanar:NO
                                          colorSpaceName:NSCalibratedRGBColorSpace
                                             bytesPerRow:width * 4
                                            bitsPerPixel:32];
  if (rep == nil) {
    return nil;
  }
  memcpy([rep bitmapData], [[icon objectForKey:@"pixels"] bytes], width * height * 4);
  NSImage *image = [[NSImage alloc] initWithSize:NSMakeSize(width, height)];
  [image addRepresentation:rep];
  return image;
}

/* The processes that have a tile: the applications', and for one with no
 * window of its own (a wrapper script) whatever it started. */
static NSSet *OwnedProcesses(NSArray *windows, NSDictionary *tilePids, NSArray *adoptions)
{
  NSMutableSet *owned = [NSMutableSet setWithObject:@(getpid())];
  NSMutableSet *withWindows = [NSMutableSet set];
  for (GWClientWindow *window in windows) {
    [withWindows addObject:@(window.pid)];
  }
  GWProcessTree *tree = nil;
  for (NSNumber *pid in [tilePids allValues]) {
    if ([pid intValue] <= 0) {
      continue;
    }
    [owned addObject:pid];
    if (![withWindows containsObject:pid]) {
      tree = tree ?: [GWProcessTree currentTree];
      [owned unionSet:[tree processesStartedBy:[pid intValue]]];
    }
  }
  for (NSDictionary *adoption in adoptions) {
    [owned addObject:[adoption objectForKey:@"pid"]];
  }
  return owned;
}

NSArray *GWDockReadPrograms(GWWindowServer *server, NSArray *windows, NSDictionary *tilePids,
                            NSArray *adoptions, NSSet *known)
{
  NSMutableSet *classes = [NSMutableSet set];
  NSMutableArray *bundles = [NSMutableArray arrayWithArray:[tilePids allKeys]];
  [bundles addObjectsFromArray:[adoptions valueForKey:@"path"]];
  for (NSString *path in bundles) {
    [classes addObjectsFromArray:GWWindowClassNamesOfBundle(path)];
  }
  NSArray *groups =
      GWDockProgramGroups(windows, OwnedProcesses(windows, tilePids, adoptions), classes);
  NSArray *directories = GWXDGDataDirectories([[NSProcessInfo processInfo] environment]);
  for (NSMutableDictionary *group in groups) {
    if ([known containsObject:[group objectForKey:GWProgramKey]]) {
      continue;
    }
    GWDesktopEntry *entry = GWDockEntryForClass(
        [group objectForKey:GWProgramClass], [group objectForKey:GWProgramInstance], directories);
    [group setObject:[entry.name length] > 0 ? entry.name : [group objectForKey:GWProgramClass]
              forKey:GWProgramName];
    for (NSNumber *window in [group objectForKey:GWProgramWindows]) {
      NSDictionary *icon = GWDockWindowIcon([server longsOfProperty:@"_NET_WM_ICON"
                                                             window:[window unsignedLongValue]]);
      if (icon != nil) {
        [group setObject:icon forKey:GWProgramImage];
        break;
      }
    }
    NSString *file = GWDockIconFile(entry.icon, directories);
    if (file != nil) {
      [group setObject:file forKey:GWProgramIcon];
    }
  }
  return groups;
}

NSImage *GWDockProgramImage(NSDictionary *program)
{
  NSDictionary *icon = [program objectForKey:GWProgramImage];
  NSString *file = [program objectForKey:GWProgramIcon];
  NSImage *image = icon != nil ? ImageOfWindowIcon(icon) : nil;
  if (image == nil && file != nil) {
    image = [[NSImage alloc] initWithContentsOfFile:file];
  }
  return image ?: [[NSWorkspace sharedWorkspace] iconForFileType:@"app"];
}
