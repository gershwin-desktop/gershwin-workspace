/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* S-NET-004 (Q-C-0218): browsing waits for the mDNS daemon to be listening,
 * because the Avahi backend aborts the whole process when it browses without
 * its daemon.  Asking whether it may browse must itself be safe. */

#import "GWNetwork.h"
#import "Testing.h"
#import <Foundation/Foundation.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

/* Whether anything listens on the socket at path. */
static BOOL Listening(NSString *path)
{
  struct sockaddr_un address;
  int fd = socket(AF_UNIX, SOCK_STREAM, 0);
  BOOL connected;

  if (fd < 0) {
    return NO;
  }
  memset(&address, 0, sizeof(address));
  address.sun_family = AF_UNIX;
  strncpy(address.sun_path, [path fileSystemRepresentation], sizeof(address.sun_path) - 1);
  connected = connect(fd, (struct sockaddr *)&address, sizeof(address)) == 0;
  close(fd);
  return connected;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("S-NET-004 Q-C-0218 browsing only with a daemon listening")
  BOOL available = [GWNetworkBrowser mDNSAvailable];
  BOOL daemon = Listening(@"/run/avahi-daemon/socket") ||
                Listening(@"/var/run/avahi-daemon/socket") || Listening(@"/var/run/mdnsd") ||
                Listening(@"/var/run/mDNSResponder") || Listening(@"/run/mdnsd");
  PASS(!daemon ? !available : YES, "with no daemon listening, discovery is not offered");
  PASS([GWNetworkBrowser mDNSAvailable] == available,
       "asking again gives the same answer, and does not abort the process");
  END_SET("S-NET-004 Q-C-0218 browsing only with a daemon listening")

  [pool release];
  return 0;
}
