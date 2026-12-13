/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* A file operation rebuilds the sidebar only when it changes what the
 * sidebar lists: a disk mounted or ejected, a listed place or a folder
 * holding one moved or removed, or something new where places and disks
 * appear.  Copying a file into a folder of its own changes none of that. */

#import "Testing.h"
#import <Foundation/Foundation.h>

#include "../../Workspace/FileViewer/GWSidebarChanges.m"

static NSDictionary *op(NSString *operation, NSString *source, NSString *destination,
                        NSString *file)
{
  return [NSDictionary dictionaryWithObjectsAndKeys:operation, @"operation", source, @"source",
                                                    destination, @"destination",
                                                    [NSArray arrayWithObject:file], @"files",
                                                    nil];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSArray *shown = [NSArray arrayWithObjects:@"/home/u", @"/home/u/Desktop", @"/home/u/Documents",
                                             @"/media/Stick", nil];
  NSArray *roots = [NSArray arrayWithObject:@"/media"];

  PASS(GWSidebarChangeAffects(op(@"UnmountOperation", @"/media", @"/media", @"Stick"), shown,
                              roots),
       "ejecting a disk changes the sidebar");
  PASS(GWSidebarChangeAffects(op(@"MountOperation", @"/mnt", @"/mnt", @"Disk"), shown, roots),
       "mounting a disk changes the sidebar");
  PASS(GWSidebarChangeAffects(op(@"NSWorkspaceMoveOperation", @"/home/u", @"/tmp", @"Documents"),
                              shown, roots),
       "moving a listed place away changes the sidebar");
  PASS(GWSidebarChangeAffects(op(@"NSWorkspaceRecycleOperation", @"/home", @"/home/u/.Trash", @"u"),
                              shown, roots),
       "removing a folder that holds a listed place changes the sidebar");
  PASS(GWSidebarChangeAffects(op(@"NSWorkspaceCreateDirOperation", @"/home/u", @"/home/u", @"Music"),
                              shown, roots),
       "a new folder next to the listed places changes the sidebar");
  PASS(GWSidebarChangeAffects(op(@"NSWorkspaceCopyOperation", @"/tmp", @"/media", @"Folder"),
                              shown, roots),
       "something new in a mount root changes the sidebar");

  PASS(GWSidebarChangeAffects(op(@"NSWorkspaceCopyOperation", @"/home/u/Documents",
                                 @"/home/u/Documents/Old", @"a.txt"),
                              shown, roots) == NO,
       "copying a file between folders inside a place leaves the sidebar alone");
  PASS(GWSidebarChangeAffects(op(@"NSWorkspaceDestroyOperation", @"/media/Stick/Photos",
                                 @"/media/Stick/Photos", @"b.jpg"),
                              shown, roots) == NO,
       "deleting a file on a disk leaves the sidebar alone");
  PASS(GWSidebarChangeAffects(op(@"NSWorkspaceMoveOperation", @"/home/u/Documentsx", @"/tmp",
                                 @"c"),
                              shown, roots) == NO,
       "a folder whose name only starts like a place's is not that place");
  PASS(GWSidebarChangeAffects(nil, shown, roots) == NO, "no operation changes nothing");

  [arp release];
  return 0;
}
