/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Pictures drawn for the screen, kept between starts (S-SHELL-361).  What
 * the first frame shows is made from files several times its size: the
 * desktop picture is decoded and scaled to the monitor, the application's
 * icon scaled to the Dock.  The pixels that come out are kept in the
 * user's caches under a key that says how they were made, with the size
 * and the modification time of every file they were made from; the next
 * start takes them as they are and reads none of those files. */

#import <AppKit/AppKit.h>

/* The pixels kept under key, nil when none are kept or when one of the
 * files at sources is not what it was when they were kept. */
NSBitmapImageRep *GWKeptRendering(NSString *key, NSArray *sources);

/* Keeps pixels under key for the files at sources as they are now.  The
 * file is written on another thread; a rendering that cannot be kept is
 * simply made again at the next start. */
void GWKeepRendering(NSBitmapImageRep *pixels, NSString *key, NSArray *sources);

/* The folder the renderings are kept in; set to keep them elsewhere
 * (tests), nil for the user's caches. */
void GWSetRenderingFolder(NSString *folder);

/* (Tests) Returns when everything handed to GWKeepRendering is written. */
void GWWaitForKeptRenderings(void);
