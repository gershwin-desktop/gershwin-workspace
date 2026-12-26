/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWDockWindowMatch.h"
#import <GWCore/GWCore.h>
#import <GWPlatform/GWWindowServer.h>

NSString *GWFoldedWindowClass(NSString *name)
{
  NSMutableString *folded = [NSMutableString stringWithString:[name lowercaseString] ?: @""];
  for (NSString *gap in @[ @" ", @"-", @"_" ]) {
    [folded replaceOccurrencesOfString:gap
                            withString:@""
                               options:0
                                 range:NSMakeRange(0, [folded length])];
  }
  return folded;
}

NSArray *GWWindowClassNamesOfBundle(NSString *path)
{
  NSMutableArray *names = [NSMutableArray array];
  NSString *name = [[path lastPathComponent] stringByDeletingPathExtension];
  if ([name length] > 0) {
    [names addObject:GWFoldedWindowClass(name)];
  }
  NSDictionary *info = GWBundleInfoAtPath(path);
  /* The wrapper maker writes the class of the program a wrapper starts
   * under GSX11WindowClass; bundles of our own may declare GWWindowClass. */
  for (NSString *key in @[ @"GWWindowClass", @"GSX11WindowClass" ]) {
    id declared = [info objectForKey:key];
    if ([declared isKindOfClass:[NSString class]]) {
      declared = [NSArray arrayWithObject:declared];
    }
    if (![declared isKindOfClass:[NSArray class]]) {
      continue;
    }
    for (id entry in declared) {
      if ([entry isKindOfClass:[NSString class]] && [entry length] > 0) {
        [names addObject:GWFoldedWindowClass(entry)];
      }
    }
  }
  return names;
}

int GWProcessOfWindowNamed(NSArray *windows, NSArray *names)
{
  if ([names count] == 0) {
    return 0;
  }
  for (GWClientWindow *window in windows) {
    /* Tooltips, splash screens and helpers never identify an
     * application, and a title alone never does (S-PLAT-502). */
    if (window.skipsTaskbar || window.pid <= 0) {
      continue;
    }
    if ([names containsObject:GWFoldedWindowClass(window.windowClass)] ||
        [names containsObject:GWFoldedWindowClass(window.windowInstance)]) {
      return window.pid;
    }
  }
  return 0;
}

/* (T-039) */
BOOL GWBundleAsksForNoDockTile(NSString *path)
{
  NSDictionary *info = GWBundleInfoAtPath(path);
  if ([[[info objectForKey:@"GSSuppressAppIcon"] description] boolValue]) {
    return YES;
  }
  NSString *domain = [info objectForKey:@"CFBundleIdentifier"]
                         ?: ([info objectForKey:@"NSExecutable"]
                                 ?: [[path lastPathComponent] stringByDeletingPathExtension]);
  NSDictionary *defaults = [[NSUserDefaults standardUserDefaults] persistentDomainForName:domain];
  return [[[defaults objectForKey:@"GSSuppressAppIcon"] description] boolValue];
}
