/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* Which programs belong to this session (S-DOCK-023, Q-B-0051).  The
 * per-user notification centre carries the launch notices of every session
 * of the user, also those on other displays, and the process table shows
 * every user's programs, so a notice is acted on only when its program runs
 * as the current user on the same X display and screen.  The decisions are
 * plain functions; GWLaunchNoticeBelongsToSession reads the system. */

#ifndef GW_PROCESS_OWNERSHIP_H
#define GW_PROCESS_OWNERSHIP_H

#import <Foundation/Foundation.h>

/* Key of a launch notice's user info that names the display of the
 * launch, when its sender knows it. */
extern NSString *const GWLaunchNoticeDisplayKey;

/* YES for ":N", ":N.S" and "unix:N" names (the server on this machine).
 * "localhost:N" is not: it is usually a forwarded connection to another
 * machine's server. */
BOOL GWDisplayNameIsLocal(NSString *name);

/* Whether two display names are the same server and screen.  A missing
 * screen is screen 0; local names compare by number, other names also by
 * host without regard to case.  An unknown (nil or empty) name matches
 * nothing. */
BOOL GWSameDisplay(NSString *a, NSString *b);

/* The rule.  pid is the notice's process (0 when it names none);
 * noticeDisplay the display it names, if any; processUser and
 * processDisplay what the system says of that process (-1 and nil when
 * unknown, GWUserOther for another user of unknown number); ourUser and ourDisplay this session's.
 * A notice naming neither a process nor a display is not ours; unknown facts do not exclude. */
BOOL GWLaunchNoticeIsOurs(int pid, NSString *noticeDisplay, int processUser,
                          NSString *processDisplay, int ourUser, NSString *ourDisplay);

/* GWUserOfProcess answers this when the process is known to belong to
 * another user whose number the system does not tell (a refused signal). */
#define GWUserOther (-2)

/* The user who owns process pid, -1 when it cannot be told. */
int GWUserOfProcess(int pid);

/* The display in the environment of process pid, where the system lets
 * it be read (Linux, for processes of this user); nil otherwise. */
NSString *GWDisplayOfProcess(int pid);

/* The rule applied to a launch notice's user info, with the facts read from
 * the system. */
BOOL GWLaunchNoticeBelongsToSession(NSDictionary *info);

#endif
