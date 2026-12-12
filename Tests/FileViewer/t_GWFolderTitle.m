/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* A folder window is titled with what the folder goes by: the Trash as the
 * Trash, not by the hidden folder that holds it, a disk by its name, any
 * other folder by its own name. */

#import "Testing.h"
#import <Foundation/Foundation.h>

#include "../../Workspace/FileViewer/GWFolderTitle.m"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSString *trash = [NSHomeDirectory() stringByAppendingPathComponent:@".Trash"];
  NSString *docs = [NSTemporaryDirectory() stringByAppendingPathComponent:@"Reports"];

  PASS([GWFolderTitle([FSNode nodeWithPath:trash], trash)
           isEqual:NSLocalizedString(@"Recycler", @"")],
       "the Trash is titled as the Trash");
  PASS([GWFolderTitle([FSNode nodeWithPath:docs], trash) isEqual:@"Reports"],
       "a folder by its name");
  PASS([GWFolderTitle([FSNode nodeWithPath:@"/"], trash) isEqual:[[FSNode nodeWithPath:@"/"] name]],
       "a disk by the name it goes by");

  [arp release];
  return 0;
}
