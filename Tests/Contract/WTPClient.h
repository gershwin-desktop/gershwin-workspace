/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* WTPClient.h - the test side of the Workspace Test Protocol (WTP.h): a
 * connection to whichever application answers under WTPConnectionName, and
 * typed helpers so a test reads as the scenario it checks. */

#import <Foundation/Foundation.h>
#import "WTP.h"

/* A C string describing object, for ObjectTesting messages: PASS formats
 * with printf, which has no %@. */
static inline const char *WTPStr(id object)
{
  return [[object description] UTF8String];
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
