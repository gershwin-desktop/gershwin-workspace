/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The messages that say a helper program is not installed (S-SHELL-129).
 * The layers that need a program (network mounts, disk images, archives,
 * image writing) only return text, which travels through several layers
 * before an alert shows it.  A message made here is remembered with the
 * program it names, so whatever shows it can recognize it and offer the
 * program's package with PackageManager, without every layer between
 * having to carry the name.  Thread-safe: workers make the messages, the
 * main thread shows them. */

#import <Foundation/Foundation.h>

/* format with the program's name for its one %@, remembered as naming
 * program. */
FOUNDATION_EXPORT NSString *GWMissingProgramMessage(NSString *program, NSString *format);

/* The program a message made above names when text holds it, as it is or
 * inside a longer sentence; nil otherwise.  Only the most recent messages
 * are remembered. */
FOUNDATION_EXPORT NSString *GWMissingProgramInText(NSString *text);
