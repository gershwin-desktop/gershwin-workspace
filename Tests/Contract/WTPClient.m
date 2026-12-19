/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "WTPClient.h"

@implementation WTPClient

+ (WTPClient *)connectWithTimeout:(NSTimeInterval)timeout
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: timeout];

  do
    {
      id proxy = [NSConnection rootProxyForConnectionWithRegisteredName: WTPConnectionName
                                                                   host: @""];

      if (proxy != nil)
        {
          WTPClient *client = [[[WTPClient alloc] init] autorelease];

          [proxy setProtocolForProxy: @protocol(WTP)];
          client->_app = [proxy retain];
          return client;
        }
      [NSThread sleepForTimeInterval: 0.25];
    }
  while ([deadline timeIntervalSinceNow] > 0);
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
  NSDictionary *answer = [_app waitForIdle: timeout];

  /* Asked again once the application has left the wait it was in. */
  while (![WTPClient succeeded: answer]
         && [[answer objectForKey: WTPKeyError] isEqual: WTPErrorNested]
         && [deadline timeIntervalSinceNow] > 0)
    {
      [NSThread sleepForTimeInterval: 0.05];
      answer = [_app waitForIdle: MAX([deadline timeIntervalSinceNow], 0.0)];
    }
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
