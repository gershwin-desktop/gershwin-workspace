/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* Dock+NodeRepContainer.m - the Dock as the container of its icons: finding, adding and
 * removing the icons of paths, and following changes to them. */

#include "config.h"
#import <AppKit/AppKit.h>
#import "DockPrivate.h"
#import "DockIcon.h"
#import "FSNodeRep.h"
#import "Workspace.h"

@implementation Dock (NodeRepContainer)

- (void)nodeContentsDidChange:(NSDictionary *)info
{
  NSString *operation = [info objectForKey: @"operation"];
	NSString *source = [info objectForKey: @"source"];	  
	NSString *destination = [info objectForKey: @"destination"];	 
	NSArray *files = [info objectForKey: @"files"];	 
  NSUInteger i, count;
  
  if ([operation isEqual: NSWorkspaceMoveOperation]
        || [operation isEqual: NSWorkspaceDestroyOperation]
		    || [operation isEqual: NSWorkspaceRecycleOperation]
        || [operation isEqual: @"WorkspaceRenameOperation"]) {
    count = [icons count];
    
    for (i = 0; i < count; i++) {
      DockIcon *icon = [icons objectAtIndex: i];
      FSNode *node = [icon node];
      
      if ([source isEqual: [node parentPath]]) {
        if ([files containsObject: [node name]]) {
          if ([icon isSpecialIcon] == NO) {
            [self removeIcon: icon];
            count--;
            i--;
          }
        }
      }
    }
  }  
  
  if ([operation isEqual: NSWorkspaceMoveOperation]
      || [operation isEqual: NSWorkspaceCopyOperation]
			|| [operation isEqual: NSWorkspaceRecycleOperation]) { 
    DockIcon *icon = [self trashIcon];
    NSString *trashPath = [[icon node] path];
    
    if ([destination isEqual: trashPath]) {
      [icon setTrashFull: YES];
    }
  }

  if ([operation isEqual: @"WorkspaceRecycleOutOperation"]
			    || [operation isEqual: @"WorkspaceemptyTrashOperation"]
          || [operation isEqual: NSWorkspaceMoveOperation]
          || [operation isEqual: NSWorkspaceDestroyOperation]) { 
    DockIcon *icon = [self trashIcon];
    FSNode *node = [icon node];
    NSString *trashPath = [node path];
    NSString *basePath;
    
    if ([operation isEqual: @"WorkspaceemptyTrashOperation"]
                || [operation isEqual: NSWorkspaceDestroyOperation]) { 
      basePath = destination;  
    } else {
      basePath = source;  
    }
    
    if ([basePath isEqual: trashPath]) {
      [icon updateTrashFull];
    }
  }
}

/* An application whose path went away leaves the Dock, unless it comes
 * back within a second (a rename in place, an update). */
- (void)checkRemovedAppsAtPaths:(NSArray *)paths
{
  NSEnumerator *e = [[NSArray arrayWithArray: icons] objectEnumerator];
  DockIcon *icon;

  while ((icon = [e nextObject]) != nil) {
    if ([icon isSpecialIcon] == NO && [paths containsObject: [[icon node] path]]) {
      [NSTimer scheduledTimerWithTimeInterval: 1.0
                                       target: self
                                     selector: @selector(checkRemovedApp:)
                                     userInfo: icon
                                      repeats: NO];
    }
  }
}

- (void)watchedPathChanged:(NSDictionary *)info
{
  CREATE_AUTORELEASE_POOL(arp);
  NSString *event = [info objectForKey: @"event"];
  NSString *path = [info objectForKey: @"path"];

  if ([event isEqual: @"GWWatchedPathDeleted"]) {
    [self checkRemovedAppsAtPaths: [NSArray arrayWithObject: path]];
  } else if ([event isEqual: @"GWWatchedPathRenamed"]) {
    /* A watched path was moved away. */
    NSString *oldpath = [info objectForKey: @"oldpath"];

    if (oldpath) {
      [self checkRemovedAppsAtPaths: [NSArray arrayWithObject: oldpath]];
    }
  } else if ([event isEqual: @"GWFileDeletedInWatchedDirectory"]) {
    NSMutableArray *paths = [NSMutableArray array];
    NSEnumerator *e = [[info objectForKey: @"files"] objectEnumerator];
    NSString *fname;

    while ((fname = [e nextObject]) != nil) {
      [paths addObject: [path stringByAppendingPathComponent: fname]];
    }
    [self checkRemovedAppsAtPaths: paths];
    if ([path isEqual: [manager trashPath]]) {
      [[self trashIcon] updateTrashFull];
    }
  } else if ([event isEqual: @"GWFileCreatedInWatchedDirectory"]) {
    if ([path isEqual: [manager trashPath]]) {
      [[self trashIcon] updateTrashFull];
    }
  }

  RELEASE (arp);
}

- (void)unselectOtherReps:(id)arep
{
  NSUInteger i;
  
  for (i = 0; i < [icons count]; i++) {
    DockIcon *icon = [icons objectAtIndex: i];    

    if (icon != arep) {
      [icon unselect];
    }
  }
}

- (FSNSelectionMask)selectionMask
{
  return NSSingleSelectionMask;
}

- (void)setBackgroundColor:(NSColor *)acolor
{
  NSColor *hlgtcolor = [acolor highlightWithLevel: 0.2];
  NSUInteger i;
  
  for (i = 0; i < [icons count]; i++)
    [[icons objectAtIndex: i] setHighlightColor: hlgtcolor];
  
  ASSIGN (backColor, hlgtcolor);
  if ([self superview]) {
    [self tile];
  }
}

- (NSColor *)backgroundColor
{
  return backColor;
}

- (NSColor *)textColor
{
  return [NSColor controlTextColor];
}

- (NSColor *)disabledTextColor
{
  return [NSColor disabledControlTextColor];
}

- (void)dragMountpointStarted:(NSNotification *)notification
{
  NSUInteger i;
  BOOL allAreMountpoints = NO;
  
  if ([notification userInfo]) {
    NSNumber *value = [[notification userInfo] objectForKey: @"allAreMountpoints"];
    if (value) {
      allAreMountpoints = [value boolValue];
    }
  }

  /* Update all trash icons with the drag state */
  for (i = 0; i < [icons count]; i++) {
    DockIcon *icon = [icons objectAtIndex: i];
    if ([icon isTrashIcon]) {
      [icon setIsDragMountpointOnly: allAreMountpoints];
    }
  }
}

- (void)dragMountpointEnded:(NSNotification *)notification
{
  NSUInteger i;
  
  /* Reset the mountpoint flag on all trash icons */
  for (i = 0; i < [icons count]; i++) {
    DockIcon *icon = [icons objectAtIndex: i];
    if ([icon isTrashIcon]) {
      [icon setIsDragMountpointOnly: NO];
    }
  }
}

- (BOOL)allPathsAreMountpoints:(NSArray *)paths
{
  NSWorkspace *workspace = [NSWorkspace sharedWorkspace];
  NSArray *volumePaths = [workspace mountedLocalVolumePaths];
  NSSet *extraVolumes = [[FSNodeRep sharedInstance] volumes];
  NSUInteger i;

  if ([paths count] == 0) {
    return NO;
  }

  for (i = 0; i < [paths count]; i++) {
    NSString *path = [paths objectAtIndex: i];
    if ((![volumePaths containsObject: path]) && (![extraVolumes containsObject: path])) {
      return NO;
    }
  }

  return YES;
}

@end
