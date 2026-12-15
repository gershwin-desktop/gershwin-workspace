/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

#import <Foundation/Foundation.h>

@class GWToolRun;

/**
 * Keeps the application list (make_services) current while Workspace
 * runs, without watching any folder: an application the file manager
 * shows or Workspace launches is registered when the list does not know
 * it yet or its Info.plist changed since the list was written. The list
 * is then rebuilt once and every running application is told to read it
 * again, so Open With and document icons know the application. An
 * application deleted since is left out of a menu that is about to open,
 * and the list is rebuilt without it.
 */
@interface GWApplicationRegistry : NSObject
{
  NSString *_listPath;
  NSString *_toolPath;
  NSDate *_listDate;
  NSDictionary *_listedApplications;
  NSSet *_listedPaths;
  NSMutableDictionary *_noted;
  NSMutableSet *_missingNoted;
  NSTimer *_debounceTimer;
  BOOL _updatePending;
  GWToolRun *_rebuild;
  NSString *_rebuildTool;
}

/** The list make_services writes for this user. */
+ (NSString *)defaultListPath;

/** toolPath is make_services, run to rebuild the list at listPath. */
- (instancetype)initWithListPath:(NSString *)listPath
                    servicesTool:(NSString *)toolPath;

/**
 * YES when the application at appPath (a bundle or an AppImage) is not in
 * the list, or its Info.plist is newer than the list.
 */
- (BOOL)needsRegistering:(NSString *)appPath;

/**
 * Called when the file manager shows an application or Workspace launches
 * one. Schedules a rebuild if the application needs registering and was
 * not already asked for in its present state; returns YES then.
 */
- (BOOL)noteApplicationAtPath:(NSString *)appPath;

/**
 * appNames ("Name.app", as NSWorkspace lists them for a file type) without
 * those the list names at a path where nothing is any more. When one is
 * gone the list is rebuilt, once per state of the list.
 */
- (NSArray *)presentApplications:(NSArray *)appNames;

- (BOOL)isUpdatePending;

/**
 * Runs toolPath (make_services) without waiting for it. While a run is
 * going, further requests are gathered into one more run afterwards.
 */
- (void)rebuildWithTool:(NSString *)toolPath;

/** Tells every running application to read the application list again. */
- (void)announceApplicationsChanged;

@end
