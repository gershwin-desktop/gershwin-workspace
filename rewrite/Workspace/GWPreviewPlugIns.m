/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWPreviewPlugIns.h"
#import <GWCore/GWCore.h>

const NSTimeInterval GWPreviewPlugInLimit = 2.0;

@implementation GWPreviewPlugIns

/* The bundles of Library/Previewers in every domain, by the extensions
 * their Info.plist lists under GWPreviewExtensions; a bundle's code is
 * loaded only when a file of its type is first asked for. */
+ (id<GWPreviewPlugIn>)plugInForExtension:(NSString *)extension
{
  static NSMutableDictionary *bundles; /* extension -> bundle path */
  static NSMutableDictionary *loaded;  /* bundle path -> plug-in or NSNull */
  /* The thumbnail workers ask as well as the main thread, and the tables
   * are built on the first question. */
  @synchronized(self) {
    if (bundles == nil) {
      bundles = [NSMutableDictionary dictionary];
      loaded = [NSMutableDictionary dictionary];
      NSArray *libraries =
          NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSAllDomainsMask, YES);
      /* The user's domain comes first and wins. */
      for (NSString *library in [libraries reverseObjectEnumerator]) {
        NSString *folder = [library stringByAppendingPathComponent:@"Previewers"];
        for (NSString *name in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:folder
                                                                                   error:NULL]) {
          NSString *bundlePath = [folder stringByAppendingPathComponent:name];
          NSDictionary *info = GWBundleInfoAtPath(bundlePath);
          id types = [info objectForKey:@"GWPreviewExtensions"];
          if (![types isKindOfClass:[NSArray class]]) {
            continue;
          }
          for (NSString *type in types) {
            if ([type isKindOfClass:[NSString class]]) {
              [bundles setObject:bundlePath forKey:[type lowercaseString]];
            }
          }
        }
      }
    }
    NSString *bundlePath = [extension length] > 0 ? [bundles objectForKey:extension] : nil;
    if (bundlePath == nil) {
      return nil;
    }
    id plugIn = [loaded objectForKey:bundlePath];
    if (plugIn == nil) {
      Class principal = [[NSBundle bundleWithPath:bundlePath] principalClass];
      plugIn = [principal instancesRespondToSelector:@selector(previewImageForPath:maximumSize:)]
                   ? [[principal alloc] init]
                   : nil;
      [loaded setObject:plugIn ?: [NSNull null] forKey:bundlePath];
    }
    return plugIn == [NSNull null] ? nil : plugIn;
  }
}

+ (NSImage *)imageOfPath:(NSString *)path maximumSize:(NSSize)size
{
  id<GWPreviewPlugIn> plugIn = [self plugInForExtension:[[path pathExtension] lowercaseString]];
  if (plugIn == nil) {
    return nil;
  }
  NSDate *started = [NSDate date];
  NSImage *image = nil;
  @try {
    image = [plugIn previewImageForPath:path maximumSize:size];
  }
  @catch (NSException *e) {
    NSLog(@"previewer for %@ failed: %@", path, [e reason]);
    image = nil;
  }
  /* Past the limit the file keeps its generic picture. */
  return [image isKindOfClass:[NSImage class]] &&
                 -[started timeIntervalSinceNow] <= GWPreviewPlugInLimit
             ? image
             : nil;
}

@end
