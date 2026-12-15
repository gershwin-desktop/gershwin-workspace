/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* A stand-in for rclone's remote control daemon, so the Cloud Storage
 * tests need neither rclone nor a cloud server.  It listens on 127.0.0.1,
 * answers each call with the reply set for its path (or with the next of
 * several replies, the last of which then stays), and records every call
 * it got. */

#import <Foundation/Foundation.h>

@interface CloudMockRC : NSObject {
  int _listener;
  unsigned short _port;
  NSLock *_lock;
  NSMutableDictionary *_replies;
  NSMutableArray *_calls;
  NSString *_expectedAuthorization;
  volatile BOOL _stopping;
  BOOL _running;
}

/* Starts listening on a free port; only requests with this user and
 * password are answered, anything else gets 401 as from rclone. */
- (instancetype)initWithUser:(NSString *)user password:(NSString *)password;

- (NSURL *)url;

/* The reply to calls of path: HTTP status and JSON body. */
- (void)replyTo:(NSString *)path status:(int)status json:(id)json;

/* Several replies to path, one per call; the last one is repeated. */
- (void)replyTo:(NSString *)path withSequence:(NSArray *)jsonReplies;

/* Each call: a dictionary with "path", "params" (the decoded JSON input)
 * and "authorized" (whether the password matched). */
- (NSArray *)calls;
- (NSArray *)callsTo:(NSString *)path;
- (void)forgetCalls;

- (void)stop;

@end
