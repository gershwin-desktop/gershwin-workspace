/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* One tile of the Dock (Desktop.md section 2.2 to 2.4) and the pure rules
 * the Dock is laid out by: the launch state machine and the magnified
 * tile lengths.  No window is needed, so the rules are tested alone. */

#import <AppKit/AppKit.h>

@class GWDockIndicators;

typedef NS_ENUM(NSInteger, GWDockTileKind) {
  GWDockTileWorkspace = 0,
  GWDockTileApplication,
  GWDockTileFolder,
  GWDockTileTrash,
  /* A minimized window shown live (S-DOCK-060); name is its title. */
  GWDockTileMiniature,
  /* A plain X11 program, one for each window class (S-DOCK-068). */
  GWDockTileProgram
};

/* S-DOCK-021: one value, changed only by the four events. */
typedef NS_ENUM(NSInteger, GWLaunchState) {
  GWLaunchStateIdle = 0,
  GWLaunchStateLaunching,
  GWLaunchStateRunning
};

typedef NS_ENUM(NSInteger, GWLaunchEvent) {
  GWLaunchEventRequest = 0, /* the user asked for a launch */
  GWLaunchEventDidLaunch,   /* the launch notice, or a window of it was seen */
  GWLaunchEventEnded        /* the process ended, the launch failed or it quit */
};

GWLaunchState GWNextLaunchState(GWLaunchState state, GWLaunchEvent event);

/* S-DOCK-049, S-DOCK-050: the lengths along the bar of tiles whose rest
 * centres are restCentres (count of them, rest length restLength each)
 * with the pointer at pointer, magnified by progress (0 at rest, 1 full)
 * up to largeLength for the tile under it.  Tiles within spread rest
 * lengths grow with a sinusoidal falloff; lengths are whole points so the
 * same pointer always gives the same layout. */
void GWDockMagnifiedLengths(const CGFloat *restCentres, NSUInteger count, CGFloat restLength,
                            CGFloat largeLength, CGFloat spread, CGFloat pointer, CGFloat progress,
                            CGFloat *lengths);

/* How far the bar's start moves back so the point under the pointer stays
 * put while tiles grow: the growth of the tiles before the pointer, and of
 * the tile under it the part before the pointer. */
CGFloat GWDockGrowthBefore(const CGFloat *restStarts, const CGFloat *lengths, NSUInteger count,
                           CGFloat restLength, CGFloat pointer);

/* (T-039) S-DOCK-054: the part of image that is not transparent, as a
 * fraction of the image (origin bottom left); the unit rect when all of it
 * is, or nothing can be read. */
NSRect GWOpaqueFractionOfImage(NSImage *image);

/* (T-039) S-DOCK-054: where art of the given proportions is drawn in a
 * square box: its larger side fills the box, centred, so icons with wide
 * transparent margins look as large as those without. */
NSRect GWDockArtRect(NSSize art, NSRect box);

/* (S-DOCK-055) The size in device pixels that art points long is drawn at
 * on a display scaled by scale, rounded up to a whole step so a magnifying
 * Dock does not make a new image for every frame. */
NSUInteger GWDockIconPixels(CGFloat points, CGFloat scale);

/* (S-DOCK-053, Q-B-0154) The reflection under an icon in the 3D style: the
 * rectangle just below art, a quarter of its height, cut short where the
 * room above floor ends. */
NSRect GWDockReflectionRect(NSRect art, CGFloat floor);

/* How opaque the reflection is at depth (0 at the icon, 1 at its far end):
 * a fixed share of the icon at the top, fading to nothing. */
CGFloat GWDockReflectionAlpha(CGFloat depth);

@interface GWDockTile : NSObject
- (instancetype)initWithKind:(GWDockTileKind)kind name:(NSString *)name path:(NSString *)path;

@property (nonatomic, readonly) GWDockTileKind kind;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *path;
/* Kept in the Dock when its application is not running (S-DOCK-016). */
@property (nonatomic) BOOL pinned;
@property (nonatomic, readonly) GWLaunchState launchState;
@property (nonatomic, readonly) BOOL running;
/* The process the launch is known by; 0 when none is (S-DOCK-022). */
@property (nonatomic) int pid;
@property (nonatomic, strong) NSDate *launchStarted;
/* While a launch waits and knows no process, whether its window is to be
 * looked for at now: half a second after the launch starts, then backing
 * off (S-DOCK-030, S-PLAT-505).  A YES moves the next look on. */
- (BOOL)windowLookIsDueAt:(NSTimeInterval)now;
/* The launch ID the launcher gave the process of the launch (S-DOCK-070). */
@property (nonatomic, copy) NSString *launchID;
/* The GWDockBounce of the icon while it hops (S-DOCK-022), else nil. */
@property (nonatomic, strong) id bounce;
/* The exit watch of pid; replaced when pid changes. */
@property (nonatomic, strong) id processWatch;
@property (nonatomic, strong) NSImage *image;
/* (T-039) GWOpaqueFractionOfImage of image, measured once when it is set. */
@property (nonatomic, readonly) NSRect artFraction;
/* Its path is a link: the icon is its target's and the Dock draws the link
 * arrow over it (S-DOCK-055). */
@property (nonatomic) BOOL isLink;
/* A fresh image of image whose longer side is pixels, made once for each
 * size (S-DOCK-055). */
- (NSImage *)imageForPixels:(NSUInteger)pixels;
/* The part of imageForPixels: that is art, in that image's points. */
- (NSRect)artRectForPixels:(NSUInteger)pixels;
/* (S-DOCK-053, Q-B-0154) The mirrored, fading strip under the art of
 * imageForPixels:, made once for each size and drawn from that, so a frame
 * costs one draw and no pixel work. */
- (NSImage *)reflectionForPixels:(NSUInteger)pixels;
/* What the application shows on its tile: count, progress, urgency
 * (S-DOCK-057). */
@property (nonatomic, readonly, strong) GWDockIndicators *indicators;

/* The client window of a miniature tile; 0 for the other kinds. */
@property (nonatomic) unsigned long windowID;
/* A miniature's application icon (S-DOCK-069). */
@property (nonatomic, strong) id badge; /* GWDockBadge */

/* A program tile's window class, windows and published processes.  An
 * application tile kept from a program (its desktop entry or program file)
 * has the class too: that program's windows belong to it (S-DOCK-068). */
@property (nonatomic, copy) NSString *programKey;
/* What a program tile is kept in the Dock as: its desktop entry, else its
 * program file; nil when neither is known (S-DOCK-068). */
@property (nonatomic, copy) NSString *keepPath;
@property (nonatomic, copy) NSArray *windowIDs;
@property (nonatomic, copy) NSSet *pids;

/* Applies a launch event; answers whether the state changed. */
- (BOOL)handleLaunchEvent:(GWLaunchEvent)event;

/* Whether name or path names this tile's application, however it is
 * spelled (S-DOCK-014). */
- (BOOL)matchesApplicationName:(NSString *)name path:(NSString *)path;
@end
