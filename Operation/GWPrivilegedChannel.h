/*
 * GWPrivilegedChannel.h
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#ifndef GW_PRIVILEGED_CHANNEL_H
#define GW_PRIVILEGED_CHANNEL_H

#import <Foundation/Foundation.h>

/* The messages between Workspace and the file operation it runs as root
 * (GWPrivilegedExecutor.h). They travel over the pipes of the sudo
 * process, not over a connection: a socket the root process listened on
 * could be reached by every user of the machine, a pipe only by the two
 * processes. A message is a property list array, its first element the
 * name; on the wire it is the length of the binary property list (four
 * bytes, most significant first) followed by the list. */

/* The flag Workspace is started with to be the root side (main.m). */
extern const char *const GWFileOperationHelperFlag;

/* Workspace to root: the archived operation dictionary once the root side
 * is ready (sending it earlier could fill the pipe while sudo asks for the
 * password, and block Workspace), then whether only older items are
 * replaced, then the start; Stop and the answers to the questions the
 * root side asked at any time. */
extern NSString *const GWPrivilegedOperation; /* data */
extern NSString *const GWPrivilegedOnlyOlder; /* bool */
extern NSString *const GWPrivilegedStart;
extern NSString *const GWPrivilegedStop;   /* bool */
extern NSString *const GWPrivilegedAnswer; /* integer */

/* Root to Workspace: running, so sudo was given the password; then
 * FileOpInfoProtocol, message by message. */
extern NSString *const GWPrivilegedReady;
extern NSString *const GWPrivilegedRegistered;    /* bool: names clash */
extern NSString *const GWPrivilegedProgressItems; /* items, bytes */
extern NSString *const GWPrivilegedProgressDone;  /* items, bytes */
extern NSString *const GWPrivilegedStatusText;    /* text or nothing */
extern NSString *const GWPrivilegedHideProgress;
extern NSString *const GWPrivilegedProcessedFiles; /* data */
extern NSString *const GWPrivilegedCompletedItems; /* data */
extern NSString *const GWPrivilegedDidChange;
extern NSString *const GWPrivilegedEndOperation;
extern NSString *const GWPrivilegedCleanUp;
extern NSString *const GWPrivilegedAskToSkip;  /* name, error: answer */
extern NSString *const GWPrivilegedErrorAlert; /* message: answer */

/* The bytes of one message, or nil if it is no property list. */
NSData *GWPrivilegedEncodeMessage(NSArray *message);

/* Takes the complete messages off the front of buffer and leaves a
 * partial one there. Sets *malformed and stops at a message that does not
 * decode to an array starting with a name. */
NSArray *GWPrivilegedTakeMessages(NSMutableData *buffer, BOOL *malformed);

/* Writes all of data to descriptor; NO when the other side has gone. */
BOOL GWPrivilegedWriteAll(int descriptor, NSData *data);

#endif
