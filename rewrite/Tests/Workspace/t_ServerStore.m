/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Go > Connect to Server's addresses and the servers it remembers
 * (Network.md 1.4): an address read the way Connect reads it (S-NET-202),
 * the recent servers (S-NET-201) and the favorite servers (S-NET-207), and
 * what picture each kind of Network entry wears (S-NET-111). */

#import "Testing.h"
#import <Foundation/Foundation.h>

#import "../../Workspace/GWNetworkPictures.h"
#import "../../Workspace/GWServerStore.h"

int main(void)
{
  NSString *home = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"gwserverstore-%d", getpid()]];
  /* The servers are defaults keys: keep them out of the real ones. */
  setenv("GNUSTEP_USER_DEFAULTS_DIR",
         [[home stringByAppendingPathComponent:@"Defaults"] fileSystemRepresentation], 1);
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *error = nil;

  START_SET("S-NET-202 an address is read the way Connect reads it")
  PASS_EQUAL(GWNormalizedServerAddress(@"nas.local", &error), @"smb://nas.local",
             "a bare host name is an SMB server");
  PASS_EQUAL(GWNormalizedServerAddress(@"smb://nas.local/Public", &error),
             @"smb://nas.local/Public", "an SMB share keeps its share");
  PASS_EQUAL(GWNormalizedServerAddress(@"sftp://ada@pi.local:2222", &error),
             @"sftp://ada@pi.local:2222", "an SFTP server keeps its user and port");
  PASS_EQUAL(GWNormalizedServerAddress(@"  SMB://NAS  ", &error), @"smb://NAS",
             "spaces around the address and the case of the scheme do not count");
  error = nil;
  PASS(GWNormalizedServerAddress(@"ftp://files.example", &error) == nil && [error length] > 0,
       "a scheme no route can mount is refused with a reason");
  error = nil;
  PASS(GWNormalizedServerAddress(@"", &error) == nil && [error length] > 0,
       "an empty address is refused with a reason");
  END_SET("S-NET-202 an address is read the way Connect reads it")

  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  [defaults removeObjectForKey:@"GWRecentServers"];
  [defaults removeObjectForKey:@"GWFavoriteServers"];
  GWServerStore *store = [[[GWServerStore alloc] initWithDefaults:defaults] autorelease];

  START_SET("S-NET-201 the recent servers")
  PASS([[store recentServers] count] == 0, "with nothing connected there are no recent servers");
  for (int i = 0; i < 12; i++) {
    [store rememberServer:[NSString stringWithFormat:@"smb://host%d/share", i]];
  }
  NSArray *recent = [store recentServers];
  PASS([recent count] == 10, "the last ten connected servers are kept");
  PASS([[recent firstObject] isEqual:@"smb://host11/share"] &&
           [[recent lastObject] isEqual:@"smb://host2/share"],
       "the newest comes first");
  [store rememberServer:@"smb://host5/share"];
  recent = [store recentServers];
  PASS([recent count] == 10 && [[recent firstObject] isEqual:@"smb://host5/share"],
       "a server connected again moves to the front, not twice into the list");
  [store clearRecentServers];
  PASS([[store recentServers] count] == 0, "Clear Recent Servers empties the list");
  END_SET("S-NET-201 the recent servers")

  START_SET("S-NET-207 the favorite servers")
  PASS([store addFavorite:@"nas.local"], "an address is added to the favorites");
  PASS([store addFavorite:@"sftp://pi.local"], "a second one is added after it");
  PASS(![store addFavorite:@"smb://nas.local"], "the same server is not added twice");
  PASS(![store addFavorite:@"ftp://files.example"], "an address that cannot be used is not added");
  PASS_EQUAL([store favoriteServers], (@[ @"smb://nas.local", @"sftp://pi.local" ]),
             "the favorites are kept in the order added, written the one way");
  [store removeFavorites:@[ @"smb://nas.local" ]];
  PASS_EQUAL([store favoriteServers], (@[ @"sftp://pi.local" ]), "Remove takes a favorite away");
  GWServerStore *again = [[[GWServerStore alloc] initWithDefaults:defaults] autorelease];
  PASS_EQUAL([again favoriteServers], (@[ @"sftp://pi.local" ]),
             "the favorites are kept in the defaults");
  [store removeFavorites:[store favoriteServers]];
  END_SET("S-NET-207 the favorite servers")

  START_SET("S-NET-111 each kind of entry wears a device picture, never a document")
  PASS_EQUAL(GWNetworkPictureKind(GWNetworkEntryHost, GWNetworkDeviceComputer), @"computer",
             "a computer wears a computer");
  PASS_EQUAL(GWNetworkPictureKind(GWNetworkEntryHost, GWNetworkDeviceFileServer), @"fileServer",
             "a file server wears a file server");
  PASS_EQUAL(GWNetworkPictureKind(GWNetworkEntryHost, GWNetworkDevicePrinter), @"printer",
             "a printer wears a printer");
  PASS_EQUAL(GWNetworkPictureKind(GWNetworkEntryWorkgroup, GWNetworkDeviceComputer),
             @"networkFolder", "a workgroup wears the network folder");
  PASS_EQUAL(GWNetworkPictureKind(GWNetworkEntryShare, GWNetworkDeviceComputer), @"sharePoint",
             "a share wears a share point");
  END_SET("S-NET-111 each kind of entry wears a device picture, never a document")

  [[NSFileManager defaultManager] removeItemAtPath:home error:NULL];
  [pool release];
  return 0;
}
