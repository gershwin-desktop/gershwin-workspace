/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The Rewind panel's geometry (S-VIEW-353) and the numbering of its
 * background requests (S-VIEW-357): plain rules without a window. */

#import <Foundation/Foundation.h>

/* UI metrics shared with the other panels of the rewrite. */
static const CGFloat Margin = 20;
static const CGFloat Gap = 12;
static const CGFloat ButtonHeight = 24;
static const CGFloat MinimumButtonWidth = 72;

/* The frames of the panel's parts in its content view (origin bottom left). */
typedef struct {
  NSRect title, snapshots, items, schedule, show, restore, spinner, status;
} GWRewindFrames;

NSSize GWRewindContentSize(void);
NSSize GWRewindMinimumContentSize(void);
GWRewindFrames GWRewindLayoutFrames(NSSize content);

/* A result is shown only if it answers the latest request; beginning a
 * request, also one nothing waits for, drops every pending result. */
@interface GWRewindRequests : NSObject
- (NSUInteger)begin;
- (BOOL)isCurrent:(NSUInteger)request;
@end
