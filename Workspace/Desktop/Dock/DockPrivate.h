/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* DockPrivate.h - the Dock's methods that its own source files share:
 * Dock.m and the Dock+*.m categories call each other through these. */

#ifndef DOCKPRIVATE_H
#define DOCKPRIVATE_H

#import "Dock.h"
#import "DockMagnification.h"
#import "DockMiniatureWatcher.h"

@interface Dock (Miniatures) <DockMiniatureWatcherDelegate>

- (void)startMiniatures;
- (void)layoutMiniaturesFrom:(CGFloat *)pos
                   magnified:(DockMagnification)shown;
- (void)placeMiniatures;
- (NSRect)x11RectForRect:(NSRect)rect inView:(NSView *)view;

@end

@interface Dock (Insertion)

- (void)growIn:(NSView *)item;
- (CGFloat)presenceOf:(NSView *)item;
- (CGFloat)missingLength;

@end

@interface Dock (LaunchRefreshRound)

- (NSUInteger)_runLaunchRefreshRoundOfLaunchingIcons:(BOOL)launchingOnly;

@end

@interface Dock (Magnification)

- (void)layoutIcons;
- (BOOL)magnificationEnabledDefault;
- (CGFloat)largeIconSizeDefault;
- (void)magnificationDefaultsDidChange:(NSNotification *)notif;
- (void)magnifyTick:(NSTimer *)timer;
- (CGFloat)distanceFromBarToPointer:(NSPoint)p;
- (void)setMagnifyInterval:(NSTimeInterval)interval;
- (NSTimeInterval)magnifyIntervalForDistance:(CGFloat)distance
                                        near:(CGFloat)nearDistance;

@end

/* Implemented in Dock.m and Dock+NodeRepContainer.m, used by the other
 * Dock+*.m files. */
@interface Dock (Shared)

/* Where the section of folders and the Trash begins. */
- (NSUInteger)firstDocumentIndex;
- (DockIcon *)folderIconForPath:(NSString *)path;
- (NSRect)rectForSpanStart:(CGFloat)start
                    length:(CGFloat)length
                 thickness:(CGFloat)thickness;
- (BOOL)allPathsAreMountpoints:(NSArray *)paths;
- (void)updateIconGeometries;

@end

#endif
