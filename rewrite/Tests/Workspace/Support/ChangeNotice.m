/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Posts the file system change notice the way the operations do: from ARC
 * code, with its info made there.  The runtime over-releases a notice's
 * info that code without ARC made once an ARC observer reads it. */

#import <GWCore/GWCore.h>

void PostFileSystemChange(NSString *source, NSArray *originalNames)
{
  [[NSNotificationCenter defaultCenter] postNotificationName:GWFileSystemDidChangeNotification
                                                      object:nil
                                                    userInfo:@{
                                                      GWFileSystemSourceKey : source,
                                                      GWFileSystemOrigFilesKey : originalNames
                                                    }];
}
