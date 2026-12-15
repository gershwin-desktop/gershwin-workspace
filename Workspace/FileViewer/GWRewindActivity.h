/* GWRewindActivity.h
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#ifndef GW_REWIND_ACTIVITY_H
#define GW_REWIND_ACTIVITY_H

#import <Foundation/Foundation.h>

/* What the Rewind window is busy with: looking for the snapshots of the
 * folder it shows, putting items back, both or neither. The two run on
 * their own threads and may overlap (the window can turn to another folder
 * while a restore copies), yet they shared one spinner and one status line,
 * so whichever ended first stopped the spinner and wrote over the other's
 * status.
 *
 * Activities: Listing, Restoring (each on or off).
 * Transitions:
 *   ListStarted     Listing on (a new folder; an older listing is dropped)
 *   ListEnded       Listing off
 *   RestoreStarted  Restoring on
 *   RestoreEnded    Restoring off
 * The spinner turns while either is on. The status line belongs to a
 * restore while one runs, then to the listing, then to the last result.
 *
 * Foundation-only so the table can be walked headless (t_GWRewindActivity). */

typedef enum {
  GWRewindIdle = 0,
  GWRewindListing = 1 << 0,
  GWRewindRestoring = 1 << 1
} GWRewindActivity;

typedef enum {
  GWRewindListStarted,
  GWRewindListEnded,
  GWRewindRestoreStarted,
  GWRewindRestoreEnded
} GWRewindActivityEvent;

static inline unsigned
GWRewindActivityAfterEvent(unsigned activity, GWRewindActivityEvent event)
{
  switch (event) {
    case GWRewindListStarted:
      return activity | GWRewindListing;
    case GWRewindListEnded:
      return activity & ~(unsigned)GWRewindListing;
    case GWRewindRestoreStarted:
      return activity | GWRewindRestoring;
    case GWRewindRestoreEnded:
      return activity & ~(unsigned)GWRewindRestoring;
  }
  return activity;
}

static inline BOOL
GWRewindActivityIsBusy(unsigned activity)
{
  return activity != GWRewindIdle;
}

/* Which activity the status line speaks for now; GWRewindIdle when it
 * shows what the last one that ended left there. */
static inline GWRewindActivity
GWRewindActivityShownInStatus(unsigned activity)
{
  if (activity & GWRewindRestoring) {
    return GWRewindRestoring;
  }
  if (activity & GWRewindListing) {
    return GWRewindListing;
  }
  return GWRewindIdle;
}

#endif
