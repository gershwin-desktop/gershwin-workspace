/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The old entry points of the desktop, kept only until it calls
 * GWOperations itself.  Every call goes to the operations engine; nothing
 * here touches files. */

#import <AppKit/AppKit.h>
#import <GWCore/GWCore.h>

@interface GWFileActions : NSObject
+ (BOOL)perform:(NSDragOperation)operation
          paths:(NSArray *)paths
       toFolder:(NSString *)folder
          error:(NSString **)error;
+ (NSArray *)duplicatePaths:(NSArray *)paths;
+ (BOOL)setLabel:(GWLabel)label ofPath:(NSString *)path;
/* Starts making the folder; answers nil, the folder appears through the
 * folder model. */
+ (NSString *)newFolderIn:(NSString *)folder;
+ (BOOL)compressPaths:(NSArray *)paths;
+ (BOOL)renamePath:(NSString *)path toName:(NSString *)name error:(NSString **)error;
+ (BOOL)moveToTrash:(NSArray *)paths;
+ (BOOL)isPackage:(NSString *)path;
@end
