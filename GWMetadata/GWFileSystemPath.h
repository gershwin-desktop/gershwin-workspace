/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#ifndef GWFILESYSTEMPATH_H
#define GWFILESYSTEMPATH_H

/* A path as the C library takes it.  GNUstep's -fileSystemRepresentation
   returns UTF-16 on Windows, where the narrow-string calls want UTF-8; on
   the other platforms it is the plain -fileSystemRepresentation. */
#ifdef _WIN32
#define GW_FSREP(path) [(path) UTF8String]
#else
#define GW_FSREP(path) [(path) fileSystemRepresentation]
#endif

#endif /* GWFILESYSTEMPATH_H */
