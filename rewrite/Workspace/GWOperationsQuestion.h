/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The modal questions of the operations (S-OPS-009, S-OPS-101, S-OPS-109,
 * S-OPS-113) and the refusals before one starts (S-OPS-004 to S-OPS-007).
 * They are the toolkit's alert panel, the one Help > Workspace Help shows;
 * only a question the alert cannot hold, the conflict question with its
 * five choices and checkbox (S-OPS-101), has a panel of its own, and so do
 * the notices, which the alert panel cannot show without a modal session.
 * Questions are shown one at a time, in the order they were asked; an
 * answer is given to the asker's block exactly once. */

#import <AppKit/AppKit.h>

@interface GWOperationsQuestion : NSObject

/* buttons: titles, the default first; the answer is the index of the
 * button pressed (the last one for Escape when cancelIndex is negative,
 * else cancelIndex).  checkboxes: titles, each starting in the state of
 * the NSNumber at its index in states (off when missing); their states
 * come with the answer.  The panel is queued and shown on a later turn of
 * the run loop, so the caller never waits for it (S-OPS-011). */
+ (void)askTitle:(NSString *)title
            text:(NSString *)text
         buttons:(NSArray *)buttons
     cancelIndex:(NSInteger)cancelIndex
      checkboxes:(NSArray *)checkboxes
          states:(NSArray *)states
           reply:(void (^)(NSUInteger index, NSArray *checked))reply;

/* A question with no checkboxes. */
+ (void)askTitle:(NSString *)title
            text:(NSString *)text
         buttons:(NSArray *)buttons
     cancelIndex:(NSInteger)cancelIndex
           reply:(void (^)(NSUInteger index))reply;

/* A confirmation before the work starts (S-OPS-009): as the question above.  A question of
 * its own panel opens under the menu bar like the small dialogs, where one during the work
 * opens in the middle of the screen; the alert panel is placed by the theme. */
+ (void)confirmTitle:(NSString *)title
                text:(NSString *)text
             buttons:(NSArray *)buttons
         cancelIndex:(NSInteger)cancelIndex
               reply:(void (^)(NSUInteger index))reply;

/* An alert with one OK button (S-OPS-004 to S-OPS-007, S-OPS-113). */
+ (void)tellTitle:(NSString *)title text:(NSString *)text;

/* A notice that nothing waits for, in a panel of its own laid out as the
 * alert panel is: it is not queued with the questions, holds up no
 * operation and leaves the key window alone (S-DESK-049). */
+ (void)noteTitle:(NSString *)title text:(NSString *)text;

/* YES while a panel is up or waiting to be shown. */
+ (BOOL)isAsking;

@end
