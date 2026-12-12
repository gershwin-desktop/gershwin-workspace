/* DockIcon.h
 *  
 * Copyright (C) 2005-2012 Free Software Foundation, Inc.
 *
 * Author: Enrico Sersale <enrico@imago.ro>
 * Date: January 2005
 *
 * This file is part of the GNUstep Workspace application
 *
 * This program is free software; you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation; either version 2 of the License, or
 * (at your option) any later version.
 * 
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 * 
 * You should have received a copy of the GNU General Public License
 * along with this program; if not, write to the Free Software
 * Foundation, Inc., 31 Milk Street #960789 Boston, MA 02196 USA.
 */



#import <AppKit/NSView.h>
#import "FSNIcon.h"
#import "DockStack.h"
#import "DockLaunchState.h"
#import "DockStyleGeometry.h"

@class NSColor;
@class GWX11ClientSnapshot;
@class NSImage;
@class Dock;

/* A running application springs open by bringing its windows forward, so a
 * file drag can go on into one of them. */
@interface DockIcon : FSNIcon <FSNSpringOpening>
{
  NSString *appName;
  /* What the Dock's label says while the pointer rests on the icon. */
  NSString *labelText;

  BOOL isWsIcon;
  BOOL isTrashIcon;
  NSImage *trashFullIcon;
  /* The icon and the full trash at the resolution they are drawn at (the
   * size the pointer magnifies them to, or the scale factor's); drawn
   * instead of the images made for 48 points, which would only be scaled. */
  NSImage *sharpIcon;
  NSImage *sharpTrashFullIcon;
  /* The icon's faded mirror image on the 3D shelf, made from reflectionSource
   * at reflectionPixels wide, the largest size it was drawn at so far. */
  NSImage *reflection;
  NSImage *reflectionSource;
  int reflectionPixels;
  /* The visible artwork of artSource at artPixels wide, read from its
   * pixels once, so that every icon's artwork is drawn at the same size
   * and stands on the shelf rather than its transparent margins. */
  NSImage *artSource;
  NSInteger artPixels;
  DockArtBox artBox;
  int sharpPixels;
  NSImage *ejectIcon;
  BOOL trashFull;
  BOOL docked;
  BOOL isDragMountpointOnly;
  /* Idle, bouncing or running: the one place that decides whether the icon
   * bounces and whether it shows the running dot (DockLaunchState.h). */
  DockLaunchState launchState;
  /* Bumped on every launch state change, so a window scan started before
   * it cannot apply what it saw to a launch it was not looking at. */
  unsigned long launchGeneration;
  BOOL launching;
  BOOL apphidden;  
  BOOL appactive;  
  float dissFract;
  int minimumLaunchClicks;
    
  NSColor *darkerColor;
  NSColor *highlightColor;
  NSImage *highlightImage;
  BOOL useHligtImage;
    
  NSImage *dragIcon;
  BOOL isDndSourceIcon;

  /* The flash before springing open inverts the highlight the icon has
   * while the drag rests on it. */
  BOOL springFlashing;
  BOOL springRestingLit;

  /* How a folder kept in the Dock shows its stack. */
  DockStackViewStyle stackViewStyle;
  DockStackSort stackSort;

  /* PID tracking for robust non-GNUstep app support */
  pid_t appPID;
  BOOL isX11OnlyApp;

  /* While the pointer magnifies the Dock, the size the icon is drawn at;
   * 0 while the Dock is at rest and the icon draws at its own size. */
  CGFloat magnifiedSize;

  /* Cached window visibility check */
  NSTimeInterval lastWindowCheck;
  BOOL windowCheckResult;

  /* Bounce animation tracking */
  NSTimer *bounceTimer;
  float bounceVelocity;
  float bounceOffset;
  float bounceGravity;
  int pauseCounter;  /* Tracks pause between bounces (counts down in timer frames) */
  NSTimeInterval bounceStart;  /* When the bounce began, for the launch timeout */
  NSTimeInterval lastLivenessCheck;  /* When the bounce last asked for the process */

  /* Unity Launcher API state */
  int64_t badgeCount;
  BOOL countVisible;
  double progressValue;
  BOOL progressVisible;
  BOOL urgent;

  NSFileManager *fm;
  NSNotificationCenter *nc; 
  id ws;
}

- (id)initForNode:(FSNode *)anode
          appName:(NSString *)aname
         iconSize:(int)isize;

- (NSString *)path;

- (NSString *)appName;

- (NSString *)labelText;

/* Where the icon's image is drawn in the view, magnified or not. */
- (NSRect)imageRect;
        
- (void)setWsIcon:(BOOL)value;

- (BOOL)isWsIcon;

- (void)setTrashIcon:(BOOL)value;

- (void)setTrashFull:(BOOL)value;

- (BOOL)isTrashIcon;

- (BOOL)isSpecialIcon;

/* A folder kept in the Dock, in the section before the Trash. */
- (BOOL)isFolderIcon;

- (BOOL)isApplicationIcon;

- (Dock *)dock;

- (DockStackViewStyle)stackViewStyle;
- (void)setStackViewStyle:(DockStackViewStyle)style;
- (DockStackSort)stackSort;
- (void)setStackSort:(DockStackSort)sort;

/* The highlight that says a drop here would be taken. */
- (void)showDropHighlight:(BOOL)lit;

/* How large the icon draws, which the Dock works out from how near the
 * pointer is, and the tile it has been given for it; a size of 0 puts the
 * icon back to its own size.  Both at once, because the Dock changes them
 * together for every frame of the magnification. */
- (void)setMagnifiedIconSize:(CGFloat)size frame:(NSRect)frame;

- (CGFloat)magnifiedIconSize;

- (void)setDocked:(BOOL)value;

- (BOOL)isDocked;

- (void)setSingleClickLaunch:(BOOL)value;

- (void)setLaunched:(BOOL)value;

- (BOOL)isLaunched;

/* Whether a launch was asked for and the app has not shown up yet: the icon
 * bounces. */
- (BOOL)isLaunching;

/* Moves the icon's launch state (see DockLaunchState.h); starting and
 * stopping the bounce happen here and nowhere else. */
- (void)handleLaunchEvent:(DockLaunchEvent)event;

- (void)setAppPID:(pid_t)pid;

- (pid_t)appPID;

- (void)setIsX11OnlyApp:(BOOL)value;

- (BOOL)isX11OnlyApp;

- (BOOL)hasVisibleWindows;

- (void)refreshLaunchedState;

/* Refresh the launched/pid state asynchronously: the X window scans run on a
 * worker thread (they do synchronous X round-trips that would block the main
 * thread and wedge the app), and the resulting state changes are applied back
 * on the main thread. */
- (void)refreshLaunchedStateAsync;
/* For the Dock, which refreshes every icon on one worker thread: it reads
   these on the main thread and gives them to the worker, which hands the
   connection back itself when the whole round is done. */
- (NSDictionary *)launchedStateInputs;
- (void)refreshLaunchedStateWorker:(NSDictionary *)inputs
                           windows:(GWX11ClientSnapshot *)windows;

- (void)setAppHidden:(BOOL)value;

- (BOOL)isAppHidden;

- (void)animateLaunch;

- (void)_bounceTimerFired:(NSTimer *)timer;

- (void)setHighlightColor:(NSColor *)color;

- (void)setHighlightImage:(NSImage *)image;

- (void)setUseHlightImage:(BOOL)value;

- (void)setIsDndSourceIcon:(BOOL)value;

- (BOOL)acceptsDraggedPaths:(NSArray *)paths;

- (void)setDraggedPaths:(NSArray *)paths;

- (void)setIsDragMountpointOnly:(BOOL)value;

- (BOOL)isDragMountpointOnly;

/* Unity Launcher API property accessors */
- (void)setBadgeCount:(int64_t)count;
- (int64_t)badgeCount;
- (void)setCountVisible:(BOOL)visible;
- (BOOL)isCountVisible;
- (void)setProgressValue:(double)value;
- (double)progressValue;
- (void)setProgressVisible:(BOOL)visible;
- (BOOL)isProgressVisible;
- (void)setUrgent:(BOOL)value;
- (BOOL)isUrgent;

@end
