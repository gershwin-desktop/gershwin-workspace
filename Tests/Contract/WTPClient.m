/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "WTPClient.h"

@implementation WTPClient

/* How long a call into the application may take before the test gives up
 * on it.  Without a limit a call into an application that never answers,
 * such as one held in a tracking loop by a button the test keeps down,
 * waits for ever and the suite runs into the CI job's time limit; with it
 * the call raises, the test fails and the next ones go on. */
static const NSTimeInterval WTPReplyLimit = 120.0;

/* How long the application may take to hand over its root object.  A
 * busy application answers within this, a hung one does not. */
static const NSTimeInterval WTPConnectLimit = 30.0;

+ (WTPClient *)connectWithTimeout:(NSTimeInterval)timeout
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: timeout];
  NSString *silent = nil;

  do
    {
      NSConnection *connection = [NSConnection connectionWithRegisteredName: WTPConnectionName
                                                                       host: @""];
      id proxy = nil;

      if (connection != nil)
        {
          [connection setReplyTimeout: MAX(timeout, WTPConnectLimit)];
          [connection setRequestTimeout: MAX(timeout, WTPConnectLimit)];
          NS_DURING
            proxy = [connection rootProxy];
          NS_HANDLER
            proxy = nil;
            silent = [localException reason];
          NS_ENDHANDLER
        }
      else
        {
          silent = nil;
        }
      if (proxy != nil)
        {
          WTPClient *client = [[[WTPClient alloc] init] autorelease];

          [connection setReplyTimeout: WTPReplyLimit];
          [connection setRequestTimeout: WTPReplyLimit];
          [proxy setProtocolForProxy: @protocol(WTP)];
          client->_app = [proxy retain];
          return client;
        }
      [NSThread sleepForTimeInterval: 0.25];
    }
  while ([deadline timeIntervalSinceNow] > 0);
  /* An application that holds the name but does not answer is there and
   * hung: that fails the test, where no application at all skips it. */
  if (silent != nil)
    {
      [NSException raise: NSPortTimeoutException
                  format: @"the application holds %@ but does not answer (%@)",
                          WTPConnectionName, silent];
    }
  return nil;
}

- (void)dealloc
{
  [_app release];
  [super dealloc];
}

- (id<WTP>)app
{
  return _app;
}

+ (BOOL)succeeded:(NSDictionary *)answer
{
  return [[answer objectForKey: WTPKeyOK] boolValue];
}

- (BOOL)waitUntilIdle:(NSTimeInterval)timeout
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: timeout];
  NSConnection *connection = [(NSDistantObject *)_app connectionForProxy];
  NSTimeInterval limit = [connection replyTimeout];
  NSDictionary *answer;

  /* The application answers only once it is idle or timeout has passed. */
  [connection setReplyTimeout: MAX(limit, timeout + WTPReplyLimit)];
  answer = [_app waitForIdle: timeout];

  /* Asked again once the application has left the wait it was in. */
  while (![WTPClient succeeded: answer]
         && [[answer objectForKey: WTPKeyError] isEqual: WTPErrorNested]
         && [deadline timeIntervalSinceNow] > 0)
    {
      [NSThread sleepForTimeInterval: 0.05];
      answer = [_app waitForIdle: MAX([deadline timeIntervalSinceNow], 0.0)];
    }
  [connection setReplyTimeout: limit];
  return [WTPClient succeeded: answer];
}

- (NSDictionary *)windowForPath:(NSString *)path
{
  NSArray *all = [_app windows];
  NSUInteger i;

  for (i = 0; i < [all count]; i++)
    {
      NSDictionary *w = [all objectAtIndex: i];

      if ([[w objectForKey: WTPWindowKind] isEqual: WTPKindViewer]
          && [[[w objectForKey: WTPWindowPath] stringByStandardizingPath]
                 isEqualToString: [path stringByStandardizingPath]])
        {
          return w;
        }
    }
  return nil;
}

- (NSDictionary *)windowNumbered:(NSNumber *)number
{
  NSArray *all = [_app windows];
  NSUInteger i;

  for (i = 0; i < [all count]; i++)
    {
      NSDictionary *w = [all objectAtIndex: i];

      if ([[w objectForKey: WTPWindowNumber] isEqual: number])
        {
          return w;
        }
    }
  return nil;
}

- (NSDictionary *)itemNamed:(NSString *)name inWindow:(NSNumber *)window
{
  NSArray *items = [_app itemsInWindow: window];
  NSUInteger i;

  for (i = 0; i < [items count]; i++)
    {
      NSDictionary *item = [items objectAtIndex: i];

      if ([[item objectForKey: WTPItemName] isEqualToString: name])
        {
          return item;
        }
    }
  return nil;
}

- (NSArray *)itemNamesInWindow:(NSNumber *)window
{
  NSArray *items = [_app itemsInWindow: window];
  NSMutableArray *names = [NSMutableArray array];
  NSUInteger i;

  for (i = 0; i < [items count]; i++)
    {
      [names addObject: [[items objectAtIndex: i] objectForKey: WTPItemName]];
    }
  return names;
}

- (NSDictionary *)menuItem:(NSString *)path
{
  NSString *parent = @"";
  NSArray *items;
  NSUInteger i;
  NSRange sep = [path rangeOfString: @" > " options: NSBackwardsSearch];

  if (sep.location != NSNotFound)
    {
      parent = [path substringToIndex: sep.location];
    }
  items = [_app menuItemsUnder: parent];
  for (i = 0; i < [items count]; i++)
    {
      NSDictionary *item = [items objectAtIndex: i];

      if ([[item objectForKey: WTPMenuPath] isEqualToString: path])
        {
          return item;
        }
    }
  return nil;
}

@end
