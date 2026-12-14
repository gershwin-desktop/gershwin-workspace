/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-or-later
 */

#import "GWMenuCommands.h"
#import <AppKit/AppKit.h>

NSString * const GWGoPlaceHome = @"GWGoPlaceHome";
NSString * const GWGoPlaceComputer = @"GWGoPlaceComputer";
NSString * const GWGoPlaceApplications = @"GWGoPlaceApplications";

static BOOL GWIsExistingFolder(NSString *path)
{
  BOOL isDir = NO;

  return ([[NSFileManager defaultManager] fileExistsAtPath: path isDirectory: &isDir]
          && isDir);
}

NSString *GWTerminalFolderForPaths(NSArray *paths, NSString *shownFolder)
{
  NSString *folder = shownFolder;

  if ([paths count] > 0)
    {
      folder = [paths objectAtIndex: 0];
      if (GWIsExistingFolder(folder) == NO)
        {
          folder = [folder stringByDeletingLastPathComponent];
        }
    }
  if ([folder length] == 0 || GWIsExistingFolder(folder) == NO)
    {
      return nil;
    }
  return folder;
}

static NSString *applicationsFolder(NSSearchPathDomainMask domain)
{
  NSArray *dirs = NSSearchPathForDirectoriesInDomains(NSApplicationDirectory, domain, YES);

  return [dirs count] > 0 ? [dirs objectAtIndex: 0] : nil;
}

NSString *GWCounterpartOfPath(NSString *path)
{
  NSString *p = [path stringByStandardizingPath];
  NSString *home = [NSHomeDirectory() stringByStandardizingPath];
  NSString *userApps = [applicationsFolder(NSUserDomainMask) stringByStandardizingPath];
  NSString *systemApps = [applicationsFolder(NSSystemDomainMask) stringByStandardizingPath];

  if ([p isEqual: home])
    {
      return @"/";
    }
  if ([p isEqual: @"/"])
    {
      return home;
    }
  if (userApps != nil && systemApps != nil)
    {
      if ([p isEqual: userApps])
        {
          return systemApps;
        }
      if ([p isEqual: systemApps])
        {
          return userApps;
        }
    }
  return nil;
}

NSString *GWGoPathForPlace(NSString *place, BOOL option)
{
  NSString *path = nil;

  if ([place isEqual: GWGoPlaceHome])
    {
      path = NSHomeDirectory();
    }
  else if ([place isEqual: GWGoPlaceComputer])
    {
      path = @"/";
    }
  else if ([place isEqual: GWGoPlaceApplications])
    {
      path = applicationsFolder(NSSystemDomainMask);
    }
  return (option && path != nil) ? GWCounterpartOfPath(path) : path;
}

NSString *GWApplicationPathForTypedName(NSString *typed,
                                        NSString *(^lookup)(NSString *name))
{
  NSString *name = [typed stringByTrimmingCharactersInSet:
    [NSCharacterSet whitespaceAndNewlineCharacterSet]];

  if ([name length] == 0)
    {
      return nil;
    }
  if ([name hasPrefix: @"~"] || [name isAbsolutePath])
    {
      NSString *path = [[name stringByExpandingTildeInPath] stringByStandardizingPath];

      return GWIsExistingFolder(path) ? path : nil;
    }
  if ([[name pathExtension] isEqual: @"app"])
    {
      name = [name stringByDeletingPathExtension];
    }
  return lookup(name);
}

NSMenuItem *GWOptionCounterpartItem(NSMenu *menu, NSString *key, NSUInteger mods)
{
  NSUInteger i;

  for (i = 0; i < [menu numberOfItems]; i++)
    {
      NSMenuItem *item = [menu itemAtIndex: i];
      SEL action = [item action];

      if ([item hasSubmenu])
        {
          NSMenuItem *found = GWOptionCounterpartItem([item submenu], key, mods);

          if (found != nil)
            {
              return found;
            }
          continue;
        }
      if (sel_isEqual(action, @selector(goToHome:)) == NO
          && sel_isEqual(action, @selector(goToComputer:)) == NO
          && sel_isEqual(action, @selector(goToApplications:)) == NO)
        {
          continue;
        }
      if ([[item keyEquivalent] isEqualToString: key]
          && ([item keyEquivalentModifierMask] & (NSCommandKeyMask | NSControlKeyMask)) == mods)
        {
          return item;
        }
    }
  return nil;
}
