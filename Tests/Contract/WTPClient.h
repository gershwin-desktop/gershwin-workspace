/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* WTPClient.h - the test side of the Workspace Test Protocol (WTP.h): a
 * connection to whichever application answers under WTPConnectionName, and
 * typed helpers so a test reads as the scenario it checks. */

#import <Foundation/Foundation.h>
#import "WTP.h"

/* A local copy of a value that came over the connection.  Collections and
 * strings from the application are proxies, whose -description names the
 * proxy, not the value. */
static inline id WTPPlain(id value)
{
  if ([value isKindOfClass: [NSArray class]])
    {
      NSMutableArray *copy = [NSMutableArray array];
      NSUInteger i;

      for (i = 0; i < [value count]; i++)
        {
          [copy addObject: WTPPlain([value objectAtIndex: i])];
        }
      return copy;
    }
  if ([value isKindOfClass: [NSDictionary class]])
    {
      NSMutableDictionary *copy = [NSMutableDictionary dictionary];
      NSArray *keys = [value allKeys];
      NSUInteger i;

      for (i = 0; i < [keys count]; i++)
        {
          [copy setObject: WTPPlain([value objectForKey: [keys objectAtIndex: i]])
                   forKey: WTPPlain([keys objectAtIndex: i])];
        }
      return copy;
    }
  if ([value isKindOfClass: [NSString class]])
    {
      return [NSString stringWithString: value];
    }
  if ([value isKindOfClass: [NSNumber class]])
    {
      return [NSNumber numberWithDouble: [value doubleValue]];
    }
  return value;
}

/* A C string describing object, for ObjectTesting messages: PASS formats
 * with printf, which has no %@. */
static inline const char *WTPStr(id object)
{
  return [[WTPPlain(object) description] UTF8String];
}

@interface WTPClient : NSObject
{
  id _app;
}

/* The connected client, or nil when nothing answers within timeout seconds. */
+ (WTPClient *)connectWithTimeout:(NSTimeInterval)timeout;

/* The remote object, for calls this class has no helper for. */
- (id<WTP>)app;

/* YES once the app reports idle.  Named apart from the protocol's
 * -waitForIdle:, which answers a dictionary. */
- (BOOL)waitUntilIdle:(NSTimeInterval)timeout;

/* The window dictionary of the first viewer window showing path, or nil. */
- (NSDictionary *)windowForPath:(NSString *)path;
/* Its current description, looked up again by number. */
- (NSDictionary *)windowNumbered:(NSNumber *)number;
- (NSDictionary *)itemNamed:(NSString *)name inWindow:(NSNumber *)window;
- (NSArray *)itemNamesInWindow:(NSNumber *)window;
- (NSDictionary *)menuItem:(NSString *)path;
/* YES when the command answered WTPKeyOK. */
+ (BOOL)succeeded:(NSDictionary *)answer;

@end
