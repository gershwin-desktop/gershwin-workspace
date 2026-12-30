/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* The focus handover when the key window closes (S-VIEW-337, Q-C-0051,
 * Q-C-0052).  The window manager keeps offering focus around while the old
 * window goes away, and a late offer can reach a window after the
 * replacement already has its own focus; a menu command would then go to
 * the wrong window.  So a handover stays in force until the manager has
 * left focus alone for a while, and meanwhile a window other than the taker
 * refuses an offer, which restarts the wait.
 *
 * Main thread only.  Times are seconds on any one clock; the callers pass
 * them in so the rule can be tested without waiting. */

#import <AppKit/AppKit.h>

@interface GWKeyHandover : NSObject

/* How long the manager must leave focus alone for the handover to end. */
@property (nonatomic) NSTimeInterval quietInterval;

/* The longest a handover may last however often the manager offers focus,
 * because the toolkit asks a window whether it can become key on its own
 * occasions too, and those must not keep the other windows locked out. */
@property (nonatomic) NSTimeInterval longestHandover;

+ (GWKeyHandover *)sharedHandover;

/* The current time on the clock the handover is used with. */
+ (NSTimeInterval)now;

/* window takes the keyboard from the closing key window; any earlier
 * handover is replaced. */
- (void)beginForTaker:(id)taker at:(NSTimeInterval)now;

/* Whether window must refuse a focus offer that arrives at now: a handover
 * is in force and window is not its taker.  A refusal restarts the wait;
 * an offer after the quiet interval finds the handover over. */
- (BOOL)refusesOfferTo:(id)window at:(NSTimeInterval)now;

/* Ends the handover at once: the user's own click picks the key window. */
- (void)end;

/* window became key on the application's own request; a window other than
 * the taker means the application chose anew, which ends the handover. */
- (void)noteKeyWindow:(id)window;

@end

/* The window of a viewer: it asks the handover before it takes the window
 * manager's focus offer, so a refused offer never makes it key, not even
 * briefly (Q-C-0052).  An offer read while another window of the
 * application holds the keyboard is stale and dropped as well.  Only those
 * offers are refused: the application making a window key, or the user's
 * press, always wins. */
@interface GWViewerWindow : NSWindow
@end
