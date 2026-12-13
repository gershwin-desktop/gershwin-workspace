/* t_MDNSDaemonProbe.m - network browsing starts only when the mDNS daemon
 * answers at its socket.  Without the daemon the Avahi backend asserts
 * and aborts the process; that used to be caught with a process-wide
 * SIGABRT handler, which swallowed real crashes on every thread.
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */
#import <Foundation/Foundation.h>
#import "NetworkServiceManager.h"
#import "Testing.h"
#include <signal.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSString *dir = NSTemporaryDirectory();
  NSString *listening = [dir stringByAppendingPathComponent:
    [NSString stringWithFormat:@"mdns-%d.sock", getpid()]];
  NSString *stale = [dir stringByAppendingPathComponent:
    [NSString stringWithFormat:@"mdns-stale-%d.sock", getpid()]];
  struct sockaddr_un addr;
  struct sigaction before;
  struct sigaction after;
  int fd;
  int staleFd;

  memset(&addr, 0, sizeof(addr));
  addr.sun_family = AF_UNIX;
  strncpy(addr.sun_path, [listening fileSystemRepresentation], sizeof(addr.sun_path) - 1);
  fd = socket(AF_UNIX, SOCK_STREAM, 0);
  bind(fd, (struct sockaddr *)&addr, sizeof(addr));
  listen(fd, 1);

  /* A socket file whose daemon is gone. */
  strncpy(addr.sun_path, [stale fileSystemRepresentation], sizeof(addr.sun_path) - 1);
  staleFd = socket(AF_UNIX, SOCK_STREAM, 0);
  bind(staleFd, (struct sockaddr *)&addr, sizeof(addr));
  close(staleFd);

  PASS(GWMDNSDaemonListensAt(@[ @"/nonexistent/socket", listening ]),
       "a daemon listening at one of the sockets is found");
  PASS(GWMDNSDaemonListensAt(@[ @"/nonexistent/socket" ]) == NO,
       "no socket, no daemon");
  PASS(GWMDNSDaemonListensAt(@[ stale ]) == NO, "a socket nobody listens at is no daemon");

  sigaction(SIGABRT, NULL, &before);
  [NetworkServiceManager sharedManager];
  [NSThread sleepForTimeInterval:0.5];
  sigaction(SIGABRT, NULL, &after);
  PASS(after.sa_handler == before.sa_handler, "the network services leave SIGABRT alone");

  close(fd);
  unlink([listening fileSystemRepresentation]);
  unlink([stale fileSystemRepresentation]);
  [arp release];
  return 0;
}
