/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* WorkspaceServices.m - the helper processes Workspace talks to over
 * distributed objects: fswatcher for file system changes, ddbd for
 * annotations and mdextractor for the metadata index, how each is started
 * and found, and what happens when one goes away. */

#import <AppKit/AppKit.h>
#import "Workspace.h"
#import "FSNFunctions.h"

@implementation Workspace (Services)

/* The daemons are started with --daemon so that they do not relaunch
 * themselves, and --auto so that they stop once no client is left. */
static NSArray *GWDaemonArguments(void)
{
  return [NSArray arrayWithObjects: @"--daemon", @"--auto", nil];
}

- (void)connectFSWatcher
{
  if (fswatcherLink == nil) {
    fswatcherLink = [[GWDaemonLink alloc] initWithName: @"fswatcher"
                                             arguments: GWDaemonArguments()
                                              protocol: @protocol(FSWatcherProtocol)
                                                  wait: 6.0
                                                target: self
                                              upAction: @selector(fswatcherLinkEnded:)
                                            diedAction: @selector(fswatcherLinkDied:)];
  }
  [fswatcherLink connect];
}

/* Once fswatcher answers it is told every path watched so far, the ones
 * asked for while it was starting included. */
- (void)fswatcherLinkEnded:(GWDaemonLink *)link
{
  id fswatcher = [link proxy];
  NSEnumerator *enumerator = [watchedPaths objectEnumerator];
  NSString *path;

  if (fswatcher == nil) {
    fswnotifications = NO;
    return;
  }
  [fswatcher registerClient: (id <FSWClientProtocol>)self isGlobalWatcher: NO];
  fswnotifications = YES;
  while ((path = [enumerator nextObject])) {
    NSUInteger i;

    for (i = 0; i < [watchedPaths countForObject: path]; i++) {
      [fswatcher client: (id <FSWClientProtocol>)self addWatcherForPath: path];
    }
  }
}

- (void)fswatcherLinkDied:(GWDaemonLink *)link
{
  if (NSRunAlertPanel(nil,
                      NSLocalizedString(@"The fswatcher connection died.\nDo you want to restart it?", @""),
                      NSLocalizedString(@"Yes", @""),
                      NSLocalizedString(@"No", @""),
                      nil)) {
    [self connectFSWatcher];
  } else {
    fswnotifications = NO;
    NSRunAlertPanel(nil,
                    NSLocalizedString(@"fswatcher notifications disabled!", @""),
                    NSLocalizedString(@"OK", @""),
                    nil,
                    nil);
  }
}

- (void)connectDDBd
{
  if (ddbdLink == nil) {
    ddbdLink = [[GWDaemonLink alloc] initWithName: @"ddbd"
                                        arguments: GWDaemonArguments()
                                         protocol: @protocol(DDBdProtocol)
                                             wait: 6.0
                                           target: self
                                         upAction: @selector(daemonLinkEnded:)
                                       diedAction: @selector(ddbdLinkDied:)];
  }
  [ddbdLink connect];
}

/* ddbd and mdextractor need nothing done once they answer. */
- (void)daemonLinkEnded:(GWDaemonLink *)link
{
}

- (void)ddbdLinkDied:(GWDaemonLink *)link
{
  NSRunAlertPanel(nil,
                  NSLocalizedString(@"ddbd connection died.", @""),
                  NSLocalizedString(@"OK", @""),
                  nil,
                  nil);
}

- (NSString *)ddbdGetAnnotationsForPath:(NSString *)path
{
  return [[ddbdLink proxy] annotationsForPath: path];
}

- (void)connectMDExtractor
{
  if (mdextractorLink == nil) {
    mdextractorLink = [[GWDaemonLink alloc] initWithName: @"mdextractor"
                                               arguments: nil
                                                protocol: @protocol(MDExtractorProtocol)
                                                    wait: 8.0
                                                  target: self
                                                upAction: @selector(daemonLinkEnded:)
                                              diedAction: @selector(mdextractorLinkDied:)];
  }
  [mdextractorLink connect];
}

- (void)mdextractorLinkDied:(GWDaemonLink *)link
{
  if (NSRunAlertPanel(nil,
                      NSLocalizedString(@"The mdextractor connection died.\nDo you want to restart it?", @""),
                      NSLocalizedString(@"Yes", @""),
                      NSLocalizedString(@"No", @""),
                      nil)) {
    [self connectMDExtractor];
  }
}

- (void)disconnectDaemons
{
  id fswatcher = [fswatcherLink proxy];

  if (fswatcher != nil) {
    NS_DURING
      [fswatcher unregisterClient: (id <FSWClientProtocol>)self];
    NS_HANDLER
    NS_ENDHANDLER
  }
  [fswatcherLink disconnect];
  [ddbdLink disconnect];
  [mdextractorLink disconnect];
}

- (void)addWatcherForPath:(NSString *)path
{
  // Always add to watchedPaths first - this queues it for later registration if fswatcher isn't available yet
  [watchedPaths addObject: path];
  
  /* While fswatcher starts the path waits in watchedPaths, which it is
   * told once it answers. */
  if (fswnotifications) {
    [self connectFSWatcher];
    [[fswatcherLink proxy] client: (id <FSWClientProtocol>)self addWatcherForPath: path];
  }
}

- (void)removeWatcherForPath:(NSString *)path
{
  [watchedPaths removeObject: path];

  if (fswnotifications) {
    [self connectFSWatcher];
    [[fswatcherLink proxy] client: (id <FSWClientProtocol>)self removeWatcherForPath: path];
  }
}

- (void)removeWatchersInsidePath:(NSString *)path
{
  NSEnumerator *enumerator = [[watchedPaths allObjects] objectEnumerator];
  NSString *watched;

  while ((watched = [enumerator nextObject]) != nil) {
    if ([watched isEqualToString: path] || isSubpathOfPath(path, watched)) {
      [self removeWatcherForPath: watched];
    }
  }
}

@end
