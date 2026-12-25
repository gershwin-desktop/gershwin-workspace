/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Tiles for plain X11 programs (S-DOCK-068): one for each WM_CLASS, named
 * and pictured from its desktop entry and the window's own icon.  Pure
 * decisions over a reading of the client list and the files it names. */

#ifndef GW_DOCK_PROGRAMS_H
#define GW_DOCK_PROGRAMS_H

#import <AppKit/AppKit.h>
#import <GWPlatform/GWPlatform.h>

/* Keys of the dictionaries below. */
extern NSString *const GWProgramKey;      /* the folded WM_CLASS */
extern NSString *const GWProgramClass;    /* WM_CLASS class */
extern NSString *const GWProgramInstance; /* WM_CLASS instance */
extern NSString *const GWProgramWindows;  /* NSNumber window ids */
extern NSString *const GWProgramPids;     /* NSSet of the published processes */
/* NO when every window is a dialog or transient: such a group keeps a tile
 * it has, but makes none. */
extern NSString *const GWProgramHasMainWindow;
extern NSString *const GWProgramName;  /* what a new tile is called */
extern NSString *const GWProgramIcon;  /* path of an icon file, when found */
extern NSString *const GWProgramImage; /* GWDockWindowIcon of a window */
/* The file the program is kept in the Dock as: its desktop entry when that
 * is a launcher (S-SHELL-140), else the program file of its first process;
 * absent when neither is known. */
extern NSString *const GWProgramKeepPath;
/* The kept file (one of keptFiles below) whose tile the program's windows
 * belong to, when one is. */
extern NSString *const GWProgramKeptFile;

/* The programs among windows (GWClientWindow objects, taskbar ones) in the
 * order their first window comes: toolkit windows, windows of a process in
 * ownedPids (they have a tile already) and classes naming a bundle of
 * bundleClasses (folded, as GWWindowClassNamesOfBundle) are left out. */
NSArray *GWDockProgramGroups(NSArray *windows, NSSet *ownedPids, NSSet *bundleClasses);

/* The desktop entry of a window class among the applications folders of
 * directories: one that declares it in StartupWMClass, else one whose file
 * id is the class, else one whose program is the instance; nil when none. */
GWDesktopEntry *GWDockEntryForClass(NSString *windowClass, NSString *instance,
                                    NSArray *directories);

/* The image of a _NET_WM_ICON property (width, height and ARGB pixels,
 * repeated) as premultiplied RGBA: keys "width", "height" and "pixels"; the
 * smallest one of at least 128 pixels, else the largest.  nil when the
 * property holds none that is complete. */
NSDictionary *GWDockWindowIcon(NSArray *cardinals);

/* Whether the kept file path (a desktop entry or a program file) starts the
 * program of windowClass and instance, whose desktop entry is entryPath and
 * whose first process runs executable (either may be nil): the same entry
 * or program file, an entry that fits the class as GWDockEntryForClass
 * would choose it, or a program file named as the instance. */
BOOL GWDockKeptFileStartsProgram(NSString *path, NSString *windowClass, NSString *instance,
                                 NSString *entryPath, NSString *executable);

/* The keys of an entry of keptFiles below: the tile's file, the process
 * its launch started (0 when none) and that launch's ID ("" when none);
 * a plain path string is an entry with neither (S-DOCK-070). */
extern NSString *const GWKeptPath;
extern NSString *const GWKeptPid;
extern NSString *const GWKeptLaunchID;

/* The programs of windows that no tile covers, for the worker: tilePids
 * maps the path of each application tile to its process (0 when unknown),
 * adoptions is what GWAdoptionsForWindows found, and a program not in known
 * gets its name, picture and the file it is kept as (GWProgramName,
 * GWProgramIcon, GWProgramImage, GWProgramKeepPath), and GWProgramKeptFile
 * when one of keptFiles starts it. */
NSArray *GWDockReadPrograms(GWWindowServer *server, NSArray *windows, NSDictionary *tilePids,
                            NSArray *adoptions, NSSet *known, NSArray *keptFiles);

/* The picture of a new program's tile, else the generic one. */
NSImage *GWDockProgramImage(NSDictionary *program);

#endif
