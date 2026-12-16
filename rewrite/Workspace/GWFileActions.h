/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The file changes the viewers start.  Until the operations engine of
 * Operations.md is wired to the windows these run at once on the main
 * thread; the views never create icons themselves, they follow the folder
 * models (S-CORE-091). */

#import <AppKit/AppKit.h>
#import <GWCore/GWCore.h>

@interface GWFileActions : NSObject
/* Move, copy or link paths into folder (NSDragOperationMove, Copy, Link). */
+ (BOOL)perform:(NSDragOperation)operation
          paths:(NSArray *)paths
       toFolder:(NSString *)folder
          error:(NSString **)error;
/* "name copy.ext", then "name copy 2.ext" and so on. */
+ (NSArray *)duplicatePaths:(NSArray *)paths;
+ (BOOL)setLabel:(GWLabel)label ofPath:(NSString *)path;
/* "untitled folder", numbered when taken; answers the new path. */
+ (NSString *)newFolderIn:(NSString *)folder;
+ (BOOL)compressPaths:(NSArray *)paths;
+ (BOOL)renamePath:(NSString *)path toName:(NSString *)name error:(NSString **)error;
/* The freedesktop Trash of the home folder. */
+ (BOOL)moveToTrash:(NSArray *)paths;
/* A folder that shows as one item: an application or other bundle. */
+ (BOOL)isPackage:(NSString *)path;
@end
