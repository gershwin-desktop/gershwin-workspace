/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWFileActions.h"
#import "GWOperations.h"

@implementation GWFileActions

+ (BOOL)perform:(NSDragOperation)operation
          paths:(NSArray *)paths
       toFolder:(NSString *)folder
          error:(NSString **)error
{
  return [[GWOperations sharedOperations] transferPaths:paths
                                               toFolder:folder
                                              operation:operation
                                                  error:error];
}

+ (NSArray *)duplicatePaths:(NSArray *)paths
{
  [[GWOperations sharedOperations] duplicatePaths:paths];
  return @[];
}

+ (BOOL)setLabel:(GWLabel)label ofPath:(NSString *)path
{
  return [GWOperations setLabel:label ofPath:path];
}

+ (NSString *)newFolderIn:(NSString *)folder
{
  [[GWOperations sharedOperations] newFolderIn:folder completion:nil];
  return nil;
}

+ (BOOL)compressPaths:(NSArray *)paths
{
  return [GWOperations compressPaths:paths];
}

+ (BOOL)renamePath:(NSString *)path toName:(NSString *)name error:(NSString **)error
{
  return [[GWOperations sharedOperations] renamePath:path toName:name error:error];
}

+ (BOOL)moveToTrash:(NSArray *)paths
{
  [[GWOperations sharedOperations] trashPaths:paths];
  return YES;
}

+ (BOOL)isPackage:(NSString *)path
{
  return [GWOperations isPackage:path];
}

@end
