/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* One Info window (Operations.md part 2): a thin view over GWItemInfo.  Its
 * sections are rows of a table, each filled from the model, and every
 * control writes at once through the metadata writers or the operations
 * engine, then reads the item again (S-INSP-201). */

#import <AppKit/AppKit.h>

@class GWInspectorWindowController;

@protocol GWInspectorOwner <NSObject>
- (void)infoWindowWillClose:(GWInspectorWindowController *)controller;
/* Locking that needs the privileged helper (S-INSP-205). */
- (void)infoWindow:(GWInspectorWindowController *)controller
         setLocked:(BOOL)locked
            ofPath:(NSString *)path;
@end

/* The open sections of every window, by English title (S-INSP-005). */
extern NSString *const GWInfoWindowOpenSectionsKey;

@interface GWInspectorWindowController : NSWindowController <NSWindowDelegate, NSTextViewDelegate>

- (instancetype)initWithPath:(NSString *)path owner:(id<GWInspectorOwner>)owner;

@property (nonatomic, readonly, copy) NSString *path;

/* Reads the item again; closes the window when it is gone (S-INSP-301). */
- (void)refresh;
/* The item moved: the window follows it and keeps its place (S-INSP-302). */
- (void)followToPath:(NSString *)path;
/* Shows another item in the same window, as the live Inspector does when
 * the selection changes (S-INSP-502); a pending comment is written first. */
- (void)showItemAtPath:(NSString *)path;
/* Shows an alert titled with the window's title (S-INSP-201). */
- (void)reportFailure:(NSString *)reason;

@end
