/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */
/*
 * Changes fswatcher reports in watched folders, gathered into as few
 * changes as tell the same.
 *
 * Another program that creates or removes many files in a shown folder
 * makes fswatcher send a change for every few files it reads at once.
 * Every change makes each view showing the folder sort and lay out all its
 * items again and draw, so a burst of a few thousand files took seconds to
 * settle while the views worked through hundreds of changes.  Here the
 * creations and removals in each folder wait until no new one has come for
 * a moment (or until a longer moment has passed, so a long burst is shown
 * as it goes) and go out as one removal and one creation per folder.
 *
 * Names are kept by what happened to them last: a file created and removed
 * again is only removed, one removed and created again (replaced) is
 * removed and then created.  A change of any other kind first sends what
 * waits, so the order of events the views see is kept.
 *
 * A timer on the main run loop sends the changes; nothing here blocks.
 */
#import <Foundation/Foundation.h>

@interface GWWatchEventCoalescer : NSObject {
@private
  void (^_handler)(NSDictionary *info);
  NSMutableArray *_folders;      /* folder paths, in the order they came */
  NSMutableDictionary *_changes; /* folder path -> GWWatchFolderChanges */
  NSTimer *_timer;
  NSDate *_firstPending;
  NSTimeInterval _quietInterval;
  NSTimeInterval _maximumDelay;
}

/* The handler gets each change as fswatcher would have sent it: a
 * dictionary with "path", "event" and, for creations and removals,
 * "files". */
- (id)initWithHandler:(void (^)(NSDictionary *info))handler;

/* How long no new creation or removal must come before the waiting ones go
 * out (default 0.03 s), and how long any may wait at most (default 0.2 s). */
- (void)setQuietInterval:(NSTimeInterval)interval;
- (void)setMaximumDelay:(NSTimeInterval)delay;

- (void)addEvent:(NSDictionary *)info;

/* Sends what waits now. */
- (void)flush;

@end
