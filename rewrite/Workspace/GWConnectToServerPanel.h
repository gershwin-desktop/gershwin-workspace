/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Go > Connect to Server (S-NET-201, S-NET-207): a window of its own, as
 * the classic convention has it, with the server address, the recent
 * servers behind a clock button, a "+" that adds the address to the
 * favorite servers listed below it, and Remove, Browse and Connect.  It is
 * laid out by the metrics of the classic dialogs (GWPanelMetrics.h). */

#import <AppKit/AppKit.h>

@class GWServerStore;

@interface GWConnectToServerPanel : NSWindowController
+ (instancetype)sharedPanel;
- (instancetype)initWithStore:(GWServerStore *)store;

/* Shows the window with text in the address field, nil for the newest
 * recent server (or "sftp://" with none, as the old application has it). */
- (void)showWithAddress:(NSString *)text;

/* Connect with a usable address: the window closes and this gets it,
 * written the one way (GWNormalizedServerAddress). */
@property (nonatomic, copy) void (^connectHandler)(NSString *address);
/* Browse: Go > Network. */
@property (nonatomic, copy) void (^browseHandler)(void);

/* What the address field holds. */
- (NSString *)address;
- (void)setAddress:(NSString *)text;

/* The buttons' actions, also for tests. */
- (void)connect:(id)sender;
- (void)browse:(id)sender;
- (void)addFavorite:(id)sender;
- (void)removeFavorite:(id)sender;
- (void)pickRecent:(id)sender;
@end
