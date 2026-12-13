/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* Dock+Dragging.m - files, folders and applications dropped onto the Dock and its
 * icons. */

#include "config.h"
#import <AppKit/AppKit.h>
#import "DockPrivate.h"
#import "DockIcon.h"
#import "Workspace.h"
#import "X11AppSupport.h"
#import "FSNFunctions.h"

@implementation Dock (DraggingDestination)

/* The paths of a drag that could be kept in the Dock: folders, and only
 * folders, from outside it. */
- (NSArray *)draggedFolderPaths:(id <NSDraggingInfo>)sender
{
  NSPasteboard *pb = [sender draggingPasteboard];
  NSArray *paths;
  NSUInteger i;

  if (dndSourceIcon != nil || [[pb types] containsObject: @"DockIconPboardType"])
    return nil;

  paths = [FSNSpringLoader draggedPathsOfDraggingInfo: sender];
  if ([paths count] == 0)
    return nil;

  for (i = 0; i < [paths count]; i++)
    {
      FSNode *nd = [FSNode nodeWithPath: [paths objectAtIndex: i]];

      if ([nd isDirectory] == NO || [nd isPackage])
        return nil;
    }

  return paths;
}

/* Where dragged folders would be kept with the pointer at p, or -1 when
 * letting go there does something else.  The middle of a folder takes the
 * items into it and the middle of the Trash throws them away; between
 * icons they are kept.  Among the applications they can only be kept at
 * the start of the folders. */
- (NSInteger)folderInsertionIndexAtPoint:(NSPoint)p
{
  NSUInteger docs = [self firstDocumentIndex];
  DockIcon *icon;
  NSRect r;
  CGFloat along;
  NSUInteger i;

  /* The gap the icons moved apart for stays: the pointer is in it. */
  if (folderTargetIndex != -1 && NSPointInRect(p, folderGapRect))
    return folderTargetIndex;
  if (NSPointInRect(p, dividerRect))
    return docs;

  icon = [self iconContainingPoint: p];
  if (icon == nil || [icon isWsIcon])
    return -1;

  i = [icons indexOfObjectIdenticalTo: icon];
  r = [icon frame];
  /* How far into the icon the pointer is, in the order the icons go. */
  along = (position == DockPositionBottom)
    ? (p.x - NSMinX(r)) / NSWidth(r)
    : (NSMaxY(r) - p.y) / NSHeight(r);

  if ([icon isFolderIcon])
    {
      if (along < 0.25)
        return i;
      if (along > 0.75)
        return i + 1;
      return -1;
    }
  if ([icon isTrashIcon])
    return (along < 0.25) ? (NSInteger)i : -1;

  return (along < 0.25 || along > 0.75) ? (NSInteger)docs : -1;
}

/* Opens or moves the gap for dragged folders.  Returns whether the drag is
 * over a place that keeps them. */
- (BOOL)trackFolderInsertion:(id <NSDraggingInfo>)sender
{
  NSInteger index = -1;

  if ([self draggedFolderPaths: sender] != nil)
    index = [self folderInsertionIndexAtPoint:
                    [self convertPoint: [sender draggingLocation] fromView: nil]];

  if (index != folderTargetIndex)
    {
      folderTargetIndex = index;
      [self tile];
    }

  return (index != -1);
}

/* The Dock keeps a reference to the folder; nothing is moved or copied. */
- (NSDragOperation)keepingOperation:(id <NSDraggingInfo>)sender
{
  NSDragOperation mask = [sender draggingSourceOperationMask];

  if (mask & NSDragOperationLink)
    return NSDragOperationLink;
  if (mask & NSDragOperationGeneric)
    return NSDragOperationGeneric;
  return mask & NSDragOperationCopy;
}

- (void)keepDraggedFolders:(id <NSDraggingInfo>)sender
{
  NSArray *paths = [self draggedFolderPaths: sender];
  NSInteger index = folderTargetIndex;
  NSUInteger i;

  folderTargetIndex = -1;

  for (i = 0; i < [paths count]; i++)
    {
      NSString *path = [paths objectAtIndex: i];
      DockIcon *kept = [self folderIconForPath: path];

      if (kept != nil)
        {
          /* Already in the Dock: it moves to where it was dropped. */
          NSUInteger at = [icons indexOfObjectIdenticalTo: kept];

          RETAIN (kept);
          [icons removeObjectAtIndex: at];
          if ((NSInteger)at < index)
            index--;
          [icons insertObject: kept atIndex: index];
          RELEASE (kept);
          index++;
        }
      else if ([self addFolderIconAtPath: path atIndex: index] != nil)
        {
          index++;
        }
    }

  [self saveDockConfiguration];
}

/* Applications and folders each keep to their own side of the divider. */
- (BOOL)icon:(DockIcon *)a sharesSectionWith:(DockIcon *)b
{
  return ([a isFolderIcon] && [b isFolderIcon])
    || ([a isApplicationIcon] && [b isApplicationIcon]);
}

/* A dragged application is added after the application under the pointer,
 * or after the last one when the pointer is past them. */
- (NSInteger)applicationTargetIndexForIndex:(NSUInteger)index
{
  NSUInteger docs = [self firstDocumentIndex];

  return (index < docs) ? (NSInteger)index : (NSInteger)docs - 1;
}

/* A file drag resting on an icon springs it open: a running application
 * comes to the front, the Workspace icon opens the System Disk, a folder
 * opens. */
- (void)trackSpringForDrag:(id <NSDraggingInfo>)sender
{
  NSPoint p = [self convertPoint: [sender draggingLocation] fromView: nil];
  DockIcon *icon = nil;
  FSNode *springNode;

  /* Between icons, where a folder is about to be kept, nothing opens. */
  if (folderTargetIndex == -1)
    icon = [self iconContainingPoint: p];

  if (icon != springIcon)
    {
      [[FSNSpringLoader sharedLoader] pointerLeftView: springIcon];
      springIcon = icon;
    }

  if (icon == nil || [icon isTrashIcon])
    return;

  springNode = [icon isWsIcon] ? [FSNode nodeWithPath: path_separator()]
                               : [icon node];

  [[FSNSpringLoader sharedLoader]
    pointerRestsOnNode: springNode
                inView: icon
               flasher: icon
          draggedPaths: [FSNSpringLoader draggedPathsOfDraggingInfo: sender]];
}

- (void)leaveSpringIcon
{
  [[FSNSpringLoader sharedLoader] pointerLeftView: springIcon];
  springIcon = nil;
}

- (NSDragOperation)draggingEntered:(id <NSDraggingInfo>)sender
{
  /* A drag needs the Dock as it lies: the gap for the dragged item is
   * opened in the plain layout, not around the pointer. */
  [self endMagnification];

  NSPoint location = [sender draggingLocation];
  DockIcon *icon;
  NSUInteger i;
        
  isDragTarget = YES;  
  targetIndex = -1;
  targetRect = NSZeroRect;
  dragdelay = 0;
  
  /* Reset mountpoint flag on all trash icons at the start */
  for (i = 0; i < [icons count]; i++) {
    DockIcon *trashIcon = [icons objectAtIndex: i];
    if ([trashIcon isTrashIcon]) {
      [trashIcon setIsDragMountpointOnly: NO];
    }
  }

  if ([self trackFolderInsertion: sender]) {
    return [self keepingOperation: sender];
  }

  location = [self convertPoint: location fromView: nil];
  icon = [self iconContainingPoint: location];
                 
  if (icon) {
    NSUInteger index = [icons indexOfObjectIdenticalTo: icon];
        
    if (dndSourceIcon && ([sender draggingSource] == dndSourceIcon)) {
      if ((icon != dndSourceIcon)
          && [self icon: icon sharesSectionWith: dndSourceIcon]) {
        RETAIN (dndSourceIcon);
        [icons removeObject: dndSourceIcon];
        [icons insertObject: dndSourceIcon atIndex: index];
        RELEASE (dndSourceIcon);
        [self tile];  
        return NSDragOperationMove;    
      }

    } else {
      NSPasteboard *pb = [sender draggingPasteboard];
      
      if ([[pb types] containsObject: @"DockIconPboardType"]) {
        if ([icon isTrashIcon] == NO) {
          targetIndex = [self applicationTargetIndexForIndex: index];
          return NSDragOperationMove;
        }
        
      } else if ([[pb types] containsObject: NSFilenamesPboardType]) {
        NSArray *sourcePaths = [pb propertyListForType: NSFilenamesPboardType];
        
        if (!sourcePaths || [sourcePaths count] == 0) {
          return NSDragOperationNone;
        }
        
        NSString *path = [sourcePaths objectAtIndex: 0];
        FSNode *node = [FSNode nodeWithPath: path];
      
        if ([node isApplication] && ([icon isSpecialIcon] == NO)) {
          NSUInteger i;
          
          for (i = 0; i < [icons count]; i++) {
            if ([[[icons objectAtIndex: i] node] isEqualToNode: node]) {
              isDragTarget = NO;
              return NSDragOperationNone;
            }
          }
          
          targetIndex = [self applicationTargetIndexForIndex: index];
          /* Decide operation based on source writability */
          {
            NSString *fromPath = [path stringByDeletingLastPathComponent];
            NSDragOperation sourceDragMask = [sender draggingSourceOperationMask];
            forceCopy = NO;

            if (sourceDragMask & NSDragOperationMove)
              {
                if ([[NSFileManager defaultManager] isWritableFileAtPath: fromPath])
                  {
                    return NSDragOperationMove;
                  }
                forceCopy = YES;
                return NSDragOperationCopy;
              }
            if (sourceDragMask & NSDragOperationCopy)
              {
                return NSDragOperationCopy;
              }
            if (sourceDragMask & NSDragOperationLink)
              {
                return NSDragOperationLink;
              }
          }
          
        } else {
          if ([icon acceptsDraggedPaths: sourcePaths]) {
            /* If dragging over Trash icon with only mountpoints, mark it */
            if ([icon isTrashIcon]) {
              if ([self allPathsAreMountpoints: sourcePaths]) {
                [icon setIsDragMountpointOnly: YES];
              } else {
                [icon setIsDragMountpointOnly: NO];
              }
            }
            {
              NSString *fromPath = [[sourcePaths objectAtIndex: 0] stringByDeletingLastPathComponent];
              NSDragOperation sourceDragMask = [sender draggingSourceOperationMask];
              forceCopy = NO;

              if (sourceDragMask & NSDragOperationMove)
                {
                  if ([[NSFileManager defaultManager] isWritableFileAtPath: fromPath])
                    {
                      return NSDragOperationMove;
                    }
                  forceCopy = YES;
                  return NSDragOperationCopy;
                }
              if (sourceDragMask & NSDragOperationCopy)
                {
                  return NSDragOperationCopy;
                }
              if (sourceDragMask & NSDragOperationLink)
                {
                  return NSDragOperationLink;
                }
            }
          } else {
            /* Reset flag if icon rejects the drag */
            if ([icon isTrashIcon]) {
              [icon setIsDragMountpointOnly: NO];
            }
            [icon showDropHighlight: NO];
          }
        }
      }
    }
  }

  isDragTarget = NO;    
  forceCopy = NO;
  return NSDragOperationNone;
}

- (NSDragOperation)draggingUpdated:(id <NSDraggingInfo>)sender
{
  NSPoint location;
  DockIcon *icon;
  BOOL keeping = [self trackFolderInsertion: sender];

  [self trackSpringForDrag: sender];

  if (keeping) {
    isDragTarget = YES;
    [self unselectOtherReps: nil];
    return [self keepingOperation: sender];
  }
 
  if (dragdelay < 2) {
    dragdelay++;
    return NSDragOperationNone;
  }
  
  isDragTarget = YES;  
  location = [sender draggingLocation];  
  icon = [self iconContainingPoint: location];
 
  if (targetIndex != -1) {
    if (NSEqualRects(targetRect, NSZeroRect)) {
      [self tile];
      return NSDragOperationMove;
    }
  }

  if (targetIndex != -1) {
    if (NSPointInRect(location, NSInsetRect(targetRect, 0.0, 2.0))) {
      return NSDragOperationMove;
    }
  }
  
  location = [self convertPoint: location fromView: nil];
  
  if (NSPointInRect(location, NSInsetRect(targetRect, 0.0, 2.0))) {
    return NSDragOperationMove;
  }
  
  if (icon == nil) {
    icon = [self iconContainingPoint: location];
  }
    
  if (icon) {
    NSUInteger index = [icons indexOfObjectIdenticalTo: icon];

    if (dndSourceIcon && ([sender draggingSource] == dndSourceIcon)) {
      if ((icon != dndSourceIcon)
          && [self icon: icon sharesSectionWith: dndSourceIcon]) {
        RETAIN (dndSourceIcon);
        [icons removeObject: dndSourceIcon];
        [icons insertObject: dndSourceIcon atIndex: index];
        RELEASE (dndSourceIcon);
        [self tile];
      } 
      
      return NSDragOperationMove;
    
    } else {
      NSPasteboard *pb = [sender draggingPasteboard];

      if (pb && [[pb types] containsObject: @"DockIconPboardType"]) {
        NSInteger appTarget = [self applicationTargetIndexForIndex: index];

        if ((targetIndex != appTarget) && ([icon isTrashIcon] == NO)) {
          targetIndex = appTarget;
          [self tile];
          return NSDragOperationMove;
        }

      } else if (pb && [[pb types] containsObject: NSFilenamesPboardType]) {
        NSArray *sourcePaths = [pb propertyListForType: NSFilenamesPboardType]; 
        NSString *path = [sourcePaths objectAtIndex: 0];
        FSNode *node = [FSNode nodeWithPath: path];

        if (([node isApplication] == NO) 
                          || ([node isApplication] && [icon isTrashIcon])) {
          if ([icon acceptsDraggedPaths: sourcePaths]) {
            /* If dragging over Trash icon with only mountpoints, mark it */
            if ([icon isTrashIcon] && [self allPathsAreMountpoints: sourcePaths]) {
              [icon setIsDragMountpointOnly: YES];
            } else if ([icon isTrashIcon]) {
              [icon setIsDragMountpointOnly: NO];
            }

            if (forceCopy) {
              return NSDragOperationCopy;
            }

            /* Fallback: compute based on source writability if forceCopy not set */
            {
              NSString *fromPath = [[sourcePaths objectAtIndex: 0] stringByDeletingLastPathComponent];
              NSDragOperation sourceDragMask = [sender draggingSourceOperationMask];

              if (sourceDragMask & NSDragOperationMove) {
                if ([[NSFileManager defaultManager] isWritableFileAtPath: fromPath]) {
                  return NSDragOperationMove;
                }
                forceCopy = YES;
                return NSDragOperationCopy;
              }
              if (sourceDragMask & NSDragOperationCopy) {
                return NSDragOperationCopy;
              }
              if (sourceDragMask & NSDragOperationLink) {
                return NSDragOperationLink;
              }

              return NSDragOperationNone;
            }
          } else {
            [icon showDropHighlight: NO];
          }

        } else if (([icon isTrashIcon] == NO)
                   && (targetIndex != [self applicationTargetIndexForIndex: index])) {
          targetIndex = [self applicationTargetIndexForIndex: index];
          [self tile]; 
          return NSDragOperationMove;
        } 
      }
    }   
  }

  return NSDragOperationNone;
}

- (void)draggingExited:(id <NSDraggingInfo>)sender
{
  NSUInteger i;
  
  [self leaveSpringIcon];
  if (folderTargetIndex != -1) {
    folderTargetIndex = -1;
    [self tile];
  }

  isDragTarget = NO;  
  dragdelay = 0;
  forceCopy = NO;
  
  /* Reset the mountpoint flag on all trash icons */
  for (i = 0; i < [icons count]; i++) {
    DockIcon *icon = [icons objectAtIndex: i];
    if ([icon isTrashIcon]) {
      [icon setIsDragMountpointOnly: NO];
    }
  }
  
  [self unselectOtherReps: nil];

  /* The dragged icon is not removed here either: a drag never takes an
   * item out of the Dock (see -iconDragEnded:). */
  if (targetIndex != -1) {
    targetIndex = -1;
    targetRect = NSZeroRect;
    [self tile];
  }
}

- (BOOL)prepareForDragOperation:(id <NSDraggingInfo>)sender
{
  return isDragTarget;
}

- (BOOL)performDragOperation:(id <NSDraggingInfo>)sender
{
  return isDragTarget;
}

- (void)concludeDragOperation:(id <NSDraggingInfo>)sender
{
  NSUInteger i;

  [self leaveSpringIcon];

  if (folderTargetIndex != -1) {
    [self keepDraggedFolders: sender];
    [self unselectOtherReps: nil];
    isDragTarget = NO;
    targetIndex = -1;
    targetRect = NSZeroRect;
    [self tile];
    return;
  }
  
  /* Reset the mountpoint flag on all trash icons */
  for (i = 0; i < [icons count]; i++) {
    DockIcon *icon = [icons objectAtIndex: i];
    if ([icon isTrashIcon]) {
      [icon setIsDragMountpointOnly: NO];
    }
  }
  
  [self unselectOtherReps: nil];

  if (dndSourceIcon && ([sender draggingSource] == dndSourceIcon)) {
    [dndSourceIcon setIsDndSourceIcon: NO];
    [self setDndSourceIcon: nil];

  } else {
    NSPasteboard *pb = [sender draggingPasteboard];

    if ([[pb types] containsObject: @"DockIconPboardType"]) { 
      [self addDraggedIcon: [pb dataForType: @"DockIconPboardType"] 
                   atIndex: targetIndex];
      /* Persist after adding a dragged icon from another dock */
      [self saveDockConfiguration];

    } else if ([[pb types] containsObject: NSFilenamesPboardType]) {
      NSArray *sourcePaths = [pb propertyListForType: NSFilenamesPboardType];
      NSPoint location = [sender draggingLocation];
      DockIcon *icon;
      BOOL concluded = NO;

      location = [self convertPoint: location fromView: nil];
      icon = [self iconContainingPoint: location];

      // Handle multiple applications being dropped
      if ([sourcePaths count] >= 1) {
        NSUInteger pathIndex;
        NSUInteger addedCount = 0;
        
        for (pathIndex = 0; pathIndex < [sourcePaths count]; pathIndex++) {
          NSString *path = [sourcePaths objectAtIndex: pathIndex];
          FSNode *node = [FSNode nodeWithPath: path];
          NSString *appName = [[node name] stringByDeletingPathExtension];
          
          if ([node isApplication]) {
            if ((icon == nil) || (icon && ([icon isTrashIcon] == NO))) {
              BOOL duplicate = NO;
              NSUInteger i;

              for (i = 0; i < [icons count]; i++) {
                DockIcon *checkIcon = [icons objectAtIndex: i];

                /* The same logical application can be reached via different
                 * paths (domain copies, symlinks); match by name so dragging
                 * it to the Dock never produces a duplicate icon. */
                if ([[checkIcon appName] isEqual: appName]) {
                  RETAIN (checkIcon);
                  [icons removeObject: checkIcon];
                  [icons insertObject: checkIcon atIndex: targetIndex];
                  RELEASE (checkIcon);
                  duplicate = YES;      
                  break;
                }
              }

              if (duplicate == NO) {
                DockIcon *newIcon = [self addIconForApplicationAtPath: path
                                                          withName: appName 
                                                           atIndex: targetIndex];
                [newIcon setDocked: YES];
                addedCount++;
              }

              concluded = YES;
            }
          }
        }
        
        /* Persist after adding new application icons */
        if (addedCount > 0) {
          [self saveDockConfiguration];
        }
      }
      
      if (concluded == NO) {
        if (icon) {
          [icon setDraggedPaths: sourcePaths];
        }
      }    
    }
  }

  isDragTarget = NO;
  targetIndex = -1;
  targetRect = NSZeroRect;
  
  [self tile];
}

- (BOOL)isDragTarget
{
  return isDragTarget;
}

- (BOOL)isDragInProgress
{
  return isDragTarget || (dndSourceIcon != nil);
}

- (void)_launchRefreshTimerFired:(NSTimer *)timer
{
  [self _runLaunchRefreshRoundOfLaunchingIcons: NO];
}

/* One scan round on the shared worker thread: either the bouncing icons
 * only (the fast launch scan) or every other icon that needs one (the
 * regular round, which leaves the bouncing ones to the fast scan). Returns
 * how many icons the round covers. */
- (NSUInteger)_runLaunchRefreshRoundOfLaunchingIcons:(BOOL)launchingOnly
{
  NSMutableArray *round = [NSMutableArray arrayWithCapacity: [icons count]];

  /* The X window scans (windowsOfApplication:/hasWindowsForPID:) open X
   * connections and issue synchronous round-trips.  Done on the main
   * thread they can wedge the app: while the main thread blocks in a
   * synchronous X request it stops draining the GNUstep event queue, the X
   * server gets stuck writing the accumulated events, and the reply never
   * comes (X11 self-deadlock).  So the scans happen on a worker thread and
   * the state changes are applied back on the main thread.
   *
   * One worker for the whole round, not one per icon: a Dock with eighteen
   * icons was creating eighteen threads and eighteen X connections every
   * two seconds, about ten threads a second for as long as the session
   * lasted, each with an eight megabyte stack. */
  for (DockIcon *icon in icons)
    {
      if ([icon isFolderIcon])
        continue;

      /* refreshLaunchedStateWorker: takes the early-return path and makes
       * no X call at all unless the icon is X11-tracked or is launched with
       * a pid still to discover (DockIconNeedsLaunchedStateScan, Dock.h) -
       * which most docked icons at rest are neither. Detaching a thread for
       * a round that would only relay every icon's own input back unread
       * costs a thread and a stack for nothing. */
      if ([icon isLaunching] != launchingOnly)
        continue;

      if (DockIconNeedsLaunchedStateScan([icon isX11OnlyApp], [icon isLaunched],
                                         [icon isLaunching], [icon appPID]) == NO)
        continue;

      [round addObject: [NSArray arrayWithObjects: icon,
                         [icon launchedStateInputs], nil]];
    }

  if ([round count] == 0)
    return 0;

  [self performLaunchRefreshSelector: @selector(_refreshLaunchedStatesWorker:)
                               target: self
                           withObject: round];
  return [round count];
}

/* Worker thread: refresh every icon of the round over one X connection.
   Each icon applies its own result on the main thread, one at a time, as it
   always did. Unlike a one-shot worker, this runs on the Dock's persistent
   launchRefreshThread (see -performLaunchRefreshSelector:target:withObject:
   below), so the connection is not given back here - it stays open for the
   next round, and is only closed when that thread itself stops. */
- (void)_refreshLaunchedStatesWorker:(NSArray *)round
{
  NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
  /* One reading of the client list for the whole round: every icon asking
     for its own walked the list again, a round trip per window per icon. */
  GWX11ClientSnapshot *windows = [[GWX11WindowManager sharedManager] clientSnapshot];

  for (NSArray *pair in round)
    {
      [[pair objectAtIndex: 0] refreshLaunchedStateWorker: [pair objectAtIndex: 1]
                                                   windows: windows];
    }

  [pool drain];
}

@end
