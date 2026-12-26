/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* What a program that could not start for want of a library gets instead
 * of the crash alert (S-SHELL-126 to S-SHELL-128): an alert that names the
 * libraries and offers to install the packages that provide them with
 * PackageManager.  The packages are those the application bundle's
 * Dependencies.plist names, else those the system's file search finds; the
 * search runs on a worker thread.  Install hands a request in the shape of
 * a Dependencies.plist to PackageManager's installer, OnDemand, which
 * installs what it lists.
 *
 * A helper program the application runs (smbnetfs, sshfs, fuseiso, the
 * archive and image tools) that is not installed gets the same offer
 * (S-SHELL-129): its message is made with GWMissingProgramMessage, and the
 * alert that shows it comes here first.
 *
 * Main thread only. */

#import <Foundation/Foundation.h>

@interface GWLibraryOffer : NSObject

/* The program called name, started from path, ended because the loader
 * found none of libraries. */
+ (void)offerLibraries:(NSArray *)libraries forProgram:(NSString *)name atPath:(NSString *)path;

/* When text holds a message of GWMissingProgramMessage, shows title and
 * text with the offer to install the program's package (after the search,
 * on a worker) and answers YES; NO for any other text, which the caller
 * shows as it would have. */
+ (BOOL)offerTitle:(NSString *)title text:(NSString *)text;

/* The seam of the tests: when set, the packages that provide a library
 * or program come from this block (called on the worker) instead of the system's
 * file search. */
+ (void)setResolver:(NSArray * (^)(NSString *library))resolver;

/* The seam of the tests: when set, the alert goes to this block (message,
 * information, the button that installs, nil when there is nothing to
 * install), which answers YES to install, instead of an alert panel. */
+ (void)setQuestionHandler:(BOOL (^)(NSString *message, NSString *information,
                                     NSString *action))handler;

/* The seam of the tests: when set, the request file goes to this block,
 * which answers YES when the installer took it, instead of OnDemand. */
+ (void)setHandOffHandler:(BOOL (^)(NSString *requestPath))handler;

@end

/* [GWLibraryOffer offerTitle:text:] for the alerts of operations, disk
 * images, network mounts and image writing.  Their sources are also built
 * into unit tests that have no launcher, so the class is looked up by name
 * rather than linked. */
static inline BOOL GWOfferMissingProgram(NSString *title, NSString *text)
{
  Class offer = NSClassFromString(@"GWLibraryOffer");
  return offer != Nil && [offer offerTitle:title text:text];
}
