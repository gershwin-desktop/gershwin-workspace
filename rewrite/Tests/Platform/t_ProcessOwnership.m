/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* A launch notice is ours only when its program runs as this user on this
 * display and screen (S-DOCK-023, Q-B-0051): the per-user notification
 * centre is shared by the sessions of that user on other displays. */

#import "GWProcessOwnership.h"
#import "Testing.h"
#include <unistd.h>

int main(void)
{
  @autoreleasepool {
    START_SET("display names")
    PASS(GWDisplayNameIsLocal(@":0"), "\":0\" is local");
    PASS(GWDisplayNameIsLocal(@":10.1"), "\":10.1\" is local");
    PASS(GWDisplayNameIsLocal(@"unix:0"), "\"unix:0\" is local");
    PASS(!GWDisplayNameIsLocal(@"localhost:10.0"),
         "\"localhost\" is a forwarded connection, a different server");
    PASS(!GWDisplayNameIsLocal(@"host:0"), "another host is not local");
    PASS(!GWDisplayNameIsLocal(nil) && !GWDisplayNameIsLocal(@""), "no name is not local");
    PASS(GWSameDisplay(@":0", @"unix:0"), "\":0\" and \"unix:0\" are one server");
    PASS(GWSameDisplay(@":0", @":0.0"), "no screen is screen 0");
    PASS(!GWSameDisplay(@":0", @":0.1"), "another screen is another display");
    PASS(!GWSameDisplay(@":0", @":1"), "another number is another display");
    PASS(!GWSameDisplay(@":10.0", @"localhost:10.0"), "a forwarded display is not the local one");
    PASS(GWSameDisplay(@"Host:3", @"host:3.0"), "other hosts compare by name without case");
    PASS(!GWSameDisplay(nil, @":0") && !GWSameDisplay(@":0", @""),
         "an unknown display matches none");
    END_SET("display names")

    START_SET("whose notice")
    int me = (int)getuid();
    PASS(GWLaunchNoticeIsOurs(100, nil, me, @":0", me, @":0"), "same user, same display");
    PASS(!GWLaunchNoticeIsOurs(100, nil, me + 1, @":0", me, @":0"), "another user");
    PASS(!GWLaunchNoticeIsOurs(100, nil, me, @":1", me, @":0"), "another display");
    PASS(!GWLaunchNoticeIsOurs(100, nil, me, @":0.1", me, @":0"), "another screen");
    PASS(GWLaunchNoticeIsOurs(100, nil, -1, nil, me, @":0"),
         "a process that cannot be inspected is taken as ours");
    PASS(GWLaunchNoticeIsOurs(100, @":0", me, @":9", me, @":0"),
         "the display the notice names wins over the process environment");
    PASS(!GWLaunchNoticeIsOurs(100, @"localhost:10.0", me, nil, me, @":0"),
         "a notice naming a forwarded display");
    PASS(GWLaunchNoticeIsOurs(0, @":0", -1, nil, me, @":0"), "no pid but our display");
    PASS(!GWLaunchNoticeIsOurs(0, @":1", -1, nil, me, @":0"), "no pid, another display");
    PASS(!GWLaunchNoticeIsOurs(0, nil, -1, nil, me, @":0"), "neither pid nor display");
    PASS(GWLaunchNoticeIsOurs(100, nil, me, nil, me, nil), "no display of our own: not compared");
    END_SET("whose notice")

    START_SET("this process")
    NSDictionary *info = @{@"NSApplicationProcessIdentifier" : @((int)getpid())};
    PASS(GWLaunchNoticeBelongsToSession(info), "a notice for this very process is ours");
    PASS(!GWLaunchNoticeBelongsToSession(@{}), "an empty notice is not");
    END_SET("this process")
  }
  return 0;
}
