/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The pure decisions of starting a program (S-SHELL-101 to S-SHELL-132):
 * the environment a launched program gets, whether its binary can run on
 * this system at all, the tail of its stderr and whether an early exit
 * deserves an alert.  Nothing here starts a process or shows a window, so
 * all of it is tested headless.  The launcher that uses it is
 * GWLauncher in the Workspace sources. */

#ifndef GW_LAUNCH_ENVIRONMENT_H
#define GW_LAUNCH_ENVIRONMENT_H

#import <Foundation/Foundation.h>

/* How long a launch is watched (S-SHELL-120), in seconds. */
extern const NSTimeInterval GWLaunchWatchSeconds;

/* ---- Environment (S-SHELL-101 to S-SHELL-106) ---- */

/* The variables that make toolkits other than GNUstep's use the desktop
 * scale: QT_SCALE_FACTOR and WINIT_X11_SCALE_FACTOR (programs made with
 * winit, such as PhotoCraft) with the scale as written by %g, and GDK_SCALE
 * with the scale rounded to a whole number, at least 1.  Empty for a scale
 * that is not above zero. */
NSDictionary *GWScaleVariables(double scale);

/* The environment a launched native program gets.  base is the
 * environment of the caller; nothing in it is lost.  The scale variables are
 * added, then each group of table whose required paths all exist.
 *
 * table is an array of groups, each a dictionary with the optional keys
 * "Requires" (an array of absolute paths), "Lists" and "Variables" (names
 * and values).  A value of "Lists" goes in front of the colon-separated list
 * the variable holds, unless the list has it; one of "Variables" is set only
 * when the name is not set yet.  Entries of any other shape are ignored. */
NSDictionary *GWLaunchEnvironment(NSDictionary *base, NSArray *table, double scale);

/* Answers whether a path of a Requires list exists. */
typedef BOOL (^GWPathExists)(NSString *path);

/* GWLaunchEnvironment for one program (S-SHELL-125).  exists is asked
 * whether a required path exists, nil for the real file system, so a test
 * can pose as a system with or without the modules.  A set-ID program
 * (setID) gets no variable of the LD_ family added: its loader ignores
 * them, and libraries of the desktop have no business in a program that
 * runs with other rights.  In LD_PRELOAD spaces separate the libraries as
 * well as colons, as the loaders read it.  On Windows the table is not
 * used at all: none of its modules or preloads exists there. */
NSDictionary *GWLaunchEnvironmentFor(NSDictionary *base, NSArray *table, double scale, BOOL setID,
                                     GWPathExists exists);

/* YES for a file with the set-user-ID or set-group-ID bit (never on
 * Windows). */
BOOL GWProgramIsSetID(NSString *path);

/* ---- Binaries (S-SHELL-110 to S-SHELL-114) ---- */

typedef NS_ENUM(NSInteger, GWBinaryKind) {
  /* Not an ELF file: a script, a bundle program, an unreadable file. */
  GWBinaryKindOther = 0,
  /* An ELF file that can run on this system. */
  GWBinaryKindNative,
  /* An ELF file for another system or another processor. */
  GWBinaryKindForeign
};

/* What the host is, so that a test can pose as another one. */
typedef struct {
  unsigned char elfClass;  /* 1 for 32 bits, 2 for 64 bits */
  unsigned char dataOrder; /* 1 little endian, 2 big endian */
  unsigned short machine;  /* e_machine */
  unsigned char osABI;     /* the host's own ELFOSABI, 0 when it has none */
  BOOL isLinux;            /* the host is Linux (the ABI note is native) */
} GWBinaryHost;

GWBinaryHost GWBinaryHostCurrent(void);

/* Classifies the first bytes of a file (at least the ELF header and the
 * program headers should be in them; 8 KiB is plenty).  For a foreign
 * binary what is set to a phrase that completes "This is ...", for
 * instance "a Linux program" or "a program for the AArch64 processor". */
GWBinaryKind GWClassifyExecutableHeader(NSData *header, GWBinaryHost host, NSString **what);

/* Reads the head of the file and classifies it for this system. */
GWBinaryKind GWClassifyExecutableAtPath(NSString *path, NSString **what);

/* ---- Out-of-memory score (S-SHELL-130) ---- */

/* Writes 0 to the oom_score_adj file at path.  NO when it cannot be
 * written. */
BOOL GWResetOOMScoreFile(NSString *path);

/* Resets the score of the process with this id: Linux only, YES on other
 * systems (nothing to do) and when the process is already gone. */
BOOL GWResetOOMScore(int pid);

/* ---- Stderr and early exits (S-SHELL-120 to S-SHELL-124) ---- */

/* The last lines of captured stderr, at most maxLines and maxBytes, never
 * starting inside a line that was cut by the byte limit nor inside a UTF-8
 * sequence; trailing blank lines are dropped.  nil when nothing is left. */
NSString *GWStderrTail(NSData *captured, NSUInteger maxLines, NSUInteger maxBytes);

/* YES when a program that ended after elapsed seconds, with this exit
 * status (or, when signalled, signal number), should get an alert: it ended
 * inside the watch, and either with a status other than 0 or by a crash
 * signal (SEGV, BUS, ILL, FPE, ABRT, TRAP, SYS).  Being killed, terminated,
 * interrupted, hung up or quit is a deliberate stop and gets none. */
BOOL GWLaunchFailureWanted(NSTimeInterval elapsed, int status, BOOL signalled);

/* The text of the alert of a program that ended badly, in the classic
 * wording: the title is GWLaunchCrashTitle; tail may be nil. */
extern NSString *const GWLaunchCrashTitle;
NSString *GWLaunchFailureMessage(NSString *name, int status, BOOL signalled, NSString *tail);
/* The title of the alert of a program that was never started. */
NSString *GWLaunchFailureTitle(NSString *name);

/* The alert of a refused foreign binary. */
NSString *GWForeignBinaryMessage(NSString *name, NSString *what);

#endif
