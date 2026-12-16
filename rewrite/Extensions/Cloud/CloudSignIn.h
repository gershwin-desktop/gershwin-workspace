/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* Storages such as Google Drive have no password to type: the user signs
 * in on the service's own page in the web browser.  "rclone authorize"
 * waits on localhost for the browser to come back from that page and then
 * prints the settings it got, the token above all.  A sign-in runs it,
 * hands on the page to open, and returns those settings, for
 * -[CloudRCClient addRemote:...settings:error:]. */

#import <Foundation/Foundation.h>

extern NSString *const CloudSignInErrorDomain;

enum { CloudSignInCancelled = 1, CloudSignInFailed = 2 };

@interface CloudSignIn : NSObject {
  NSString *_rclone;
  NSTask *_task;
  NSLock *_lock;
  BOOL _cancelled;
}

- (instancetype)initWithRclone:(NSString *)rclone;

/* Signs in to a storage of the rclone backend, with the preset settings
 * the backend needs to know beforehand (such as the region).  The page to
 * open goes to target's selector, on the calling thread, as an NSURL.
 * Blocks until the user is done in the browser, so it is called off the
 * main thread; nil and an error when the sign-in failed or was cancelled. */
- (NSDictionary *)settingsForBackend:(NSString *)backend
                              preset:(NSDictionary *)preset
                          linkTarget:(id)target
                            selector:(SEL)selector
                               error:(NSError **)error;

/* Ends a sign-in that is waiting, from any thread. */
- (void)cancel;

@end
