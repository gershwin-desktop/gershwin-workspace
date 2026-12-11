/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* Smart folders: searches kept in .savedSearch files, which other file
 * managers read too, shown in a folder window like a folder, and some of
 * them listed in the sidebar. */

#ifndef GW_SMART_FOLDERS_H
#define GW_SMART_FOLDERS_H

#import <Foundation/Foundation.h>

@class GWSearchQuery;

/* Posted when the smart folders listed in the sidebar change. */
extern NSString *const GWSmartFoldersSidebarDidChangeNotification;

/* The sidebar's list with a smart folder added last, or taken out. */
NSArray *GWSmartFoldersSidebarPaths(NSArray *paths, NSString *path, BOOL shown);

@interface GWSmartFolders : NSObject

/* Where smart folders are saved: Library/Saved Searches in the home folder. */
+ (NSString *)savedSearchesDirectory;

/* The smart folders listed in the sidebar, those whose file is still there. */
+ (NSArray *)sidebarPaths;
+ (void)setPath:(NSString *)path shownInSidebar:(BOOL)shown;

#ifdef HAVE_MDKIT
/* The search a smart folder does, as a folder window's search bar shows
 * it; nil, with the reason in error, for a file no search bar can show. */
+ (GWSearchQuery *)queryOfSmartFolderAtPath:(NSString *)path error:(NSString **)error;

/* Writes the search as a smart folder; NO, with the reason in error, for a
 * search a smart folder cannot hold. */
+ (BOOL)writeQuery:(GWSearchQuery *)query toPath:(NSString *)path error:(NSString **)error;

/* Tells that a smart folder cannot be shown, and why. */
+ (void)reportSmartFolderAtPath:(NSString *)path cannotBeShown:(NSString *)reason;

/* Turns live search folders (.lsf) of earlier versions into smart folders
 * in dir; the paths of those written.  One a smart folder cannot hold is
 * left as it is. */
+ (NSArray *)convertLiveSearchFolders:(NSArray *)paths intoDirectory:(NSString *)dir;

/* Does that once for the live search folders earlier versions kept a list
 * of, and lists the smart folders in the sidebar as those were. */
+ (void)migrateLiveSearchFolders;

/* Asks where to save the search, and whether to list it in the sidebar,
 * and saves it there; the file's path, or nil when nothing was saved. */
+ (NSString *)saveQueryWithPanel:(GWSearchQuery *)query suggestedName:(NSString *)name;
#endif

@end

#endif /* GW_SMART_FOLDERS_H */
