/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Our own addition to the stream: the documented behaviour is to watch a
 * whole tree, which costs one kernel watch per directory.  A client that
 * shows a single folder asks for the folder alone.  Call before
 * FSEventStreamStart. */

#import "FSEvents.h"

void GWEventStreamSetRecursive(FSEventStreamRef streamRef, Boolean recursive);

/* NO on a platform that has only the timer fallback, where a stream says
 * "scan everything" at intervals instead of naming changes. */
Boolean GWEventStreamHasNativeBackend(void);
