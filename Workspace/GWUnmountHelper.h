/*
 * GWUnmountHelper.h
 *
 * Copyright (c) 2026 Simon Peter
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * Shared utility for robust unmounting of volumes with privilege escalation
 */

#import <Foundation/Foundation.h>

#ifdef _WIN32
#include <errno.h>
/* The processes serving FUSE and disk image mounts are ended with kill().
 * Windows has no POSIX signals and no such mounts, so kill() only needs to
 * report "no such process" there. */
#ifndef SIGKILL
#define SIGKILL 9
#endif
static inline int GWStubKill(int pid, int sig)
{
  (void)pid;
  (void)sig;
  errno = ESRCH;
  return -1;
}
#define kill(p, s) GWStubKill((p), (s))
#endif

@interface GWUnmountHelper : NSObject

/* Where sudo is installed (GWPathOfTool), nil without it. */
+ (NSString *)findSudoPath;

/* Where Workspace's helper tool "name" is: next to the application in its
 * bundle's Tools, or else in $PATH (the installed tools directory). nil
 * when it is not installed. */
+ (NSString *)pathOfHelperTool:(NSString *)name;

/* Runs launchPath with arguments and waits for it; YES when it exits with
 * status 0. "output" gets what it wrote to stdout and stderr together. */
+ (BOOL)runCommand:(NSString *)launchPath arguments:(NSArray *)arguments output:(NSString **)output;

/* Like runCommand:arguments:output:, but gives the exit status, or -1 when
 * launchPath could not be run. */
+ (int)statusOfCommand:(NSString *)launchPath arguments:(NSArray *)arguments output:(NSString **)output;

/* Unmounts a FUSE volume (sshfs, smbnetfs, fuseiso) as the user who
 * mounted it: with fusermount where FUSE ships it (Linux), else with
 * umount, which is how the BSDs let a user unmount their own FUSE mount.
 * YES when it is unmounted. */
+ (BOOL)unmountFUSEPath:(NSString *)path;

/**
 * Robustly unmount a volume at the given path.
 * Where DiskArbitration is built in (NextBSD), a volume diskarbitrationd
 * manages is unmounted or ejected through it (gw-diskarb) and nothing else;
 * any other volume, and every volume elsewhere, tries, in turn:
 * 1. NSWorkspace unmountAndEjectDeviceAtPath (only if shouldEject=YES)
 * 2. umount <path>
 * 3. sudo -A -E umount <path>
 * A volume that is in use is not forced: that fails, and the caller can
 * ask and then use the force: variant.
 *
 * @param mountPoint The path to unmount (e.g., "/media/user/VOLUME")
 * @param shouldEject YES to eject physical media (CD/DVD/USB), NO to only unmount filesystem
 * @return YES if unmount succeeded, NO if all attempts failed
 */
+ (BOOL)unmountPath:(NSString *)mountPoint eject:(BOOL)shouldEject;

/**
 * Unmount path with optional device path for logging.
 * Same as unmountPath:eject: but logs device path if provided.
 *
 * @param mountPoint The path to unmount
 * @param devicePath Optional device path for logging (can be nil)
 * @param shouldEject YES to eject physical media, NO to only unmount
 * @return YES if unmount succeeded, NO if all attempts failed
 */
+ (BOOL)unmountPath:(NSString *)mountPoint devicePath:(NSString *)devicePath eject:(BOOL)shouldEject;

/**
 * Like unmountPath:devicePath:eject: but returns a best-effort error string
 * (captured stdout/stderr) describing the last failed attempt.
 */
+ (BOOL)unmountPath:(NSString *)mountPoint
		devicePath:(NSString *)devicePath
			eject:(BOOL)shouldEject
			error:(NSString **)errorString;

/**
 * Like unmountPath:devicePath:eject:error:, and with force YES, a volume
 * that is in use is unmounted all the same ("umount -f"). Open files on it
 * lose what they still hold, so force only after the person agreed.
 */
+ (BOOL)unmountPath:(NSString *)mountPoint
         devicePath:(NSString *)devicePath
              eject:(BOOL)shouldEject
              force:(BOOL)force
              error:(NSString **)errorString;

/**
 * Convenience method: unmount without ejecting (for ISO writing, CDROM burning)
 */
+ (BOOL)unmountPath:(NSString *)mountPoint;

@end
