/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* A stand-in for "rclone authorize", so sign-in tests need neither rclone
 * nor a browser nor a cloud service.  It is a shell script in folder that
 * writes its arguments to folder/args, prints the sign-in link to standard
 * error as rclone does, and then the settings encoded as rclone encodes
 * them.  When folder/fail exists it ends with an error instead; when
 * folder/hang exists it waits until it is stopped. */

#import <Foundation/Foundation.h>

/* The link the fake asks the user to open. */
extern NSString *const CloudFakeRcloneLink;

/* Writes the script and returns its path. */
NSString *CloudFakeRclone(NSString *folder, NSDictionary *settings);
