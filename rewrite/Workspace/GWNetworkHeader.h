/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* S-NET-113: the bar over the shares of a server in a folder window: whom
 * the window is connected as ("Connected as: Guest") and the Connect As...
 * button, which asks for a name and a password. */

#import <AppKit/AppKit.h>

extern const CGFloat GWNetworkHeaderHeight;

@interface GWNetworkHeader : NSView
/* The server entry the window shows; the label follows its user. */
@property (nonatomic, copy) NSString *host;
/* What the label reads. */
- (NSString *)text;
@end
