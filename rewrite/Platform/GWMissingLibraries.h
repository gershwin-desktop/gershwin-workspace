/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The pure part of a program that cannot start because a library it needs
 * is missing (S-SHELL-126 to S-SHELL-128): the libraries the loader's
 * message names, how this system finds the package that provides one, and
 * the request PackageManager gets.  Nothing here runs a program or shows a
 * window, so all of it is tested headless.  The offer itself is
 * GWLibraryOffer in the Workspace sources. */

#ifndef GW_MISSING_LIBRARIES_H
#define GW_MISSING_LIBRARIES_H

#import <Foundation/Foundation.h>

/* The libraries the loader's output names as not found, in order, each
 * once: the messages of glibc ("error while loading shared libraries: X:
 * cannot open shared object file"), musl ("Error loading shared library X:
 * No such file or directory"), the FreeBSD loader ('Shared object "X" not
 * found') and the OpenBSD loader ("can't load library 'X'").  A library that
 * is there but cannot be used (wrong class, a missing symbol) is not
 * missing.  Empty for any other text. */
NSArray *GWMissingLibrariesInLoaderOutput(NSString *output);

/* The package systems whose tools can name the package of a file that is
 * not installed. */
typedef NS_ENUM(NSInteger, GWPackageSystem) {
  GWPackageSystemNone = 0,
  /* Debian and its descendants: apt-file. */
  GWPackageSystemDebian,
  /* Arch Linux: pacman's file database. */
  GWPackageSystemArch,
  /* FreeBSD: the provides command of pkg. */
  GWPackageSystemFreeBSD,
  /* OpenBSD: pkg_locate. */
  GWPackageSystemOpenBSD
};

/* The system this runs on. */
GWPackageSystem GWPackageSystemCurrent(void);

/* The command (the program's name and its arguments) that names the
 * packages providing library on system, nil where there is none. */
NSArray *GWProviderQuery(NSString *library, GWPackageSystem system);

/* The same for a helper program (S-SHELL-129): the package that installs
 * an executable of that name in a bin or sbin folder. */
NSArray *GWProgramProviderQuery(NSString *program, GWPackageSystem system);

/* The package names, each once and in order, in what that command
 * printed; names only, without versions or repositories. */
NSArray *GWProvidersInQueryOutput(NSString *output, GWPackageSystem system);

/* The request PackageManager's installer (OnDemand, dependency mode) reads:
 * the shape of a Dependencies.plist.  A bundle's own Dependencies.plist
 * (dependencies, may be nil) is kept as it is, with its per-system entries;
 * the packages found for the libraries are added to its list. */
NSDictionary *GWPackageRequest(NSDictionary *dependencies, NSArray *packages);

/* The packages a request installs, for the alert; the per-system entries
 * are left to the installer. */
NSArray *GWPackagesOfRequest(NSDictionary *request);

/* Where the request for the program called name is written in directory:
 * the installer names what it installs after the file. */
NSString *GWPackageRequestPath(NSString *directory, NSString *name);

/* The application bundle (the folder ending in .app) that holds the
 * program at path, nil for a program that is in none. */
NSString *GWApplicationBundleOfProgram(NSString *path);

#endif
