/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The searches the sidebar lists (S-SRCH-505): the built-in searches under
 * "Search For" and the saved searches the user chose to list. */

#import <Foundation/Foundation.h>
#import <GWCore/GWCore.h>

/* Posted when the listed saved searches change, so every sidebar updates. */
extern NSString *const GWSidebarSearchesDidChangeNotification;

/* The listed saved searches, in order; a file that has gone is left out. */
NSArray *GWSidebarSavedSearchPaths(void);
void GWSidebarAddSavedSearch(NSString *path);
void GWSidebarRemoveSavedSearch(NSString *path);
/* Once: the live search folders of earlier versions, listed under the
 * defaults key lsfolders_paths, become listed saved searches
 * (S-SRCH-506). */
void GWSidebarConvertLiveSearchFolders(void);

/* The titles of the built-in searches, in sidebar order. */
NSArray *GWSidebarBuiltInSearchTitles(void);
/* The search a title stands for, made now so its dates are those of this
 * moment (S-SRCH-230); it looks through the home folder. */
GWSearchSpec *GWSidebarBuiltInSearch(NSString *title, NSDate *now);
