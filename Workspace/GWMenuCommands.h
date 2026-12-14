/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-or-later
 */

/* GWMenuCommands.h - the decisions behind Open in Terminal, the Option
 * counterparts of the Go menu and Open With > Other..., kept free of
 * AppKit so they can be tested headless. */

#ifndef GWMENUCOMMANDS_H
#define GWMENUCOMMANDS_H

#import <Foundation/Foundation.h>

/* The folder a shell should start in: the folder of the first of paths (the
 * path itself when it is a folder, its parent when it is a file), or
 * shownFolder when nothing is selected. nil when that is not an existing
 * folder, so the caller can refuse instead of starting a shell elsewhere. */
NSString *GWTerminalFolderForPaths(NSArray *paths, NSString *shownFolder);

/* The Go menu items that have a counterpart behind the Option key. */
extern NSString * const GWGoPlaceHome;
extern NSString * const GWGoPlaceComputer;
extern NSString * const GWGoPlaceApplications;

/* Where a Go item leads: its own place, or with option its counterpart
 * (Home and Computer swap; the system Applications folder becomes the
 * one of the user). nil for an unknown place or a counterpart the system
 * does not have. */
NSString *GWGoPathForPlace(NSString *place, BOOL option);

/* The folder Option leads to instead of path, so a sidebar place and its Go
 * item agree: the home folder and the root swap, and the user's and the
 * system's Applications folders swap. nil when path has no counterpart. */
NSString *GWCounterpartOfPath(NSString *path);

@class NSMenu, NSMenuItem;

/* The Go item in menu (searched with its submenus) whose shortcut is key with
 * exactly the Command and Control modifiers mods, among the items that have
 * an Option counterpart. nil when there is none. */
NSMenuItem *GWOptionCounterpartItem(NSMenu *menu, NSString *key, NSUInteger mods);

/* The application a name typed in Open With > Other... stands for: a path
 * (absolute or with ~) must exist, a plain name, with or without ".app", is
 * looked up with lookup (NSWorkspace -fullPathForApplication:). nil when it
 * is empty or nothing is found. */
NSString *GWApplicationPathForTypedName(NSString *typed,
                                        NSString *(^lookup)(NSString *name));

#endif
