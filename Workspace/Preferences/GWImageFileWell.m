/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "GWImageFileWell.h"

@implementation GWImageFileWell

+ (NSString *)imageFileOnPasteboard:(NSPasteboard *)pb
{
  NSArray *paths;
  NSString *path;

  if ([[pb types] containsObject:NSFilenamesPboardType] == NO) {
    return nil;
  }
  paths = [pb propertyListForType:NSFilenamesPboardType];
  if ([paths isKindOfClass:[NSArray class]] == NO || [paths count] != 1) {
    return nil;
  }
  path = [paths objectAtIndex:0];
  if ([path isKindOfClass:[NSString class]] == NO ||
      [[NSImage imageFileTypes] containsObject:[[path pathExtension] lowercaseString]] == NO) {
    return nil;
  }
  return path;
}

- (void)dealloc
{
  [_droppedPath release];
  [super dealloc];
}

- (NSString *)droppedPath
{
  return _droppedPath;
}

/* Files only: NSImageView registers for picture data, which the desktop
 * could not keep. */
- (void)setEditable:(BOOL)flag
{
  [super setEditable:flag];
  if (flag) {
    [self registerForDraggedTypes:[NSArray arrayWithObject:NSFilenamesPboardType]];
  }
}

- (NSDragOperation)draggingEntered:(id<NSDraggingInfo>)sender
{
  if ([self isEditable] && [self isEnabled] &&
      [[self class] imageFileOnPasteboard:[sender draggingPasteboard]] != nil) {
    return NSDragOperationCopy;
  }
  return NSDragOperationNone;
}

- (NSDragOperation)draggingUpdated:(id<NSDraggingInfo>)sender
{
  return [self draggingEntered:sender];
}

- (BOOL)prepareForDragOperation:(id<NSDraggingInfo>)sender
{
  return [self draggingEntered:sender] != NSDragOperationNone;
}

/* The file is only named here; whoever the action goes to decides whether
 * to show it, as it does for one chosen in the open panel. */
- (BOOL)performDragOperation:(id<NSDraggingInfo>)sender
{
  NSString *path = [[self class] imageFileOnPasteboard:[sender draggingPasteboard]];

  if (path == nil) {
    return NO;
  }
  ASSIGN(_droppedPath, path);
  [self sendAction:[self action] to:[self target]];
  return YES;
}

@end
