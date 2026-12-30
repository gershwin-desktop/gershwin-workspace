/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* What an ELF file is for (S-SHELL-115): a program, a shared library, an
 * object file or a core dump.  Read from the file's own header, never from
 * its name or its permissions, so a program that lost its executable bit
 * (a download, a copy from a volume without permissions) is still known
 * as a program, and a library that has the bit is still no program. */

#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, GWExecutableRole) {
  /* Not an ELF file, or one too damaged to tell. */
  GWExecutableRoleNone = 0,
  /* Something to run: a fixed-address or position-independent program,
   * static or dynamic. */
  GWExecutableRoleProgram,
  /* A shared library (a shared object that is no program). */
  GWExecutableRoleLibrary,
  /* A relocatable object file, the output of a compiler. */
  GWExecutableRoleObject,
  /* The memory of a program that crashed. */
  GWExecutableRoleCoreDump
};

/* Reads length bytes at offset; fewer (or nil) at the end of the file. */
typedef NSData * (^GWExecutableReader)(unsigned long long offset, NSUInteger length);

/* Classifies the file read through read.  The header and, for a shared
 * object, its program headers and dynamic section are read, nothing else. */
GWExecutableRole GWExecutableRoleOfImage(GWExecutableReader read);

/* Classifies the regular file at path; GWExecutableRoleNone for anything
 * else (a folder, a device, a FIFO, a file that cannot be read). */
GWExecutableRole GWExecutableRoleOfFile(NSString *path);

/* What a file of this name is by convention, without a look at it: a
 * library ("libz.so", "libz.so.1.2"), an object file ("a.o"), a core dump
 * ("core", "core.1234").  Only a first word: the header decides. */
GWExecutableRole GWExecutableRoleLikelyOfName(NSString *name);

/* The kind shown for a role (S-SHELL-116): "Executable", "Shared Library",
 * "Object File", "Core Dump"; nil for GWExecutableRoleNone. */
NSString *GWExecutableRoleKind(GWExecutableRole role);

/* ---- Opening an ELF file (S-SHELL-117 to S-SHELL-119) ---- */

/* What is known about a file being opened. */
typedef struct {
  GWExecutableRole role;
  /* It is a program of another system or processor (S-SHELL-110). */
  BOOL foreign;
  /* The user may run it now (the system's own access check). */
  BOOL runnable;
  /* The user owns it, or is the administrator: they may change its mode. */
  BOOL owned;
  /* Its owner's executable bit (for the administrator: any bit) is set. */
  BOOL ownerMarked;
  /* Any executable bit is set. */
  BOOL anyMarked;
  /* The volume it is on is read-only. */
  BOOL readOnlyVolume;
  /* An application claims it. */
  BOOL claimed;
} GWExecutableFacts;

typedef NS_ENUM(NSInteger, GWExecutableOpening) {
  /* Not an ELF file: opened the way any document is. */
  GWExecutableOpeningAsDocument = 0,
  /* A program that can run here: run it. */
  GWExecutableOpeningRun,
  /* A program of another system: refused, whatever its bits. */
  GWExecutableOpeningRefuseForeign,
  /* A program the user owns without its bit: ask to mark it and run it. */
  GWExecutableOpeningAskToMark,
  /* Without its bit, and the user does not own it. */
  GWExecutableOpeningNotOwner,
  /* Without its bit, on a volume that cannot be changed. */
  GWExecutableOpeningReadOnly,
  /* Marked, but the system does not let the user run it (the bit is not
   * the user's, or the volume does not allow programs). */
  GWExecutableOpeningNotAllowed,
  /* No program (a library, an object file, a core dump) that an
   * application claims: it opens there. */
  GWExecutableOpeningInApplication,
  /* No program and nobody claims it: the user is told it cannot open. */
  GWExecutableOpeningNotAProgram
};

/* Decides what opening a file does (S-SHELL-117, S-SHELL-118).  Nothing
 * here changes a file: marking happens only after the user agreed. */
GWExecutableOpening GWDecideExecutableOpening(GWExecutableFacts facts);

/* Gathers the facts of the file at path for role; claimed and foreign are
 * the caller's (they need the application database and the host). */
GWExecutableFacts GWExecutableFactsOfFile(NSString *path, GWExecutableRole role);

/* Sets the owner's executable bit, nothing else (S-SHELL-119).  NO and an
 * error text when it cannot be set. */
BOOL GWMarkOwnerExecutable(NSString *path, NSString **error);

/* The texts of the alerts (S-SHELL-117, S-SHELL-118).  The title of each
 * is GWLaunchFailureTitle's ("<name> could not be opened"). */
NSString *GWExecutableOpeningMessage(GWExecutableOpening opening, NSString *name,
                                     GWExecutableRole role);
/* The button that marks and opens; the other button is "Cancel". */
extern NSString *const GWMarkExecutableButton;
/* The alert when marking failed. */
NSString *GWMarkExecutableFailedMessage(NSString *name, NSString *error);
